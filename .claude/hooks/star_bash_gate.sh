#!/usr/bin/env bash
# STAR PreToolUse shell gate (Claude Code) — skip non-red-line Bash prompts at involve=low (§7.7).
set -uo pipefail
here="$(dirname -- "${BASH_SOURCE[0]}")"
source "${here}/../../.agents/scripts/json.sh" || { echo "${0##*/}: cannot load .agents/scripts/json.sh; run execs/update.sh" >&2; exit 1; }
source "${here}/../../.agents/scripts/involve_core.sh" || { echo "${0##*/}: cannot load .agents/scripts/involve_core.sh; run execs/update.sh" >&2; exit 1; }
source "${here}/../../.agents/scripts/bash_gate_core.sh" || { echo "${0##*/}: cannot load .agents/scripts/bash_gate_core.sh; run execs/update.sh" >&2; exit 1; }

root="${CLAUDE_PROJECT_DIR:-${PWD}}"
input=$(cat)

transcript="" cmd=""
{ IFS= read -r -d '' transcript || true; IFS= read -r -d '' cmd || true; } < <(
    printf '%s' "${input}" | star_json_eval 't=at(r,"transcript_path"); c=at(r,"tool_input.command"); printf "%s%c%s%c", (type(t)=="string"?val(t):""), 0, (type(c)=="string"?val(c):""), 0' 2>/dev/null
)
star_bash_gate_allow "${cmd}" || exit 0
[[ "$(star_involve_from_transcript claude "${transcript}" "${root}")" == "low" ]] || exit 0

printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow","permissionDecisionReason":"involve=low (star_bash_gate.sh); red-line commands keep their prompt"}}\n'
