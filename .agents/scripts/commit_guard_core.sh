#!/usr/bin/env bash
# Shared core for STAR's commit and launch guard (conventions §1 and §2).
# Sourced by each harness's thin star_commit_guard.sh adapter, which supplies
# `deny() { ... }` in that harness's native refusal format.

if declare -F star_commit_guard_run >/dev/null 2>&1; then
    return 0 2>/dev/null || exit 0
fi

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

# 10 MB. No source file, plan, or report comes near it; a checkpoint clears it by
# orders of magnitude.
STAR_GUARD_SIZE_LIMIT=$((10 * 1024 * 1024))

# Append one path to over_list when its size exceeds the limit.
star__guard_add_over() { # $1 = path, $2 = size in bytes
    local LC_ALL=C name="$1" size="${2//[[:space:]]/}"
    case "${size}" in ''|*[!0-9]*) return 0 ;; esac
    (( size > STAR_GUARD_SIZE_LIMIT )) || return 0
    name="${name//[[:cntrl:]]/ }"
    over_list="${over_list:+${over_list}, }${name} ($((size / 1024 / 1024)) MB)"
}

# Paths over the limit that a commit run in $1 would record, left in over_list:
# the staged blobs (a staged deletion records nothing, and an LFS pointer is
# sized as the pointer it is), plus each pathspec named on the commit line,
# whose working-tree content is what such a commit records.
star__guard_oversize() { # $1 = checkout directory, $2… = pathspecs from the commit line
    local dir="$1" f size
    shift
    over_list=""
    while IFS= read -r -d '' f; do
        size="$(git -C "${dir}" cat-file -s ":${f}" 2>/dev/null)" || continue
        star__guard_add_over "${f}" "${size}"
    done < <(git -C "${dir}" diff --cached --name-only --diff-filter=d -z 2>/dev/null)
    for f in "$@"; do
        case "${f}" in /*) ;; *) f="${dir}/${f}" ;; esac
        [[ -f "${f}" ]] || continue
        size="$(wc -c < "${f}" 2>/dev/null)" || continue
        star__guard_add_over "${f#"${dir}"/}" "${size}"
    done
}

# A directory named relative to another, quote-stripped and resolved; empty when
# it does not exist.
star__guard_resolve_dir() { # $1 = base directory, $2 = path as written
    local d="$2"
    d="${d#\'}"; d="${d#\"}"; d="${d%\'}"; d="${d%\"}"
    case "${d}" in /*) ;; *) d="$1/${d}" ;; esac
    (cd -- "${d}" 2>/dev/null && pwd -P)
}

# Resolve the run's actual checkout before checking its content-based review.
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

# The command a segment runs: past wrappers, shell keywords, assignments,
# options, and a timeout's duration or a nice's count. Sets ci (its index, or
# the token count when there is none) and cmd0 (its quote-stripped form), and
# syntax_only when a shell wrapper carries -n, which reads a script without
# running it.
star__guard_command_position() {
    local t in_shell=0
    ci=0; cmd0=""; syntax_only=0
    while [[ ${ci} -lt ${#tok[@]} ]]; do
        # A quote pair can span tokens (`bash -c "git add -A"` splits as `"git`),
        # so each side strips on its own.
        t="${tok[ci]}"
        t="${t#\'}"; t="${t#\"}"; t="${t%\'}"; t="${t%\"}"
        case "${t##*/}" in
            env|command|exec|nohup|setsid|time|nice|caffeinate|stdbuf|timeout|sudo|xargs|eval|source|.|if|then|do|else|elif|while|until|'{'|'!')
                in_shell=0; ci=$((ci + 1)) ;;
            sh|bash|zsh)
                in_shell=1; ci=$((ci + 1)) ;;
            --*|*=*)
                ci=$((ci + 1)) ;;
            -*)
                (( in_shell )) && [[ ${t} == *n* ]] && syntax_only=1
                ci=$((ci + 1)) ;;
            *)
                # Durations and counts are wrapper arguments; numbered run
                # scripts are commands, not numeric arguments.
                if [[ ${t} =~ ^[0-9]+(\.[0-9]+)?[smhd]?$ ]]; then ci=$((ci + 1)); else cmd0="${t}"; break; fi ;;
        esac
    done
}

