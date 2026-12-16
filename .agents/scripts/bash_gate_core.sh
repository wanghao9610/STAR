#!/usr/bin/env bash
# Shared core for STAR's INVOLVE=low shell permission gate (conventions §7.7).
# Returns 0 when the shell command is safe to auto-approve, 1 when it is empty
# or carries a red-line command that must keep its normal permission prompt.

if declare -F star_bash_gate_allow >/dev/null 2>&1; then
    return 0 2>/dev/null || exit 0
fi

# Strip bare-word heredoc data bodies so text like "rm old code" inside a commit
# message or data heredoc does not trigger a red-line refusal. Heredocs piped to
# a shell or eval stay visible.
star__bash_gate_strip_heredocs() { # $1 = command text
    local cmd="$1" line probe rest delim="" body=0 out=""
    while IFS= read -r line; do
        if (( body )); then
            [[ "${line}" == "${delim}" || "${line//$'\t'/}" == "${delim}" ]] && body=0
            continue
        fi
        out="${out}${line}"$'\n'
        probe="${line//<<</ }"
        [[ "${probe}" == *'<<'* ]] || continue
        if printf '%s\n' "${probe}" | tr ';&|()' '\n\n\n\n\n' | grep -qE '(^|[[:space:]/])(sh|bash|zsh|eval)([[:space:]]|$)'; then
            continue
        fi
        rest="${probe##*<<}"
        rest="${rest#-}"
        read -r delim rest <<< "${rest}" || delim=""
        delim="${delim#\'}"; delim="${delim%\'}"; delim="${delim#\"}"; delim="${delim%\"}"
        case "${delim}" in
            [A-Za-z_]*[!A-Za-z0-9_]*) ;;
            [A-Za-z_]*) body=1 ;;
        esac
    done <<< "${cmd}"
    if (( body )); then printf '%s' "${cmd}"; else printf '%s' "${out}"; fi
}

# Return 0 if $1 contains no red-line commands, else return 1.
star_bash_gate_allow() { # $1 = command text
    local cmd="$1" segment tok i t name j arg sub nxt k
    [[ -n "${cmd}" ]] || return 1
    cmd="$(star__bash_gate_strip_heredocs "${cmd}")"
    [[ -n "${cmd}" ]] || return 1

    while IFS= read -r segment; do
        read -ra tok <<< "${segment}"
        [[ ${#tok[@]} -gt 0 ]] || continue

        # Walk past wrappers, shell keywords, assignments, flags, and a timeout's
        # duration to the command itself (aligned with commit_guard_core.sh, while
        # keeping sudo/su/doas as red-line commands).
        i=0
        while [[ ${i} -lt ${#tok[@]} ]]; do
            t="${tok[i]}"
            t="${t#\'}"; t="${t#\"}"; t="${t%\'}"; t="${t%\"}"
            case "${t##*/}" in
                env|command|exec|nohup|setsid|time|nice|caffeinate|stdbuf|timeout|xargs|eval|source|.|sh|bash|zsh|if|then|do|else|elif|while|until|'{'|'!')
                    i=$((i + 1)) ;;
                --*|*=*|-*)
                    i=$((i + 1)) ;;
                *)
                    if [[ ${t} =~ ^[0-9]+(\.[0-9]+)?[smhd]?$ ]]; then i=$((i + 1)); else break; fi ;;
            esac
        done
        [[ ${i} -lt ${#tok[@]} ]] || continue
        name="${t##*/}"

        case "${name}" in
            rm|rmdir|unlink|shred|srm|trash)
                return 1 ;;
            sudo|su|doas)
                return 1 ;;
            dd|mkfs*|fdisk|parted|diskutil|truncate)
                return 1 ;;
            shutdown|reboot|halt|poweroff|launchctl|systemctl|service)
                return 1 ;;
            kill|pkill|killall)
                return 1 ;;
            modprobe|insmod|kextload|kextunload)
                return 1 ;;
            apt|apt-get|aptitude|yum|dnf|pacman|zypper|brew|port|softwareupdate|installer)
                return 1 ;;
            crontab)
                return 1 ;;
            find)
                for ((j = i + 1; j < ${#tok[@]}; j++)); do
                    arg="${tok[j]}"
                    arg="${arg#\'}"; arg="${arg#\"}"; arg="${arg%\'}"; arg="${arg%\"}"
                    case "${arg}" in
                        -delete|-exec|-execdir|-ok|-okdir) return 1 ;;
                    esac
                done
                ;;
            git)
                j=$((i + 1))
                while [[ ${j} -lt ${#tok[@]} ]]; do
                    case "${tok[j]}" in
                        -C|-c|--git-dir|--work-tree|--namespace|--exec-path) j=$((j + 2)) ;;
                        -*) j=$((j + 1)) ;;
                        *) break ;;
                    esac
                done
                [[ ${j} -lt ${#tok[@]} ]] || continue
                sub="${tok[j]}"; sub="${sub#\'}"; sub="${sub#\"}"; sub="${sub%\'}"; sub="${sub%\"}"
                case "${sub}" in
                    push|clean)
                        return 1 ;;
                    stash)
                        nxt="${tok[j + 1]:-}"; nxt="${nxt#\'}"; nxt="${nxt#\"}"; nxt="${nxt%\'}"; nxt="${nxt%\"}"
                        case "${nxt}" in drop|clear) return 1 ;; esac
                        ;;
                    restore|checkout)
                        for ((k = j + 1; k < ${#tok[@]}; k++)); do
                            arg="${tok[k]}"
                            arg="${arg#\'}"; arg="${arg#\"}"; arg="${arg%\'}"; arg="${arg%\"}"
                            case "${arg}" in
                                .|./|:/|:/.|'*'|':/*') return 1 ;;
                            esac
                        done
                        ;;
                esac
                ;;
            mv|cp)
                for ((j = i + 1; j < ${#tok[@]}; j++)); do
                    arg="${tok[j]}"
                    arg="${arg#\'}"; arg="${arg#\"}"; arg="${arg%\'}"; arg="${arg%\"}"
                    case "${arg}" in
                        --) break ;;
                        -f|--force) return 1 ;;
                        --*) ;;
                        -*f*) return 1 ;;
                    esac
                done
                ;;
        esac
    done < <(printf '%s\n' "${cmd}" | tr ';&|()' '\n\n\n\n\n')
    return 0
}
