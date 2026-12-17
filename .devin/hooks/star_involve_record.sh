#!/usr/bin/env bash
# STAR UserPromptSubmit hook (Devin) — record the typed STAR command's involve= token per session (§7.7).
set -uo pipefail
here="$(dirname -- "${BASH_SOURCE[0]}")"
source "${here}/star_involve_level.sh" || exit 0

input=$(cat)
prompt="" sid=""
star_json_read "${input}" prompt 'prompt' sid 'session_id'

token="$(star_devin_prompt_token "${prompt}")" || exit 0
state="$(star_devin_state_file "${sid}")" || exit 0
star_state_write_line "${state}" "${token}" || true
exit 0
