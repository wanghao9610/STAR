#!/usr/bin/env bash
# STAR PreToolUse edit gate (Qwen Code) — skip file-edit prompts at INVOLVE=low (§7.7).
set -uo pipefail
here="$(dirname -- "${BASH_SOURCE[0]}")"
source "${here}/../../.agents/scripts/json.sh" || { echo "${0##*/}: cannot load .agents/scripts/json.sh; run execs/update.sh" >&2; exit 1; }
source "${here}/../../.agents/scripts/involve_core.sh" || { echo "${0##*/}: cannot load .agents/scripts/involve_core.sh; run execs/update.sh" >&2; exit 1; }

root_logical="$(star_involve_normalize_root "${QWEN_PROJECT_DIR:-${PWD}}")"
root_physical="$(cd -- "${root_logical}" 2>/dev/null && pwd -P)" || root_physical="${root_logical}"
input=$(cat)

[[ "$(star_involve_env_level "${root_physical}")" == "low" ]] || exit 0

path="$(printf '%s' "${input}" | star_json_eval 'x=at(r,"tool_input.file_path"); if(type(x)!="string" || val(x)=="") x=at(r,"tool_input.notebook_path"); if(type(x)=="string") raw(x)' 2>/dev/null)"
star_involve_path_ok "${root_logical}" "${root_physical}" "${path}" || exit 0

printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow","permissionDecisionReason":"INVOLVE=low"}}\n'
