#!/usr/bin/env bash
# Read the workflow template subset without modifying the repository or Git state.
set -u
export GIT_OPTIONAL_LOCKS=0 LC_ALL=C
root=.
json=false
while [ "$#" -gt 0 ]; do
    case "$1" in
        --root) [ "$#" -ge 2 ] && [ -n "$2" ] || { echo 'validate.sh: --root requires a directory' >&2; exit 2; }; root=$2; shift 2 ;;
        --root=*) root=${1#--root=}; [ -n "$root" ] || { echo 'validate.sh: --root requires a directory' >&2; exit 2; }; shift ;;
        --json) json=true; shift ;;
        -h|--help) echo 'Usage: validate.sh [--root ROOT] [--json]'; exit 0 ;;
        *) echo "validate.sh: unrecognized argument: $1" >&2; exit 2 ;;
    esac
done
source "$(dirname -- "${BASH_SOURCE[0]}")/../../../../.agents/scripts/json.sh" || { echo "${0##*/}: cannot load .agents/scripts/json.sh; run execs/update.sh" >&2; exit 2; }
WORKFLOW_JSON=$(cat "${STAR_JSON_LIB%/*}/workflow.awk")
if [ -d "$root" ]; then
    root=$(cd "$root" && pwd -P)
else
    case "$root" in /*) ;; *) root=$PWD/$root ;; esac
    root=$(star_json_new 'n=split(a(1),parts,"/"); path=""; for(i=1;i<=n;i++) {if(parts[i]=="" || parts[i]==".") continue; if(parts[i]=="..") sub("/[^/]*$","",path); else path=path "/" parts[i]}; print (path=="" ? "/" : path)' "$root")
fi

# Bash inventories files; one batched awk pass reads them and checks the graph.
inv_errors=()
file_kinds=()
file_names=()
file_paths=()
file_errs=()
readable_idx=()

queue_file() {
    local idx=${#file_paths[@]}
    file_kinds+=("$1")
    file_names+=("$2")
    file_paths+=("$3")
    if [ ! -f "$3" ] || [ ! -r "$3" ]; then
        file_errs+=('File is not a readable regular file.')
    else
        file_errs+=('')
        readable_idx+=("$idx")
    fi
}
read_single_record() {
    local kind=$1 name=$2 path=$3 record
    if [ ! -f "$path" ] || [ ! -r "$path" ]; then
        star_json_new 'r=object(); put(r,"kind",string(a(1))); put(r,"name",string(a(2))); put(r,"path",string(a(3))); put(r,"read_error",string(a(4))); print json(r)' "$kind" "$name" "$path" 'File is not a readable regular file.'
    elif ! iconv -f UTF-8 -t UTF-8 "$path" >/dev/null 2>&1; then
        star_json_new 'r=object(); put(r,"kind",string(a(1))); put(r,"name",string(a(2))); put(r,"path",string(a(3))); put(r,"read_error",string(a(4))); print json(r)' "$kind" "$name" "$path" 'Cannot read UTF-8 text.'
    elif record=$(star_json_awk 'END { r=object(); put(r,"kind",string(a(1))); put(r,"name",string(a(2))); put(r,"path",string(a(3))); put(r,"text",string(input)); print json(r) }' "$kind" "$name" "$path" < "$path" 2>/dev/null); then
        printf '%s\n' "$record"
    else
        star_json_new 'r=object(); put(r,"kind",string(a(1))); put(r,"name",string(a(2))); put(r,"path",string(a(3))); put(r,"read_error",string(a(4))); print json(r)' "$kind" "$name" "$path" 'Cannot read file.'
    fi
}
collect() {
    local base=$1 kind=$2 entry child name
    [ -e "$base" ] || return 0
    if [ ! -d "$base" ] || [ ! -r "$base" ] || [ ! -x "$base" ]; then inv_errors+=("$base"); return; fi
    for entry in "$base"/* "$base"/.[!.]* "$base"/..?*; do
        [ -e "$entry" ] || [ -L "$entry" ] || continue
        name=${entry##*/}
        if [ "$kind" = plan ]; then
            case "$name" in *_plan.md) queue_file plan "$name" "$entry" ;; esac
        elif [ -d "$entry" ]; then
            if [ ! -r "$entry" ] || [ ! -x "$entry" ]; then inv_errors+=("$entry"); continue; fi
            child=$entry/EXEC_LOG.md
            if [ -e "$child" ] || [ -L "$child" ]; then queue_file run "$name" "$child"; fi
        fi
    done
}

if [ ! -d "$root" ]; then
    result=$(star_json_new 'r=object(); u=array(); x=object(); put(x,"code",string("unreadable")); put(x,"path",string(a(1))); put(x,"message",string("Root is not a directory.")); add(u,x); put(r,"findings",array()); put(r,"unknowns",u); print json(r)' "$root")
