#!/usr/bin/env bash
# Resolve the involve level for Claude Code's permission gates (§7.7, §7.12).
# Sourced by star_involve_gate.sh and star_bash_gate.sh; prints low / medium / high / empty.
_star_il_here="$(dirname -- "${BASH_SOURCE[0]}")"
source "${_star_il_here}/../../.agents/scripts/json.sh" || { echo "${0##*/}: cannot load .agents/scripts/json.sh; run execs/update.sh" >&2; exit 1; }
source "${_star_il_here}/../../.agents/scripts/involve_core.sh" || { echo "${0##*/}: cannot load .agents/scripts/involve_core.sh; run execs/update.sh" >&2; exit 1; }

star_involve_level() { # $1 = hook payload, $2 = project root
    local transcript
    transcript="$(printf '%s' "$1" | star_json_field transcript_path 2>/dev/null)"
    star_involve_from_transcript claude "${transcript}" "$2"
}
