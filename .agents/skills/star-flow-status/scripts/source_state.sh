#!/usr/bin/env bash
# Bind an owned Markdown artifact to explicit source contents. Bash 3.2, awk, git.
# check is read-only and never starts the interpreter: 0 current, 1 stale, 2 unknown.
set -euo pipefail
export LC_ALL=C
source "$(dirname -- "${BASH_SOURCE[0]}")/../../../../.agents/scripts/json.sh" || { echo "${0##*/}: cannot load .agents/scripts/json.sh; run execs/update.sh" >&2; exit 2; }

result() { star_json_object status "$1" reason "$2"; }
unknown() { result unknown "$1"; exit 2; }
stale() { result stale "$1"; exit 1; }
usage() {
    printf '%s\n' \
        'Usage: source_state.sh --root ROOT record ARTIFACT --kind KIND [--reason TEXT] [--runtime ABSOLUTE_PYTHON] SOURCE...' \
        '       source_state.sh --root ROOT check ARTIFACT --kind KIND [--runtime ABSOLUTE_PYTHON] [--require PATH ...]' \
        '       source_state.sh --root ROOT clear ARTIFACT --kind analysis-exemption' \
        'Kinds: analysis, results, method, environment, analysis-exemption.' \
        'Sources: --file PATH, --document PATH, --plan PATH, --method-plan PATH, --report PATH, --exemption PATH.' \
        'Paths are root-relative files. Results check --report analyses and --exemption execution records recursively.'
}
[[ ${1:-} != --help && ${1:-} != -h ]] || { usage; exit 0; }
[[ ${1:-} == --root && -n ${2:-} ]] || unknown '--root is required'
root=$(cd -- "$2" 2>/dev/null && pwd -P) || unknown 'root is unavailable'
shift 2
[[ $# -ge 2 ]] || unknown 'action and artifact are required'
action=$1; artifact=$2; shift 2
valid_path() {
    case "$1" in ''|/*|.|..|../*|*/../*|*/..|./*|*/./*|*/.|*$'\n'*|*$'\r'*|*$'\t'*) return 1 ;; esac
}
valid_path "$artifact" || unknown 'invalid artifact path'
[[ -f "$root/$artifact" && ! -L "$root/$artifact" ]] || unknown 'artifact must be an existing regular Markdown file'
artifact_parent=$(cd -- "$(dirname -- "$root/$artifact")" && pwd -P) || unknown 'artifact parent is unavailable'
[[ $artifact_parent == "$root" || $artifact_parent == "$root/"* ]] || unknown 'artifact resolves outside the selected checkout'
kind=''; reason=''; runtime=''; sources=(); modes=(); required=()
while [[ $# -gt 0 ]]; do
    [[ $# -ge 2 ]] || unknown 'missing option value'
    case "$1" in
        --kind) [[ -z $kind ]] || unknown 'duplicate kind'; kind=$2 ;;
        --reason) reason=$2 ;;
        --runtime) [[ -z $runtime ]] || unknown 'duplicate runtime'; runtime=$2 ;;
        --file|--document|--plan|--method-plan|--report|--exemption)
            [[ $action == record ]] || unknown 'source options belong to record'
            valid_path "$2" && [[ $2 != "$artifact" ]] || unknown 'invalid or self-referencing source'
            modes+=("${1#--}"); sources+=("$2") ;;
        --require)
            [[ $action == check ]] || unknown '--require belongs to check'
            valid_path "$2" || unknown 'invalid required source'; required+=("$2") ;;
        *) unknown 'unsupported option' ;;
    esac
    shift 2
