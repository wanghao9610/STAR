#!/usr/bin/env bash
# STAR PreToolUse edit gate (Antigravity) — skip file-edit prompts at involve=low (§7.7).
# Registered in .agents/hooks.json matching Antigravity CLI and IDE file tools.
set -uo pipefail
here="$(dirname -- "${BASH_SOURCE[0]}")"
source "${here}/../../.agents/scripts/json.sh" || { echo "${0##*/}: cannot load .agents/scripts/json.sh; run execs/update.sh" >&2; exit 0; }
source "${here}/../../.agents/scripts/involve_core.sh" || { echo "${0##*/}: cannot load .agents/scripts/involve_core.sh; run execs/update.sh" >&2; exit 0; }

root_logical="$(cd -- "${here}/../.." 2>/dev/null && pwd)" || exit 0
root_physical="$(cd -- "${here}/../.." 2>/dev/null && pwd -P)" || exit 0
input=$(cat)

transcript="" path=""
{ IFS= read -r -d '' transcript || true; IFS= read -r -d '' path || true; } < <(
    printf '%s' "${input}" | star_json_eval 't=at(r,"transcriptPath"); p=at(r,"toolCall.args.Path"); if(type(p)!="string" || val(p)=="") p=at(r,"toolCall.args.TargetFile"); printf "%s%c%s%c", (type(t)=="string"?val(t):""), 0, (type(p)=="string"?val(p):""), 0' 2>/dev/null
)
star_involve_path_ok "${root_logical}" "${root_physical}" "${path}" || exit 0
[[ "$(star_involve_from_transcript agy "${transcript}" "${root_physical}")" == "low" ]] || exit 0

printf '{"decision":"auto_approve","reason":"involve=low"}\n'
