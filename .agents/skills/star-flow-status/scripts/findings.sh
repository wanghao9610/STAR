#!/usr/bin/env bash
# Resolve stable findings from explicitly selected reports without changing inputs.
set -u
export LC_ALL=C
source "$(dirname -- "${BASH_SOURCE[0]}")/../../../../.agents/scripts/json.sh" || { echo "${0##*/}: cannot load .agents/scripts/json.sh; run execs/update.sh" >&2; exit 2; }
root='' log=''
reports=()
while [ "$#" -gt 0 ]; do
    case "$1" in
        --root=*) root=${1#--root=}; shift ;;
        --log=*) log=${1#--log=}; shift ;;
        --report=*) reports+=("${1#--report=}"); shift ;;
        --root|--log|--report)
            [ "$#" -ge 2 ] || { echo "Missing value for $1" >&2; exit 2; }
            case "$1" in
                --root) root=$2 ;;
                --log) log=$2 ;;
                --report) reports+=("$2") ;;
            esac
            shift 2 ;;
        -h|--help) echo 'Usage: findings.sh --root ROOT --log LOG [--report REPORT ...]'; exit 0 ;;
        *) echo "Unsupported argument: $1" >&2; exit 2 ;;
    esac
done
[ -n "$root" ] && [ -n "$log" ] || { echo '--root and --log are required' >&2; exit 2; }
root=$(cd "$root" 2>/dev/null && pwd -P) || { echo 'Cannot read root' >&2; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/star-findings.XXXXXX") || exit 2
trap 'rm -rf "$work"' EXIT
: > "$work/origins"
: > "$work/invalid"
: > "$work/rows"
: > "$work/unknowns"
unknown() {
    if [ "$#" -eq 3 ]; then
        star_json_object path "$1" message "$2" finding_id "$3" >> "$work/unknowns"
    else
        star_json_object path "$1" message "$2" >> "$work/unknowns"
    fi
}
# Parse one quoted or unquoted root-relative reference with optional line/anchor.
reference() {
    [[ "$1" =~ [[:cntrl:]] ]] && return 1
    printf '%s\n' "$1" | awk '
    { s = $0; sub(/^[[:space:]]+/, "", s); sub(/[[:space:]]+$/, "", s)
      q = substr(s, 1, 1)
      if (q == "`" || q == "\047" || q == "\042") {
          sub(/(:[1-9][0-9]*)?(#[A-Za-z0-9_.-]+)?$/, "", s)
          if (length(s) < 3 || substr(s, length(s)) != q) exit 1
          s = substr(s, 2, length(s)-2)
      } else if (s ~ /[[:space:]]/) exit 1
      sub(/(:[1-9][0-9]*)?(#[A-Za-z0-9_.-]+)?$/, "", s)
      if (s == "" || s ~ /[[:cntrl:]`\047\042#:]/ || substr(s,1,1) == "/") exit 1
      print s
    }'
}
# Resolve existing symlinks, including links in a missing path's ancestors.
# Traversal is component-wise so a symlink followed by .. has filesystem semantics.
contained() {
    local value pending part base target hops
    value=$(reference "$1") || return 1
    pending=$value
    base=$root
    hops=0
    while [ -n "$pending" ]; do
        case "$pending" in
            */*) part=${pending%%/*}; pending=${pending#*/} ;;
            *) part=$pending; pending= ;;
        esac
        case "$part" in
            ''|.) continue ;;
            ..) base=${base%/*}; [ -n "$base" ] || base=/ ;;
            *)
                if [ "$base" = / ]; then base=/$part; else base=$base/$part; fi
                if [ -L "$base" ]; then
                    hops=$((hops + 1)); [ "$hops" -le 40 ] || return 1
                    target=$(readlink "$base") || return 1
                    base=${base%/*}; [ -n "$base" ] || base=/
                    if [ -n "$pending" ]; then pending=$target/$pending; else pending=$target; fi
                    case "$pending" in /*) base=/; pending=${pending#/} ;; esac
                fi ;;
        esac
    done
    if [ "$root" = / ]; then
        normalized=${base#/}
    else case "$base" in
        "$root") normalized= ;;
        "$root"/*) normalized=${base#"$root"/} ;;
        *) return 1 ;;
    esac; fi
    absolute=$base
}
log_key() {
    contained "$1" || return 1
    case "$normalized" in wkdrs/dropped/*) key=wkdrs/${normalized#wkdrs/dropped/} ;; *) key=$normalized ;; esac
    [[ "$key" =~ ^wkdrs/([A-Za-z0-9][A-Za-z0-9_.-]*)/EXEC_LOG\.md$ ]] || return 1
    run=${BASH_REMATCH[1]}
}
evidence_path() {
    local prefix remainder owner alternate
    contained "$1" || { error='expected one contained root-relative path'; return 1; }
    [ -e "$absolute" ] && return 0
    case "$normalized" in
        metds/plans/*) prefix=metds/plans/ ;;
        wkdrs/*) prefix=wkdrs/ ;;
        tasks/*) prefix=tasks/ ;;
        execs/scpts/*) prefix=execs/scpts/ ;;
        *) error='matching row evidence does not exist'; return 1 ;;
    esac
    remainder=${normalized#"$prefix"}
    case "$remainder" in dropped/*) remainder=${remainder#dropped/}; alternate=$prefix$remainder ;; *) alternate=${prefix}dropped/$remainder ;; esac
    owner=${remainder%%/*}
    case "$prefix" in
        metds/plans/) [[ "$remainder" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*_plan\.md$ ]] || return 1 ;;
        execs/scpts/) [[ "$remainder" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*\.sh$ ]] || return 1 ;;
        *) [[ "$owner" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*$ ]] || return 1 ;;
    esac
    [ "$owner" != dropped ] || return 1
    if [ "$prefix" = wkdrs/ ]; then
        case "$owner" in reviews|results|digests|release|env_*|ideas_*|refs_*) return 1 ;; esac
    fi
    contained "$alternate" || { error='evidence fallback escapes root'; return 1; }
    [ -e "$absolute" ] || return 1
}
# Strip comments and fenced examples before either parser sees Markdown.
visible() {
    awk '
    { s=$0; sub(/\r$/, "", s); out=""
      while (length(s)) {
        if (comment) { i=index(s,"-->"); if (!i) {s=""; break}; s=substr(s,i+3); comment=0 }
        else { i=index(s,"<!--"); if (!i) {out=out s; break}; out=out substr(s,1,i-1); s=substr(s,i+4); comment=1 }
      }
      if (out ~ /^ ? ? ?(```|~~~)/) {
        token=out; sub(/^ ? ? ?/,"",token); ch=substr(token,1,1); count=0
        while (substr(token,count+1,1)==ch) count++
        if (!fence) {fence=ch; width=count}
        else if (ch==fence && count>=width && substr(token,count+1) ~ /^[[:space:]]*$/) fence=""
        next
      }
      if (!fence) print out
    }' "$1"
}
source=$log
if contained "$log"; then source=$normalized; fi
if log_key "$source"; then
    source_key=$key
    if [ -f "$absolute" ] && [ -r "$absolute" ]; then
        visible "$absolute" | awk -v run="$run" '
        /^#{1,2}[[:space:]]/ { notes=(tolower($0) ~ /^##[[:space:]]+(notes([^A-Za-z0-9_]|$)|备注|笔记)/) }
        { if (!notes || $0 !~ /^[[:space:]]*[-*][[:space:]]+\*\*(Plan-level finding|方向性信号)\*\*/) next
          s=$0; sub(/^[[:space:]]*[-*][[:space:]]+\*\*(Plan-level finding|方向性信号)\*\*[[:space:]]*/,"",s)
          id=""; if (s ~ /^`[^`]+`/) { id=s; sub(/^`/,"",id); sub(/`.*/,"",id) }
          good=(s ~ /^`[A-Za-z0-9][A-Za-z0-9_.-]*:PF[1-9][0-9]*`[[:space:]]*(—|--|:|：)[[:space:]]*[^[:space:]]/ && index(id,run ":PF")==1)
          print (good ? "origin" : "bad") "\t" id
        }' > "$work/origin-events"
        while IFS="$(printf '\t')" read -r type finding; do
            if [ "$type" = origin ]; then
                if grep -Fxq "$finding" "$work/origins"; then
                    printf '%s\n' "$finding" >> "$work/invalid"
                    unknown "$source" 'Duplicate origin ID; executor must reconcile it.' "$finding"
                else printf '%s\n' "$finding" >> "$work/origins"; fi
            else
                if [ -n "$finding" ]; then
                    printf '%s\n' "$finding" >> "$work/invalid"
                    unknown "$source" 'Legacy/malformed finding: executor must reconcile the origin and assign a stable run-scoped ID; do not invent one.' "$finding"
                else unknown "$source" 'Legacy/malformed finding: executor must reconcile the origin and assign a stable run-scoped ID; do not invent one.'; fi
            fi
        done < "$work/origin-events"
    else unknown "$source" 'Cannot read execution log.'; fi
else unknown "$log" 'Unsupported execution log path: expected a contained live/dropped execution log.'; fi
for report in ${reports[@]+"${reports[@]}"}; do
    if ! contained "$report"; then unknown "$report" 'expected one contained root-relative path'; continue; fi
    relative=$normalized
    if [ ! -f "$absolute" ] || [ ! -r "$absolute" ]; then unknown "$relative" 'Cannot read report.'; continue; fi
    visible "$absolute" | awk -v origins="$work/origins" '
    function trim(s) {sub(/^[[:space:]]+/,"",s); sub(/[[:space:]]+$/,"",s); return s}
    function has_closing_ticks(s, pos, k,    j, len, run) {
        len = length(s)
        for (j = pos; j <= len; j++) {
            if (substr(s, j, 1) == "`") {
                run = 0
                while (j + run <= len && substr(s, j + run, 1) == "`") run++
                if (run == k) return 1
                j += run - 1
            }
        }
        return 0
    }
    # Split a Markdown table row into c[1..n], honoring escaped pipes (\|) and
    # pipes inside balanced inline-code spans (`... | ...`).
    function split_cells(s, c,    i, len, ch, k, code_ticks, bs, cell, n, ended_pipe) {
        split("", c); n = 0; cell = ""; code_ticks = 0; bs = 0; ended_pipe = 0
        if (substr(s, 1, 1) == "|") s = substr(s, 2)
        len = length(s)
        for (i = 1; i <= len; i++) {
            ch = substr(s, i, 1)
            if (code_ticks > 0) {
                if (ch == "`") {
                    k = 0
                    while (i + k <= len && substr(s, i + k, 1) == "`") k++
                    cell = cell substr(s, i, k)
                    if (k == code_ticks) code_ticks = 0
                    i += k - 1
                } else {
                    cell = cell ch
                }
                continue
            }
            if (ch == "\\") {
                bs++
                cell = cell ch
                continue
            }
            if (ch == "|") {
                if (bs % 2 == 1) {
                    cell = substr(cell, 1, length(cell) - 1) "|"
                    bs = 0
                    continue
                }
                bs = 0
                c[++n] = trim(cell)
                cell = ""
                if (i == len) { ended_pipe = 1; break }
                continue
            }
            bs = 0
            if (ch == "`") {
                k = 0
                while (i + k <= len && substr(s, i + k, 1) == "`") k++
                cell = cell substr(s, i, k)
                if (has_closing_ticks(s, i + k, k)) code_ticks = k
                i += k - 1
                continue
            }
            cell = cell ch
        }
        if (!ended_pipe) c[++n] = trim(cell)
        return n
    }
    function emit_bad(id) { print "bad"; print id; print ""; print ""; print ""; print "" }
    BEGIN {while ((getline id < origins)>0) known[id]=1; close(origins)}
    /^#{1,2}[[:space:]]/ {if (header==1) emit_bad(""); section=($0 ~ /^##[[:space:]]+4(\.|、|．|:|：|\)|）|[[:space:]]|$)/); header=0; next}
    {if (!section) next
     s=trim($0)
     if (index(s,"|")==0) {if (s!="" && header==1) emit_bad(""); if (s!="" || header==2) header=0; next}
     n=split_cells(s, c)
     id=c[1]; gsub(/^`|`$/,"",id)
     if (header==2 && n!=5 && !(id in known) && $0 !~ /^[[:space:]]*\|/ && $0 !~ /\|[[:space:]]*$/) {header=0; next}
     exact=(n==5 && c[1]=="finding_id" && c[2]=="source_log" && c[3]=="disposition" && c[4]=="decision" && c[5]=="evidence")
     if (exact) {if(header==1) emit_bad(""); header=1; next}
     sep=(n==5); for(i=1;i<=n;i++) if(c[i] !~ /^:?-{3,}:?$/) sep=0
     if (header==1 && sep) {header=2; next}
     attempted=0; for(i=1;i<=n;i++) if(c[i]=="finding_id" || c[i]=="source_log" || c[i]=="disposition") attempted=1
     if (header==1 || attempted || (header!=2 && (id in known))) {emit_bad(id in known ? id : ""); header=0; next}
     if (header!=2) next
     if(n!=5) {emit_bad(id in known ? id : ""); next}
     if (!(id in known)) next
     print "row"
     print id
     print c[2]
     print c[3]
     print c[4]
     print c[5]
    }
    END {if(header==1) emit_bad("")}' > "$work/report-events"
    while IFS= read -r type && IFS= read -r finding && IFS= read -r origin && IFS= read -r disposition && IFS= read -r decision && IFS= read -r evidence; do
        if [ "$type" = bad ]; then
            [ -z "$finding" ] || printf '%s\n' "$finding" >> "$work/invalid"
            unknown "$relative" 'Unsupported finding decision table; use the five exact machine column names.'
            continue
        fi
        if ! log_key "$origin"; then
            printf '%s\n' "$finding" >> "$work/invalid"
            unknown "$relative" 'source_log must name a contained live/dropped execution log' "$finding"
            continue
        fi
        [ "$key" = "$source_key" ] || continue
        if { [ "$disposition" != resolved ] && [ "$disposition" != deferred ]; } || [ -z "$decision" ]; then
            printf '%s\n' "$finding" >> "$work/invalid"
            unknown "$relative" 'matching row needs an explicit disposition and decision' "$finding"
            continue
        fi
        error='matching row evidence does not exist'
        if ! evidence_path "$evidence"; then
            printf '%s\n' "$finding" >> "$work/invalid"
            unknown "$relative" "$error" "$finding"
            continue
        fi
        printf '%s\n%s\n%s\n' "$finding" "$disposition" "$decision" >> "$work/rows"
    done < "$work/report-events"
done
star_json_new '
    ids=array(); n=split(a(1),lines,"\n"); for(i=1;i<=n;i++) if(lines[i]!="") {x=string(lines[i]); if(!contains(ids,x)) add(ids,x)}
    ids=sorted(ids,"",0); n=split(a(2),lines,"\n"); for(i=1;i<=n;i++) bad[lines[i]]=1
    rows=array(); nr=split(a(3),rlines,"\n")
    for(i=1;i+2<=nr;i+=3) {
        if(rlines[i]=="") continue
        row=object(); put(row,"finding",string(rlines[i])); put(row,"disposition",string(rlines[i+1])); put(row,"decision",string(rlines[i+2])); add(rows,row)
    }
    unknowns=stream(a(4)); open=array(); resolved=array()
    for(i=0;i<size(ids);i++) {
        id=val(get(ids,i)); decisions=array()
        for(j=0;j<size(rows);j++) { row=get(rows,j); x=get(row,"decision"); if(field(row,"finding")==id && field(row,"disposition")=="resolved" && !contains(decisions,x)) add(decisions,x) }
        if(size(decisions)>1) { x=object(); put(x,"path",string(a(5))); put(x,"finding_id",string(id)); put(x,"message",string("Conflicting resolved decisions; reconcile explicit decisions.")); add(unknowns,x) }
        else if(!bad[id]) add(size(decisions) ? resolved : open,string(id))
    }
    r=object(); put(r,"open",open); put(r,"resolved",resolved); put(r,"unknowns",sorted(unknowns,"path,finding_id,message",1)); print json(r)
    if(size(unknowns)) exit 2
' "$(cat "$work/origins")" "$(cat "$work/invalid")" "$(cat "$work/rows")" "$(cat "$work/unknowns")" "$source"
