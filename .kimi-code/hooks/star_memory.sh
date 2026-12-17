#!/usr/bin/env bash
# STAR UserPromptSubmit hook (Kimi Code) — inject the project-memory index once per session (§12).
set -uo pipefail
here="$(dirname -- "${BASH_SOURCE[0]}")"
root="$(cd -- "${here}/../.." 2>/dev/null && pwd -P)" || exit 0
source "${root}/.agents/scripts/memory.sh" || { echo "${0##*/}: cannot load .agents/scripts/memory.sh; run execs/update.sh" >&2; exit 1; }
star_memory_run "${root}" kimi UserPromptSubmit "${1:-}"
