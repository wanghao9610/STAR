#!/usr/bin/env bash
# STAR PreToolUse hook (Antigravity) — guard against costly git operations (§1) and unreviewed launches (§2).
# Registered under PreToolUse matching run_command in .agents/hooks.json; fails closed on exit 1.
set -uo pipefail
here="${BASH_SOURCE[0]}"; [[ "${here}" == */* ]] && here="${here%/*}" || here=.
[ -r "${here}/../../.agents/scripts/json.sh" ] || { echo "${0##*/}: cannot load .agents/scripts/json.sh; run execs/update.sh" >&2; exit 1; }
source "${here}/../../.agents/scripts/commit_guard_core.sh" || { echo "${0##*/}: cannot load .agents/scripts/commit_guard_core.sh; run execs/update.sh" >&2; exit 1; }
deny() {
    local msg
    msg="$(star_guard_json_escape "$1 (declined by .agy/hooks/star_commit_guard.sh — ${2:-hand it to the user to run})")"
    printf '{"decision":"deny","reason":"%s"}\n' "${msg}"
    exit 0
}
star_commit_guard_json "${here}" agy
exit 0
