#!/usr/bin/env bash
# STAR PermissionRequest edit gate (Codex CLI) — skip apply_patch prompts at INVOLVE=low (§7.7).
set -uo pipefail
here="$(dirname -- "${BASH_SOURCE[0]}")"
source "${here}/../../.agents/scripts/json.sh" || { echo "${0##*/}: cannot load .agents/scripts/json.sh; run execs/update.sh" >&2; exit 1; }
source "${here}/../../.agents/scripts/involve_core.sh" || { echo "${0##*/}: cannot load .agents/scripts/involve_core.sh; run execs/update.sh" >&2; exit 1; }

root_logical="$(cd -- "${here}/../.." 2>/dev/null && pwd)" || exit 0
root_physical="$(cd -- "${here}/../.." 2>/dev/null && pwd -P)" || exit 0
input=$(cat)

[[ "$(star_involve_env_level "${root_physical}")" == "low" ]] || exit 0

headers="$(printf '%s' "${input}" | star_json_field tool_input.command 2>/dev/null | grep -E '^\*\*\* (Add|Update|Delete) File: |^\*\*\* Move to: ')"
[[ -n "${headers}" ]] || exit 0
printf '%s\n' "${headers}" | grep -qE '^\*\*\* Delete File: |^\*\*\* Move to: ' && exit 0

while IFS= read -r header; do
    star_involve_path_ok "${root_logical}" "${root_physical}" "${header#*: }" || exit 0
done <<< "${headers}"

printf '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}\n'
