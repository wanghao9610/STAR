#!/usr/bin/env bash
# Resolve the involve level for Devin's permission gates (§7.7).
# Sourced by star_involve_gate.sh, star_bash_gate.sh, and star_involve_record.sh.
_star_dil_here="$(dirname -- "${BASH_SOURCE[0]}")"
source "${_star_dil_here}/../../.agents/scripts/involve_core.sh" || { echo "${0##*/}: cannot load .agents/scripts/involve_core.sh; run execs/update.sh" >&2; exit 1; }

star_devin_state_file() { # $1 = session_id -> path, or return 1 for an unusable id
    local sid
    sid="$(printf '%s' "$1" | LC_ALL=C tr -cd 'A-Za-z0-9._-')"
    case "${sid}" in ''|.|..) return 1 ;; esac
    printf '%s/star-devin-involve-%s/%s' "${TMPDIR:-/tmp}" "$(id -u)" "${sid}"
}

star_devin_prompt_token() { star_involve_prompt_token "$1"; }

star_devin_env_low() { # $1 = project root
    [ "$(star_involve_env_level "$1")" = "low" ]
}

star_devin_involve_low() { # $1 = project root, $2 = session_id (may be empty)
    local state token
    if state="$(star_devin_state_file "${2:-}")" && token="$(star_state_read_line "${state}")"; then
        if [ -n "${token}" ]; then
            [ "${token}" = low ]
            return
        fi
    fi
    star_devin_env_low "$1"
}
