#!/usr/bin/env bash
source "$(dirname -- "${BASH_SOURCE[0]}")/../../.agents/scripts/json.sh" || { echo "${0##*/}: cannot load .agents/scripts/json.sh; run execs/update.sh" >&2; exit 1; }
# STAR UserPromptSubmit hook (Kimi Code) — inject the session's model id into
# context once per session so skills record a real model_id instead of
# "unrecorded".
#
# Why UserPromptSubmit and not SessionStart: in Kimi, SessionStart is
# observation-only (fire-and-forget) and cannot inject context, and its payload
# carries no model id. UserPromptSubmit is the only context-injecting event —
# on exit 0 its stdout is appended to context. We fire once per session by
# keying a marker file on the payload's session_id, so it does not repeat every
# turn.
#
# Kimi does not expose the active model to hooks, so we read `default_model`
# from config.toml — the CONFIGURED default, which can differ from the active
# model if it was overridden with `kimi -m` or `/model`. Self-reported per
# research-workflow-conventions §8, so a mid-session switch can leave a stale
# value.
#
# Registration: Kimi does not auto-load project config, so this hook cannot be
# committed live the way the other harnesses' are. Add the [[hooks]] block from
# .kimi-code/hooks.example.toml to your global config at
# $KIMI_CODE_HOME/config.toml (default ~/.kimi-code/config.toml) to enable it.
# It registers a relative command path, which resolves per-project because Kimi
# runs hooks with the working directory set to the project root.

input=$(cat)

# --- session_id, for once-per-session dedup ---
sid=$(printf '%s' "$input" | star_json_field session_id 2>/dev/null | LC_ALL=C tr -cd 'A-Za-z0-9._-')

# Dedup only when we actually have a session id. Without one, every session
# would share a single marker: the first would create it and every later one
# would exit silently, which is indistinguishable from healthy dedup and leaves
# provenance permanently "unrecorded". Injecting once per turn is noisier than
# intended but always correct, so that is the safer failure.
case "${sid}" in
  ''|.|..) ;;
  *)
    marker_dir="${TMPDIR:-/tmp}/star-kimi-$(id -u)"
    marker="${marker_dir}/model_id_${sid}"
    # Already injected for this session → stay silent (exit 0, no stdout).
    if [ -d "$marker_dir" ] && [ -O "$marker_dir" ] && [ ! -L "$marker_dir" ]; then
      if [ -f "$marker" ] && [ -O "$marker" ] && [ ! -L "$marker" ]; then
        exit 0
      fi
    fi
    if mkdir -p "$marker_dir" 2>/dev/null && chmod 700 "$marker_dir" 2>/dev/null && \
       [ -d "$marker_dir" ] && [ -O "$marker_dir" ] && [ ! -L "$marker_dir" ]; then
      tmp="$(mktemp "$marker_dir/.tmp.XXXXXX" 2>/dev/null)" || tmp=""
      if [ -n "$tmp" ]; then
        chmod 600 "$tmp" 2>/dev/null || true
        mv -f -- "$tmp" "$marker" 2>/dev/null || rm -f -- "$tmp" 2>/dev/null || true
      fi
      find "$marker_dir" -maxdepth 1 -type f -mtime +7 -exec rm -f -- {} + 2>/dev/null || true
    fi
    ;;
esac

# --- configured default model from config.toml (global; Kimi has no per-project config) ---
model=""
cfg="${KIMI_CODE_HOME:-$HOME/.kimi-code}/config.toml"
if [ -f "$cfg" ]; then
  model=$(LC_ALL=C awk '
    { sub(/\r$/, "") }
    /^[[:space:]]*\[/ { exit }
    /^[[:space:]]*default_model[[:space:]]*=/ {
      sub(/^[^=]*=[[:space:]]*/, "")
      q = sprintf("%c", 39)
      if (substr($0, 1, 1) == "\"") {
        sub(/^"/, ""); sub(/".*$/, "")
      } else if (substr($0, 1, 1) == q) {
        sub("^" q, ""); sub(q ".*$", "")
      } else {
        sub(/[[:space:]]*#.*$/, ""); sub(/[[:space:]]+$/, "")
      }
      print; exit
    }' "$cfg")
fi

if [ -n "${model:-}" ]; then
  ctx="STAR provenance: this Kimi session has configured default model ${model} (from config.toml; the active model may differ if it was overridden with kimi -m or /model). When a STAR skill records a model_id or a model_trail entry (research-workflow-conventions section 8), record the model actually answering — normally ${model} — verbatim; do not write 'unrecorded'."
else
  ctx="STAR provenance: no Kimi default model could be read from config.toml. When a STAR skill records a model_id or a model_trail entry (research-workflow-conventions section 8), record the model you are running if known, otherwise write 'unrecorded'; do not guess."
fi

printf '%s\n' "$ctx"
exit 0
