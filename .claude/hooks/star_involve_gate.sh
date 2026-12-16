#!/usr/bin/env bash
# STAR PreToolUse edit gate (Claude Code) — skip edit prompts at involve=low (§7.7).
set -uo pipefail
here="$(dirname -- "${BASH_SOURCE[0]}")"
source "${here}/../../.agents/scripts/json.sh" || { echo "${0##*/}: cannot load .agents/scripts/json.sh; run execs/update.sh" >&2; exit 1; }
source "${here}/../../.agents/scripts/involve_core.sh" || { echo "${0##*/}: cannot load .agents/scripts/involve_core.sh; run execs/update.sh" >&2; exit 1; }

root_logical="$(star_involve_normalize_root "${CLAUDE_PROJECT_DIR:-${PWD}}")"
root_physical="$(cd -- "${root_logical}" 2>/dev/null && pwd -P)" || root_physical="${root_logical}"
input=$(cat)

transcript="" path=""
{ IFS= read -r -d '' transcript || true; IFS= read -r -d '' path || true; } < <(
    printf '%s' "${input}" | star_json_eval 't=at(r,"transcript_path"); p=at(r,"tool_input.file_path"); if(type(p)!="string" || val(p)=="") p=at(r,"tool_input.notebook_path"); printf "%s%c%s%c", (type(t)=="string"?val(t):""), 0, (type(p)=="string"?val(p):""), 0' 2>/dev/null
)
star_involve_path_ok "${root_logical}" "${root_physical}" "${path}" || exit 0
[[ "$(star_involve_from_transcript claude "${transcript}" "${root_physical}")" == "low" ]] || exit 0

printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow","permissionDecisionReason":"involve=low"}}\n'
