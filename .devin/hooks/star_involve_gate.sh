#!/usr/bin/env bash
# STAR PreToolUse edit gate (Devin) — skip file-edit prompts at involve=low (§7.7).
# Registered in .devin/hooks.v1.json matching ^(edit|write|notebook_edit)$.
set -uo pipefail
here="$(dirname -- "${BASH_SOURCE[0]}")"
source "${here}/star_involve_level.sh" || exit 0

star_involve_init_root "${DEVIN_PROJECT_DIR:-${PWD}}"
input=$(cat)
sid="" path=""
star_json_read "${input}" sid 'session_id' path 'tool_input.file_path|tool_input.notebook_path'

star_involve_path_ok "${path}" || exit 0
star_devin_involve_low "${STAR_ROOT}" "${sid}" || exit 0

printf '{"decision":"approve","reason":"involve=low"}\n'