else
    collect "$root/metds/plans" plan
    collect "$root/metds/plans/dropped" plan
    collect "$root/wkdrs" run
    collect "$root/wkdrs/dropped" run

    # Single-pass UTF-8 check over all readable files (LF-separated so bytes cannot bridge files);
    # fall back to per-file iconv only when an invalid byte sequence is present.
    if [ "${#readable_idx[@]}" -gt 0 ]; then
        if ! {
            for idx in "${readable_idx[@]}"; do printf '%s\n' "${file_paths[idx]}"; done
        } | awk '{ p=$0; while ((getline l < p) > 0) print l; close(p); print "" }' | iconv -f UTF-8 -t UTF-8 >/dev/null 2>&1; then
            for idx in "${readable_idx[@]}"; do
                if ! iconv -f UTF-8 -t UTF-8 "${file_paths[idx]}" >/dev/null 2>&1; then
                    file_errs[idx]='Cannot read UTF-8 text.'
                fi
            done
        fi
    fi

    # Feed manifest to one AWK pass: read all files, build state, and validate immediately
    # if no run requires Git worktree/branch lookup.
    pass1=$(
        {
            for p in ${inv_errors[@]+"${inv_errors[@]}"}; do
                printf 'I\n\n\n%s\nCannot enumerate directory.\n' "$p"
            done
            for ((i=0; i<${#file_paths[@]}; i++)); do
                if [ -n "${file_errs[i]}" ]; then
                    printf 'E\n%s\n%s\n%s\n%s\n' "${file_kinds[i]}" "${file_names[i]}" "${file_paths[i]}" "${file_errs[i]}"
                else
                    printf 'F\n%s\n%s\n%s\n\n' "${file_kinds[i]}" "${file_names[i]}" "${file_paths[i]}"
                fi
            done
        } | star_json_awk "$WORKFLOW_JSON"'
END {
    records = array()
    n = split(input, lines, "\n")
    for (i = 1; i + 4 <= n; i += 5) {
        tag = lines[i]; kind = lines[i+1]; name = lines[i+2]; path = lines[i+3]; err = lines[i+4]
        rec = object()
        if (tag == "I") {
            put(rec, "kind", string("inventory_error"))
            put(rec, "code", string("unreadable"))
            put(rec, "path", string(path))
            put(rec, "message", string(err))
        } else if (tag == "E") {
            put(rec, "kind", string(kind))
            put(rec, "name", string(name))
            put(rec, "path", string(path))
            put(rec, "read_error", string(err))
        } else if (tag == "F") {
            put(rec, "kind", string(kind))
            put(rec, "name", string(name))
            put(rec, "path", string(path))
            text = ""; first = 1; rc = 0
            while ((rc = (getline line < path)) > 0) {
                if (!first) text = text "\n"
                text = text line
                first = 0
            }
            close(path)
            if (rc < 0) put(rec, "read_error", string("Cannot read file."))
            else put(rec, "text", string(text))
        } else continue
        add(records, rec)
    }
    state = prepare_state(records)
    p = get(state, "plans"); rr = get(state, "runs")
    for (i = 0; i < size(rr); i++) have_run[field(get(rr, i), "name")] = 1
    for (i = 0; i < size(p); i++) pcount[field(get(p, i), "name")]++
    missing = array()
    for (i = 0; i < size(p); i++) {
        pl = get(p, i)
        if (pcount[field(pl, "name")] != 1) continue
        runs = get(pl, "runs")
        for (j = 0; j < size(runs); j++) {
            rn = val(get(runs, j))
            if (safe_run(rn) && !have_run[rn] && !mseen[rn]++) add(missing, string(rn))
        }
    }
    if (!size(missing)) {
        print "DONE"
        print json(validate(state))
    } else {
        missing = sorted(missing, "", 0)
        print "NEED"
        print json(state)
        for (i = 0; i < size(missing); i++) print val(get(missing, i))
    }
}'
    ) || exit 2

    {
        IFS= read -r status_tag
        if [ "$status_tag" = DONE ]; then
            IFS= read -r result
        else
            IFS= read -r state
            missing_names=()
            while IFS= read -r name; do
                [ -n "$name" ] && missing_names+=("$name")
            done
        fi
    } <<< "$pass1"

    if [ "$status_tag" != DONE ]; then
        trees='' trees_loaded=false trees_available=false
        resolved='' resolution_issues=''
        for name in ${missing_names[@]+"${missing_names[@]}"}; do
            reason='' code=missing_run unknown=false found=false
            if [ "$trees_loaded" = false ]; then
                trees_loaded=true
                if trees=$(git --no-pager -C "$root" worktree list --porcelain 2>/dev/null); then trees_available=true; fi
            fi
            if [ "$trees_available" = false ]; then
                code=run_resolution unknown=true reason="Cannot inspect Git worktrees/branches for run $name."
            else
                tree=$(printf '%s\n' "$trees" | awk -v wanted="$name" '/^worktree / {p=substr($0,10)} /^branch refs\/heads\// {if(substr($0,19)==wanted) print p}')
                if [ -n "$tree" ] && [ ! -d "$tree" ]; then
                    code=run_resolution unknown=true reason="Run worktree is unavailable: $tree"
                else
                    if [ -n "$tree" ]; then
                        for relative in "wkdrs/$name/EXEC_LOG.md" "wkdrs/dropped/$name/EXEC_LOG.md"; do
                            if [ -e "$tree/$relative" ]; then
                                resolved=$resolved$(read_single_record run "$name" "$tree/$relative")$'\n'
                                found=true; break
                            fi
                        done
                    fi
                    if [ "$found" = false ]; then
                        if branches=$(git --no-pager -C "$root" branch --list '--format=%(refname:short)' "$name" 2>/dev/null); then
                            if [ "$branches" = "$name" ]; then
                                for relative in "wkdrs/$name/EXEC_LOG.md" "wkdrs/dropped/$name/EXEC_LOG.md"; do
                                    spec=refs/heads/$name:$relative
                                    if content=$(git --no-pager -C "$root" show "$spec" 2>/dev/null); then
                                        if ! printf '%s' "$content" | iconv -f UTF-8 -t UTF-8 >/dev/null 2>&1; then
                                            code=run_resolution unknown=true reason="Cannot read $spec."; break
                                        fi
                                        resolved=$resolved$(printf '%s' "$content" | star_json_awk 'END {r=object(); put(r,"kind",string("run")); put(r,"name",string(a(1))); put(r,"path",string(a(2))); put(r,"text",string(input)); print json(r)}' "$name" "$spec")$'\n'
                                        found=true; break
                                    elif ! present=$(git --no-pager -C "$root" ls-tree --name-only "refs/heads/$name" -- "$relative" 2>/dev/null) || [ -n "$present" ]; then
                                        code=run_resolution unknown=true reason="Cannot read $spec."; break
                                    fi
                                done
                            fi
                        else code=run_resolution unknown=true reason="Cannot inspect branch for run $name."
                        fi
                    fi
                fi
            fi
            if [ "$found" = false ]; then
                [ -n "$reason" ] || reason="No execution log at live/dropped paths, named worktree or branch for $name."
                resolution_issues=$resolution_issues$(star_json_new 'x=object(); put(x,"kind",string("unresolved")); put(x,"run",string(a(1))); put(x,"code",string(a(2))); put(x,"message",string(a(3))); put(x,"unknown",boolean(a(4)=="true")); print json(x)' "$name" "$code" "$reason" "$unknown")$'\n'
            fi
        done
        result=$(printf '%s\n%s\n%s\n' "$state" "$resolved" "$resolution_issues" | star_json_awk "$WORKFLOW_JSON"'
          END {
              all=stream(input); state=get(all,0); plans=get(state,"plans")
              for(j=0;j<size(plans);j++) pcount[field(get(plans,j),"name")]++
              for(i=1;i<size(all);i++) {
                  x=get(all,i)
                  if(field(x,"kind")=="run") add(get(state,"runs"),document_record(x))
                  else if(field(x,"kind")=="unresolved") {
                      rn=field(x,"run"); bucket=(field(x,"unknown")=="true" ? "unknowns" : "findings")
                      for(j=0;j<size(plans);j++) {
                          pl=get(plans,j)
                          if(pcount[field(pl,"name")]==1 && contains(get(pl,"runs"),string(rn))) add(get(state,bucket),issue(field(x,"code"),field(pl,"path"),field(x,"message")))
                      }
                  }
              }
              print json(validate(state))
          }') || exit 2
    fi
fi

if [ "$json" = true ]; then
    printf '%s\n' "$result"
    printf '%s' "$result" | star_json_eval 'if(size(get(r,"unknowns"))) exit 2; if(size(get(r,"findings"))) exit 1; exit 0' >/dev/null
    exit $?
else
    printf '%s' "$result" | star_json_eval '
      f=get(r,"findings"); u=get(r,"unknowns")
      if(!size(f) && !size(u)) print "No workflow state inconsistencies found."
      for(i=0;i<size(f);i++) {x=get(f,i); print "finding " field(x,"code") ": " field(x,"path") ": " field(x,"message")}
      for(i=0;i<size(u);i++) {x=get(u,i); print "unknown " field(x,"code") ": " field(x,"path") ": " field(x,"message")}
      if(size(u)) exit 2
      if(size(f)) exit 1
      exit 0'
    exit $?
fi
