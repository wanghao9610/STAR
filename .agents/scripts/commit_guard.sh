#!/usr/bin/env bash
# Shared core for STAR's commit and launch guard (conventions §1 and §2).
# Sourced by each harness's thin star_commit_guard.sh adapter, which supplies
# `deny() { ... }` in that harness's native refusal format.
# Requires Bash 3.2, POSIX awk, and git (zero jq/Python/Perl dependency).

if declare -F star_commit_guard_run >/dev/null 2>&1; then
    return 0 2>/dev/null || exit 0
fi

_star_cg_dir="${BASH_SOURCE[0]}"
case "${_star_cg_dir}" in */*) _star_cg_dir="${_star_cg_dir%/*}" ;; *) _star_cg_dir=. ;; esac
# shellcheck source=shell_heredoc.sh
source "${_star_cg_dir}/shell_heredoc.sh" || {
    echo "${0##*/}: cannot load .agents/scripts/shell_heredoc.sh; run execs/update.sh" >&2
    exit 1
}

# Sanitize all control bytes and JSON-escape quotes/backslashes for embedding inside "...".
star_guard_json_escape() {
    local LC_ALL=C s="$1"
    s="${s//[[:cntrl:]]/ }"
    s="${s//\\/\\\\}"
    s="${s//\"/\\\"}"
    printf '%s' "${s}"
}

# Sanitize all control bytes for plain-text refusal lines (Pi stdout, Devin stderr).
star_guard_plain_clean() {
    local LC_ALL=C s="$1"
    s="${s//[[:cntrl:]]/ }"
    printf '%s' "${s}"
}

# 10 MB. No source file, plan, or report comes near it; a checkpoint or build
# artifact clears it easily.
STAR_GUARD_SIZE_LIMIT=$((10 * 1024 * 1024))

# Append one path to caller's over_list (deduplicated via over_seen) when its
# size exceeds STAR_GUARD_SIZE_LIMIT. Preserves quotes and backslashes so
# star_guard_json_escape renders the real filename in JSON diagnostics.
star__guard_add_over() { # $1 = path, $2 = size in bytes
    local LC_ALL=C name="$1" size="${2//[[:space:]]/}"
    case "${size}" in ''|*[!0-9]*) return 0 ;; esac
    (( size > STAR_GUARD_SIZE_LIMIT )) || return 0
    name="${name//[[:cntrl:]]/ }"
    case "${over_seen}" in
        *"|${name}|"*) return 0 ;;
    esac
    over_seen="${over_seen}${name}|"
    over_list="${over_list:+${over_list}, }${name} ($((size / 1024 / 1024)) MB)"
}

