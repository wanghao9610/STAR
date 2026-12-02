#!/usr/bin/env bash
source "$(dirname -- "${BASH_SOURCE[0]}")/../../.agents/scripts/json.sh" || { echo "${0##*/}: cannot load .agents/scripts/json.sh; run execs/update.sh" >&2; exit 1; }
# Skip Devin's permission prompt for shell commands while the project runs at
# INVOLVE=low (.env, workflow conventions §7.7) — the shell counterpart of
# star_involve_gate.sh, so a goal-driven run (goal mode re-invoking star-auto)
# is not parked at a prompt for every ls, grep, or python call. The red lines
# stay prompts at every level: deletion, sudo, disk and device writes, system
# and package installs, process kills, service control, git push, the git
# commands that delete files or discard uncommitted work (clean, stash drop /
# clear, a restore or checkout of the whole tree), and forced mv/cp — this gate
# stays silent on those, and the normal permission flow takes over.
# Confirmation points are untouched: the STOP line and the questions a skill
# must ask are model turns, not permission prompts a hook can answer.
# star_commit_guard.sh runs beside this gate on the same matcher and blocks by
# exit code 2, which Devin honours whatever this approve says, so a blanket add
# is still declined, not allowed (confirmed in a live run). A PreToolUse
# approve does skip Devin's permission prompt: the same run showed a write the
# auto permission mode rejects going through at INVOLVE=low.
#
# The level is resolved on each call (star_involve_level.sh): the `involve=`
# token of the session's most recent STAR command, which star_involve_record.sh
# keeps from UserPromptSubmit because tool payloads carry no transcript, else
# .env's INVOLVE. A new invocation or an edit to .env takes effect without a
# restart.
#
# A floor, not a proof. It reads one shell line at a time, cannot resolve
# quoting, and does not match redirection — `> file` overwrites pass, since the
# skills write logs and reports through them. Silence means "no decision", so
# every red line, every other level, a payload it cannot read, and a project
# that sets no level all fall through to the normal permission flow.
#
# Registered under PreToolUse matching ^exec$ in .devin/hooks.v1.json — anchored,
# because Devin matches a regex anywhere in the tool name and an MCP tool such as
# mcp__<server>__exec_command must not inherit this approve.
set -uo pipefail

root="${DEVIN_PROJECT_DIR:-${PWD}}"

# The payload is read before the level is tested: a hook that exits without
# reading stdin leaves the runtime's write to fail.
input=$(cat)

source "$(dirname -- "${BASH_SOURCE[0]}")/star_involve_level.sh" || exit 0
star_devin_involve_low "${root}" "$(printf '%s' "${input}" | star_json_field session_id 2>/dev/null)" || exit 0

# The shell command, from exec's tool_input.
command_text() { printf '%s' "$input" | star_json_field 'tool_input.command' 2>/dev/null; }

cmd="$(command_text)"
[[ -n "${cmd}" ]] || exit 0

# A heredoc body is data, not commands — a commit-message line reading "rm old
# code" is not the rm it spells. Drop each body through its delimiter before
# the segments are read. Only a bare-word delimiter (EOF-shaped) opens one, and
# a here-string's <<< is erased first, so an arithmetic x<<2 cannot swallow the
# lines after it and hide a real command; anything malformed falls back to
# reading every line, which errs toward the prompt, never past it.
strip_heredocs() {
    local line probe rest delim="" body=0 out=""
    while IFS= read -r line; do
        if (( body )); then
            [[ "${line}" == "${delim}" || "${line//$'\t'/}" == "${delim}" ]] && body=0
            continue
        fi
        out="${out}${line}"$'\n'
        probe="${line//<<</ }"
        [[ "${probe}" == *'<<'* ]] || continue
        # A heredoc fed into a shell or eval runs commands, not data; keep its
        # body visible to the red-line scan below.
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
    # A body that never closes was no heredoc — a quoted `<<EOF` in an echo, say —
    # so every line is read as written.
    if (( body )); then printf '%s' "${cmd}"; else printf '%s' "${out}"; fi
}
cmd="$(strip_heredocs)"
[[ -n "${cmd}" ]] || exit 0

