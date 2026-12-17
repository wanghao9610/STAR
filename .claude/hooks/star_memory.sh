#!/usr/bin/env bash
# STAR SessionStart and SubagentStart hook (Claude Code) — inject the project-memory index (§12).
set -uo pipefail
here="$(dirname -- "${BASH_SOURCE[0]}")"
root="$(cd -- "${here}/../.." 2>/dev/null && pwd -P)" || exit 0
source "${root}/.agents/scripts/memory.sh" || { echo "${0##*/}: cannot load .agents/scripts/memory.sh; run execs/update.sh" >&2; exit 1; }
event="SessionStart"
[ "${1:-}" = "--subagent" ] && event="SubagentStart"
star_memory_run "${root}" hook "${event}" "${1:-}"