# Size check for staged blobs (O(1) git forks via cat-file --batch-check) and
# working-tree pathspecs for `git commit` or `git add`. Populates caller's over_list.
star__guard_oversize() { # $1 = checkout directory, $2 = commit | add, $3... = pathspecs
    local dir="$1" mode="$2" f size meta path _old_m new_m _old_s new_s _st idx target
    local -a shas=() staged_paths=()
    shift 2
    over_list=""
    over_seen="|"

    if [[ "${mode}" == "commit" ]]; then
        while IFS= read -r -d '' meta && IFS= read -r -d '' path; do
            read -r _old_m new_m _old_s new_s _st <<< "${meta}"
            [[ "${new_m}" == "160000" ]] && continue
            case "${new_s}" in
                ''|*[!0-9a-fA-F]*|0000000000000000000000000000000000000000*) continue ;;
            esac
            shas+=("${new_s}")
            staged_paths+=("${path}")
        done < <(git -C "${dir}" diff --cached --raw --no-renames --no-abbrev --diff-filter=d -z 2>/dev/null)
        if (( ${#shas[@]} > 0 )); then
            idx=0
            while IFS= read -r size; do
                (( idx < ${#staged_paths[@]} )) || break
                star__guard_add_over "${staged_paths[idx]}" "${size}"
                idx=$((idx + 1))
            done < <(printf '%s\n' "${shas[@]}" | git -C "${dir}" cat-file --batch-check='%(objectsize)' 2>/dev/null)
        fi
        if (( $# > 0 )); then
            while IFS= read -r -d '' f; do
                [[ -f "${dir}/${f}" ]] || continue
                size="$(wc -c < "${dir}/${f}" 2>/dev/null)" || continue
                star__guard_add_over "${f}" "${size}"
            done < <(git -C "${dir}" ls-files -z --modified -- "$@" 2>/dev/null)
            for f in "$@"; do
                [[ -n "${f}" ]] || continue
                target="${f}"
                case "${target}" in
                    /*) ;;
                    *)
                        while [[ "${target}" == ./* ]]; do target="${target#./}"; done
                        target="${dir}/${target}" ;;
                esac
                [[ -f "${target}" ]] || continue
                size="$(wc -c < "${target}" 2>/dev/null)" || continue
                star__guard_add_over "${target#"${dir}"/}" "${size}"
            done
        fi
    elif [[ "${mode}" == "add" ]] && (( $# > 0 )); then
        while IFS= read -r -d '' f; do
            [[ -f "${dir}/${f}" ]] || continue
            size="$(wc -c < "${dir}/${f}" 2>/dev/null)" || continue
            star__guard_add_over "${f}" "${size}"
        done < <(git -C "${dir}" ls-files -z --others --modified --exclude-standard -- "$@" 2>/dev/null)
    fi
}

# A directory named relative to another, resolved; empty when it does not exist.
star__guard_resolve_dir() { # $1 = base directory, $2 = path (quotes already shed or raw)
    local d="$2"
    d="${d#\'}"; d="${d#\"}"; d="${d%\'}"; d="${d%\"}"
    [[ -n "${d}" ]] || return 1
    # shellcheck disable=SC2088
    case "${d}" in
        '~') d="${HOME:-}" ;;
        '~/'*) [[ -n "${HOME:-}" ]] && d="${HOME}/${d#\~/}" || return 1 ;;
        '~'*) return 1 ;;
        /*) ;;
        *) d="$1/${d}" ;;
    esac
    [[ -n "${d}" ]] || return 1
    (cd -- "${d}" 2>/dev/null && pwd -P)
}

# Whether a pathspec names the whole tree or current directory, normalizing
# repeated slashes, `././` chains, `:/`, and `:(top)` magic prefixes.
star__cg_is_blanket_pathspec() { # $1 = pathspec word (quotes already shed)
    local p="$1" magic=""
    [[ -n "${p}" ]] || return 1
    if [[ "${p}" == ':('*')'* ]]; then
        magic="${p#:(}"
        magic="${magic%%)*}"
        p="${p#*)}"
        case ",${magic}," in *,exclude,*|*,!*,*) return 1 ;; esac
        [[ -z "${p}" ]] && return 0
    elif [[ "${p}" == ':/'* ]]; then
        p="${p#:/}"
        [[ -z "${p}" ]] && return 0
    fi
    [[ "${p}" == /* ]] && return 1
    while [[ "${p}" == *//* ]]; do p="${p//\/\///}"; done
    while [[ "${p}" == ./* ]]; do p="${p#./}"; done
    while [[ "${p}" == */ || "${p}" == */. ]]; do
        p="${p%/}"
        p="${p%/.}"
    done
    case "${p}" in
        ''|.|'*'|'**') return 0 ;;
    esac
    return 1
}

# Split one shell segment into unquoted words (`tok`) and raw tokens (`raw`),
# honoring single quotes, double quotes, ANSI-C $'…', and backslashes so quoted
# filenames with spaces and `-C "/dir with spaces"` stay intact.
star__cg_parse_words() { # $1 = segment; populates caller's tok=() and raw=()
    local s="$1" i=0 n=${#1} c nxt q="" w="" r="" in_word=0
    tok=()
    raw=()
    if [[ "${s}" != *[\'\"\\]* ]]; then
        read -ra tok <<< "${s}"
        raw=(${tok[@]+"${tok[@]}"})
        return 0
    fi
    while (( i < n )); do
        c="${s:i:1}"
        if [[ -z "${q}" ]]; then
            case "${c}" in
                ' '|$'\t'|$'\n'|$'\r')
                    if (( in_word )); then
                        tok+=("${w}"); raw+=("${r}")
                        w=""; r=""; in_word=0
                    fi
                    i=$((i + 1)); continue ;;
                "'")
                    q="'"; r+="${c}"; in_word=1; i=$((i + 1)); continue ;;
                '"')
                    q='"'; r+="${c}"; in_word=1; i=$((i + 1)); continue ;;
                '$')
                    if [[ "${s:i+1:1}" == "'" ]]; then
                        q="a"; r+="$'"; in_word=1; i=$((i + 2)); continue
                    elif [[ "${s:i+1:1}" == '"' ]]; then
                        q='"'; r+='$"'; in_word=1; i=$((i + 2)); continue
                    fi ;;
                '\')
                    in_word=1
                    r+="${c}"
                    if (( i + 1 < n )); then
                        i=$((i + 1))
                        w+="${s:i:1}"; r+="${s:i:1}"
                    fi
                    i=$((i + 1)); continue ;;
            esac
            w+="${c}"; r+="${c}"; in_word=1; i=$((i + 1))
        elif [[ "${q}" == "'" ]]; then
            r+="${c}"
            if [[ "${c}" == "'" ]]; then q=""
            else w+="${c}"; fi
            i=$((i + 1))
        elif [[ "${q}" == "a" ]]; then
            r+="${c}"
            if [[ "${c}" == "'" ]]; then
                q=""
            elif [[ "${c}" == '\' && $((i + 1)) -lt n ]]; then
                i=$((i + 1))
                c="${s:i:1}"
                r+="${c}"
                case "${c}" in
                    n) w+=$'\n' ;;
                    t) w+=$'\t' ;;
                    r) w+=$'\r' ;;
                    *) w+="${c}" ;;
                esac
            else
                w+="${c}"
            fi
            i=$((i + 1))
        else
            r+="${c}"
            if [[ "${c}" == '"' ]]; then
                q=""
            elif [[ "${c}" == '\' && $((i + 1)) -lt n ]]; then
                nxt="${s:i+1:1}"
                case "${nxt}" in
                    '"'|'\'|'$'|'`')
                        i=$((i + 1)); w+="${nxt}"; r+="${nxt}" ;;
                    *)
                        w+="${c}" ;;
                esac
            else
                w+="${c}"
            fi
            i=$((i + 1))
        fi
    done
    if (( in_word )); then
        tok+=("${w}"); raw+=("${r}")
    fi
}

# Find the command a segment runs: walk past wrappers (and their value-taking
# flags), shell keywords, assignments, redirections, and duration/count args.
# $1 = unwrap_sudo (1 = unwrap sudo/doas as in commit_guard, 0 = stop at them).
# Reads caller's tok[]. Sets:
#   ci          — index of the command in tok[] (or ${#tok[@]} if none)
#   cmd0        — command word (empty if none or unwrapped into shell_code)
#   syntax_only — 1 when a shell wrapper carries -n (syntax check only)
#   shell_code  — non-empty when `sh/bash/zsh -c <code>` or `eval <args...>`
#                 must be recursively scanned as shell text
star_command_position() {
    local unwrap_sudo="${1:-1}" t base wrap="" need_dur=0 shell_c=0
    local s_val rest_args k q
    ci=0
    cmd0=""
    syntax_only=0
    shell_code=""
    while (( ci < ${#tok[@]} )); do
        t="${tok[ci]}"
        if [[ -z "${t}" ]]; then
            ci=$((ci + 1))
            continue
        fi
        if [[ "${t}" == "--" ]]; then
            ci=$((ci + 1))
            case "${wrap}" in
                env|sudo|shell) wrap="${wrap}_post" ;;
                *) wrap="" ;;
            esac
            continue
        fi

        case "${wrap}" in
            env)
                case "${t}" in
                    -u|--unset|-C|--chdir|-P|-a|--argv0)
                        ci=$((ci + 2)); continue ;;
                    -S|--split-string)
                        if (( ci + 1 < ${#tok[@]} )); then
                            s_val="${tok[ci + 1]}"
                            rest_args=""
                            for ((k = ci + 2; k < ${#tok[@]}; k++)); do
                                printf -v q '%q' "${tok[k]}"
                                rest_args="${rest_args} ${q}"
                            done
                            shell_code="${s_val}${rest_args}"
                            return 0
                        fi
                        ci=$((ci + 1)); continue ;;
                    --split-string=*)
                        s_val="${t#--split-string=}"
                        rest_args=""
                        for ((k = ci + 1; k < ${#tok[@]}; k++)); do
                            printf -v q '%q' "${tok[k]}"
                            rest_args="${rest_args} ${q}"
                        done
                        shell_code="${s_val}${rest_args}"
                        return 0 ;;
                    -[iv0]*S)
                        if (( ci + 1 < ${#tok[@]} )); then
                            s_val="${tok[ci + 1]}"
                            rest_args=""
                            for ((k = ci + 2; k < ${#tok[@]}; k++)); do
                                printf -v q '%q' "${tok[k]}"
                                rest_args="${rest_args} ${q}"
                            done
                            shell_code="${s_val}${rest_args}"
                            return 0
                        fi
                        ci=$((ci + 1)); continue ;;
                    -S?*|-[iv0]*S?*)
                        s_val="${t#*S}"
                        rest_args=""
                        for ((k = ci + 1; k < ${#tok[@]}; k++)); do
                            printf -v q '%q' "${tok[k]}"
                            rest_args="${rest_args} ${q}"
                        done
                        shell_code="${s_val}${rest_args}"
                        return 0 ;;
                    -[!-]*[uCPa])
                        if [[ "${t}" =~ ^-[iv0]*[uCPa]$ ]]; then ci=$((ci + 2)); else ci=$((ci + 1)); fi
                        continue ;;
                    *=*|-*)
                        ci=$((ci + 1)); continue ;;
                esac ;;
            env_post)
                case "${t}" in
                    *=*) ci=$((ci + 1)); continue ;;
                esac ;;
            xargs)
                case "${t}" in
                    -I|-J|-L|-n|-P|-d|-E|-a|-s|-R|-S|\
                    --replace|--max-lines|--max-args|--max-procs|--delimiter|\
                    --eof|--arg-file|--max-chars|--process-slot-var)
                        ci=$((ci + 2)); continue ;;
                    -[!-]*[IJLnPdEasRS])
                        if [[ "${t}" =~ ^-[0rtpxo]*[IJLnPdEasRS]$ ]]; then ci=$((ci + 2)); else ci=$((ci + 1)); fi
                        continue ;;
                    -*)
                        ci=$((ci + 1)); continue ;;
                esac ;;
            timeout)
                case "${t}" in
                    -s|--signal|-k|--kill-after)
                        ci=$((ci + 2)); continue ;;
                    -[!-]*[sk])
                        if [[ "${t}" =~ ^-[fv]*[sk]$ ]]; then ci=$((ci + 2)); else ci=$((ci + 1)); fi
                        continue ;;
                    -*)
                        ci=$((ci + 1)); continue ;;
                esac
                if (( need_dur )); then
                    need_dur=0
                    ci=$((ci + 1))
                    continue
                fi ;;
            nice)
                case "${t}" in
                    -n|--adjustment) ci=$((ci + 2)); continue ;;
                    -*) ci=$((ci + 1)); continue ;;
                esac ;;
            ionice)
                case "${t}" in
                    -c|--class|-n|--classdata|-p|-P|-u) ci=$((ci + 2)); continue ;;
                    -*) ci=$((ci + 1)); continue ;;
                esac ;;
            stdbuf)
                case "${t}" in
                    -i|--input|-o|--output|-e|--error) ci=$((ci + 2)); continue ;;
                    -*) ci=$((ci + 1)); continue ;;
                esac ;;
            sudo)
                case "${t}" in
                    -u|--user|-g|--group|-C|--close-from|-D|--chdir|-h|--host|\
                    -p|--prompt|-r|--role|-t|--type|-T|--command-timeout|-U|--other-user|--chroot)
                        ci=$((ci + 2)); continue ;;
                    *=*|-*) ci=$((ci + 1)); continue ;;
                esac ;;
            doas)
                case "${t}" in
                    -a|-C|-u) ci=$((ci + 2)); continue ;;
                    -*) ci=$((ci + 1)); continue ;;
                esac ;;
            sudo_post)
                case "${t}" in
                    *=*) ci=$((ci + 1)); continue ;;
                esac ;;
            time)
                case "${t}" in
                    -f|--format|-o|--output) ci=$((ci + 2)); continue ;;
                    -*) ci=$((ci + 1)); continue ;;
                esac ;;
            caffeinate)
                case "${t}" in
                    -t|-w) ci=$((ci + 2)); continue ;;
                    -*) ci=$((ci + 1)); continue ;;
                esac ;;
            exec)
                case "${t}" in
                    -a) ci=$((ci + 2)); continue ;;
                    -*) ci=$((ci + 1)); continue ;;
                esac ;;
            shell)
                case "${t}" in
                    -o|+o|--rcfile|--init-file)
                        ci=$((ci + 2)); continue ;;
                    -[A-Za-z]*o)
                        [[ "${t}" == *n* ]] && syntax_only=1
                        [[ "${t}" == *c* ]] && shell_c=1
                        ci=$((ci + 2)); continue ;;
                    +[A-Za-z]*o)
                        ci=$((ci + 2)); continue ;;
                    -[A-Za-z]*)
                        [[ "${t}" == *n* ]] && syntax_only=1
                        [[ "${t}" == *c* ]] && shell_c=1
                        ci=$((ci + 1)); continue ;;
                    -*|+*)
                        ci=$((ci + 1)); continue ;;
                esac
                if (( shell_c )); then
                    (( ! syntax_only )) && shell_code="${t}"
                    return 0
                fi ;;
            shell_post)
                if (( shell_c )); then
                    (( ! syntax_only )) && shell_code="${t}"
                    return 0
                fi
                wrap="" ;;
        esac

        base="${t##*/}"
        case "${base}" in
            env)               wrap="env"; ci=$((ci + 1)) ;;
            xargs)             wrap="xargs"; ci=$((ci + 1)) ;;
            timeout|gtimeout)  wrap="timeout"; need_dur=1; ci=$((ci + 1)) ;;
            nice)              wrap="nice"; ci=$((ci + 1)) ;;
            ionice)            wrap="ionice"; ci=$((ci + 1)) ;;
            stdbuf)            wrap="stdbuf"; ci=$((ci + 1)) ;;
            time)              wrap="time"; ci=$((ci + 1)) ;;
            caffeinate)        wrap="caffeinate"; ci=$((ci + 1)) ;;
            exec)              wrap="exec"; ci=$((ci + 1)) ;;
            sh|bash|zsh|dash|ksh) wrap="shell"; shell_c=0; ci=$((ci + 1)) ;;
            sudo)
                if [[ "${unwrap_sudo}" == "1" ]]; then
                    wrap="sudo"; ci=$((ci + 1))
                else
                    cmd0="${t}"; break
                fi ;;
            doas)
                if [[ "${unwrap_sudo}" == "1" ]]; then
                    wrap="doas"; ci=$((ci + 1))
                else
                    cmd0="${t}"; break
                fi ;;
            eval)
                if (( ci + 1 < ${#tok[@]} )); then
                    shell_code="${tok[*]:ci+1}"
                    return 0
                fi
                wrap=""; ci=$((ci + 1)) ;;
            coproc)
                wrap=""; ci=$((ci + 1))
                [[ "${tok[ci + 1]:-}" == '{' ]] && ci=$((ci + 1)) ;;
            command|nohup|setsid|source|.|if|then|do|else|elif|while|until|'{'|'!')
                wrap=""; ci=$((ci + 1)) ;;
            *=*|-*)
                ci=$((ci + 1)) ;;
            *)
                if [[ ${t} =~ ^[0-9]+(\.[0-9]+)?[smhd]?$ ]]; then
                    ci=$((ci + 1))
                else
                    cmd0="${t}"; break
                fi ;;
        esac
    done
}

# Resolve a STAR run's actual checkout before checking its content-based review.
# No run log means this is not a recognized STAR launch. A missing helper in a
# recognized run fails closed so old installations cannot bypass the review.
star__guard_unreviewed_run() { # $1 = root, $2 = run name
    local root="$1" run="$2" run_root="$1" dir="$1/wkdrs/$2" helper reason
    if [[ ! -f "${dir}/EXEC_LOG.md" ]]; then
        run_root="$(dirname -- "${root}")/$(basename -- "${root}")--wt/${run}"
        dir="${run_root}/wkdrs/${run}"
    fi
    [[ -f "${dir}/EXEC_LOG.md" ]] || return 0
    helper="${run_root}/.agents/skills/star-code-reviewer/scripts/review_state.sh"
    if [[ ! -f "${helper}" ]]; then
        printf 'STAR conventions §2: review-state helper missing for wkdrs/%s/; update STAR and verify the review before launch' "${run}"
        return 0
    fi
    if ! reason="$(bash "${helper}" --root "${run_root}" check "${run}" 2>/dev/null)"; then
        reason="$(star_guard_plain_clean "${reason}")"
        printf 'STAR conventions §2: wkdrs/%s/ review does not authorize launch: %s' "${run}" "${reason:-invalid review state; refresh the review}"
    fi
    return 0
}

# Pluggable post-segment callback. In STAR this hosts the §2 launch gate
# (execs/scpts/*.sh, execs/run.sh <run>, redirects to wkdrs/<run>/.await*) and
# §11.9 `git worktree remove --force`. STAGE and STORY replace this with a no-op.
if ! declare -F star__commit_guard_extra >/dev/null 2>&1; then
    star__commit_guard_extra() {
        local phase="$1" root="$2"
        case "${phase}" in
            segment)
                local cmd0="$4" syntax_only="$5"
                local launch_run="" rj ra lj lt launch_reason
                if (( ! syntax_only )); then
                    case "${cmd0}" in
                        execs/scpts/*.sh|*/execs/scpts/*.sh)
                            launch_run="${cmd0##*execs/scpts/}"; launch_run="${launch_run%.sh}" ;;
                        execs/run.sh|*/execs/run.sh)
                            rj=$((ci + 1))
                            ra=""
                            while (( rj < ${#tok[@]} )); do
                                ra="${tok[rj]}"
                                case "${ra}" in
                                    -h|--help|-l|--list|--check|--env) ra=""; break ;;
                                    --) rj=$((rj + 1)); ra=""; continue ;;
                                    -*) rj=$((rj + 1)); ra=""; continue ;;
                                    *) break ;;
                                esac
                            done
                            if [[ -n "${ra}" ]]; then
                                case "${ra}" in
                                    ./execs/scpts/*) ra="${ra#./execs/scpts/}" ;;
                                    execs/scpts/*) ra="${ra#execs/scpts/}" ;;
                                esac
                                launch_run="${ra%.sh}"
                            fi ;;
                    esac
                fi
                if [[ -z "${launch_run}" ]]; then
                    for ((lj = 0; lj < ${#tok[@]}; lj++)); do
                        lt="${tok[lj]}"
                        case "${lt}" in
                            \>*|[0-9]\>*) lt="${lt#[0-9]}"; lt="${lt#>}"; lt="${lt#>}" ;;
                            *) (( lj > 0 )) && [[ "${tok[lj - 1]}" == *\> ]] || continue ;;
                        esac
                        case "${lt}" in
                            wkdrs/*/.await|wkdrs/*/.await.*|*/wkdrs/*/.await|*/wkdrs/*/.await.*)
                                launch_run="${lt##*wkdrs/}"; launch_run="${launch_run%%/*}" ;;
                        esac
                    done
                fi
                if [[ -n "${launch_run}" && "${launch_run}" != */* ]]; then
                    launch_reason="$(star__guard_unreviewed_run "${root}" "${launch_run}")"
                    [[ -n "${launch_reason}" ]] && \
                        deny "${launch_reason}" "run star-code-reviewer on that run first; the launch follows the review"
                fi
                ;;
            git)
                local sub="$4" sub_i="$5" j arg wt_remove=0
                if [[ "${sub}" == "worktree" ]]; then
                    for ((j = sub_i + 1; j < ${#tok[@]}; j++)); do
                        arg="${tok[j]}"
                        case "${arg}" in
                            --) break ;;
                            remove) wt_remove=1 ;;
                            --for|--forc|--force|--force=*)
                                (( wt_remove )) && \
                                    deny "STAR conventions §11.9: a forced worktree removal deletes the tree's untracked artifacts. Move them to the main checkout first — a clean tree removes without --force." ;;
                            --*) ;;
                            -*f*)
                                (( wt_remove )) && \
                                    deny "STAR conventions §11.9: a forced worktree removal deletes the tree's untracked artifacts. Move them to the main checkout first — a clean tree removes without --force." ;;
                        esac
                    done
                fi
                ;;
        esac
    }
fi

# The command line with every ; & | ( ) inside a quoted string blanked, and a
# quoted newline joined, so a commit message in the `type(scope): …` style does
# not cut its own command in two. Backticks inside double quotes stay intact so
# command substitution still splits into its own segment.
star__guard_quote_masked() {
    awk '
        {
            out = ""; n = length($0)
            for (i = 1; i <= n; i++) {
                c = substr($0, i, 1)
                if (esc) { esc = 0; out = out c; continue }
                if (c == "\\" && q != "\047") { esc = 1; out = out c; continue }
                if (q == "" && (c == "\"" || c == "\047")) q = c
                else if (q != "" && c == q) q = ""
                else if (q != "" && index(";&|()", c)) c = " "
                out = out c
            }
            if (q != "") printf "%s ", out; else print out
        }
        END { if (q != "") print "" }'
}

# Check one pass of newline-separated command segments from stdin.
star__cg_check_segments() { # $1 = root, $2 = base_work_dir, $3 = recursion depth
    local root="$1" base_work_dir="$2" depth="${3:-0}" work_dir="$2"
    local segment ci cmd0 syntax_only shell_code next_dir
    local git_dir i j arg cluster rest_f after_dd want_v vq
    local paths staged worktree dry del force prune mirror
    local over_list over_seen
    local -a tok=() raw=() add_paths=() commit_paths=()

    while IFS= read -r segment; do
        segment="${segment//$'\x1d'/(}"
        segment="${segment//$'\x1e'/)}"
        star__cg_parse_words "${segment}"
        (( ${#tok[@]} > 0 )) || continue

        star_command_position 1
        if [[ -n "${shell_code}" ]]; then
            if (( depth < 5 )); then
                star__cg_check_text "${root}" "${work_dir}" "${shell_code}" $((depth + 1))
            fi
            continue
        fi

        if [[ "${cmd0}" == "cd" ]]; then
            i=$((ci + 1))
            while (( i < ${#tok[@]} )); do
                case "${tok[i]}" in
                    --) i=$((i + 1)); break ;;
                    -L|-P|-e|-@) i=$((i + 1)) ;;
                    *) break ;;
                esac
            done
            next_dir="$(star__guard_resolve_dir "${work_dir}" "${tok[i]:-${HOME:-.}}")"
            [[ -n "${next_dir}" ]] && work_dir="${next_dir}"
            continue
        fi

        star__commit_guard_extra segment "${root}" "${work_dir}" "${cmd0}" "${syntax_only}"

        case "${cmd0##*/}" in
            git) ;;
            *) continue ;;
        esac

        # Walk past git's own options — `git -C dir add` and attached
        # `git -C/dir add` both move `git_dir` before the subcommand.
        git_dir="${work_dir}"
        i=$((ci + 1))
        while (( i < ${#tok[@]} )); do
            case "${tok[i]}" in
                -C)
                    next_dir="$(star__guard_resolve_dir "${git_dir}" "${tok[i + 1]:-}")"
                    [[ -n "${next_dir}" ]] && git_dir="${next_dir}"
                    i=$((i + 2)) ;;
                -C?*)
                    next_dir="$(star__guard_resolve_dir "${git_dir}" "${tok[i]#-C}")"
                    [[ -n "${next_dir}" ]] && git_dir="${next_dir}"
                    i=$((i + 1)) ;;
                -c|--git-dir|--work-tree|--namespace|--exec-path|--super-prefix|--config-env)
                    i=$((i + 2)) ;;
                -*) i=$((i + 1)) ;;
                *) break ;;
            esac
        done
        (( i < ${#tok[@]} )) || continue

        case "${tok[i]}" in
            add|stage)
                after_dd=0
                add_paths=()
                for ((j = i + 1; j < ${#tok[@]}; j++)); do
                    arg="${tok[j]}"
                    if (( ! after_dd )); then
                        case "${arg}" in
                            --) after_dd=1; continue ;;
                            -A|--al*|-u|--up*|--no-ignore-r*)
                                deny "STAR conventions §1.1: a blanket add stages work this run did not do, and in a research repository it sweeps in checkpoints, datasets and scratch. Stage the paths this run wrote, by name." ;;
                            -f|--for|--forc|--force)
                                deny "STAR conventions §1.6: a force-add puts a git-ignored path — .env, datas/, inits/ — into history. Stage a tracked path instead." ;;
                            --*) continue ;;
                            -*[Auf]*)
                                deny "STAR conventions §1.1 and §1.6: this flag cluster carries a blanket or forced add. Stage the paths this run wrote, by name." ;;
                            -*) continue ;;
                        esac
                    fi
                    if star__cg_is_blanket_pathspec "${arg}"; then
                        deny "STAR conventions §1.1: a blanket add stages work this run did not do, and in a research repository it sweeps in checkpoints, datasets and scratch. Stage the paths this run wrote, by name."
                    fi
                    add_paths+=("${arg}")
                done
                if (( ${#add_paths[@]} > 0 )); then
                    star__guard_oversize "${git_dir}" add "${add_paths[@]}"
                    [[ -n "${over_list}" ]] && \
                        deny "STAR conventions §1.6: this add stages a file over 10 MB — ${over_list}. Clearing a large file back out of history needs a rewrite §1.3 forbids, so leave it unstaged."
                fi
                ;;
            commit)
                want_v=0; after_dd=0; vq=""
                commit_paths=()
                for ((j = i + 1; j < ${#tok[@]}; j++)); do
                    arg="${tok[j]}"
                    if [[ -n "${vq}" ]]; then
                        star_open_quote "${raw[j]}"
                        continue
                    fi
                    if (( after_dd )); then
                        if star__cg_is_blanket_pathspec "${arg}"; then
                            deny "STAR conventions §1.1: a commit naming the whole tree commits every tracked modification under it, including work this run did not do. Stage the paths this run wrote, by name, then commit without it."
                        fi
                        commit_paths+=("${arg}")
                        continue
                    fi
                    if (( want_v )); then
                        want_v=0
                        star_open_quote "${raw[j]}"
                        continue
                    fi
                    case "${arg}" in
                        --) after_dd=1 ;;
                        -m|--message|-F|--file|-t|--template|-C|--reuse-message|-c|--reedit-message|--fixup|--squash|--author|--date|--cleanup|--trailer|--pathspec-from-file|-U|--unified|--inter-hunk-context)
                            case "${raw[j]}" in
                                -*\"\"|-*\'\') ;;
                                *) want_v=1 ;;
                            esac ;;
                        --message=*|--file=*|--template=*|--reuse-message=*|--reedit-message=*|--fixup=*|--squash=*|--author=*|--date=*|--cleanup=*|--trailer=*|--pathspec-from-file=*|--unified=*|--inter-hunk-context=*)
                            star_open_quote "${raw[j]}" ;;
                        --am*)
                            deny "STAR conventions §1.3: no history rewrites — the user owns the branch and the remote. Make a new commit instead." ;;
                        --all)
                            deny "STAR conventions §1.1: commit --all stages every tracked modification, including work this run did not do. Stage the paths this run wrote, by name, then commit without it." ;;
                        --*) ;;
                        -*)
                            # Only an `a` before the first value-taking letter is `-a`:
                            # `-uall` and `-Sabc` carry the letter inside their value.
                            cluster="${arg#-}"; cluster="${cluster%%[uSCcmFtU]*}"
                            [[ "${cluster}" == *a* ]] && \
                                deny "STAR conventions §1.1: commit -a stages every tracked modification, including work this run did not do. Stage the paths this run wrote, by name, then commit without -a."
                            rest_f="${arg#-}"
                            rest_f="${rest_f#"${cluster}"}"
                            if [[ "${rest_f}" == [mFtCcU] ]]; then
                                case "${raw[j]}" in
                                    -*\"\"|-*\'\') ;;
                                    *) want_v=1 ;;
                                esac
                            elif [[ -n "${rest_f}" ]]; then
                                star_open_quote "${raw[j]}"
                            fi ;;
                        *)
                            if star__cg_is_blanket_pathspec "${arg}"; then
                                deny "STAR conventions §1.1: a commit naming the whole tree commits every tracked modification under it, including work this run did not do. Stage the paths this run wrote, by name, then commit without it."
                            fi
                            commit_paths+=("${arg}") ;;
                    esac
                done
                star__guard_oversize "${git_dir}" commit ${commit_paths[@]+"${commit_paths[@]}"}
                [[ -n "${over_list}" ]] && \
                    deny "STAR conventions §1.6: this commit records a file over 10 MB — ${over_list}. Clearing a large file back out of history needs a rewrite §1.3 forbids, so leave it out of the commit."
                ;;
            rebase)
                deny "STAR conventions §1.3: no history rewrites — the user owns the branch and the remote." ;;
            filter-branch|filter-repo)
                deny "STAR conventions §1.3: no history rewrites — the user owns the branch and the remote." ;;
            reset)
                for ((j = i + 1; j < ${#tok[@]}; j++)); do
                    case "${tok[j]}" in
                        --) break ;;
                        --ha*)
                            deny "STAR conventions §1.3: reset --hard discards uncommitted work, including anything the user had in the tree." ;;
                    esac
                done
                ;;
            tag)
                for ((j = i + 1; j < ${#tok[@]}; j++)); do
                    arg="${tok[j]}"
                    case "${arg}" in
                        --) break ;;
                        -d|--del*)
                            deny "STAR conventions §1.3: deleting a tag removes an immutable milestone record — leave tags to the user." ;;
                        -f|--for|--forc|--force|--force=*)
                            deny "STAR conventions §1.3: moving a tag rewrites what a milestone record points at — leave tags where they are." ;;
                        --*) ;;
                        -*[df]*)
                            deny "STAR conventions §1.3: this flag cluster deletes or moves a tag — leave tags to the user." ;;
                    esac
                done
                ;;
            update-ref)
                for ((j = i + 1; j < ${#tok[@]}; j++)); do
                    arg="${tok[j]}"
                    case "${arg}" in
                        --stdin)
                            deny "STAR conventions §1.3: update-ref --stdin can move or delete refs and tags the guard cannot inspect." ;;
                        refs/tags/*)
                            deny "STAR conventions §1.3: update-ref on a tag moves or deletes it outside git tag — leave tags where they are." ;;
                    esac
                done
                ;;
            branch)
                for ((j = i + 1; j < ${#tok[@]}; j++)); do
                    arg="${tok[j]}"
                    case "${arg}" in
                        --) break ;;
                        -D|--delete-force)
                            deny "STAR conventions §11: a force-deleted branch takes its unmerged commits and run records with it. Merge or discard at the confirmation point first; a merged branch deletes with -d." ;;
                        -M)
                            deny "STAR conventions §1.3: branch -M force-renames over an existing branch, rewriting where its history points. Use -m or pick a fresh branch name." ;;
                        -C)
                            deny "STAR conventions §1.3: branch -C force-copies over an existing branch, rewriting where its history points. Use -c or pick a fresh branch name." ;;
                        -f|--for|--forc|--force|--force=*)
                            deny "STAR conventions §1.3: forcing a branch onto another commit rewrites where its history points. Create a new branch instead." ;;
                        --*) ;;
                        -*[DfMC]*)
                            deny "STAR conventions §1.3 and §11: this flag cluster carries a forced branch delete, move, or copy. Merge or discard at the confirmation point first." ;;
                    esac
                done
                ;;
            switch)
                for ((j = i + 1; j < ${#tok[@]}; j++)); do
                    arg="${tok[j]}"
                    case "${arg}" in
                        --) break ;;
                        -C|--force-c*)
                            deny "STAR conventions §1.3: switch -C resets an existing branch to another commit — a history rewrite in effect. Pick a fresh branch name." ;;
                        -f|--for|--forc|--force|--force=*|--dis*)
                            deny "STAR conventions §1.3: a forced switch discards uncommitted work, including anything the user had in the tree." ;;
                        --*) ;;
                        -*[Cf]*)
                            deny "STAR conventions §1.3: this flag cluster carries a forced switch or a branch reset. Pick a fresh branch name, and keep uncommitted work." ;;
                    esac
                done
                ;;
            checkout)
                paths=0
                for ((j = i + 1; j < ${#tok[@]}; j++)); do
                    arg="${tok[j]}"
                    if star__cg_is_blanket_pathspec "${arg}"; then
                        deny "STAR conventions §1.3: a checkout of the whole tree discards uncommitted work, including anything the user had in the tree. Name the paths to restore."
                    fi
                    (( paths )) && continue
                    case "${arg}" in
                        --) paths=1 ;;
                        -B)
                            deny "STAR conventions §1.3: checkout -B resets an existing branch to another commit — a history rewrite in effect. Pick a fresh branch name." ;;
                        -f|--for|--forc|--force|--force=*)
                            deny "STAR conventions §1.3: a forced checkout discards uncommitted work, including anything the user had in the tree." ;;
                        --*) ;;
                        -*[Bf]*)
                            deny "STAR conventions §1.3: this flag cluster carries a forced checkout or a branch reset. Pick a fresh branch name, and keep uncommitted work." ;;
                    esac
                done
                ;;
            restore)
                staged=0; worktree=0; paths=0; after_dd=0
                for ((j = i + 1; j < ${#tok[@]}; j++)); do
                    arg="${tok[j]}"
                    if star__cg_is_blanket_pathspec "${arg}"; then
                        paths=1
                        continue
                    fi
                    (( after_dd )) && continue
                    case "${arg}" in
                        --) after_dd=1 ;;
                        -S|--st*) staged=1 ;;
                        -W|--wo*) worktree=1 ;;
                        --*) ;;
                        -*) [[ "${arg}" == *S* ]] && staged=1; [[ "${arg}" == *W* ]] && worktree=1 ;;
                    esac
                done
                if (( paths && (worktree || !staged) )); then
                    deny "STAR conventions §1.3: restoring the whole working tree discards uncommitted work, including anything the user had in the tree. Name the paths to restore; restore --staged alone only unstages."
                fi
                ;;
            clean)
                dry=0
                for ((j = i + 1; j < ${#tok[@]}; j++)); do
                    arg="${tok[j]}"
                    case "${arg}" in
                        --) break ;;
                        --no-dr*) dry=0 ;;
                        -n|--dr*|-[!-]*n*) dry=1 ;;
                    esac
                done
                if (( ! dry )); then
                    for ((j = i + 1; j < ${#tok[@]}; j++)); do
                        arg="${tok[j]}"
                        case "${arg}" in
                            --) break ;;
                            -f|--for|--forc|--force|--force=*|-d|-x|-X)
                                deny "STAR conventions §1.3: git clean deletes untracked files with no way back. Remove a named path instead." ;;
                            --*) ;;
                            -*[fdxX]*)
                                deny "STAR conventions §1.3: this flag cluster forces a clean, deleting untracked files with no way back. Remove a named path instead." ;;
                        esac
                    done
                fi
                ;;
            stash)
                case "${tok[i + 1]:-}" in
                    drop|clear)
                        deny "STAR conventions §1.3: dropping or clearing stashes destroys uncommitted work the user set aside. Leave the stash list to the user." ;;
                esac
                ;;
            push)
                del=0; force=0; prune=0; mirror=0; dry=0; want_v=0; vq=""
                for ((j = i + 1; j < ${#tok[@]}; j++)); do
                    arg="${tok[j]}"
                    if [[ -n "${vq}" ]]; then star_open_quote "${raw[j]}"; continue; fi
                    if (( want_v )); then want_v=0; star_open_quote "${raw[j]}"; continue; fi
                    case "${arg}" in
                        --repo|-o|--push-option|--receive-pack|--exec) want_v=1 ;;
                        --repo=*|-o*|--push-option=*|--receive-pack=*|--exec=*) star_open_quote "${raw[j]}" ;;
                        --no-dr*) dry=0 ;;
                        -n|--dr*) dry=1 ;;
                        -d|--de*) del=1 ;;
                        --pru*) prune=1 ;;
                        --m*) mirror=1 ;;
                        -f|--for|--forc|--force|--force-w*|--force-i*) force=1 ;;
                        --*) ;;
                        -*)
                            [[ "${arg}" == *d* ]] && del=1
                            [[ "${arg}" == *f* ]] && force=1
                            [[ "${arg}" == *n* ]] && dry=1 ;;
                        +*) force=1 ;;
                        :?*) del=1 ;;
                    esac
                done
                (( dry )) && continue
                (( mirror )) && \
                    deny "STAR conventions §1.3: push --mirror force-updates and prunes every ref on the remote. Leave remote rewrites to the user."
                (( force )) && \
                    deny "STAR conventions §1.3: a forced push rewrites remote history, and the remote is the user's. Leave forced pushes to the user."
                (( del || prune )) && \
                    deny "STAR conventions §1.3: this push deletes or prunes remote branches or tags, and the remote is the user's. Leave remote deletes to the user."
                ;;
            *)
                star__commit_guard_extra git "${root}" "${git_dir}" "${tok[i]}" "${i}" ;;
        esac
    done
}

# Run heredoc stripping, backslash-newline joining, and dual-pass segment
# inspection (raw + quote-masked) over a command string.
star__cg_check_text() { # $1 = root, $2 = base_work_dir, $3 = cmd, $4 = depth
    local root="$1" base_work_dir="$2" cmd="$3" depth="${4:-0}"
    # shellcheck disable=SC2034
    local bodies="" bsnl=$'\\\n' protected masked

    star_strip_heredocs
    cmd="${cmd//"${bsnl}"/ }"

    protected="$(star_protect_pathspec_magic "${cmd}")"
    case "${protected}" in
        *[\;\&\|\(\)\`]*)
            star__cg_check_segments "${root}" "${base_work_dir}" "${depth}" < <(printf '%s\n' "${protected}" | tr ';&|()`' '\n\n\n\n\n\n') ;;
        *)
            star__cg_check_segments "${root}" "${base_work_dir}" "${depth}" <<< "${protected}" ;;
    esac

    # Only run the quote-masked pass when quotes can hide a separator or newline.
    case "${cmd}" in
        *\"*|*\'*)
            case "${cmd}" in
                *[\;\&\|\(\)]*|*$'\n'*)
                    masked="$(printf '%s\n' "${cmd}" | star__guard_quote_masked)"
                    if [[ "${masked}" != "${cmd}" ]]; then
                        protected="$(star_protect_pathspec_magic "${masked}")"
                        star__cg_check_segments "${root}" "${base_work_dir}" "${depth}" < <(printf '%s\n' "${protected}" | tr ';&|()`' '\n\n\n\n\n\n')
                    fi ;;
            esac ;;
    esac
}

# Run the guard over an already-decoded command and optional working directory.
star_commit_guard_run() { # $1 = root, $2 = cmd, $3 = work_dir (optional)
    local root="$1" cmd="$2" work_dir="${3:-}" base_work_dir
    case "${cmd}" in
        *g*i*t*|*execs/scpts/*|*execs/run.sh*|*.await*) ;;
        *) return 0 ;;
    esac
    if [[ -z "${work_dir}" || "${work_dir}" == "." || "${work_dir}" == "${root}" ]]; then
        base_work_dir="${root}"
    else
        work_dir="$(star__guard_resolve_dir "${root}" "${work_dir}")"
        base_work_dir="${work_dir:-${root}}"
    fi
    star__cg_check_text "${root}" "${base_work_dir}" "${cmd}" 0
}

# Read a JSON hook payload from stdin, fast-path exit with zero forks on
# non-matching raw text, then load json.sh, extract command and cwd in a single
# AWK pass, and run the guard.
star_commit_guard_json() { # $1 = hook_dir, $2 = mode (tool_input | cursor | devin | agy)
    local here="$1" mode="$2" input="" root cmd="" work_dir=""
    IFS= read -r -d '' input || true
    case "${input}" in
        *git*|*g[\'\"\\]*|*execs/scpts*|*execs\\/scpts*|*execs/run.sh*|*execs\\/run.sh*|*.await*|*\\u*) ;;
        *) return 0 ;;
    esac
    # shellcheck source=json.sh
    source "${here}/../../.agents/scripts/json.sh" || {
        echo "${0##*/}: cannot load .agents/scripts/json.sh; run execs/update.sh" >&2
        exit 1
    }
    root="$(cd -- "${here}/../.." 2>/dev/null && pwd -P)" || return 0
    case "${mode}" in
        cursor)     star_json_read "${input}" cmd 'command' work_dir 'cwd' ;;
        devin)      star_json_read "${input}" cmd 'tool_input.command' work_dir 'tool_input.workdir|cwd' ;;
        agy)        star_json_read "${input}" cmd 'toolCall.args.CommandLine' work_dir 'toolCall.args.Cwd|cwd' ;;
        *)          star_json_read "${input}" cmd 'tool_input.command' work_dir 'cwd' ;;
    esac
    star_commit_guard_run "${root}" "${cmd}" "${work_dir}"
}
