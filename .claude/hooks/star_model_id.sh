#!/usr/bin/env bash
# STAR SessionStart and SubagentStart hook (Claude Code) — inject model_id provenance (§8).
set -uo pipefail
here="$(dirname -- "${BASH_SOURCE[0]}")"
root="$(cd -- "${here}/../.." 2>/dev/null && pwd -P)" || exit 0
source "${root}/.agents/scripts/model_id.sh" || { echo "${0##*/}: cannot load .agents/scripts/model_id.sh; run execs/update.sh" >&2; exit 1; }
star_model_id_run "${root}" claude "$@"
