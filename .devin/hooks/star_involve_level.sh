#!/usr/bin/env bash
# Resolve the involve level for Devin's permission gates (§7.7).
# Sourced by star_involve_gate.sh, star_bash_gate.sh, and star_involve_record.sh.
_star_dil_here="$(dirname -- "${BASH_SOURCE[0]}")"
source "${_star_dil_here}/../../.agents/scripts/involve.sh" || { echo "${0##*/}: cannot load .agents/scripts/involve.sh; run execs/update.sh" >&2; exit 1; }

star_devin_prompt_token() { star_involve_prompt_token "$1"; }
star_devin_env_low() { [ "$(star_involve_env_level "$1")" = "low" ]; }