# One shell line can carry several commands, so each is read on its own:
# `cd x && sudo make install` is the sudo it looks like.
while IFS= read -r segment; do
    read -ra tok <<< "${segment}"
    [[ ${#tok[@]} -gt 0 ]] || continue

    # Walk past wrappers, shell keywords, assignments, flags, and a timeout's
    # duration to the command itself, so `env rm`, `timeout 30 rm`, `xargs rm`
    # and `if true; then rm` are the rm they carry.
    i=0
    while [[ ${i} -lt ${#tok[@]} ]]; do
        t="${tok[i]}"
        # A quote pair can span tokens (`bash -c "rm x"` splits as `"rm x"`),
        # so each side strips on its own, not only as a pair.
        t="${t#\'}"; t="${t#\"}"; t="${t%\'}"; t="${t%\"}"
        case "${t##*/}" in
            env|command|exec|nohup|setsid|time|nice|caffeinate|stdbuf|timeout|xargs|eval|sh|bash|zsh|if|then|do|else|elif|while|until|'{'|'!')
                i=$((i + 1)) ;;
            *=*|-*|[0-9]*)
                i=$((i + 1)) ;;
            *)
                break ;;
        esac
    done
    [[ ${i} -lt ${#tok[@]} ]] || continue
    # The walk left this token's quote-stripped form in t.
    name="${t##*/}"

    case "${name}" in
        rm|rmdir|unlink|shred|srm|trash)
            exit 0 ;;
        sudo|su|doas)
            exit 0 ;;
        dd|mkfs*|fdisk|parted|diskutil|truncate)
            exit 0 ;;
        shutdown|reboot|halt|poweroff|launchctl|systemctl|service)
            exit 0 ;;
        kill|pkill|killall)
            exit 0 ;;
        modprobe|insmod|kextload|kextunload)
            exit 0 ;;
        apt|apt-get|aptitude|yum|dnf|pacman|zypper|brew|port|softwareupdate|installer)
            exit 0 ;;
        crontab)
            exit 0 ;;
        find)
            # A find that deletes or executes is whatever it carries.
            for ((j = i + 1; j < ${#tok[@]}; j++)); do
                arg="${tok[j]}"
                arg="${arg#\'}"; arg="${arg#\"}"; arg="${arg%\'}"; arg="${arg%\"}"
                case "${arg}" in
                    -delete|-exec|-execdir|-ok|-okdir) exit 0 ;;
                esac
            done
            ;;
        git)
            # Walk past git's own options — `git -C dir push` names its
            # subcommand third. Push goes outward and is hard to retract.
            j=$((i + 1))
            while [[ ${j} -lt ${#tok[@]} ]]; do
                case "${tok[j]}" in
                    -C|-c|--git-dir|--work-tree|--namespace|--exec-path) j=$((j + 2)) ;;
                    -*) j=$((j + 1)) ;;
                    *) break ;;
                esac
            done
            [[ ${j} -lt ${#tok[@]} ]] || continue
            # Quotes cling to the words they open and close (`bash -c "git
            # stash clear"`), so each word read below sheds them first.
            sub="${tok[j]}"; sub="${sub#\'}"; sub="${sub#\"}"; sub="${sub%\'}"; sub="${sub%\"}"
            case "${sub}" in
                push)
                    exit 0 ;;
                clean)
                    # Removes untracked and, with -x, git-ignored files:
                    # datas/, inits/, .env.
                    exit 0 ;;
                stash)
                    # drop and clear throw stashed work away for good.
                    nxt="${tok[j + 1]:-}"; nxt="${nxt#\'}"; nxt="${nxt#\"}"; nxt="${nxt%\'}"; nxt="${nxt%\"}"
                    case "${nxt}" in drop|clear) exit 0 ;; esac
                    ;;
                restore|checkout)
                    # Only a pathspec covering the whole tree discards every
                    # uncommitted change; restoring named paths is how a failed
                    # group of edits is rolled back, and prompting it would
                    # re-block a designed restore.
                    for ((k = j + 1; k < ${#tok[@]}; k++)); do
                        arg="${tok[k]}"
                        arg="${arg#\'}"; arg="${arg#\"}"; arg="${arg%\'}"; arg="${arg%\"}"
                        case "${arg}" in
                            .|./|:/|:/.|'*'|':/*') exit 0 ;;
                        esac
                    done
                    ;;
            esac
            ;;
        mv|cp)
            # Only the forced form; a plain mv is how a dropped plan's files
            # move aside (§8), and prompting it would re-block a designed move.
            for ((j = i + 1; j < ${#tok[@]}; j++)); do
                arg="${tok[j]}"
                arg="${arg#\'}"; arg="${arg#\"}"; arg="${arg%\'}"; arg="${arg%\"}"
                case "${arg}" in
                    --) break ;;
                    -f|--force) exit 0 ;;
                    --*) ;;
                    -*f*) exit 0 ;;
                esac
            done
            ;;
    esac
done < <(printf '%s\n' "${cmd}" | tr ';&|()' '\n\n\n\n\n')

printf '{"decision":"approve","reason":"involve=low (star_bash_gate.sh); red-line commands keep their prompt"}\n'
