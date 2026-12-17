#!/usr/bin/env bash
# Portable shell heredoc stripper and quote helpers shared by commit_guard.sh
# and bash_gate.sh. Requires Bash 3.2; zero jq/Python/Perl dependency.
if declare -F star_strip_heredocs >/dev/null 2>&1; then
    return 0 2>/dev/null || exit 0
fi

# True when the unquoted shell text on a heredoc's pipeline feeds sh/bash/zsh/
# dash/ksh or eval — in that case the heredoc body is executed as shell code
# rather than treated as inert data, so it must stay visible in `cmd`.
star__heredoc_feeds_shell() { # $1 = unquoted pipeline text
    local re='(^|[[:space:];&|()`/])(sh|bash|zsh|dash|ksh|eval)([[:space:];&|()`<>]|$)'
    [[ "$1" =~ ${re} ]]
}

# A heredoc body is data, not commands — a commit-message line reading "rm old
# code" or "git add -A" is not the command it spells. Drop each body through
# its delimiter before the segments are read, keeping the bodies aside in
# `bodies`, EXCEPT when the heredoc is fed to a shell (`bash <<EOF`,
# `cat <<EOF | sh`, `eval "$(cat <<EOF ...)"`), in which case the body stays in
# `cmd` so downstream guards inspect every line it runs.
#
# Only a `<<` the shell would read as an operator opens a heredoc: not inside
# quotes, not after a comment's `#`, not a here-string's `<<<`, and not inside
# `$((…))`, `((…))`, or `${…}`, where `<<` is a shift or part of a pattern.
# Quotes are followed across lines and into a `$(…)` inside double quotes,
# where a commit message's heredoc sits. Only an identifier-like delimiter
# (letters, digits, underscore, hyphen, starting with a letter or underscore;
# quoted or backslash-escaped such as `<<\EOF` or `<<'END-MSG'`) counts, so an
# unbraced `x<<2` cannot swallow the lines after it and hide a real command,
# and a body that never meets its delimiter is read again line by line.
#
# Caller sets `cmd` and initializes `bodies=""`; on return `cmd` has data
# heredoc bodies and unquoted `#` comments stripped, and `bodies` holds all
# parsed heredoc bodies.
star_strip_heredocs() {
    # st is a stack of quoting contexts, innermost last: n unquoted (the line,
    # or a `$(…)` / `(…)` inside it), b a backtick substitution, d double
    # quotes, s single quotes, a an ANSI-C $'…', m arithmetic (`$((…))` or
    # `((…))`), r a parenthesis inside it, p a parameter expansion `${…}`.
    local line rest delim="" body=0 keep_body=0 strip_tabs=0 out="" held="" st="n"
    local found href_start i n c dq bad_q rn ri rc tline unq_cmd="" was_unq=1
    while IFS= read -r line; do
        if (( body )); then
            if [[ "${line}" == "${delim}" ]]; then
                body=0
                bodies="${bodies}${held}"
                (( keep_body )) && out="${out}${held}"
                held=""
                keep_body=0
                continue
            elif (( strip_tabs )); then
                tline="${line}"
                while [[ "${tline}" == $'\t'* ]]; do tline="${tline#$'\t'}"; done
                if [[ "${tline}" == "${delim}" ]]; then
                    body=0
                    bodies="${bodies}${held}"
                    (( keep_body )) && out="${out}${held}"
                    held=""
                    keep_body=0
                    continue
                fi
            fi
            held="${held}${line}"$'\n'
            continue
        fi
        if [[ "${st}" == "n" ]]; then
            unq_cmd=""
            was_unq=1
        else
            unq_cmd="${unq_cmd} "
            was_unq=0
        fi
        found=0
        href_start=0
        rest=""
        n=${#line}
        for ((i = 0; i < n; i++)); do
            c="${line:i:1}"
            case "${st: -1}" in
                s)
                    (( was_unq )) && { unq_cmd="${unq_cmd} "; was_unq=0; }
                    [[ "${c}" == "'" ]] && st="${st%?}" ;;
                a)
                    (( was_unq )) && { unq_cmd="${unq_cmd} "; was_unq=0; }
                    if [[ "${c}" == '\' ]]; then i=$((i + 1))
                    elif [[ "${c}" == "'" ]]; then st="${st%?}"; fi ;;
                d)
                    (( was_unq )) && { unq_cmd="${unq_cmd} "; was_unq=0; }
                    case "${c}" in
                        '\') i=$((i + 1)) ;;
                        '"') st="${st%?}" ;;
                        '`') st="${st}b"; unq_cmd="${unq_cmd}\`"; was_unq=1 ;;
                        '$')
                            case "${line:i+1:2}" in
                                '((') st="${st}m"; i=$((i + 2)) ;;
                                '('*) st="${st}n"; i=$((i + 1)); unq_cmd="${unq_cmd}("; was_unq=1 ;;
                                '{'*) st="${st}p"; i=$((i + 1)) ;;
                            esac ;;
                    esac ;;
                m|r|p)
                    (( was_unq )) && { unq_cmd="${unq_cmd} "; was_unq=0; }
                    # A `<<` in here is a shift or a pattern: it opens nothing.
                    case "${c}" in
                        '\') i=$((i + 1)) ;;
                        "'") st="${st}s" ;;
                        '"') st="${st}d" ;;
                        '`') st="${st}b"; unq_cmd="${unq_cmd}\`"; was_unq=1 ;;
                        '$')
                            case "${line:i+1:2}" in
                                '((') st="${st}m"; i=$((i + 2)) ;;
                                '('*) st="${st}n"; i=$((i + 1)); unq_cmd="${unq_cmd}("; was_unq=1 ;;
                                '{'*) st="${st}p"; i=$((i + 1)) ;;
                                "'"*) st="${st}a"; i=$((i + 1)) ;;
                            esac ;;
                        '(') [[ "${st: -1}" == p ]] || st="${st}r" ;;
                        ')')
                            case "${st: -1}" in
                                r) st="${st%?}" ;;
                                m) [[ "${line:i+1:1}" == ')' ]] && { st="${st%?}"; i=$((i + 1)); } ;;
                            esac ;;
                        '}') [[ "${st: -1}" == p ]] && st="${st%?}" ;;
                    esac ;;
                *)
                    was_unq=1
                    case "${c}" in
                        '\')
                            if (( i + 1 < n )); then
                                unq_cmd="${unq_cmd}${line:i+1:1}"
                            fi
                            i=$((i + 1)) ;;
                        "'") st="${st}s"; unq_cmd="${unq_cmd} "; was_unq=0 ;;
                        '"') st="${st}d"; unq_cmd="${unq_cmd} "; was_unq=0 ;;
                        '`')
                            unq_cmd="${unq_cmd}\`"
                            if [[ "${st: -1}" == b ]]; then st="${st%?}"; else st="${st}b"; fi ;;
                        '$')
                            case "${line:i+1:2}" in
                                '((') st="${st}m"; i=$((i + 2)); unq_cmd="${unq_cmd} "; was_unq=0 ;;
                                '('*) st="${st}n"; i=$((i + 1)); unq_cmd="${unq_cmd}(" ;;
                                '{'*) st="${st}p"; i=$((i + 1)); unq_cmd="${unq_cmd} "; was_unq=0 ;;
                                "'"*) st="${st}a"; i=$((i + 1)); unq_cmd="${unq_cmd} "; was_unq=0 ;;
                                *) unq_cmd="${unq_cmd}\$" ;;
                            esac ;;
                        '(')
                            if [[ "${line:i+1:1}" == '(' ]]; then
                                st="${st}m"; i=$((i + 1)); unq_cmd="${unq_cmd} "; was_unq=0
                            else
                                st="${st}n"; unq_cmd="${unq_cmd}("
                            fi ;;
                        ')')
                            unq_cmd="${unq_cmd})"
                            [[ ${#st} -gt 1 && "${st: -1}" == n ]] && st="${st%?}" ;;
                        ';')
                            if (( ! found )) && [[ "${st}" == "n" ]]; then unq_cmd=""; else unq_cmd="${unq_cmd};"; fi ;;
                        '&')
                            if [[ "${line:i+1:1}" == '&' ]]; then
                                if (( ! found )) && [[ "${st}" == "n" ]]; then unq_cmd=""; else unq_cmd="${unq_cmd}&&"; fi
                                i=$((i + 1))
                            elif (( ! found )) && [[ "${st}" == "n" ]] && [[ ( "${i}" -eq 0 || ( "${line:i-1:1}" != '>' && "${line:i-1:1}" != '<' ) ) && "${line:i+1:1}" != '>' ]]; then
                                unq_cmd=""
                            else
                                unq_cmd="${unq_cmd}&"
                            fi ;;
                        '|')
                            if (( ! found )) && [[ "${st}" == "n" && "${line:i+1:1}" == '|' ]]; then
                                unq_cmd=""; i=$((i + 1))
                            else
                                unq_cmd="${unq_cmd}|"
                            fi ;;
                        '#')
                            # A comment runs to the end of the line.
                            (( i == 0 )) && break
                            case "${line:i-1:1}" in [[:space:]]|';'|'&'|'|'|'('|')'|'<'|'>') break ;; esac
                            unq_cmd="${unq_cmd}#" ;;
                        '<')
                            unq_cmd="${unq_cmd}<"
                            if [[ "${line:i+1:1}" == '<' ]]; then
                                if [[ "${line:i+2:1}" == '<' ]]; then
                                    unq_cmd="${unq_cmd}<<"
                                    i=$((i + 2))
                                else
                                    unq_cmd="${unq_cmd}<"
                                    if (( ! found )); then
                                        found=1
                                        href_start=$((i + 2))
                                    fi
                                    i=$((i + 1))
                                fi
                            fi ;;
                        *)
                            unq_cmd="${unq_cmd}${c}" ;;
                    esac ;;
            esac
        done
        # A comment is not read: the line is kept up to its `#`.
        out="${out}${line:0:i}"$'\n'
        (( found )) || continue
        rest="${line:href_start:i-href_start}"
        strip_tabs=0
        if [[ "${rest}" == -* ]]; then
            strip_tabs=1
            rest="${rest#-}"
        fi
        while [[ "${rest}" == ' '* || "${rest}" == $'\t'* ]]; do rest="${rest#?}"; done
        delim=""
        dq=""
        bad_q=0
        rn=${#rest}
        for ((ri = 0; ri < rn; ri++)); do
            rc="${rest:ri:1}"
            if [[ "${dq}" == s ]]; then
                if [[ "${rc}" == "'" ]]; then dq=""
                else delim+="${rc}"; fi
            elif [[ "${dq}" == d ]]; then
                if [[ "${rc}" == '"' ]]; then dq=""
                elif [[ "${rc}" == '\' && $((ri + 1)) -lt rn ]]; then
                    ri=$((ri + 1)); delim+="${rest:ri:1}"
                else delim+="${rc}"; fi
            else
                case "${rc}" in
                    ' '|$'\t'|';'|'&'|'|'|'('|')'|'<'|'>'|'#') break ;;
                    "'") dq=s ;;
                    '"') dq=d ;;
                    '\')
                        if (( ri + 1 < rn )); then
                            ri=$((ri + 1)); delim+="${rest:ri:1}"
                        else
                            bad_q=1; break
                        fi ;;
                    *) delim+="${rc}" ;;
                esac
            fi
        done
        [[ -z "${dq}" && ${bad_q} -eq 0 ]] || delim=""
        case "${delim}" in
            [A-Za-z_]*[!A-Za-z0-9_-]*) ;;
            [A-Za-z_]*)
                body=1
                if star__heredoc_feeds_shell "${unq_cmd}"; then
                    keep_body=1
                else
                    keep_body=0
                fi ;;
        esac
    done <<< "${cmd}"
    cmd="${out}${held}"
}

