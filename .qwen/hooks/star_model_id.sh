#!/usr/bin/env bash
source "$(dirname -- "${BASH_SOURCE[0]}")/../../.agents/scripts/json.sh" || { echo "${0##*/}: cannot load .agents/scripts/json.sh; run execs/update.sh" >&2; exit 1; }
# STAR SessionStart hook (Qwen Code) — inject the runtime-reported model id into
# session context so skills record a real model_id instead of "unrecorded".
#
# Qwen Code puts a `model` field on the SessionStart payload for every start
# reason it reports — startup, resume, clear and compact alike — so unlike Claude
# Code's copy of this hook there is no start shape that arrives without one. What
# it cannot cover is the same hole everywhere: /model switches the model without
# firing any hook, so a session that starts on one model and writes with another
# would record the one it started on.
#
# The floor under that is the session transcript. Qwen Code appends one record
# per model response to <project dir>/chats/<session_id>.jsonl, each carrying
# `type: "assistant"` and the `model` that wrote it, and the payload always names
# the file in `transcript_path`. The transcript is empty at SessionStart, so the
# read cannot happen here; instead the injected line hands the skill the command
# to run at the moment it needs the value, which is also the moment the answer is
# true. The SessionStart field is passed along to that command as the fallback
# for a transcript that has no assistant turn yet.
#
# Registered under hooks.SessionStart in .qwen/settings.json. Prints one JSON
# object whose additionalContext is added to context before the first prompt.

# --resolve <transcript_path> [session_model]: print the model id of the last
# assistant turn in a transcript, or nothing at all. Run on demand by skills, per
# the line injected below. Prints nothing rather than failing, so "unrecorded"
# stays the fallback.
#
# No sidechain filter is needed here, unlike Claude Code's copy: a Qwen subagent
# writes to its own transcript, named separately in the hook payload as
# `agent_transcript_path`, so this file holds main-loop turns only — which is the
# question this answers, namely which model is writing the artifact.
#
# session_model is what SessionStart reported. It stands in when the transcript
# names nothing yet, and never wins over an id the transcript does name — that
# difference is a mid-session switch, and the transcript is the one that saw it.
if [ "${1:-}" = "--resolve" ]; then
    transcript="${2:-}"
    session_model="${3:-}"
    resolved=""
    if [ -n "${transcript}" ] && [ -r "${transcript}" ]; then
        resolved=$(star_json_models qwen < "$transcript" 2>/dev/null)
    fi

    if [ -n "${resolved}" ]; then
        printf '%s\n' "${resolved}"
    elif [ -n "${session_model}" ]; then
        printf '%s\n' "${session_model}"
    fi
    exit 0
fi

input=$(cat)

# Read one top-level string field from the payload.
payload_field() { printf '%s' "$input" | star_json_field "$1" 2>/dev/null; }

model=$(payload_field model)
transcript=$(payload_field transcript_path)
# Relative to the project root so the committed permissions.allow rule in
# .qwen/settings.json matches by prefix without hardcoding a machine path.
self=".qwen/hooks/star_model_id.sh"
# Shell-quoted: a model id may carry glob characters, which zsh aborts on when
# unmatched, and a path may carry spaces.
printf -v transcript_arg '%q' "${transcript:-}"
printf -v model_arg '%q' "${model:-}"

if [ -n "${transcript:-}" ]; then
    ctx="STAR provenance: read this session's model id when you record it, not from memory — the runtime states it at session start only, and /model changes it afterwards without saying so. Before a STAR skill records a model_id or a model_trail entry (research-workflow-conventions section 8), run: bash ${self} --resolve ${transcript_arg}${model:+ ${model_arg}} — then copy what it prints verbatim. Write 'unrecorded' only if it prints nothing, and do not guess."
elif [ -n "${model:-}" ]; then
    ctx="STAR provenance: this session's runtime-reported model id is ${model}, and the runtime named no transcript to check it against later. When a STAR skill records a model_id or a model_trail entry (research-workflow-conventions section 8), copy this exact string verbatim; do not write 'unrecorded'. If you switch models mid-session, this string is the one you started with, not the one writing."
else
    ctx="STAR provenance: the runtime stated no model id for this session and named no transcript to recover it from. When a STAR skill records a model_id or a model_trail entry (research-workflow-conventions section 8), write 'unrecorded' and do not guess."
fi

# Encode context without losing quotes, backslashes or line breaks.
star_json_context hook SessionStart "$ctx"
