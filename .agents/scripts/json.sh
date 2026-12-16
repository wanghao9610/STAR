#!/usr/bin/env bash
# Portable JSON operations for STAR scripts. Requires Bash 3.2 and POSIX awk.
if declare -F star_json_awk >/dev/null 2>&1 && [ -r "${STAR_JSON_LIB:-}" ]; then
    return 0 2>/dev/null || exit 0
fi
_star_json_dir="${BASH_SOURCE[0]}"
case "${_star_json_dir}" in */*) _star_json_dir="${_star_json_dir%/*}" ;; *) _star_json_dir=. ;; esac
STAR_JSON_LIB="$(cd -- "${_star_json_dir}" && pwd -P)/json.awk"
# The arguments travel as environment variables, exported in a subshell so they
# never stay behind in the caller's shell for its later commands to inherit.
star_json_awk() (
    program=$1 index=0
    shift
    for value in "$@"; do
        index=$((index + 1))
        export "STAR_JSON_ARG_$index=$value"
    done
    LC_ALL=C STAR_JSON_ARG_COUNT=$index exec awk -f "$STAR_JSON_LIB" -f <(printf '%s\n' "$program")
)
star_json_eval() { local program=$1; shift; star_json_awk "END { r = document(); $program }" "$@"; }
star_json_new() { local program=$1; shift; star_json_awk "END { $program }" "$@" </dev/null; }
star_json_get() { star_json_eval 'raw(at(r,a(1)))' "$1"; }
star_json_object() {
    star_json_new 'r=object(); for(i=1;i<=ENVIRON["STAR_JSON_ARG_COUNT"];i+=2) put(r,a(i),string(a(i+1))); print json(r)' "$@"
}
star_json_field() { star_json_eval 'x=at(r,a(1)); if(type(x)=="string") raw(x)' "$1"; }
star_json_context() {
    star_json_new 'r=object(); if(a(1)=="cursor") put(r,"additional_context",string(a(3))); else if(a(1)=="agy") { s=object(); put(s,"systemMessage",string(a(3))); m=object(); put(m,"systemMessage",s); arr=array(); add(arr,m); put(r,"injectSteps",arr) } else if(a(1)=="devin") { x=object(); put(x,"hookEventName",string(a(2))); put(x,"additionalContext",string(a(3))); put(r,"hookSpecificOutput",x) } else { x=object(); put(x,"hookEventName",string(a(2))); put(x,"additionalContext",string(a(3))); put(r,"hookSpecificOutput",x) }; print json(r)' "$@"
}
# Reverse line readers seek from EOF on regular files so transcript queries stop
# on the first matching line instead of reading an entire session log.
star__json_can_reverse() {
    [ -f /dev/stdin ] || return 1
    if [ -z "${STAR_JSON_REV+x}" ]; then
        if command -v tac >/dev/null 2>&1; then
            STAR_JSON_REV=tac
        elif tail -r </dev/null >/dev/null 2>&1; then
            STAR_JSON_REV='tail -r'
        else
            STAR_JSON_REV=none
        fi
    fi
    [ "${STAR_JSON_REV}" != none ]
}
star_json_models() {
    local rev=0 prog
    if star__json_can_reverse; then rev=1; fi
    prog='
    BEGIN { streaming=1; rev=(a(1)=="1"); h=a(2); arg2=a(3) }
    function check_model(r,    x,d,p,v) {
        x=0
        if(h=="claude" && field(r,"type")=="assistant" && (arg2=="true" || field(r,"isSidechain")!="true")) x=at(r,"message.model")
        else if(h=="codex" && field(r,"type")=="turn_context") x=at(r,"payload.model")
        else if(h=="qwen" && field(r,"type")=="assistant") x=get(r,"model")
        else if(h=="agy" && field(r,"type")=="PLANNER_RESPONSE") x=get(r,"model")
        else if(h=="dsh") {
            d=0; if(field(r,"type")=="request/context") d=get(r,"data")
            else if(field(r,"type")=="request/header") d=at(r,"data.header.config")
            x=get(d,"model"); if(type(x)=="string") { p=field(d,"provider"); if(p!="") x=string(p "/" val(x)) }
        }
        if(type(x)=="string") {
            v=val(x)
            if(v!="" && v!="<synthetic>" && v!="auto") { last=v; return 1 }
        }
        return 0
    }
    function handle_line(line,    r,arr,i,k,subline) {
        reset_json(); r=tryparse(line)
        if(r) { if(check_model(r) && rev) exit; return }
        if(!(rev && NR==1)) return
        if(parse_failure=="extra JSON data") {
            reset_json(); arr=trystream(line)
            if(arr) for(i=0;i<size(arr);i++) if(check_model(get(arr,i))) exit
            return
        }
        subline=line
        while((k=index(substr(subline,2),"{"))>0) {
            subline=substr(subline,k+1)
            reset_json(); r=tryparse(subline)
            if(r) { if(check_model(r)) exit; return }
        }
    }
    index($0, "\"model\"") == 0 { next }
    h=="claude" && index($0, "\"assistant\"") == 0 { next }
    h=="codex" && index($0, "\"turn_context\"") == 0 { next }
    h=="qwen" && index($0, "\"assistant\"") == 0 { next }
    h=="agy" && index($0, "\"PLANNER_RESPONSE\"") == 0 { next }
    h=="dsh" && index($0, "request") == 0 { next }
    { handle_line($0) }
    END { if(last!="") print last }'
    if [ "$rev" -eq 1 ]; then
        ( set +o pipefail 2>/dev/null || true
          # shellcheck disable=SC2086
          ${STAR_JSON_REV} 2>/dev/null | star_json_awk "$prog" 1 "${1:-}" "${2:-}" )
    else
        ( set +o pipefail 2>/dev/null || true
          LC_ALL=C grep -F '"model"' 2>/dev/null | star_json_awk "$prog" 0 "${1:-}" "${2:-}" )
    fi
}
star_json_invocations() {
    local rev=0 mode=${1:-} prog
    if star__json_can_reverse; then rev=1; fi
    prog='
    BEGIN { streaming=1; rev=(a(1)=="1"); agy=(a(2)=="agy") }
    function check_inv(r,    text,end,c,i,x,args,matched) {
        if(agy) {
            if(field(r,"type")!="USER_INPUT") return 0
            text=field(r,"content")
            if(match(text, /<USER_REQUEST>[[:space:]]*/)) {
                text=substr(text, RSTART+RLENGTH)
                end=index(text, "</USER_REQUEST>")
                if(end) text=substr(text, 1, end-1)
            }
            sub(/^[[:space:]]+/, "", text)
            sub(/[[:space:]]+$/, "", text)
            if(match(text, /^\/star(-[a-z][a-z-]*)?([[:space:]]+|$)/)) {
                last=substr(text, RSTART+RLENGTH); found=1; return 1
            }
            return 0
        }
        if(field(r,"isSidechain")=="true") return 0
        c=at(r,"message.content"); matched=0
        if(field(r,"type")=="user") {
            text=""; if(type(c)=="string") text=val(c)
            else for(i=0;i<size(c);i++) { x=get(c,i); if(field(x,"type")=="text") text=text (text!="" ? " " : "") field(x,"text") }
            if(text ~ /<command-name>[[:space:]]*\/?star(-[a-z][a-z-]*)?[[:space:]]*<\/command-name>/ && match(text,/<command-args>/)) {
                args=substr(text,RSTART+RLENGTH); end=index(args,"</command-args>"); if(end) {last=substr(args,1,end-1); found=1; matched=1}
            }
        } else if(field(r,"type")=="assistant") for(i=0;i<size(c);i++) {
            x=get(c,i); args=val(at(x,"input.args"))
            if(field(x,"type")=="tool_use" && field(x,"name")=="Skill" && val(at(x,"input.skill")) ~ /^star(-[a-z][a-z-]*)?$/ && args ~ /involve=(low|medium|high)/) {last=args; found=1; matched=1}
        }
        return matched
    }
    function handle_line(line,    r,arr,i,k,subline) {
        reset_json(); r=tryparse(line)
        if(r) { if(check_inv(r) && rev) exit; return }
        if(!(rev && NR==1)) return
        if(parse_failure=="extra JSON data") {
            reset_json(); arr=trystream(line)
            if(arr) for(i=0;i<size(arr);i++) if(check_inv(get(arr,i))) exit
            return
        }
        subline=line
        while((k=index(substr(subline,2),"{"))>0) {
            subline=substr(subline,k+1)
            reset_json(); r=tryparse(subline)
            if(r) { if(check_inv(r)) exit; return }
        }
    }
    agy && (index($0, "\"USER_INPUT\"") == 0 || (index($0, "/star") == 0 && index($0, "\\/star") == 0)) { next }
    !agy && !((index($0, "<command-name>") > 0 && index($0, "<command-args>") > 0) || (index($0, "\"Skill\"") > 0 && index($0, "\"tool_use\"") > 0 && index($0, "involve=") > 0)) { next }
    { handle_line($0) }
    END { if(found) print last }'
    if [ "$rev" -eq 1 ]; then
        ( set +o pipefail 2>/dev/null || true
          # shellcheck disable=SC2086
          ${STAR_JSON_REV} 2>/dev/null | star_json_awk "$prog" 1 "$mode" )
    elif [ "$mode" = "agy" ]; then
        ( set +o pipefail 2>/dev/null || true
          LC_ALL=C grep -F '"USER_INPUT"' 2>/dev/null | LC_ALL=C grep -F -e '/star' -e '\/star' 2>/dev/null | star_json_awk "$prog" 0 "$mode" )
    else
        ( set +o pipefail 2>/dev/null || true
          LC_ALL=C grep -F -e '<command-args>' -e 'involve=' 2>/dev/null | star_json_awk "$prog" 0 "$mode" )
    fi
}
