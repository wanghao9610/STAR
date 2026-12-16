#!/usr/bin/env bash
# STAR UserPromptSubmit hook (Kimi Code) — inject the project-memory index once per session (§12).
here="$(dirname -- "${BASH_SOURCE[0]}")"
source "${here}/../../.agents/scripts/json.sh" || { echo "${0##*/}: cannot load .agents/scripts/json.sh; run execs/update.sh" >&2; exit 1; }
source "${here}/../../.agents/scripts/memory_core.sh" || { echo "${0##*/}: cannot load .agents/scripts/memory_core.sh; run execs/update.sh" >&2; exit 1; }
root="$(cd -- "${here}/../.." 2>/dev/null && pwd -P)" || exit 0
star_memory_run "${root}" kimi UserPromptSubmit "${1:-}"
