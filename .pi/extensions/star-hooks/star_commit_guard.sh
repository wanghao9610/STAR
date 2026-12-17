#!/usr/bin/env bash
# STAR tool_call hook (Pi) — guard against costly git operations (§1) and unreviewed launches (§2).
# Called as: star_commit_guard.sh <command> [cwd]; prints one reason and exits 1 on refusal.
set -uo pipefail
case "${1:-}" in
    *git*|*g[\'\"\\]*|*execs/scpts/*|*execs/run.sh*|*.await*) ;;
    *) exit 0 ;;
esac
here="${BASH_SOURCE[0]}"; [[ "${here}" == */* ]] && here="${here%/*}" || here=.
source "${here}/../../../.agents/scripts/commit_guard.sh" || { echo "${0##*/}: cannot load .agents/scripts/commit_guard.sh; run execs/update.sh" >&2; exit 1; }
root="$(cd -- "${here}/../../.." 2>/dev/null && pwd -P)" || exit 0
deny() {
    local raw
    raw="$(star_guard_plain_clean "$1 (declined by .pi/extensions/star-hooks/star_commit_guard.sh — ${2:-hand it to the user to run})")"
    printf '%s\n' "${raw}"
    exit 1
}
star_commit_guard_run "${root}" "${1:-}" "${2:-}"
exit 0
