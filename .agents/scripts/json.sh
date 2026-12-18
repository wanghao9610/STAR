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
star_json_string() { star_json_new 'print quote(a(1))' "$1"; }
star_json_object() {
    star_json_new 'r=object(); for(i=1;i<=ENVIRON["STAR_JSON_ARG_COUNT"]+0;i+=2) put(r,a(i),string(a(i+1))); print json(r)' "$@"
}
star_json_field() { star_json_eval 'x=at(r,a(1)); if(type(x)=="string") raw(x)' "$1"; }
# Extract one or more string fields in a single JSON parse. Each argument is a
# dotted path or `|`-separated fallback chain; output is line-count-framed so
# values with newlines, quotes, tabs, or trailing spaces survive losslessly.
star_json_fields() {
    star_json_eval '
    n=ENVIRON["STAR_JSON_ARG_COUNT"]+0
    for(i=1;i<=n;i++) {
        m=split(a(i), alts, "|"); v=""
        for(j=1;j<=m;j++) {
            x=at(r, alts[j])
            if(type(x)=="string" && val(x)!="") { v=val(x); break }
        }
        if(v=="") { print 0 }
        else { k=split(v, lines, "\n"); print k; for(j=1;j<=k;j++) print lines[j] }
    }' "$@"
}
# Single-pass multi-field reader into named shell variables (Bash 3.2 safe).
# Usage: star_json_read "$json" var1 'path1' var2 'path2a|path2b' ...
star_json_read() {
    local _sjr_in="$1"
    shift
    local -a _sjr_vars=() _sjr_paths=()
    while (( $# >= 2 )); do
        _sjr_vars+=("$1")
        _sjr_paths+=("$2")
        printf -v "$1" '%s' ""
        shift 2
    done
    (( ${#_sjr_vars[@]} > 0 )) || return 0
    local _sjr_idx=0 _sjr_count _sjr_i _sjr_line _sjr_val
    while (( _sjr_idx < ${#_sjr_vars[@]} )); do
        IFS= read -r _sjr_count || break
        case "${_sjr_count}" in ''|*[!0-9]*) break ;; esac
        _sjr_val=""
        for ((_sjr_i = 0; _sjr_i < _sjr_count; _sjr_i++)); do
            IFS= read -r _sjr_line || _sjr_line=""
            if (( _sjr_i == 0 )); then _sjr_val="${_sjr_line}"; else _sjr_val="${_sjr_val}"$'\n'"${_sjr_line}"; fi
        done
        printf -v "${_sjr_vars[_sjr_idx]}" '%s' "${_sjr_val}"
        _sjr_idx=$((_sjr_idx + 1))
    done < <(printf '%s' "${_sjr_in}" | star_json_fields "${_sjr_paths[@]}" 2>/dev/null)
}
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
# Extract STAR (and /swarm, /teamwork) command invocations from a harness transcript JSONL.
# $1 = mode: claude (default/empty), agy, codex, or qwen.
# $2 = skip_first: "1" when reading from a mid-file tail chunk (drops NR==1).
# Output (chronological, oldest first, starting from the latest typed command):
# - claude: `T<tab><args>` for the latest typed matching command (if any), followed
#   by `S<tab><args>` for each subsequent Skill call dispatching a star skill
#   with a whitespace-bounded involve=(low|medium|high) token.
# - agy / codex / qwen: at most one line, `T<tab><args>` for the latest
#   matching typed command (empty args for a bare command).
star_json_invocations() {
    local rev=0 mode="${1:-claude}" skip_first="${2:-0}" prog
    [ -n "${mode}" ] || mode="claude"
    if [ "${skip_first}" != "1" ] && star__json_can_reverse; then rev=1; fi
    prog='
    function join_text(node,    out,i,x,t) {
        if(type(node)=="string") return val(node)
        if(type(node)!="array") return ""
        out=""
        for(i=0;i<size(node);i++) {
            x=get(node,i); t=field(x,"type")
            if(t=="text" || t=="input_text" || (t=="" && has(x,"text"))) {
                t=field(x,"text")
                if(t!="") out=out (out!="" ? " " : "") t
            }
        }
        return out
    }
    function norm_ws(s) {
        gsub(/[[:space:]]+/, " ", s)
        sub(/^ /, "", s)
        sub(/ $/, "", s)
        return s
    }
    function has_cmd_kw(s) {
        return index(s, "star") > 0 || index(s, "swarm") > 0 || index(s, "teamwork") > 0
    }
    function record_t(args) {
        has_t=1; t_args=norm_ws(args)
        if(!rev) ns=0
        return 1
    }
    function check_inv(r,    text,end,c,i,x,args,name,rest,rt,p,m,pts) {
        if(mode=="agy") {
            if(field(r,"type")!="USER_INPUT") return 0
            text=field(r,"content")
            if(match(text, /<USER_REQUEST>[[:space:]]*/)) {
                text=substr(text, RSTART+RLENGTH)
                end=index(text, "</USER_REQUEST>")
                if(end) text=substr(text, 1, end-1)
            }
            sub(/^[[:space:]]+/, "", text); sub(/[[:space:]]+$/, "", text)
            if(match(text, /^(\/[a-z0-9_-]+[[:space:]]+)?\/(star(-[a-z0-9-]+)?|swarm|teamwork)([[:space:]]+|$)/)) {
                return record_t(substr(text, RSTART+RLENGTH))
            }
            return 0
        }
        if(mode=="codex") {
            rt=field(r,"type"); text=""
            if(rt=="event_msg") {
                p=get(r,"payload")
                if(field(p,"type")!="user_message") return 0
                text=field(p,"message")
            } else if(rt=="response_item") {
                p=get(r,"payload")
                if(field(p,"type")!="message" || field(p,"role")!="user") return 0
                text=join_text(get(p,"content"))
            } else if(rt=="user") {
                if(field(r,"isSidechain")=="true" || field(r,"isMeta")=="true") return 0
                m=get(r,"message")
                if(type(m)=="string") text=val(m)
                else if(type(m)=="object") text=join_text(get(m,"content"))
                else text=join_text(get(r,"content"))
            } else return 0
            sub(/^[[:space:]]+/, "", text); sub(/[[:space:]]+$/, "", text)
            if(match(text, /^(\/[a-z0-9_-]+[[:space:]]+)?[$\/](star(-[a-z0-9-]+)?|swarm|teamwork)([[:space:]]+|$)/)) {
                return record_t(substr(text, RSTART+RLENGTH))
            }
            return 0
        }
        if(mode=="qwen") {
            if(field(r,"type")!="user" || field(r,"isSidechain")=="true" || field(r,"isMeta")=="true") return 0
            m=get(r,"message"); text=""
            if(type(m)=="string") text=val(m)
            else if(type(m)=="object") {
                pts=get(m,"parts")
                if(type(pts)=="array") text=join_text(pts)
                else text=join_text(get(m,"content"))
            } else text=join_text(get(r,"content"))
            sub(/^[[:space:]]+/, "", text); sub(/[[:space:]]+$/, "", text)
            if(text ~ /^<command-(name|message)>/) {
                name=""; if(match(text,/<command-name>[^<]*<\/command-name>/)) { name=norm_ws(substr(text,RSTART+14,RLENGTH-29)) }
                args=""; if(match(text,/<command-args>/)) { rest=substr(text,RSTART+RLENGTH); end=index(rest,"</command-args>"); if(end) args=substr(rest,1,end-1) }
                if(name ~ /^\/?(star(-[a-z0-9-]+)?|swarm|teamwork)$/ || args ~ /^[[:space:]]*\/(star(-[a-z0-9-]+)?|swarm|teamwork)([[:space:]]|$)/) return record_t(args)
            } else if(match(text, /^(\/[a-z0-9_-]+[[:space:]]+)?\/(star(-[a-z0-9-]+)?|swarm|teamwork)([[:space:]]+|$)/)) {
                return record_t(substr(text, RSTART+RLENGTH))
            } else if(match(text, /^Read `\.agents\/commands\/star(-auto)?\.md`[^\[\n]*\[/)) {
                rest=substr(text, RSTART+RLENGTH)
                end=index(rest, "]")
                if(end) return record_t(substr(rest, 1, end-1))
            }
            return 0
        }
        if(field(r,"isSidechain")=="true") return 0
        c=at(r,"message.content")
        if(field(r,"type")=="user") {
            if(field(r,"isMeta")=="true") return 0
            if(type(c)!="string" && type(c)!="array") return 0
            text=join_text(c)
            if(text !~ /^[[:space:]]*<command-(name|message)>/) return 0
            name=""; if(match(text,/<command-name>[^<]*<\/command-name>/)) { name=norm_ws(substr(text,RSTART+14,RLENGTH-29)) }
            args=""; if(match(text,/<command-args>/)) { rest=substr(text,RSTART+RLENGTH); end=index(rest,"</command-args>"); if(end) args=substr(rest,1,end-1) }
            if(name ~ /^\/?(star(-[a-z0-9-]+)?|swarm|teamwork)$/ || args ~ /^[[:space:]]*\/(star(-[a-z0-9-]+)?|swarm|teamwork)([[:space:]]|$)/) return record_t(args)
            return 0
        } else if(field(r,"type")=="assistant" && type(c)=="array") {
            if(rev) {
                for(i=size(c)-1;i>=0;i--) {
                    x=get(c,i); args=field(get(x,"input"),"args")
                    if(field(x,"type")=="tool_use" && field(x,"name")=="Skill" && field(get(x,"input"),"skill") ~ /^star(-[a-z0-9-]+)?$/ && args ~ /(^|[[:space:]])involve=(low|medium|high)([[:space:]]|$)/) {
                        s_list[++ns]=norm_ws(args)
                    }
                }
            } else {
                for(i=0;i<size(c);i++) {
                    x=get(c,i); args=field(get(x,"input"),"args")
                    if(field(x,"type")=="tool_use" && field(x,"name")=="Skill" && field(get(x,"input"),"skill") ~ /^star(-[a-z0-9-]+)?$/ && args ~ /(^|[[:space:]])involve=(low|medium|high)([[:space:]]|$)/) {
                        s_list[++ns]=norm_ws(args)
                    }
                }
            }
        }
        return 0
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
    BEGIN {
        streaming=1
        rev=(a(1)=="1")
        mode=a(2); if(mode=="") mode="claude"
        skip_first=(a(3)=="1")
        has_t=0; ns=0
    }
    skip_first && NR == 1 { next }
    mode=="claude" && index($0, "<command-") == 0 && index($0, "\"Skill\"") == 0 { next }
    mode=="agy" && (index($0, "\"USER_INPUT\"") == 0 || !has_cmd_kw($0)) { next }
    mode=="codex" && (!has_cmd_kw($0) || (index($0, "\"event_msg\"") == 0 && index($0, "\"response_item\"") == 0 && index($0, "\"user\"") == 0)) { next }
    mode=="qwen" && (index($0, "\"user\"") == 0 || !has_cmd_kw($0)) { next }
    { handle_line($0) }
    END {
        if(has_t) print "T\t" t_args
        if(mode=="claude") {
            if(rev) { for(i=ns;i>=1;i--) print "S\t" s_list[i] }
            else { for(i=1;i<=ns;i++) print "S\t" s_list[i] }
        }
    }'
    if [ "$rev" -eq 1 ]; then
        ( set +o pipefail 2>/dev/null || true
          # shellcheck disable=SC2086
          ${STAR_JSON_REV} 2>/dev/null | star_json_awk "$prog" 1 "$mode" 0 )
    elif [ "${skip_first}" = "1" ]; then
        ( set +o pipefail 2>/dev/null || true
          star_json_awk "$prog" 0 "$mode" 1 )
    elif [ "$mode" = "agy" ]; then
        ( set +o pipefail 2>/dev/null || true
          LC_ALL=C grep -F '"USER_INPUT"' 2>/dev/null | LC_ALL=C grep -F -e 'star' -e 'swarm' -e 'teamwork' 2>/dev/null | star_json_awk "$prog" 0 "$mode" 0 )
    elif [ "$mode" = "codex" ]; then
        ( set +o pipefail 2>/dev/null || true
          LC_ALL=C grep -F -e 'star' -e 'swarm' -e 'teamwork' 2>/dev/null | star_json_awk "$prog" 0 "$mode" 0 )
    elif [ "$mode" = "qwen" ]; then
        ( set +o pipefail 2>/dev/null || true
          LC_ALL=C grep -F '"user"' 2>/dev/null | LC_ALL=C grep -F -e 'star' -e 'swarm' -e 'teamwork' 2>/dev/null | star_json_awk "$prog" 0 "$mode" 0 )
    else
        ( set +o pipefail 2>/dev/null || true
          LC_ALL=C grep -F -e '<command-' -e '"Skill"' 2>/dev/null | star_json_awk "$prog" 0 "$mode" 0 )
    fi
}
