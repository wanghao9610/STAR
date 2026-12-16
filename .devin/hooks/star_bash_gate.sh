#!/usr/bin/env bash
# STAR PreToolUse shell gate (Devin) — skip non-red-line exec prompts at involve=low (§7.7).
# Registered in .devin/hooks.v1.json matching ^exec$.
set -uo pipefail
here="$(dirname -- "${BASH_SOURCE[0]}")"
source "${here}/../../.agents/scripts/json.sh" || { echo "${0##*/}: cannot load .agents/scripts/json.sh; run execs/update.sh" >&2; exit 1; }
source "${here}/star_involve_level.sh" || exit 0
source "${here}/../../.agents/scripts/bash_gate_core.sh" || { echo "${0##*/}: cannot load .agents/scripts/bash_gate_core.sh; run execs/update.sh" >&2; exit 1; }

root="${DEVIN_PROJECT_DIR:-${PWD}}"
input=$(cat)

sid="" cmd=""
{ IFS= read -r -d '' sid || true; IFS= read -r -d '' cmd || true; } < <(
    printf '%s' "${input}" | star_json_eval 's=at(r,"session_id"); c=at(r,"tool_input.command"); printf "%s%c%s%c", (type(s)=="string"?val(s):""), 0, (type(c)=="string"?val(c):""), 0' 2>/dev/null
)
star_bash_gate_allow "${cmd}" || exit 0
star_devin_involve_low "${root}" "${sid}" || exit 0

printf '{"decision":"approve","reason":"involve=low (star_bash_gate.sh); red-line commands keep their prompt"}\n'
