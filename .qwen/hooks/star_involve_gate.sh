#!/usr/bin/env bash
source "$(dirname -- "${BASH_SOURCE[0]}")/../../.agents/scripts/json.sh" || { echo "${0##*/}: cannot load .agents/scripts/json.sh; run execs/update.sh" >&2; exit 1; }
# Skip Qwen Code's permission prompt for file edits while the project runs at
# INVOLVE=low (.env, workflow conventions §7.7). Confirmation points are
# untouched: the STOP line, deletions and plan approval are questions a skill
# asks, not permission prompts a hook can answer.
#
# Silence means "no decision", so every other level, every path this declines,
# and a project with no .env fall through to the normal permission flow. INVOLVE
# is read on each call, so editing .env takes effect without a restart.
set -uo pipefail

root="${QWEN_PROJECT_DIR:-${PWD}}"
while [[ "${root}" == *//* ]]; do root="${root//\/\///}"; done
root="${root%/}"
root_physical="$(cd -- "${root}" 2>/dev/null && pwd -P)" || root_physical="${root}"

# The payload is read before the level is tested: the runtime writes it to this
# hook's stdin, and a hook that exits without reading leaves that write to fail.
input=$(cat)

# Exact: low only as the literal (optionally quoted, exported, indented or
# commented); a lookalike such as low1 sets no level.
involve="$([ -r "${root}/.env" ] && LC_ALL=C awk '
    /^[[:blank:]]*(export[[:blank:]]+)?INVOLVE=/ { sub(/^[^=]*=/, ""); sub(/\r$/, ""); value = $0 }
    END {
        q = sprintf("%c", 39); lv = "(low|medium|high)"
        if (value !~ ("^(" lv "|\"" lv "\"|" q lv q ")([[:blank:]]+#[^\r]*)?[[:blank:]]*$")) exit
        sub(/[[:blank:]].*$/, "", value); gsub(/"/, "", value); gsub(q, "", value); print value
    }' "${root}/.env")"
[[ "${involve}" == "low" ]] || exit 0

# The edited path, from edit/write_file (file_path) or notebook_edit
# (notebook_path).
edited_path() { printf '%s' "$input" | star_json_eval 'x=at(r,"tool_input.file_path"); if(type(x)!="string" || val(x)=="") x=at(r,"tool_input.notebook_path"); if(type(x)=="string") raw(x)' 2>/dev/null; }

# A run's worktree sits beside the project, at ../<root-dirname>--wt/<run>/
# (conventions §11.8), and its edits are the run's own as much as edits in the
# project are; any other path outside the project keeps its prompt.
wt="$(dirname "${root}")/$(basename "${root}")--wt"
wt_physical="$(dirname "${root_physical}")/$(basename "${root_physical}")--wt"
path="$(edited_path)"
while [[ "${path}" == *//* ]]; do path="${path//\/\///}"; done
case "${path}" in
    "${root}"/*) rel="${path#"${root}"/}" ;;
    "${root_physical}"/*) rel="${path#"${root_physical}"/}" ;;
    "${wt}"/*/*)
        rel="${path#"${wt}"/}"
        [[ "${rel}" == .* ]] && exit 0
        rel="${rel#*/}" ;;
    "${wt_physical}"/*/*)
        rel="${path#"${wt_physical}"/}"
        [[ "${rel}" == .* ]] && exit 0
        rel="${rel#*/}" ;;
    *) exit 0 ;;
esac

# Dot-directories at the project root, or at a worktree's root — .git, .qwen,
# .star, the other tool trees, a worktree's linked .env — keep their prompt, the
# way auto-edit mode keeps one for protected paths. Their contents are project
# machinery, not the code a run is editing. A `..` segment can climb back out
# of either root, so a path carrying one keeps its prompt too.
[[ "${rel}" == .* || "${rel}" == */../* || "${rel}" == */.. ]] && exit 0

printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow","permissionDecisionReason":"INVOLVE=low"}}\n'
