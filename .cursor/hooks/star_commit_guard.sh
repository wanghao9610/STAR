#!/usr/bin/env bash
# STAR beforeShellExecution hook (Cursor) — guard against costly git operations (§1) and unreviewed launches (§2).
set -uo pipefail
here="${BASH_SOURCE[0]}"; [[ "${here}" == */* ]] && here="${here%/*}" || here=.
[ -r "${here}/../../.agents/scripts/json.sh" ] || { echo "${0##*/}: cannot load .agents/scripts/json.sh; run execs/update.sh" >&2; exit 1; }
source "${here}/../../.agents/scripts/commit_guard_core.sh" || { echo "${0##*/}: cannot load .agents/scripts/commit_guard_core.sh; run execs/update.sh" >&2; exit 1; }
deny() {
    local msg
    msg="$(star_guard_json_escape "$1 (declined by .cursor/hooks/star_commit_guard.sh — ${2:-hand it to the user to run})")"
    printf '{"permission":"deny","user_message":"%s","agent_message":"%s"}\n' "${msg}" "${msg}"
    exit 2
}
star_commit_guard_json "${here}" cursor
exit 0
