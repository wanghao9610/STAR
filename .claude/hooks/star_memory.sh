#!/usr/bin/env bash
# STAR SessionStart and SubagentStart hook (Claude Code) — inject the project-memory index (§12).
here="$(dirname -- "${BASH_SOURCE[0]}")"
source "${here}/../../.agents/scripts/json.sh" || { echo "${0##*/}: cannot load .agents/scripts/json.sh; run execs/update.sh" >&2; exit 1; }
source "${here}/../../.agents/scripts/memory_core.sh" || { echo "${0##*/}: cannot load .agents/scripts/memory_core.sh; run execs/update.sh" >&2; exit 1; }
root="$(cd -- "${here}/../.." 2>/dev/null && pwd -P)" || exit 0
event="SessionStart"
[ "${1:-}" = "--subagent" ] && event="SubagentStart"
star_memory_run "${root}" hook "${event}" "${1:-}"