done
artifact_matches_kind() {
    local owner
    case "$kind" in
        analysis)
            [[ $artifact =~ ^wkdrs/(dropped/)?([^/]+)/EXPT_ANALYSIS_[^/]+\.md$ ]] || return 1
            owner=${BASH_REMATCH[2]}
            case "$owner" in dropped|reviews|results|digests|release|env_*|ideas_*|refs_*) return 1 ;; esac ;;
        results)
            [[ $artifact =~ ^wkdrs/results/results[^/]*\.md$ ]] ;;
        method)
            case "$artifact" in
                metds/overview.md|metds/dataset.md|metds/framework.md|metds/training.md|metds/evaluation.md) return 0 ;;
                *) return 1 ;;
            esac ;;
        environment)
            [[ $artifact =~ ^wkdrs/env_[^/]+/ENV_REPORT\.md$ ]] ;;
        analysis-exemption)
            [[ $artifact =~ ^wkdrs/(dropped/)?([^/]+)/EXEC_LOG\.md$ ]] || return 1
            owner=${BASH_REMATCH[2]}
            case "$owner" in dropped|reviews|results|digests|release|env_*|ideas_*|refs_*) return 1 ;; esac ;;
        *) return 1 ;;
    esac
}
artifact_matches_kind || unknown 'artifact path does not match its kind'

# Match findings.sh's live <-> dropped/ path equivalence across the four drop-owned layouts.
alternate_drop_path() {
    local p=$1 prefix remainder owner alternate
    case "$p" in
        metds/plans/*) prefix=metds/plans/ ;;
        wkdrs/*) prefix=wkdrs/ ;;
        tasks/*) prefix=tasks/ ;;
        execs/scpts/*) prefix=execs/scpts/ ;;
        *) return 1 ;;
    esac
    remainder=${p#"$prefix"}
    case "$remainder" in
        dropped/*) remainder=${remainder#dropped/}; alternate=$prefix$remainder ;;
        *) alternate=${prefix}dropped/$remainder ;;
    esac
    owner=${remainder%%/*}
    case "$prefix" in
        metds/plans/) [[ $remainder =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*_plan\.md$ ]] || return 1 ;;
        execs/scpts/) [[ $remainder =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*\.sh$ ]] || return 1 ;;
        *) [[ $owner =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*$ ]] || return 1 ;;
    esac
    [[ $owner != dropped ]] || return 1
    if [[ $prefix == wkdrs/ ]]; then
        case "$owner" in reviews|results|digests|release|env_*|ideas_*|refs_*) return 1 ;; esac
    fi
    printf '%s\n' "$alternate"
}
# Component-wise symlink resolution verifying fallback paths stay inside $root.
within_root() {
    local pending=$1 part base=$root target hops=0
    while [[ -n $pending ]]; do
        case "$pending" in
            */*) part=${pending%%/*}; pending=${pending#*/} ;;
            *) part=$pending; pending='' ;;
        esac
        case "$part" in
            ''|.) continue ;;
            ..) base=${base%/*}; [[ -n $base ]] || base=/ ;;
            *)
                if [[ $base == / ]]; then base=/$part; else base=$base/$part; fi
                if [[ -L $base ]]; then
                    hops=$((hops + 1)); [[ $hops -le 40 ]] || return 1
                    target=$(readlink "$base") || return 1
                    base=${base%/*}; [[ -n $base ]] || base=/
                    if [[ -n $pending ]]; then pending=$target/$pending; else pending=$target; fi
                    case "$pending" in /*) base=/; pending=${pending#/} ;; esac
                fi ;;
        esac
    done
    [[ $root == / || $base == "$root" || $base == "$root/"* ]]
}

# Shared AWK helper for canonical live <-> dropped/ path equivalence.
DROP_KEY_AWK='
function drop_key(p,    prefix, rem, owner) {
    if (index(p, "metds/plans/") == 1) prefix = "metds/plans/"
    else if (index(p, "wkdrs/") == 1) prefix = "wkdrs/"
    else if (index(p, "tasks/") == 1) prefix = "tasks/"
    else if (index(p, "execs/scpts/") == 1) prefix = "execs/scpts/"
    else return p
    rem = substr(p, length(prefix) + 1)
    if (index(rem, "dropped/") != 1) return p
    rem = substr(rem, 9)
    owner = rem; sub(/\/.*/, "", owner)
    if (prefix == "metds/plans/") { if (rem !~ /^[A-Za-z0-9][A-Za-z0-9_.-]*_plan\.md$/) return p }
    else if (prefix == "execs/scpts/") { if (rem !~ /^[A-Za-z0-9][A-Za-z0-9_.-]*\.sh$/) return p }
    else { if (owner !~ /^[A-Za-z0-9][A-Za-z0-9_.-]*$/) return p }
    if (owner == "dropped") return p
    if (prefix == "wkdrs/" && owner ~ /^(reviews|results|digests|release|env_.*|ideas_.*|refs_.*)$/) return p
    return prefix rem
}
'

