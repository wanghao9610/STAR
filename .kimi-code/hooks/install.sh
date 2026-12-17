#!/usr/bin/env bash
# Register STAR's Kimi hooks in Kimi's GLOBAL config; running it again changes nothing.
#
# Three hooks: model_id provenance, the project-memory index injected from
# .star/memory/, and the commit guard that declines the git commands the workflow
# conventions §1 forbid. The first two inject context on UserPromptSubmit; the
# guard decides instead, so it registers on PreToolUse matching Bash.
#
# Kimi has no project-level hook config, so the [[hooks]] entries must live in
# the global config at $KIMI_CODE_HOME/config.toml (default ~/.kimi-code/config.toml).
# This is one-time-per-machine setup: because the command paths are relative and
# Kimi runs hooks from the project root, those entries then cover every STAR
# project with no per-project editing.
#
# Safe to re-run: each hook is registered only when it is not actively configured
# already, so a machine set up before a hook existed gains just the missing ones.
# It backs the config up before modification, and appends new [[hooks]] table
# arrays (valid TOML) rather than rewriting anything.
set -euo pipefail

cfg="${KIMI_CODE_HOME:-$HOME/.kimi-code}/config.toml"
# script | label | event | matcher | timeout (empty matcher = every occurrence)
hooks=("star_model_id.sh|STAR model_id provenance hook|UserPromptSubmit||10"
       "star_memory.sh|STAR project-memory hook|UserPromptSubmit||10"
       "star_commit_guard.sh|STAR commit guard|PreToolUse|Bash|60")

# Make sure this repo's hook scripts are executable.
here="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
for row in "${hooks[@]}"; do
  script="${row%%|*}"
  [ -f "$here/${script}" ] && chmod +x "$here/${script}" 2>/dev/null || true
done

mkdir -p "$(dirname "$cfg")"
[ -f "$cfg" ] || : > "$cfg"

# Quote- and comment-aware TOML check: ignores comments (while preserving `#`
# inside quoted strings) and requires an active `command = ...` line referencing
# the hook script inside a [[hooks]] table entry.
has_active_line() { # $1 = file, $2 = hook script filename
  LC_ALL=C awk -v needle="$2" '
    function strip_comment(line,    i, c, q, out) {
      sub(/\r$/, "", line)
      if (line ~ /^[[:space:]]*#/) return ""
      out = ""; q = ""
      for (i = 1; i <= length(line); i++) {
        c = substr(line, i, 1)
        if (q == "") {
          if (c == "#") break
          if (c == "\"" || c == "\047") q = c
        } else if (q == "\"") {
          if (c == "\\" && i < length(line)) { out = out c substr(line, ++i, 1); continue }
          if (c == "\"") q = ""
        } else if (q == "\047") {
          if (c == "\047") q = ""
        }
        out = out c
      }
      return out
    }
    {
      out = strip_comment($0)
      if (out ~ /^[[:space:]]*$/) next
      if (out ~ /^[[:space:]]*\[/) {
        in_hooks = (out ~ /^[[:space:]]*\[\[[[:space:]]*hooks[[:space:]]*\]\][[:space:]]*$/)
        next
      }
      if (in_hooks && out ~ /^[[:space:]]*command[[:space:]]*=/ && index(out, needle) > 0) {
        found = 1
        exit
      }
    }
    END { exit !found }
  ' "$1"
}

backed_up=false
added=0
for row in "${hooks[@]}"; do
  IFS='|' read -r script label event matcher timeout <<< "$row"

  if has_active_line "$cfg" "${script}" 2>/dev/null; then
    echo "${label} already registered in $cfg — skipped."
    continue
  fi

  if [ "$backed_up" = false ]; then
    bak="$(mktemp "${cfg}.star-bak-$(date '+%Y%m%d-%H%M%S')-XXXXXX")"
    cp -p "$cfg" "$bak"
    backed_up=true
  fi

  {
    printf '\n# --- %s (added by .kimi-code/hooks/install.sh) ---\n' "${label}"
    printf '[[hooks]]\n'
    printf 'event = "%s"\n' "${event}"
    if [ -n "${matcher}" ]; then printf 'matcher = "%s"\n' "${matcher}"; fi
    printf 'command = ".kimi-code/hooks/%s"\n' "${script}"
    printf 'timeout = %s\n' "${timeout}"
  } >> "$cfg"

  echo "Registered ${label} in $cfg"
  added=$(( added + 1 ))
done

if (( added == 0 )); then
  echo "Nothing to do — all three STAR hooks were already registered."
  exit 0
fi

echo "  backup written to ${bak}"
echo "  they now run in every STAR project — no per-project setup needed."