# The end index of an option's value: the token the option names, or — when the
# value opens a quote it does not close on its own token — the token the quote
# closes on. Reads `tok` (the segment's words), since a message can span words.
star__guard_commit_option_value_end() { # $1 = first token index, $2 = value or its first token
    local k="$1" value="$2" quote
    quote="${value:0:1}"
    case "$quote" in
        \"|\')
            if [[ "${value:1}" != *"${quote}" ]]; then
                while (( ++k < ${#tok[@]} )); do
                    [[ "${tok[k]}" == *"${quote}" ]] && break
                done
            fi ;;
    esac
    printf '%s' "$k"
}

# The command line with every ; & | ( ) inside a quoted string blanked, and a
# quoted newline joined, so a commit message in the `type(scope): …` style no
# longer cuts its own command in two. The plain split still runs as well: it is
# what exposes a command quoted inside `bash -c "…"`, which this one keeps whole.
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
star__guard_check_segments() { # $1 = root, $2 = base_work_dir
    local root="$1" base_work_dir="$2" work_dir="$2"
    local segment tok ci cmd0 syntax_only next_dir
    local launch_run lj lt rj ra launch_reason
    local git_dir i sub j arg paths path_only cluster wt_remove over_list
    while IFS= read -r segment; do
        read -ra tok <<< "${segment}"
        [[ ${#tok[@]} -gt 0 ]] || continue
        star__guard_command_position

        if [[ "${cmd0}" == cd ]]; then
            next_dir="$(star__guard_resolve_dir "${work_dir}" "${tok[ci + 1]:-${HOME:-.}}")"
            [[ -n "${next_dir}" ]] && work_dir="${next_dir}"
            continue
        fi

        # A prepared STOP-line command launches only after its review (conventions
        # §2). Guard execs/scpts/<run>.sh, execs/run.sh <run>, and redirects into
        # wkdrs/<run>/.await. Non-run light scripts have no wkdrs/<name>/EXEC_LOG.md
        # and pass through star__guard_unreviewed_run untouched.
        launch_run=""
        if (( ! syntax_only )); then
            case "${cmd0}" in
                execs/scpts/*.sh|*/execs/scpts/*.sh)
                    launch_run="${cmd0##*execs/scpts/}"; launch_run="${launch_run%.sh}" ;;
                execs/run.sh|*/execs/run.sh)
                    rj=$((ci + 1))
                    ra=""
                    while [[ ${rj} -lt ${#tok[@]} ]]; do
                        ra="${tok[rj]}"
                        ra="${ra#\'}"; ra="${ra#\"}"; ra="${ra%\'}"; ra="${ra%\"}"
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
                lt="${lt#\'}"; lt="${lt#\"}"; lt="${lt%\'}"; lt="${lt%\"}"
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

        case "${cmd0##*/}" in
            git) ;;
            *) continue ;;
        esac

        # Walk past git's own options — `git -C dir add` names its subcommand third.
        git_dir="${work_dir}"
        i=$((ci + 1))
        while [[ ${i} -lt ${#tok[@]} ]]; do
            case "${tok[i]}" in
                -C)
                    next_dir="$(star__guard_resolve_dir "${git_dir}" "${tok[i + 1]:-}")"
                    [[ -n "${next_dir}" ]] && git_dir="${next_dir}"
                    i=$((i + 2)) ;;
                -c|--git-dir|--work-tree|--namespace|--exec-path) i=$((i + 2)) ;;
                -*) i=$((i + 1)) ;;
                *) break ;;
            esac
        done
        [[ ${i} -lt ${#tok[@]} ]] || continue
        sub="${tok[i]}"; sub="${sub#\'}"; sub="${sub#\"}"; sub="${sub%\'}"; sub="${sub%\"}"

        case "${sub}" in
            add|stage)
                for ((j = i + 1; j < ${#tok[@]}; j++)); do
                    arg="${tok[j]}"
                    arg="${arg#\'}"; arg="${arg#\"}"; arg="${arg%\'}"; arg="${arg%\"}"
                    case "${arg}" in
                        -A|--all|-u|--update|--no-ignore-removal|.|./|:/|:/.|':/*'|'*'|'./*')
                            deny "STAR conventions §1.1: a blanket add stages work this run did not do, and in a research repository it sweeps in checkpoints, datasets and scratch. Stage the paths this run wrote, by name." ;;
                        -f|--force)
                            deny "STAR conventions §1.6: a force-add puts a git-ignored path — .env, datas/, inits/ — into history. Stage a tracked path instead." ;;
                        --*) ;;
                        -*[Auf]*)
                            deny "STAR conventions §1.1 and §1.6: this flag cluster carries a blanket or forced add. Stage the paths this run wrote, by name." ;;
                    esac
                done
                ;;
            commit)
                paths=(); path_only=0
                for ((j = i + 1; j < ${#tok[@]}; j++)); do
                    arg="${tok[j]}"
                    arg="${arg#\'}"; arg="${arg#\"}"; arg="${arg%\'}"; arg="${arg%\"}"
                    if (( path_only )); then
                        paths+=("${arg}"); continue
                    fi
                    case "${arg}" in
                        --) path_only=1 ;;
                        -m|--message|-F|--file|-t|--template|--fixup|--squash|-C|-c|--reuse-message|--reedit-message)
                            j=$((j + 1)); j="$(star__guard_commit_option_value_end "$j" "${tok[j]:-}")" ;;
                        --message=*|--file=*|--template=*|--fixup=*|--squash=*|--reuse-message=*|--reedit-message=*)
                            j="$(star__guard_commit_option_value_end "$j" "${tok[j]#*=}")" ;;
                        -m?*|-F?*|-t?*|-C?*|-c?*)
                            j="$(star__guard_commit_option_value_end "$j" "${tok[j]:2}")" ;;
                        --amend)
                            deny "STAR conventions §1.3: no history rewrites — the user owns the branch and the remote. Make a new commit instead." ;;
                        --all)
                            deny "STAR conventions §1.1: commit --all stages every tracked modification, including work this run did not do. Stage the paths this run wrote, by name, then commit without it." ;;
                        --*) ;;
                        -*)
                            cluster="${arg#-}"; cluster="${cluster%%[uSCcmFt]*}"
                            [[ "${cluster}" == *a* ]] && \
                                deny "STAR conventions §1.1: commit -a stages every tracked modification, including work this run did not do. Stage the paths this run wrote, by name, then commit without -a." ;;
                        *) paths+=("${arg}") ;;
                    esac
                done
                star__guard_oversize "${git_dir}" ${paths[@]+"${paths[@]}"}
                [[ -n "${over_list}" ]] && \
                    deny "STAR conventions §1.6: this commit records a file over 10 MB — ${over_list}. Clearing a large file back out of history needs a rewrite §1.3 forbids, so leave it out of the commit."
                ;;
            rebase)
                deny "STAR conventions §1.3: no history rewrites — the user owns the branch and the remote." ;;
            filter-branch|filter-repo)
                deny "STAR conventions §1.3: no history rewrites — the user owns the branch and the remote." ;;
            reset)
                for ((j = i + 1; j < ${#tok[@]}; j++)); do
                    arg="${tok[j]}"
                    arg="${arg#\'}"; arg="${arg#\"}"; arg="${arg%\'}"; arg="${arg%\"}"
                    [[ "${arg}" == --hard ]] && \
                        deny "STAR conventions §1.3: reset --hard discards uncommitted work, including anything the user had in the tree."
                done
                ;;
            branch)
                for ((j = i + 1; j < ${#tok[@]}; j++)); do
                    arg="${tok[j]}"
                    arg="${arg#\'}"; arg="${arg#\"}"; arg="${arg%\'}"; arg="${arg%\"}"
                    case "${arg}" in
                        -D|--delete-force)
                            deny "STAR conventions §11: a force-deleted branch takes its unmerged commits and run records with it. Merge or discard at the confirmation point first; a merged branch deletes with -d." ;;
                        -f|--force)
                            deny "STAR conventions §1.3: forcing a branch onto another commit rewrites where its history points. Create a new branch instead." ;;
                        --*) ;;
                        -*[Df]*)
                            deny "STAR conventions §1.3 and §11: this flag cluster carries a forced branch delete or move. Merge or discard at the confirmation point first." ;;
                    esac
                done
                ;;
            switch)
                for ((j = i + 1; j < ${#tok[@]}; j++)); do
                    arg="${tok[j]}"
                    arg="${arg#\'}"; arg="${arg#\"}"; arg="${arg%\'}"; arg="${arg%\"}"
                    case "${arg}" in
                        -C|--force-create)
                            deny "STAR conventions §1.3: switch -C resets an existing branch to another commit — a history rewrite in effect. Pick a fresh branch name." ;;
                        -f|--force|--discard-changes)
                            deny "STAR conventions §1.3: a forced switch discards uncommitted work, including anything the user had in the tree." ;;
                        --*) ;;
                        -*[Cf]*)
                            deny "STAR conventions §1.3: this flag cluster carries a forced switch or a branch reset. Pick a fresh branch name, and keep uncommitted work." ;;
                    esac
                done
                ;;
            checkout)
                for ((j = i + 1; j < ${#tok[@]}; j++)); do
                    arg="${tok[j]}"
                    arg="${arg#\'}"; arg="${arg#\"}"; arg="${arg%\'}"; arg="${arg%\"}"
                    case "${arg}" in
                        --) break ;;
                        -B)
                            deny "STAR conventions §1.3: checkout -B resets an existing branch to another commit — a history rewrite in effect. Pick a fresh branch name." ;;
                        -f|--force)
                            deny "STAR conventions §1.3: a forced checkout discards uncommitted work, including anything the user had in the tree." ;;
                        --*) ;;
                        -*[Bf]*)
                            deny "STAR conventions §1.3: this flag cluster carries a forced checkout or a branch reset. Pick a fresh branch name, and keep uncommitted work." ;;
                    esac
                done
                ;;
            worktree)
                wt_remove=0
                for ((j = i + 1; j < ${#tok[@]}; j++)); do
                    arg="${tok[j]}"
                    arg="${arg#\'}"; arg="${arg#\"}"; arg="${arg%\'}"; arg="${arg%\"}"
                    case "${arg}" in
                        remove) wt_remove=1 ;;
                        --*) [[ "${arg}" == --force ]] && (( wt_remove )) && \
                                deny "STAR conventions §11.9: a forced worktree removal deletes the tree's untracked artifacts. Move them to the main checkout first — a clean tree removes without --force." ;;
                        -*f*)
                            (( wt_remove )) && \
                                deny "STAR conventions §11.9: a forced worktree removal deletes the tree's untracked artifacts. Move them to the main checkout first — a clean tree removes without --force." ;;
                    esac
                done
                ;;
        esac
    done
}

