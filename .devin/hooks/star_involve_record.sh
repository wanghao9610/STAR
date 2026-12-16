#!/usr/bin/env bash
# STAR UserPromptSubmit hook (Devin) — record the typed STAR command's involve= token per session (§7.7).
set -uo pipefail
here="$(dirname -- "${BASH_SOURCE[0]}")"
source "${here}/../../.agents/scripts/json.sh" || { echo "${0##*/}: cannot load .agents/scripts/json.sh; run execs/update.sh" >&2; exit 0; }
source "${here}/star_involve_level.sh" || exit 0

input=$(cat)
prompt="" sid=""
{ IFS= read -r -d '' prompt || true; IFS= read -r -d '' sid || true; } < <(
    printf '%s' "${input}" | star_json_eval 'p=at(r,"prompt"); s=at(r,"session_id"); printf "%s%c%s%c", (type(p)=="string"?val(p):""), 0, (type(s)=="string"?val(s):""), 0' 2>/dev/null
)
token="$(star_devin_prompt_token "${prompt}")" || exit 0
state="$(star_devin_state_file "${sid}")" || exit 0
star_state_write_line "${state}" "${token}" || true
exit 0