# The reserved block is always data. Duplicate, unclosed or malformed blocks fail.
without_state() {
    awk -v preserve="${2:-0}" '
        { raw=$0; sub(/\r$/, "") }
        $0 == "<!-- star-source-state" { if (seen++) exit 2; inside=1; next }
        inside && $0 == "-->" { inside=0; next }
        !inside { print preserve ? raw : $0 }
        END { if (inside) exit 2 }
    ' "$1"
}
metadata() {
    awk '
        { sub(/\r$/, "") }
        $0 == "<!-- star-source-state" { if (seen++) exit 2; inside=1; next }
        inside && $0 == "-->" { inside=0; next }
        inside { print }
        END { if (inside || seen != 1) exit 2 }
    ' "$1" | star_json_eval 'if(type(r)!="object") exit 2; print json(r)' 2>/dev/null
}
canonical() {
    local mode=$1
    awk -v mode="$mode" '
        function strip_comment(s,    i, c, q, out) {
            q = ""; out = ""
            for (i = 1; i <= length(s); i++) {
                c = substr(s, i, 1)
                if (q == "\"" && c == "\\") { out = out c substr(s, ++i, 1); continue }
                if (q == "\047" && c == q && substr(s, i + 1, 1) == q) { out = out c c; i++; continue }
                if (q != "" && c == q) q = ""
                else if (q == "" && (c == "\"" || c == "\047") && out == "") q = c
                else if (q == "" && c == "#" && (i == 1 || substr(s, i - 1, 1) ~ /[[:space:]]/)) break
                out = out c
            }
            sub(/^[[:space:]]+/, "", out)
            sub(/[[:space:]]+$/, "", out)
            return out
        }
        function unquote(s) {
            if (length(s) >= 2 && substr(s, 1, 1) == "\"" && substr(s, length(s)) == "\"") {
                s = substr(s, 2, length(s) - 2)
                gsub(/\\"/, "\"", s); gsub(/\\\\/, "\\", s)
            } else if (length(s) >= 2 && substr(s, 1, 1) == "\047" && substr(s, length(s)) == "\047") {
                s = substr(s, 2, length(s) - 2)
                gsub(/\047\047/, "\047", s)
            }
            return s
        }
        { sub(/\r$/, "") }
        NR == 1 && $0 ~ /^---[[:space:]]*$/ { front=1; next }
        front && $0 ~ /^---[[:space:]]*$/ { front=0; next }
        front {
            if ($0 ~ /^-([[:space:]]|$)/) { if (keep) print; next }
            if ($0 ~ /^[^[:space:]#][^:]*:/) {
                key=$0; sub(/:.*/, "", key)
                keep=key !~ /^(model_id|model_trail|created|started|updated|generated|analyzed|merged)$/
                if (mode == "plan" || mode == "method-plan") {
                    keep=key ~ /^(parent|prefix|children|depends_on|traces_to|dropped|language)$/
                    if (mode == "method-plan" && key ~ /^(status|exec_status)$/) keep=1
                    if (mode == "method-plan" && key == "finalized") {
                        value=$0; sub(/^[^:]*:[[:space:]]*/, "", value)
                        value=unquote(strip_comment(value))
                        if (value != "" && tolower(value) != "null" && value != "~" && tolower(value) != "false" && value != "—") print "finalized: present"
                    }
                }
                if (keep) print
            } else if (keep && $0 ~ /^[[:space:]]+[^#[:space:]]/) print
            next
        }
        /^#+ / && (mode == "plan" || mode == "method-plan") {
            heading=$0; sub(/ .*/, "", heading); level=length(heading)
            if (skip && level <= skip) skip=0
            title=$0; sub(/^#+[[:space:]]+/, "", title)
            if (title ~ /^([0-9]+[.)]?[[:space:]]+)?(Revision History|修订历史|修订记录)[[:space:]]*$/) skip=level
        }
        !skip { print }
        END { if (front) exit 2 }
    '
}
frontmatter_value() {
    local raw
    raw=$(awk -v key="$2" '
        function uncomment(s,    i, c, q, out) {
            q = ""; out = ""
            for (i = 1; i <= length(s); i++) {
                c = substr(s, i, 1)
                if (q == "\"" && c == "\\") {
                    if (i == length(s)) exit 2
                    out = out c substr(s, ++i, 1); continue
                }
                if (q == "\047" && c == q && substr(s, i + 1, 1) == q) { out = out c c; i++; continue }
                if (q != "" && c == q) q = ""
                else if (q == "" && (c == "\"" || c == "\047") && out == "") q = c
                else if (q == "" && c == "#" && (i == 1 || substr(s, i - 1, 1) ~ /[[:space:]]/)) break
                out = out c
            }
            if (q != "") exit 2
            sub(/[[:space:]]+$/, "", out)
            return out
        }
        { sub(/\r$/, "") }
        NR == 1 { if ($0 !~ /^---[[:space:]]*$/) exit 2; front=1; next }
        front && $0 ~ /^---[[:space:]]*$/ { front=0; exit }
        front && index($0,key ":") == 1 { value=$0; sub(/^[^:]*:[[:space:]]*/, "", value); print uncomment(value); count++ }
        END { if (front || count != 1) exit 2 }
    ' "$1") || return 2
    case "$raw" in
        \"*) printf '%s\n' "$raw" | star_json_eval 'if(type(r)!="string") exit 2; raw(r)' ;;
        \'*) printf '%s\n' "$raw" | awk '{ if ($0 !~ /^\047([^\047]|\047\047)*\047$/) exit 2; s=substr($0,2,length($0)-2); gsub(/\047\047/,"\047",s); print s }' ;;
        *) printf '%s\n' "$raw" ;;
    esac
}
existing_metadata_valid() {
    if awk '{ sub(/\r$/, "") } $0 == "<!-- star-source-state" { found=1; exit } END { exit !found }' "$root/$artifact"; then
        metadata "$root/$artifact" | binding_valid basic >/dev/null 2>&1 || return 2
    fi
}
hash_stream() { git -C "$root" hash-object --stdin 2>/dev/null; }
hash_file() { git -C "$root" hash-object --no-filters -- "$1" 2>/dev/null; }
document_hash() { without_state "$1" | canonical "$2" | hash_stream; }
source_hash() {
    local path=$1 mode=$2 resolved=$1 alt='' digest binding source_kind rc=0
    if [[ ! -e "$root/$path" && ! -L "$root/$path" ]]; then
        if alt=$(alternate_drop_path "$path"); then
            if [[ -e "$root/$alt" || -L "$root/$alt" ]]; then
                within_root "$alt" || return 2
                resolved=$alt
            fi
        fi
    fi
    [[ ! "$root/$resolved" -ef "$root/$artifact" ]] || return 2
    if [[ $mode == file && ! -e "$root/$resolved" && ! -L "$root/$resolved" ]]; then
        printf 'missing\n' | hash_stream
        return
    fi
    [[ -f "$root/$resolved" && -r "$root/$resolved" ]] || return 2
    case "$mode" in
        file)
            digest=$(hash_file "$root/$resolved") || return 2
            printf 'file\t%s\n' "$digest" | hash_stream ;;
        document|plan|method-plan) document_hash "$root/$resolved" "$mode" ;;
        report|exemption)
            [[ $kind == results ]] || return 2
            source_kind=analysis; [[ $mode != exemption ]] || source_kind=analysis-exemption
            bash "${BASH_SOURCE[0]}" --root "$root" check "$resolved" --kind "$source_kind" >/dev/null || rc=$?
            if [[ $rc -eq 1 ]]; then return 1; fi
            if [[ $rc -ne 0 ]]; then return 2; fi
            # A refreshed analysis may retain rounded values but bind new evidence.
            digest=$(document_hash "$root/$resolved" document) || return 2
            binding=$(metadata "$root/$resolved" | star_json_eval 'put(r,"sources",sorted(get(r,"sources"),"path,mode",0)); print json(r)') || return 2
            printf '%s\n%s\n' "$digest" "$binding" | hash_stream ;;
        *) return 2 ;;
    esac
}
runtime_hash() {
    local python=$1 prefix file digest expected actual rc=0
    local -a files=() rels=()
    [[ $python == /* && -f $python && -x $python && $python != *$'\n'* && $python != *$'\t'* && $python != *$'\r'* ]] || return 2
    prefix=$(cd -- "$(dirname -- "$python")/.." && pwd -P) || return 2
    for file in "$prefix"/pyvenv.cfg "$prefix"/conda-meta/*.json \
        "$prefix"/lib/python*/site-packages/*.dist-info/METADATA \
        "$prefix"/lib/python*/site-packages/*.egg-info/PKG-INFO \
        "$prefix"/lib/python*/site-packages/*.egg-info \
        "$prefix"/lib/python*/site-packages/*.egg-link \
        "$prefix"/Lib/site-packages/*.dist-info/METADATA \
        "$prefix"/Lib/site-packages/*.egg-info/PKG-INFO; do
        [[ -f $file ]] || continue
        [[ $file != *$'\n'* && $file != *$'\r'* ]] || return 2
        files+=("$file")
        rels+=("${file#"$prefix"/}")
    done
    rt_tmpdir=$(mktemp -d "${TMPDIR:-/tmp}/star-runtime.XXXXXX") || return 2
    trap 'rm -rf -- "${rt_tmpdir:-}"' EXIT
    # All paths are absolute (leading '/'), so git --stdin-paths never unquotes them.
    printf '%s\n' "$python" ${files[@]+"${files[@]}"} > "$rt_tmpdir/paths"
    if ! git -C "$root" hash-object --no-filters --stdin-paths < "$rt_tmpdir/paths" > "$rt_tmpdir/digests" 2>/dev/null; then
        rm -rf -- "$rt_tmpdir"; rt_tmpdir=''; return 2
    fi
    expected=$((1 + ${#files[@]}))
    actual=$(wc -l < "$rt_tmpdir/digests" | tr -d ' ')
    if [[ $actual != "$expected" ]]; then
        rm -rf -- "$rt_tmpdir"; rt_tmpdir=''; return 2
    fi
    {
        IFS= read -r digest < "$rt_tmpdir/digests"
        printf 'interpreter\t%s\t%s\n' "$python" "$digest"
        if [[ ${#rels[@]} -gt 0 ]]; then
            printf '%s\n' "${rels[@]}" > "$rt_tmpdir/rels"
            tail -n +2 "$rt_tmpdir/digests" | paste "$rt_tmpdir/rels" -
        fi
    } | hash_stream || rc=$?
    rm -rf -- "$rt_tmpdir"
    rt_tmpdir=''
    return "$rc"
}
binding_valid() {
    star_json_awk "$DROP_KEY_AWK"'
    function digest(id) { return type(id)=="string" && val(id) ~ /^([0-9a-f]{40}|[0-9a-f]{64})$/ }
    END {
        r=document(); src=get(r,"sources")
        if(type(r)!="object" || type(get(r,"schema"))!="number" || field(r,"schema")!=1 || field(r,"kind")!=a(1) || drop_key(field(r,"artifact"))!=drop_key(a(2)) || !digest(get(r,"digest")) || type(get(r,"reason"))!="string" || type(get(r,"runtime"))!="string" || type(get(r,"runtime_digest"))!="string" || type(src)!="array" || !size(src)) exit 1
        for(i=0;i<size(src);i++) {
            x=get(src,i); path=field(x,"path"); mode=field(x,"mode")
            if(type(get(x,"path"))!="string" || path ~ /[\n\r\t]/ || mode !~ /^(file|document|plan|method-plan|report|exemption)$/ || !digest(get(x,"digest")) || seen[path]++) exit 1
        }
        if(a(3)=="basic") exit 0
        if(a(1)=="analysis-exemption" && field(r,"reason")=="") exit 1
        if(a(1)=="environment") { if(substr(field(r,"runtime"),1,1)!="/" || field(r,"runtime") ~ /[\n\r\t]/ || !digest(get(r,"runtime_digest"))) exit 1 }
        else if(field(r,"runtime")!="" || field(r,"runtime_digest")!="") exit 1
    }' "$kind" "$artifact" "${1:-check}"
}
scope_valid() {
    star_json_eval '
        src=get(r,"sources"); for(i=0;i<size(src);i++) modes[field(get(src,i),"mode")]++
        kind=a(1)
        if(kind=="method") { if(!modes["method-plan"] || modes["method-plan"]+modes["file"]!=size(src)) exit 1 }
        else if(kind=="results") { if(!modes["report"]) exit 1 }
        else if(kind=="analysis" || kind=="analysis-exemption") { if(!modes["plan"] || !(modes["file"]+modes["document"]) || modes["report"] || modes["exemption"]) exit 1 }
        else if(modes["file"]+modes["document"]!=size(src)) exit 1
    ' "$kind"
}

case "$action" in
    clear)
        [[ $kind == analysis-exemption && -z $runtime && -z $reason ]] || unknown 'only the executor may clear an analysis exemption'
        existing_metadata_valid || unknown 'malformed source binding; preserve it for reconciliation'
        original=$(hash_file "$root/$artifact") || unknown 'artifact unreadable'
        temporary=$(mktemp "$(dirname -- "$root/$artifact")/.source-state.XXXXXX")
        trap 'rm -f -- "$temporary"' EXIT
        cp -p -- "$root/$artifact" "$temporary"
        without_state "$root/$artifact" 1 > "$temporary" || unknown 'malformed source block; preserve it for reconciliation'
        [[ $(hash_file "$root/$artifact") == "$original" ]] || unknown 'artifact changed during clearing'
        mv -- "$temporary" "$root/$artifact"
        result cleared 'exemption binding removed; execution history retained'
        ;;
    record)
        existing_metadata_valid || unknown 'malformed source binding; preserve it for reconciliation'
        [[ ${#sources[@]} -gt 0 ]] || unknown 'record requires explicit sources'
        [[ $kind != analysis-exemption || -n $reason ]] || unknown 'analysis exemption requires a reason'
        if [[ $kind == analysis-exemption ]]; then
            [[ $(frontmatter_value "$root/$artifact" status) == done ]] || unknown 'only a completed run can receive an analysis exemption'
        fi
        [[ $kind != environment || -n $runtime ]] || unknown 'environment record requires its verified interpreter'
        [[ $kind == environment || -z $runtime ]] || unknown 'runtime is only valid for environment records'
        source_digests=()
        for ((i=0; i<${#sources[@]}; i++)); do
            digest=$(source_hash "${sources[i]}" "${modes[i]}") || unknown "cannot bind source: ${sources[i]}"
            source_digests+=("$digest")
        done
        entries=$(
            for ((i=0; i<${#sources[@]}; i++)); do
                printf '%s\n%s\n%s\n' "${sources[i]}" "${modes[i]}" "${source_digests[i]}"
            done | star_json_awk '
                END {
                    r = array()
                    n = split(input, lines, "\n")
                    for (i = 1; i + 2 <= n; i += 3) {
                        p = lines[i]; m = lines[i+1]; d = lines[i+2]
                        if (seen[p]++) exit 1
                        x = object()
                        put(x, "path", string(p))
                        put(x, "mode", string(m))
                        put(x, "digest", string(d))
                        add(r, x)
                    }
                    print json(sorted(r, "path,mode", 0))
                }
            '
        ) || unknown 'duplicate sources'
        runtime_digest=''
        if [[ $kind == environment ]]; then
            [[ $(frontmatter_value "$root/$artifact" status) == verified ]] || unknown 'only a verified environment can be recorded'
            declared_runtime=$(frontmatter_value "$root/$artifact" interpreter) || unknown 'report must identify its verified interpreter'
            [[ $declared_runtime == "$runtime" ]] || unknown 'runtime does not match the interpreter verified in the report'
            runtime_digest=$(runtime_hash "$runtime") || unknown 'verified interpreter or package metadata unavailable'
        fi
        original=$(hash_file "$root/$artifact") || unknown 'artifact unreadable'
        digest=$(document_hash "$root/$artifact" document) || unknown 'invalid existing source block'
        state=$(star_json_new 'r=object(); put(r,"schema",number(1)); put(r,"kind",string(a(1))); put(r,"artifact",string(a(2))); put(r,"digest",string(a(3))); put(r,"reason",string(a(4))); put(r,"runtime",string(a(5))); put(r,"runtime_digest",string(a(6))); put(r,"sources",parse(a(7))); print json(r)' "$kind" "$artifact" "$digest" "$reason" "$runtime" "$runtime_digest" "$entries")
        scope_valid <<<"$state" || unknown 'source modes do not cover this artifact kind'
        temporary=$(mktemp "$(dirname -- "$root/$artifact")/.source-state.XXXXXX")
        trap 'rm -f -- "$temporary"' EXIT
        cp -p -- "$root/$artifact" "$temporary"
        without_state "$root/$artifact" 1 > "$temporary" || unknown 'invalid existing source block'
        printf '<!-- star-source-state\n%s\n-->\n' "$state" >> "$temporary"
        [[ $(hash_file "$root/$artifact") == "$original" ]] || unknown 'artifact changed during recording'
        mv -- "$temporary" "$root/$artifact"
        result current 'sources recorded after producer verification'
        ;;
    check)
        state=$(metadata "$root/$artifact") || unknown 'missing or malformed source binding; producer verification is required'
        # Validate binding + scope, check required coverage, and extract all fields in one AWK pass.
        extract_rc=0
        extracted=$(star_json_awk "$DROP_KEY_AWK"'
        function digest(id) { return type(id)=="string" && val(id) ~ /^([0-9a-f]{40}|[0-9a-f]{64})$/ }
        END {
            r=document(); src=get(r,"sources"); kind=a(1); art=a(2)
            if(type(r)!="object" || type(get(r,"schema"))!="number" || field(r,"schema")!=1 || field(r,"kind")!=kind || drop_key(field(r,"artifact"))!=drop_key(art) || !digest(get(r,"digest")) || type(get(r,"reason"))!="string" || type(get(r,"runtime"))!="string" || type(get(r,"runtime_digest"))!="string" || type(src)!="array" || !size(src)) exit 11
            for(i=0;i<size(src);i++) {
                x=get(src,i); path=field(x,"path"); mode=field(x,"mode")
                if(type(get(x,"path"))!="string" || path ~ /[\n\r\t]/ || mode !~ /^(file|document|plan|method-plan|report|exemption)$/ || !digest(get(x,"digest")) || seen[path]++) exit 11
                modes[mode]++
                covered[drop_key(path)]=1
            }
            if(kind=="analysis-exemption" && field(r,"reason")=="") exit 11
            if(kind=="environment") { if(substr(field(r,"runtime"),1,1)!="/" || field(r,"runtime") ~ /[\n\r\t]/ || !digest(get(r,"runtime_digest"))) exit 11 }
            else if(field(r,"runtime")!="" || field(r,"runtime_digest")!="") exit 11
            if(kind=="method") { if(!modes["method-plan"] || modes["method-plan"]+modes["file"]!=size(src)) exit 12 }
            else if(kind=="results") { if(!modes["report"]) exit 12 }
            else if(kind=="analysis" || kind=="analysis-exemption") { if(!modes["plan"] || !(modes["file"]+modes["document"]) || modes["report"] || modes["exemption"]) exit 12 }
            else if(modes["file"]+modes["document"]!=size(src)) exit 12
            missing_req=""
            argc=ENVIRON["STAR_JSON_ARG_COUNT"]+0
            for(i=3;i<=argc;i++) {
                req=a(i)
                if(!(drop_key(req) in covered)) { missing_req=req; break }
            }
            print field(r,"digest")
            print field(r,"runtime")
            print field(r,"runtime_digest")
            print missing_req
            for(i=0;i<size(src);i++) {
                x=get(src,i)
                print field(x,"mode")
                print field(x,"digest")
                print field(x,"path")
            }
        }' "$kind" "$artifact" ${required[@]+"${required[@]}"} <<<"$state" 2>/dev/null) || extract_rc=$?
        if [[ $extract_rc -eq 12 ]]; then
            unknown 'invalid source coverage'
        elif [[ $extract_rc -ne 0 ]]; then
            unknown 'invalid source binding'
        fi
        src_modes=(); src_digests=(); src_paths=()
        {
            IFS= read -r state_digest
            IFS= read -r state_runtime
            IFS= read -r state_runtime_digest
            IFS= read -r missing_req
            while IFS= read -r m && IFS= read -r d && IFS= read -r p; do
                src_modes+=("$m"); src_digests+=("$d"); src_paths+=("$p")
            done
        } <<< "$extracted"
        digest=$(document_hash "$root/$artifact" document) || unknown 'malformed artifact content'
        [[ $digest == "$state_digest" ]] || stale 'artifact content changed'
        [[ -z $missing_req ]] || stale "new or uncovered source: $missing_req"
        for ((i=0; i<${#src_paths[@]}; i++)); do
            path=${src_paths[i]}; mode=${src_modes[i]}
            valid_path "$path" && [[ $path != "$artifact" ]] || unknown 'invalid source path'
            rc=0
            digest=$(source_hash "$path" "$mode") || rc=$?
            if [[ $rc -eq 1 ]]; then
                stale "source report or exemption is stale: $path"
            elif [[ $rc -ne 0 ]]; then
                unknown "source missing, unreadable or unverified: $path"
            fi
            [[ $digest == "${src_digests[i]}" ]] || stale "source content changed: $path"
        done
        if [[ $kind == environment ]]; then
            [[ -n $runtime ]] || unknown 'pass the interpreter currently resolved from .env'
            declared_runtime=$(frontmatter_value "$root/$artifact" interpreter) || unknown 'report interpreter is missing or malformed'
            [[ $(frontmatter_value "$root/$artifact" status) == verified && $declared_runtime == "$state_runtime" ]] || unknown 'report does not verify the bound interpreter'
            [[ $runtime == "$state_runtime" ]] || stale 'configured interpreter changed'
            digest=$(runtime_hash "$runtime") || unknown 'current interpreter or package metadata unavailable'
            [[ $digest == "$state_runtime_digest" ]] || stale 'interpreter or installed package metadata changed'
        elif [[ -n $runtime ]]; then
            unknown 'runtime is only valid for environment checks'
        fi
        result current 'recorded contents match'
        ;;
    *) unknown 'use record, check or clear' ;;
esac
