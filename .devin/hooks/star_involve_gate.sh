#!/usr/bin/env bash
# STAR PreToolUse edit gate (Devin) — skip file-edit prompts at involve=low (§7.7).
# Registered in .devin/hooks.v1.json matching ^(edit|write|notebook_edit)$.
set -uo pipefail
here="$(dirname -- "${BASH_SOURCE[0]}")"
source "${here}/../../.agents/scripts/json.sh" || { echo "${0##*/}: cannot load .agents/scripts/json.sh; run execs/update.sh" >&2; exit 1; }
source "${here}/star_involve_level.sh" || exit 0

root_logical="$(star_involve_normalize_root "${DEVIN_PROJECT_DIR:-${PWD}}")"
root_physical="$(cd -- "${root_logical}" 2>/dev/null && pwd -P)" || root_physical="${root_logical}"
input=$(cat)

sid="" path=""
{ IFS= read -r -d '' sid || true; IFS= read -r -d '' path || true; } < <(
    printf '%s' "${input}" | star_json_eval 's=at(r,"session_id"); p=at(r,"tool_input.file_path"); if(type(p)!="string" || val(p)=="") p=at(r,"tool_input.notebook_path"); printf "%s%c%s%c", (type(s)=="string"?val(s):""), 0, (type(p)=="string"?val(p):""), 0' 2>/dev/null
)
star_involve_path_ok "${root_logical}" "${root_physical}" "${path}" || exit 0
star_devin_involve_low "${root_physical}" "${sid}" || exit 0

printf '{"decision":"approve","reason":"involve=low"}\n'