# Run the guard over an already-decoded command and optional working directory.
star_commit_guard_run() { # $1 = root, $2 = cmd, $3 = work_dir (optional)
    local root="$1" cmd="$2" work_dir="${3:-}" base_work_dir masked
    case "${cmd}" in
        *git*|*execs/scpts/*|*execs/run.sh*|*.await*) ;;
        *) return 0 ;;
    esac
    if [[ -z "${work_dir}" || "${work_dir}" == "." || "${work_dir}" == "${root}" ]]; then
        base_work_dir="${root}"
    else
        work_dir="$(star__guard_resolve_dir "${root}" "${work_dir}")"
        base_work_dir="${work_dir:-${root}}"
    fi

    case "${cmd}" in
        *[\;\&\|\(\)]*)
            star__guard_check_segments "${root}" "${base_work_dir}" < <(printf '%s\n' "${cmd}" | tr ';&|()' '\n\n\n\n\n') ;;
        *)
            star__guard_check_segments "${root}" "${base_work_dir}" <<< "${cmd}" ;;
    esac
    # Only run the quote-masked pass when quotes can hide a separator or newline.
    case "${cmd}" in
        *\"*|*\'*)
            case "${cmd}" in
                *[\;\&\|\(\)]*|*$'\n'*)
                    masked="$(printf '%s\n' "${cmd}" | star__guard_quote_masked)"
                    if [[ "${masked}" != "${cmd}" ]]; then
                        star__guard_check_segments "${root}" "${base_work_dir}" < <(printf '%s\n' "${masked}" | tr ';&|()' '\n\n\n\n\n')
                    fi ;;
            esac ;;
    esac
}

# Read a JSON hook payload from stdin, fast-path exit with zero forks on
# non-matching raw text, then load json.sh, extract command and cwd in a single
# AWK pass, and run the guard.
star_commit_guard_json() { # $1 = hook_dir, $2 = mode (tool_input | cursor | devin | agy)
    local here="$1" mode="$2" input="" root cmd="" work_dir="" expr
    IFS= read -r -d '' input || true
    case "${input}" in
        *git*|*execs/scpts*|*execs\\/scpts*|*execs/run.sh*|*execs\\/run.sh*|*.await*|*\\u*) ;;
        *) return 0 ;;
    esac
    source "${here}/../../.agents/scripts/json.sh" || { echo "${0##*/}: cannot load .agents/scripts/json.sh; run execs/update.sh" >&2; exit 1; }
    root="$(cd -- "${here}/../.." 2>/dev/null && pwd -P)" || return 0
    case "${mode}" in
        cursor)
            expr='c=at(r,"command"); d=at(r,"cwd"); printf "%s%c%s%c", (type(c)=="string"?val(c):""), 0, (type(d)=="string"?val(d):""), 0' ;;
        devin)
            expr='c=at(r,"tool_input.command"); d=at(r,"tool_input.workdir"); if(type(d)!="string" || val(d)=="") d=at(r,"cwd"); printf "%s%c%s%c", (type(c)=="string"?val(c):""), 0, (type(d)=="string"?val(d):""), 0' ;;
        agy)
            expr='c=at(r,"toolCall.args.CommandLine"); d=at(r,"toolCall.args.Cwd"); if(type(d)!="string" || val(d)=="") d=at(r,"cwd"); printf "%s%c%s%c", (type(c)=="string"?val(c):""), 0, (type(d)=="string"?val(d):""), 0' ;;
        *)
            expr='c=at(r,"tool_input.command"); d=at(r,"cwd"); printf "%s%c%s%c", (type(c)=="string"?val(c):""), 0, (type(d)=="string"?val(d):""), 0' ;;
    esac
    { IFS= read -r -d '' cmd || true; IFS= read -r -d '' work_dir || true; } < <(printf '%s' "${input}" | star_json_eval "${expr}" 2>/dev/null)
    star_commit_guard_run "${root}" "${cmd}" "${work_dir}"
}
