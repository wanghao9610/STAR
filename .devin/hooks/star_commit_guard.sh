#!/usr/bin/env bash
# STAR PreToolUse hook (Devin) — guard against costly git operations (§1) and unreviewed launches (§2).
# Exit 2 blocks even alongside star_bash_gate.sh approve; reason goes to both stdout JSON and stderr.
set -uo pipefail
here="${BASH_SOURCE[0]}"; [[ "${here}" == */* ]] && here="${here%/*}" || here=.
[ -r "${here}/../../.agents/scripts/json.sh" ] || { echo "${0##*/}: cannot load .agents/scripts/json.sh; run execs/update.sh" >&2; exit 1; }
source "${here}/../../.agents/scripts/commit_guard_core.sh" || { echo "${0##*/}: cannot load .agents/scripts/commit_guard_core.sh; run execs/update.sh" >&2; exit 1; }
deny() {
    local raw msg
    raw="$(star_guard_plain_clean "$1 (declined by .devin/hooks/star_commit_guard.sh — ${2:-hand it to the user to run})")"
    msg="$(star_guard_json_escape "${raw}")"
    printf '{"decision":"block","reason":"%s"}\n' "${msg}"
    printf '%s\n' "${raw}" >&2
    exit 2
}
star_commit_guard_json "${here}" devin
exit 0