# Advance caller's quote state variable `vq` ("" | "'" | '"' | "a") across one
# raw whitespace-delimited word so a multi-word quoted option value such as
# `-m "docs: mention .env"` or `-o "title=Fix tag v1.0"` is skipped whole.
star_open_quote() { # $1 = one word as written, quotes kept; updates vq
    local s="$1" i n=${#1} c
    for ((i = 0; i < n; i++)); do
        c="${s:i:1}"
        if [[ -z "${vq}" ]]; then
            case "${c}" in
                '\') i=$((i + 1)) ;;
                "'") vq="'" ;;
                '"') vq='"' ;;
                '$')
                    if [[ "${s:i+1:1}" == "'" ]]; then
                        vq="a"; i=$((i + 1))
                    elif [[ "${s:i+1:1}" == '"' ]]; then
                        vq='"'; i=$((i + 1))
                    fi ;;
            esac
        elif [[ "${vq}" == "'" ]]; then
            [[ "${c}" == "'" ]] && vq=""
        elif [[ "${vq}" == "a" ]]; then
            if [[ "${c}" == '\' ]]; then i=$((i + 1))
            elif [[ "${c}" == "'" ]]; then vq=""; fi
        else
            case "${c}" in
                '\') i=$((i + 1)) ;;
                '"') vq="" ;;
            esac
        fi
    done
}

# Protect git pathspec magic `:(<magic>)` (e.g. `:(top)`, `:(top,icase)`) from
# segment splitting at `(` and `)` without ever matching spaces, `$`, `;`, or
# nested parentheses. Fast-paths when the string contains no `:(`.
star_protect_pathspec_magic() { # $1 = command text -> stdout with \x1d / \x1e sentinels
    local s="$1" out="" pre rest magic after
    case "${s}" in
        *':('*')'*) ;;
        *) printf '%s' "${s}"; return 0 ;;
    esac
    while [[ "${s}" == *':('*')'* ]]; do
        pre="${s%%:\(*}"
        rest="${s#*:\(}"
        magic="${rest%%\)*}"
        after="${rest#*\)}"
        if [[ -n "${magic}" && "${magic}" != *[!A-Za-z0-9_,:=!-]* ]]; then
            out+="${pre}:"$'\x1d'"${magic}"$'\x1e'
            s="${after}"
        else
            out+="${pre}:("
            s="${rest}"
        fi
    done
    printf '%s%s' "${out}" "${s}"
}
