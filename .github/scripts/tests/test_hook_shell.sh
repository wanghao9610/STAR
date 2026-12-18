#!/usr/bin/env bash
# Run the harness hooks in a disposable project with Python blocked.
set -eu
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd -P)/.agents/scripts/json.sh"
repo=$(cd "$(dirname "$0")/../../.." && pwd -P)
sandbox=$(mktemp -d "${TMPDIR:-/tmp}/star-hook-tests.XXXXXX")
trap 'rm -rf "$sandbox"' EXIT
project=$sandbox/project
mkdir -p "$project" "$sandbox/bin" "$sandbox/tmp" "$sandbox/kimi"
export PYTHON_PROBE_LOG=$sandbox/python.log
for executable in python python3; do
    cat > "$sandbox/bin/$executable" <<'BLOCK'
#!/bin/sh
printf '%s\n' "$0 $*" >> "$PYTHON_PROBE_LOG"
exit 97
BLOCK
    chmod +x "$sandbox/bin/$executable"
done
export PATH="$sandbox/bin:$PATH"
export TMPDIR=$sandbox/tmp
export KIMI_CODE_HOME=$sandbox/kimi
export CLAUDE_PROJECT_DIR=$project QWEN_PROJECT_DIR=$project DEVIN_PROJECT_DIR=$project
mkdir -p "$project/.agents/scripts"
cp "$repo/.agents/scripts/"* "$project/.agents/scripts/"
hosts='claude codex qwen dsh cursor kimi-code pi agy devin'
for host in $hosts; do
    if [ "$host" = pi ]; then directory=.pi/extensions/star-hooks
    elif [ "$host" = agy ]; then directory=.agy/hooks
    else directory=.$host/hooks; fi
    mkdir -p "$project/$directory"
    cp "$repo/$directory/"*.sh "$project/$directory/"
done
cases=0 assertions=0 name=setup data=''
case_() { cases=$((cases + 1)); name=$*; }
fail() { printf 'FAIL %s: %s\n%s\n' "$name" "$*" "$data" >&2; exit 1; }
assert_equal() { assertions=$((assertions + 1)); [ "$data" = "$1" ] || fail "expected: $1"; }
assert_contains() { assertions=$((assertions + 1)); case "$data" in *"$1"*) ;; *) fail "missing: $1" ;; esac; }
assert_not_contains() { assertions=$((assertions + 1)); case "$data" in *"$1"*) fail "unexpected: $1" ;; *) ;; esac; }
assert_json() {
    local expression=$1
    shift
    assertions=$((assertions + 1))
    printf '%s\n' "$data" | star_json_eval "$expression" "$@" >/dev/null || fail "$expression"
}
hook_path() {
    if [ "$1" = pi ]; then hook=$project/.pi/extensions/star-hooks/$2.sh
    elif [ "$1" = agy ]; then hook=$project/.agy/hooks/$2.sh
    else hook=$project/.$1/hooks/$2.sh; fi
}
run() {
    local expected=$1 input=$2 script=$3 status=0
    shift 3
    data=$(cd "$project" && printf '%s' "$input" | "$BASH" "$script" "$@" 2> "$sandbox/stderr") || status=$?
    assertions=$((assertions + 1))
    [ "$status" -eq "$expected" ] || fail "exit $status, expected $expected: $(cat "$sandbox/stderr")"
}
write() { mkdir -p "$(dirname "$project/$1")"; printf '%s\n' "$2" > "$project/$1"; }
# Claude reads the last main assistant, skips synthetic/sidechain models, and
# retains a session suffix only when it describes the same model.
write claude.jsonl '{"type":"assistant","message":{"model":"claude-old"}}
{"type":"assistant","message":{"model":"claude-current"}}
{"type":"assistant","isSidechain":true,"message":{"model":"delegate-other"}}
{"type":"assistant","message":{"model":"<synthetic>"}}'
hook_path claude star_model_id
case_ 'Claude live transcript wins over stale session model'
run 0 '' "$hook" --resolve "$project/claude.jsonl" claude-old
assert_equal claude-current
case_ 'Claude preserves matching session context suffix'
run 0 '' "$hook" --resolve "$project/claude.jsonl" 'claude-current[1m]'
assert_equal 'claude-current[1m]'
case_ 'Claude unreadable transcript uses exact session fallback'
run 0 '' "$hook" --resolve "$project/absent" 'claude-fallback[1m]'
assert_equal 'claude-fallback[1m]'
write sessions/sid/subagents/workflows/wf_one/agent-a1.jsonl '{"type":"assistant","isSidechain":true,"message":{"model":"claude-delegate"}}'
case_ 'Claude delegate resolves workflow layout and sidechain turns'
run 0 '' "$hook" --resolve "$project/sessions/sid/subagents/agent-a1.jsonl"
assert_equal claude-delegate
case_ 'Claude subagent payload points at its own transcript'
payload=$(star_json_object session_id sid transcript_path "$project/sessions/session.jsonl" agent_id a1)
run 0 "$payload" "$hook" --subagent
assert_json 'if(!(equal(at(r,".hookSpecificOutput.hookEventName"),parse("\"SubagentStart\"")))) exit 1; if(!index(val(at(r,".hookSpecificOutput.additionalContext")),"/sid/subagents/agent-a1.jsonl")) exit 1'
case_ 'Claude incomplete delegate payload makes no provenance claim'
run 0 '{"agent_id":"a1"}' "$hook" --subagent
assert_json 'if(!equal(r,parse("{}"))) exit 1'
# Payload strings are data: quotes, backslashes, and shell-looking text must
# round-trip through JSON without invoking the text they carry.
model_literal='model "quoted" \ $(touch payload-executed)'
transcript_literal="$project/trace \"quoted\" \\ \$(touch payload-executed).jsonl"
for host in claude codex qwen dsh; do
    hook_path "$host" star_model_id
    case_ "$host payload extraction and JSON encoding"
    payload=$(star_json_object model "$model_literal" transcript_path "$transcript_literal")
    run 0 "$payload" "$hook"
    assert_json 'if(!(equal(at(r,".hookSpecificOutput.hookEventName"),parse("\"SessionStart\"")) && (type(at(r,".hookSpecificOutput.additionalContext"))=="string"))) exit 1'
    if [ "$host" = codex ]; then
        assert_json 'if(!index(val(at(r,".hookSpecificOutput.additionalContext")),a(1))) exit 1' "session_model_id = $model_literal"
    elif [ "$host" = dsh ]; then
        printf -v quoted_transcript '%q' "$transcript_literal"
        assert_json 'if(!index(val(at(r,".hookSpecificOutput.additionalContext")),"--resolve " a(1))) exit 1' "$quoted_transcript"
    else
        # The injected resolver command carries its arguments shell-quoted.
        printf -v quoted_transcript '%q' "$transcript_literal"
        printf -v quoted_model '%q' "$model_literal"
        assert_json 'if(!index(val(at(r,".hookSpecificOutput.additionalContext")),a(1) " " a(2))) exit 1' "$quoted_transcript" "$quoted_model"
    fi
    case_ "$host absent model and transcript remain unrecorded"
    run 0 '{}' "$hook"
    assert_json 'if(!index(val(at(r,".hookSpecificOutput.additionalContext")),"unrecorded")) exit 1'
done
# Codex resolves turn_context records and checks all registered artifact headers.
write codex.jsonl '{"type":"turn_context","payload":{"model":"gpt-old"}}
{"type":"assistant","message":{"model":"ignored"}}
{"type":"turn_context","payload":{"model":"gpt-current"}}'
hook_path codex star_model_id
case_ 'Codex live turn_context overrides stale session model'
run 0 '' "$hook" --resolve "$project/codex.jsonl" gpt-old
assert_equal gpt-current
case_ 'Codex preserves matching session suffix'
run 0 '' "$hook" --resolve "$project/codex.jsonl" 'gpt-current[large]'
assert_equal 'gpt-current[large]'
for shape in yaml html markdown; do
    case "$shape" in
        yaml) text='---
model_id: gpt-current
---' ;;
        html) text='<!-- model_id: gpt-current -->' ;;
        markdown) text='- **model_id**: `gpt-current`' ;;
    esac
    write artifact "$text"
    case_ "Codex verifies $shape model metadata"
    run 0 '' "$hook" --check "$project/artifact" "$project/codex.jsonl" gpt-old
    assert_equal ''
done
for template in code_review_template.md code_review_template_zh.md; do
    sed 's/model_id: <[^>]*>/model_id: gpt-current/' \
        "$repo/.agents/skills/star-code-reviewer/assets/$template" > "$project/artifact"
    case_ "Codex verifies rendered review template $template"
    run 0 '' "$hook" --check "$project/artifact" "$project/codex.jsonl" gpt-old
    assert_equal ''
done
write artifact '---
model_id: gpt-current[1m]
---'
case_ 'Codex --check preserves matching session suffix'
run 0 '' "$hook" --check "$project/artifact" "$project/codex.jsonl" 'gpt-current[1m]'
assert_equal ''
write artifact '# Release

<!-- 由 star-code-release 生成（model_id: gpt-current）。 -->'
case_ 'Codex --check reads CJK HTML provenance comment below line 1'
run 0 '' "$hook" --check "$project/artifact" "$project/codex.jsonl" gpt-old
assert_equal ''
case_ 'Codex rejects mismatched model metadata'
write artifact 'model_id: gpt-old'
run 1 '' "$hook" --check "$project/artifact" "$project/codex.jsonl" gpt-old
assertions=$((assertions + 1))
grep -q 'model_id mismatch' "$sandbox/stderr" || fail 'missing mismatch diagnostic'
case_ 'Codex missing transcript uses session model'
run 0 '' "$hook" --resolve "$project/absent" gpt-fallback
assert_equal gpt-fallback
# Qwen's assistant model is top-level, unlike Claude's nested field.
write qwen.jsonl '{"type":"assistant","model":"qwen-old"}
{"type":"user","model":"ignored"}
{"type":"assistant","model":"qwen-current"}'
hook_path qwen star_model_id
case_ 'Qwen uses last assistant model'
run 0 '' "$hook" --resolve "$project/qwen.jsonl" qwen-start
assert_equal qwen-current
case_ 'Qwen missing transcript uses session fallback'
run 0 '' "$hook" --resolve "$project/absent" qwen-fallback
assert_equal qwen-fallback
# DSH accepts both route shapes and skips non-JSON packed/tail records.
write dsh.jsonl '{"type":"request/context","data":{"provider":"old","model":"old"}}
packed non-json chunk
{"type":"request/header","data":{"header":{"config":{"provider":"deepseek","model":"deepseek-new"}}}}
partial tail'
hook_path dsh star_model_id
case_ 'DSH last route handles header shape and invalid lines'
run 0 '' "$hook" --resolve "$project/dsh.jsonl"
assert_equal deepseek/deepseek-new
case_ 'DSH resolves environment-provided session path'
export DSH_SESSION_JSONL=$project/dsh.jsonl
run 0 '' "$hook" --resolve
assert_equal deepseek/deepseek-new
unset DSH_SESSION_JSONL
case_ 'DSH context route without provider uses model verbatim'
write dsh.jsonl '{"type":"request/context","data":{"model":"direct-model"}}'
run 0 '' "$hook" --resolve "$project/dsh.jsonl"
assert_equal direct-model
case_ 'DSH missing session path yields no invented model'
run 0 '' "$hook" --resolve "$project/absent"
assert_equal ''
# Cursor uses its own lower-case output envelope and prefers model_id.
hook_path cursor star_model_id
case_ 'Cursor model_id takes precedence'
run 0 '{"model_id":"cursor-exact","model":"cursor-generic"}' "$hook"
assert_json 'if(!index(val(at(r,".additional_context")),"cursor-exact") || index(val(at(r,".additional_context")),"cursor-generic")) exit 1'
case_ 'Cursor falls back to model'
run 0 '{"model_id":null,"model":"cursor-fallback"}' "$hook"
assert_json 'if(!index(val(at(r,".additional_context")),"cursor-fallback")) exit 1'
case_ 'Cursor empty model_id falls back to model'
run 0 '{"model_id":"","model":"cursor-fallback"}' "$hook"
assert_json 'if(!index(val(at(r,".additional_context")),"cursor-fallback")) exit 1'
case_ 'Cursor missing model remains unrecorded'
run 0 '{}' "$hook"
assert_json 'if(!index(val(at(r,".additional_context")),"unrecorded")) exit 1'
# Kimi reads only a disposable KIMI_CODE_HOME and places dedup markers in TMPDIR.
printf '%s\n' 'default_model = "kimi-test-model" # fixture' > "$KIMI_CODE_HOME/config.toml"
hook_path kimi-code star_model_id
case_ 'Kimi configured model injects plain provenance'
run 0 '{"session_id":"model-session"}' "$hook"
assert_contains 'configured default model kimi-test-model'
case_ 'Kimi model injection deduplicates the session'
run 0 '{"session_id":"model-session"}' "$hook"
assert_equal ''
case_ 'Kimi missing session id still injects on repeated calls'
run 0 '{}' "$hook"
assert_contains kimi-test-model
run 0 '{}' "$hook"
assert_contains kimi-test-model
printf '[secondary_model]\r\ndefault_model = "kimi-bleed"\r\n' > "$KIMI_CODE_HOME/config.toml"
case_ 'Kimi ignores default_model under a nested TOML table'
run 0 '{"session_id":"table-only"}' "$hook"
assert_contains 'no Kimi default model'
printf "default_model = 'kimi-single' # note\r\n[secondary_model]\r\ndefault_model = 'kimi-other'\r\n" > "$KIMI_CODE_HOME/config.toml"
case_ 'Kimi reads single-quoted CRLF top-level default_model'
run 0 '{"session_id":"single-quoted"}' "$hook"
assert_contains 'configured default model kimi-single'
case_ 'Kimi absent test config remains unrecorded'
mv "$KIMI_CODE_HOME/config.toml" "$KIMI_CODE_HOME/config.saved"
run 0 '{"session_id":"missing-config"}' "$hook"
assert_contains 'no Kimi default model'
# Pi takes an argument and returns plain text.
hook_path pi star_model_id
case_ 'Pi preserves runtime model text'
run 0 '' "$hook" "$model_literal"
assert_contains "$model_literal"
case_ 'Pi missing model remains unrecorded'
run 0 '' "$hook"
assert_contains unrecorded
# All nine memory copies derive the fixture project root from their own paths.
for host in $hosts; do
    hook_path "$host" star_memory
    case_ "$host empty memory is silent"
    run 0 '{}' "$hook"
    assert_equal ''
done
summary='Use "quoted" paths and \ separators; $(touch payload-executed) stays text.'
write .star/memory/new.md "---
type: decision
scope: project
verified: 2099-01-01
summary: $summary
---
Owned body."
write .star/memory/old.md '---
type: env
scope: machine:test
verified: 2000-01-01
summary: Old environment
---'
write .star/memory/local/local.md '---
type: pitfall
scope: machine:test
verified: 2098-01-01
---
Fallback body sentence.'
printf '%s\r\n' '---' 'type: decision' 'scope: project' 'verified: 2099-01-02' 'summary: CRLF memory note.' '---' 'Body.' > "$project/.star/memory/crlf.md"
write .star/memory/nofm.md 'Plain heading
---
type: decision
scope: project
verified: 2099-01-03
summary: Must not parse.
---'
write .star/memory/leading-rule.md '---
type: insight
scope: project
verified: 2099-01-04
---
---
After horizontal rule.'
index=''
for host in $hosts; do
    hook_path "$host" star_memory
    case_ "$host lists shared and local memory with stale flags and leading-rule consistency"
    run 0 '' "$hook" --list
    assert_contains 'Shared (.star/memory/):'
    assert_contains 'Machine-local (.star/memory/local/):'
    assert_contains "$summary"
    assert_contains 'Fallback body sentence.'
    assert_contains 'CRLF memory note.'
    assert_contains '[leading-rule](leading-rule.md) — ---'
    assert_not_contains 'Must not parse.'
    assert_not_contains 'nofm.md'
    assert_contains '[stale: verify before relying on it]'
    if [ -z "$index" ]; then index=$data; else assert_equal "$index"; fi
    case_ "$host injects memory in its native output format"
    run 0 '{"session_id":"memory-session"}' "$hook"
    case "$host" in
        cursor) assert_json 'if(!index(val(at(r,".additional_context")),a(1))) exit 1' "$summary" ;;
        agy) assert_json 'if(!index(val(at(r,".injectSteps[0].systemMessage.systemMessage")),a(1))) exit 1' "$summary" ;;
        kimi-code|pi) assert_contains "$summary" ;;
        *) assert_json 'if(!(equal(at(r,".hookSpecificOutput.hookEventName"),parse("\"SessionStart\"")))) exit 1; if(!index(val(at(r,".hookSpecificOutput.additionalContext")),a(1))) exit 1' "$summary" ;;
    esac
done
export event=WRONG
for host in codex dsh qwen; do
    for hook_name in star_model_id star_memory; do
        hook_path "$host" "$hook_name"
        case_ "$host $hook_name ignores inherited event env var"
        run 0 '{}' "$hook"
        assert_json 'if(!(equal(at(r,".hookSpecificOutput.hookEventName"),parse("\"SessionStart\"")))) exit 1'
    done
done
unset event
hook_path claude star_memory
case_ 'Claude delegate receives memory with SubagentStart event'
run 0 '{}' "$hook" --subagent
assert_json 'if(!(equal(at(r,".hookSpecificOutput.hookEventName"),parse("\"SubagentStart\"")))) exit 1'
hook_path kimi-code star_memory
case_ 'Kimi memory deduplicates its session'
run 0 '{"session_id":"memory-session"}' "$hook"
assert_equal ''
# Invoke the sourced level helper through a fixed, test-owned wrapper; payload
# data is passed as arguments, never interpolated into shell program text.
cat > "$sandbox/level.sh" <<'LEVEL'
#!/usr/bin/env bash
. "$1"
star_involve_level "$2" "$3"
LEVEL
write .env 'INVOLVE=high'
level_helper=$project/.claude/hooks/star_involve_level.sh
level_payload=$(star_json_object transcript_path "$project/involve.jsonl")
case_ 'Involve defaults to project environment'
run 0 '' "$sandbox/level.sh" "$level_helper" '{}' "$project"
assert_equal high
write involve.jsonl '{"type":"user","message":{"content":"<command-name>/star-auto</command-name><command-args>plan involve=low</command-args>"}}
{"type":"user","message":{"content":"Discussion about involve=high"}}
{"type":"user","isSidechain":true,"message":{"content":"<command-name>/star-auto</command-name><command-args>plan involve=high</command-args>"}}'
case_ 'Involve uses typed STAR token and ignores discussion and sidechain'
run 0 '' "$sandbox/level.sh" "$level_helper" "$level_payload" "$project"
assert_equal low
printf '%s\n' '{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Skill","input":{"skill":"star-flow-status","args":""}}]}}' >> "$project/involve.jsonl"
case_ 'Involve tokenless Skill does not reset user level'
run 0 '' "$sandbox/level.sh" "$level_helper" "$level_payload" "$project"
assert_equal low
printf '%s\n' '{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Skill","input":{"skill":"star-plan-executor","args":"plan involve=medium"}}]}}' >> "$project/involve.jsonl"
case_ 'Involve follows forwarded Skill token'
run 0 '' "$sandbox/level.sh" "$level_helper" "$level_payload" "$project"
assert_equal medium
printf '%s\n' '{"type":"user","message":{"content":"<command-name>/star-flow-status</command-name><command-args></command-args>"}}' >> "$project/involve.jsonl"
case_ 'Involve next typed STAR command without token restores environment'
run 0 '' "$sandbox/level.sh" "$level_helper" "$level_payload" "$project"
assert_equal high
write involve.jsonl '{"type":"user","message":{"content":"<command-name>/star-auto</command-name><command-args>plan involve=low stop=echo involve=high more</command-args>"}}'
case_ 'Involve ignores level-looking words inside stop command'
run 0 '' "$sandbox/level.sh" "$level_helper" "$level_payload" "$project"
assert_equal low
write involve.jsonl '{"type":"user","message":{"content":"<command-name>/star-auto</command-name><command-args>plan involve=low1</command-args>"}}'
case_ 'Involve rejects lookalike token involve=low1'
run 0 '' "$sandbox/level.sh" "$level_helper" "$level_payload" "$project"
assert_equal high
write involve.jsonl '{"type":"user","message":{"content":"<command-name>/star-auto</command-name><command-args>plan multistop=x involve=low rest</command-args>"}}'
case_ 'Involve does not treat multistop= as stop='
run 0 '' "$sandbox/level.sh" "$level_helper" "$level_payload" "$project"
assert_equal low
# Edit gates allow only the registered ordinary-file shapes at low involvement.
write .env 'INVOLVE=low'
for host in claude qwen; do
    hook_path "$host" star_involve_gate
    case_ "$host edit gate allows ordinary project file"
    payload=$(star_json_new 'r=object(); x=object(); put(x,a(1),string(a(2))); put(r,"tool_input",x); print json(r)' "file_path" "$project/src/quoted file.txt")
    run 0 "$payload" "$hook"
    assert_json 'if(!(equal(at(r,".hookSpecificOutput.permissionDecision"),parse("\"allow\"")))) exit 1'
    for edited in "$project/.env" "$project//.env" "$project/src/../outside" "$sandbox/outside" \
        "${project}--wt/../outside/a.txt" "${project}--wt/.hidden/a.txt"; do
        case_ "$host edit gate leaves protected or outside path undecided"
        payload=$(star_json_new 'r=object(); x=object(); put(x,a(1),string(a(2))); put(r,"tool_input",x); print json(r)' "file_path" "$edited")
        run 0 "$payload" "$hook"
        assert_equal ''
    done
done
hook_path codex star_involve_gate
case_ 'Codex patch gate allows ordinary multiline patch'
patch='*** Begin Patch
*** Update File: src/example.sh
@@
-old
+new
*** End Patch'
payload=$(star_json_new 'r=object(); x=object(); put(x,a(1),string(a(2))); put(r,"tool_input",x); print json(r)' "command" "$patch")
run 0 "$payload" "$hook"
assert_json 'if(!(equal(at(r,".hookSpecificOutput.hookEventName"),parse("\"PermissionRequest\"")) && equal(at(r,".hookSpecificOutput.decision.behavior"),parse("\"allow\"")))) exit 1'
for patch in '*** Delete File: src/example.sh' '*** Update File: .env' '*** Update File: src/../../outside' \
    "*** Update File: ${project}//.env" "*** Update File: ${project}--wt/../outside/a.txt" \
    "*** Update File: ../${project##*/}--wt/../outside/a.txt"; do
    case_ 'Codex patch gate leaves deletion or protected paths undecided'
    payload=$(star_json_new 'r=object(); x=object(); put(x,a(1),string(a(2))); put(r,"tool_input",x); print json(r)' "command" "$patch")
    run 0 "$payload" "$hook"
    assert_equal ''
done
hook_path agy star_model_id
write agy.jsonl '{"step_index":0,"type":"USER_INPUT","content":"hi"}
{"step_index":1,"type":"PLANNER_RESPONSE","model":"gemini-4-old"}
{"step_index":2,"type":"PLANNER_RESPONSE","model":"gemini-4-live"}
{"step_index":3,"type":"PLANNER_RESPONSE","model":"auto"}'
case_ 'Antigravity --resolve reads the latest concrete PLANNER_RESPONSE model'
run 0 '' "$hook" --resolve "$project/agy.jsonl" gemini-4-old
assert_equal gemini-4-live
case_ 'Antigravity --resolve recovers concrete model when session started as auto'
run 0 '' "$hook" --resolve "$project/agy.jsonl" auto
assert_equal gemini-4-live
case_ 'Antigravity --resolve falls back to concrete session model when transcript is unreadable'
run 0 '' "$hook" --resolve "$project/absent" gemini-4-fallback
assert_equal gemini-4-fallback
case_ 'Antigravity --resolve stays empty for auto fallback when transcript is unreadable'
run 0 '' "$hook" --resolve "$project/absent" auto
assert_equal ''
case_ 'Antigravity SessionStart with transcriptPath injects shell-quoted --resolve command'
payload=$(star_json_object modelName "$model_literal" transcriptPath "$transcript_literal")
run 0 "$payload" "$hook"
printf -v quoted_transcript '%q' "$transcript_literal"
printf -v quoted_model '%q' "$model_literal"
assert_json 'if(!index(val(at(r,".injectSteps[0].systemMessage.systemMessage")),a(1) " " a(2))) exit 1' "$quoted_transcript" "$quoted_model"
case_ 'Antigravity SessionStart with auto modelName and transcriptPath still injects --resolve'
payload=$(star_json_object modelName auto transcriptPath "$project/agy.jsonl")
run 0 "$payload" "$hook"
assert_json 'if(!index(val(at(r,".injectSteps[0].systemMessage.systemMessage")),"--resolve")) exit 1; if(index(val(at(r,".injectSteps[0].systemMessage.systemMessage"))," auto ")) exit 1'
case_ 'Antigravity SessionStart injects concrete modelName via injectSteps when no transcriptPath'
run 0 '{"modelName":"gemini-4-hydrogen"}' "$hook"
assert_json 'if(type(at(r,".injectSteps[0].systemMessage.systemMessage"))!="string" || !index(val(at(r,".injectSteps[0].systemMessage.systemMessage")),"gemini-4-hydrogen")) exit 1'
case_ 'Antigravity SessionStart treats auto modelName without transcriptPath as unrecorded fallback'
run 0 '{"modelName":"auto"}' "$hook"
assert_json 'if(!index(val(at(r,".injectSteps[0].systemMessage.systemMessage")),"unrecorded")) exit 1'
case_ 'Antigravity payload extraction and JSON encoding without transcriptPath'
payload=$(star_json_object modelName "$model_literal")
run 0 "$payload" "$hook"
assert_json 'if(!index(val(at(r,".injectSteps[0].systemMessage.systemMessage")),a(1))) exit 1' "$model_literal"
case_ 'Antigravity SessionStart without modelName stays unrecorded'
run 0 '{}' "$hook"
assert_json 'if(!index(val(at(r,".injectSteps[0].systemMessage.systemMessage")),"unrecorded")) exit 1'
hook_path agy star_involve_gate
for arg_key in Path TargetFile; do
    case_ "Antigravity involve gate auto-approves a run worktree file via $arg_key"
    payload=$(star_json_new 'r=object(); tc=object(); args=object(); put(args,a(1),string(a(2))); put(tc,"args",args); put(r,"toolCall",tc); print json(r)' "$arg_key" "${project}--wt/run1/src/example.sh")
    run 0 "$payload" "$hook"
    assert_json 'if(!(equal(at(r,".decision"),parse("\"auto_approve\"")))) exit 1'
    case_ "Antigravity involve gate leaves a worktree dot-directory undecided via $arg_key"
    payload=$(star_json_new 'r=object(); tc=object(); args=object(); put(args,a(1),string(a(2))); put(tc,"args",args); put(r,"toolCall",tc); print json(r)' "$arg_key" "${project}--wt/run1/.env")
    run 0 "$payload" "$hook"
    assert_equal ''
done
for tool in write_file edit_file; do
    case_ "Antigravity involve gate auto-approves CLI $tool on a project file at INVOLVE=low"
    payload=$(star_json_new 'r=object(); tc=object(); args=object(); put(args,"Path",string(a(1))); put(tc,"name",string(a(2))); put(tc,"args",args); put(r,"toolCall",tc); print json(r)' "$project/src/quoted file.txt" "$tool")
    run 0 "$payload" "$hook"
    assert_json 'if(!(equal(at(r,".decision"),parse("\"auto_approve\"")))) exit 1'
done
for tool in write_to_file replace_file_content multi_replace_file_content; do
    case_ "Antigravity involve gate auto-approves IDE $tool on a project file at INVOLVE=low"
    payload=$(star_json_new 'r=object(); tc=object(); args=object(); put(args,"TargetFile",string(a(1))); put(tc,"name",string(a(2))); put(tc,"args",args); put(r,"toolCall",tc); print json(r)' "$project/src/quoted file.txt" "$tool")
    run 0 "$payload" "$hook"
    assert_json 'if(!(equal(at(r,".decision"),parse("\"auto_approve\"")))) exit 1'
done
for arg_key in Path TargetFile; do
    for edited in "$project/.env" "$project//.env" "$project/src/../outside" "$sandbox/outside" \
        "${project}--wt/../outside/a.txt" "${project}--wt/.hidden/a.txt"; do
        case_ "Antigravity involve gate leaves protected or outside path undecided via $arg_key"
        payload=$(star_json_new 'r=object(); tc=object(); args=object(); put(args,a(1),string(a(2))); put(tc,"args",args); put(r,"toolCall",tc); print json(r)' "$arg_key" "$edited")
        run 0 "$payload" "$hook"
        assert_equal ''
    done
done
case_ 'Antigravity hooks.json registers both CLI and IDE file tools'
assertions=$((assertions + 1))
grep -qF '"matcher": "write_file|edit_file|write_to_file|replace_file_content|multi_replace_file_content"' "$repo/.agents/hooks.json" || fail 'agy involve gate matcher'
# Antigravity involve gate resolves the latest /star* invocation's involve=
# token from transcriptPath, falling back to INVOLVE in .env.
write .env 'INVOLVE=medium'
write agy-involve-low.jsonl '{"type":"USER_INPUT","content":"<USER_REQUEST>\n/star-plan-executor 00 involve=low\n</USER_REQUEST>\n<ADDITIONAL_METADATA>x</ADDITIONAL_METADATA>"}'
case_ 'Antigravity involve gate honors per-invocation involve=low over INVOLVE=medium in .env'
payload=$(star_json_new 'r=object(); tc=object(); args=object(); put(args,"Path",string(a(1))); put(tc,"args",args); put(r,"toolCall",tc); put(r,"transcriptPath",string(a(2))); print json(r)' "$project/src/example.sh" "$project/agy-involve-low.jsonl")
run 0 "$payload" "$hook"
assert_json 'if(!(equal(at(r,".decision"),parse("\"auto_approve\"")))) exit 1'
write agy-involve-stop.jsonl '{"type":"USER_INPUT","content":"<USER_REQUEST>\n/star-auto finish plan 00 stop=never run involve=low jobs\n</USER_REQUEST>"}'
case_ 'Antigravity involve gate ignores involve=low inside stop= text'
payload=$(star_json_new 'r=object(); tc=object(); args=object(); put(args,"Path",string(a(1))); put(tc,"args",args); put(r,"toolCall",tc); put(r,"transcriptPath",string(a(2))); print json(r)' "$project/src/example.sh" "$project/agy-involve-stop.jsonl")
run 0 "$payload" "$hook"
assert_equal ''
write agy-involve-low1.jsonl '{"type":"USER_INPUT","content":"<USER_REQUEST>\n/star-auto plan involve=low1\n</USER_REQUEST>"}'
case_ 'Antigravity involve gate ignores lookalike involve=low1'
payload=$(star_json_new 'r=object(); tc=object(); args=object(); put(args,"Path",string(a(1))); put(tc,"args",args); put(r,"toolCall",tc); put(r,"transcriptPath",string(a(2))); print json(r)' "$project/src/example.sh" "$project/agy-involve-low1.jsonl")
run 0 "$payload" "$hook"
assert_equal ''
write agy-involve-multistop.jsonl '{"type":"USER_INPUT","content":"<USER_REQUEST>\n/star-auto plan multistop=x involve=low rest\n</USER_REQUEST>"}'
case_ 'Antigravity involve gate does not treat multistop= as stop='
payload=$(star_json_new 'r=object(); tc=object(); args=object(); put(args,"Path",string(a(1))); put(tc,"args",args); put(r,"toolCall",tc); put(r,"transcriptPath",string(a(2))); print json(r)' "$project/src/example.sh" "$project/agy-involve-multistop.jsonl")
run 0 "$payload" "$hook"
assert_json 'if(!(equal(at(r,".decision"),parse("\"auto_approve\"")))) exit 1'
write agy-involve-chat.jsonl '{"type":"USER_INPUT","content":"<USER_REQUEST>\nplease explain /star-auto involve=low\n</USER_REQUEST>"}'
case_ 'Antigravity involve gate ignores non-leading /star mention in plain chat'
payload=$(star_json_new 'r=object(); tc=object(); args=object(); put(args,"Path",string(a(1))); put(tc,"args",args); put(r,"toolCall",tc); put(r,"transcriptPath",string(a(2))); print json(r)' "$project/src/example.sh" "$project/agy-involve-chat.jsonl")
run 0 "$payload" "$hook"
assert_equal ''
write agy-involve-reset.jsonl '{"type":"USER_INPUT","content":"<USER_REQUEST>\n/star-plan-executor 00 involve=low\n</USER_REQUEST>"}
{"type":"USER_INPUT","content":"<USER_REQUEST>\n/star-plan-executor 00\n</USER_REQUEST>"}'
case_ 'Antigravity involve gate falls back to .env after a later bare /star command'
payload=$(star_json_new 'r=object(); tc=object(); args=object(); put(args,"Path",string(a(1))); put(tc,"args",args); put(r,"toolCall",tc); put(r,"transcriptPath",string(a(2))); print json(r)' "$project/src/example.sh" "$project/agy-involve-reset.jsonl")
run 0 "$payload" "$hook"
assert_equal ''
write .env 'INVOLVE=low'
write agy-involve-high.jsonl '{"type":"USER_INPUT","content":"<USER_REQUEST>\n/star-plan-executor 00 involve=high\n</USER_REQUEST>"}'
case_ 'Antigravity involve gate honors per-invocation involve=high over INVOLVE=low in .env'
payload=$(star_json_new 'r=object(); tc=object(); args=object(); put(args,"Path",string(a(1))); put(tc,"args",args); put(r,"toolCall",tc); put(r,"transcriptPath",string(a(2))); print json(r)' "$project/src/example.sh" "$project/agy-involve-high.jsonl")
run 0 "$payload" "$hook"
assert_equal ''
# Devin reports no model field in its SessionStart payload; the hook tolerates a
# `model` if a future event carries one, and stays unrecorded until then.
hook_path devin star_model_id
case_ 'Devin SessionStart without model stays unrecorded'
run 0 '{"source":"startup","session_id":"devin-s1"}' "$hook"
assert_json 'if(!(equal(at(r,".hookSpecificOutput.hookEventName"),parse("\"SessionStart\"")) && index(val(at(r,".hookSpecificOutput.additionalContext")),"unrecorded"))) exit 1'
case_ 'Devin SessionStart injects a model field it happens to carry'
run 0 '{"model":"swe-2"}' "$hook"
assert_json 'if(!index(val(at(r,".hookSpecificOutput.additionalContext")),a(1))) exit 1' "swe-2"
hook_path devin star_involve_gate
case_ 'Devin involve gate approves an ordinary project file'
payload=$(star_json_new 'r=object(); x=object(); put(x,a(1),string(a(2))); put(r,"tool_input",x); print json(r)' "file_path" "$project/src/quoted file.txt")
run 0 "$payload" "$hook"
assert_json 'if(!(equal(at(r,".decision"),parse("\"approve\"")))) exit 1'
for edited in "$project/.env" "$project//.env" "$project/src/../outside" "$sandbox/outside" \
    "${project}--wt/../outside/a.txt" "${project}--wt/.hidden/a.txt"; do
    case_ 'Devin involve gate leaves protected or outside path undecided'
    payload=$(star_json_new 'r=object(); x=object(); put(x,a(1),string(a(2))); put(r,"tool_input",x); print json(r)' "file_path" "$edited")
    run 0 "$payload" "$hook"
    assert_equal ''
done
hook_path devin star_bash_gate
heredoc_plain='cat <<EOF
rm -rf build
EOF'
for command_text in 'rg --files src' 'cp --reflink=auto a b' "$heredoc_plain"; do
    case_ "Devin shell gate approves ordinary command at INVOLVE=low: $command_text"
    payload=$(star_json_new 'r=object(); x=object(); put(x,a(1),string(a(2))); put(r,"tool_input",x); print json(r)' "command" "$command_text")
    run 0 "$payload" "$hook"
    assert_json 'if(!(equal(at(r,".decision"),parse("\"approve\"")))) exit 1'
done
heredoc_bash='bash <<EOF
rm -rf build
EOF'
heredoc_pipe_sh='cat <<EOF | sh
rm -rf build
EOF'
for command_text in 'rm -rf build' 'git push origin main' 'sudo make install' \
    'bash -c "find . -delete"' 'bash -c "mv a b --force"' "$heredoc_bash" "$heredoc_pipe_sh"; do
    case_ "Devin shell gate leaves destructive or privileged command undecided: $command_text"
    payload=$(star_json_new 'r=object(); x=object(); put(x,a(1),string(a(2))); put(r,"tool_input",x); print json(r)' "command" "$command_text")
    run 0 "$payload" "$hook"
    assert_equal ''
done
# Both Devin gates take low only as the exact literal: a lookalike value, or a
# later malformed line overriding an earlier low, stays undecided.
for env_lines in 'INVOLVE=low1' 'INVOLVE=low!' 'INVOLVE=low
INVOLVE=medium' 'INVOLVE=low
INVOLVE="unterminated'; do
    write .env "$env_lines"
    for gate in star_involve_gate star_bash_gate; do
        hook_path devin "$gate"
        case_ "Devin $gate stays undecided on malformed INVOLVE: ${env_lines//$'\n'/ ; }"
        if [ "$gate" = star_involve_gate ]; then
            payload=$(star_json_new 'r=object(); x=object(); put(x,a(1),string(a(2))); put(r,"tool_input",x); print json(r)' "file_path" "$project/src/quoted file.txt")
        else
            payload=$(star_json_new 'r=object(); x=object(); put(x,a(1),string(a(2))); put(r,"tool_input",x); print json(r)' "command" "rg --files src")
        fi
        run 0 "$payload" "$hook"
        assert_equal ''
    done
done
# The other edit gates read .env's INVOLVE the same exact way: a lookalike such
# as low1 is no level, while an exported quoted low with a comment still is.
other_gate() { # $1 = host
    hook_path "$1" star_involve_gate
    case "$1" in
        agy) payload=$(star_json_new 'r=object(); tc=object(); args=object(); put(args,"Path",string(a(1))); put(tc,"name",string("write_file")); put(tc,"args",args); put(r,"toolCall",tc); print json(r)' "$project/src/quoted file.txt") ;;
        codex) payload=$(star_json_new 'r=object(); x=object(); put(x,a(1),string(a(2))); put(r,"tool_input",x); print json(r)' "command" '*** Begin Patch
*** Update File: src/example.sh
@@
-old
+new
*** End Patch') ;;
        *) payload=$(star_json_new 'r=object(); x=object(); put(x,a(1),string(a(2))); put(r,"tool_input",x); print json(r)' "file_path" "$project/src/quoted file.txt") ;;
    esac
    run 0 "$payload" "$hook"
}
for host in claude codex qwen agy; do
    write .env 'INVOLVE=low1'
    case_ "$host edit gate sets no level from a lookalike INVOLVE=low1"
    other_gate "$host"
    assert_equal ''
    write .env '  export INVOLVE="low" # comment'
    case_ "$host edit gate accepts an exported quoted low with a comment"
    other_gate "$host"
    assert_contains 'low'
done
# Quoting, export, indentation, a trailing comment and CRLF still count as low.
write .env '  export INVOLVE="low" # comment'
hook_path devin star_involve_gate
case_ 'Devin involve gate accepts an exported quoted low with a comment'
payload=$(star_json_new 'r=object(); x=object(); put(x,a(1),string(a(2))); put(r,"tool_input",x); print json(r)' "file_path" "$project/src/quoted file.txt")
run 0 "$payload" "$hook"
assert_json 'if(!(equal(at(r,".decision"),parse("\"approve\"")))) exit 1'
hook_path devin star_bash_gate
case_ 'Devin shell gate accepts an exported quoted low with a comment'
payload=$(star_json_new 'r=object(); x=object(); put(x,a(1),string(a(2))); put(r,"tool_input",x); print json(r)' "command" "rg --files src")
run 0 "$payload" "$hook"
assert_json 'if(!(equal(at(r,".decision"),parse("\"approve\"")))) exit 1'
printf 'INVOLVE=low\r\n' > "$project/.env"
hook_path devin star_involve_gate
case_ 'Devin involve gate accepts a CRLF low'
payload=$(star_json_new 'r=object(); x=object(); put(x,a(1),string(a(2))); put(r,"tool_input",x); print json(r)' "file_path" "$project/src/quoted file.txt")
run 0 "$payload" "$hook"
assert_json 'if(!(equal(at(r,".decision"),parse("\"approve\"")))) exit 1'
# The run's own involve= token outranks .env (conventions §7.7): the recorder keeps
# the last typed STAR command's token per session, and both gates read it first.
devin_record() { # $1 = session_id, $2 = typed prompt
    hook_path devin star_involve_record
    payload=$(star_json_new 'r=object(); put(r,"hook_event_name",string("UserPromptSubmit")); put(r,"session_id",string(a(1))); put(r,"prompt",string(a(2))); print json(r)' "$1" "$2")
    run 0 "$payload" "$hook"
    assert_equal ''
}
devin_gate() { # $1 = gate, $2 = session_id
    hook_path devin "$1"
    if [ "$1" = star_involve_gate ]; then
        payload=$(star_json_new 'r=object(); x=object(); put(x,"file_path",string(a(1))); put(r,"tool_input",x); put(r,"session_id",string(a(2))); print json(r)' "$project/src/a.txt" "$2")
    else
        payload=$(star_json_new 'r=object(); x=object(); put(x,"command",string(a(1))); put(r,"tool_input",x); put(r,"session_id",string(a(2))); print json(r)' "rg --files src" "$2")
    fi
    run 0 "$payload" "$hook"
}
write .env 'INVOLVE=low'
case_ 'Devin recorder keeps involve=high from a typed STAR command'
devin_record dv-high '/star-plan-executor 03 involve=high'
for gate in star_involve_gate star_bash_gate; do
    case_ "Devin $gate keeps its prompt under involve=high although .env says low"
    devin_gate "$gate" dv-high
    assert_equal ''
    case_ "Devin $gate in another session still reads .env's low"
    devin_gate "$gate" dv-other
    assert_json 'if(!(equal(at(r,".decision"),parse("\"approve\"")))) exit 1'
done
case_ 'Devin recorder ignores a prompt that is not a STAR command'
devin_record dv-high 'thanks, carry on involve=low'
devin_gate star_involve_gate dv-high
assert_equal ''
case_ 'Devin recorder ignores a lookalike command such as /start'
devin_record dv-start '/start something involve=high'
devin_gate star_involve_gate dv-start
assert_json 'if(!(equal(at(r,".decision"),parse("\"approve\"")))) exit 1'
case_ 'Devin STAR command without a token hands the level back to .env'
devin_record dv-high '/star-flow-status'
devin_gate star_involve_gate dv-high
assert_json 'if(!(equal(at(r,".decision"),parse("\"approve\"")))) exit 1'
write .env 'INVOLVE=medium'
case_ 'Devin involve=low on the typed command approves under .env medium'
devin_record dv-low '/star-auto finish leaf 03 stop=any paid API call involve=low'
devin_gate star_involve_gate dv-low
assert_json 'if(!(equal(at(r,".decision"),parse("\"approve\"")))) exit 1'
case_ 'Devin token before stop= still counts, one after it is the stop line text'
devin_record dv-stop '/star-auto goal involve=low stop=ask before involve=high runs'
devin_gate star_involve_gate dv-stop
assert_json 'if(!(equal(at(r,".decision"),parse("\"approve\"")))) exit 1'
case_ 'Devin recorder ignores lookalike involve=low1'
devin_record dv-low1 '/star-auto goal involve=low1'
devin_gate star_involve_gate dv-low1
assert_equal ''
case_ 'Devin recorder does not treat multistop= as stop='
devin_record dv-mstop '/star-auto goal multistop=x involve=low rest'
devin_gate star_involve_gate dv-mstop
assert_json 'if(!(equal(at(r,".decision"),parse("\"approve\"")))) exit 1'
write .env 'INVOLVE=low'
case_ 'Devin hooks.v1.json registers the involve recorder on UserPromptSubmit'
assertions=$((assertions + 1))
star_json_eval 'x=at(r,"UserPromptSubmit.0.hooks.0.command"); if(!index(val(x),".devin/hooks/star_involve_record.sh")) exit 1' < "$repo/.devin/hooks.v1.json" >/dev/null || fail 'devin recorder registration'
case_ 'Devin hooks.v1.json registers its own hook copies on the documented matchers'
assertions=$((assertions + 1))
grep -qF '"matcher": "^exec$"' "$repo/.devin/hooks.v1.json" || fail 'devin exec matcher is not anchored'
assertions=$((assertions + 1))
grep -qF '"matcher": "^(edit|write|notebook_edit)$"' "$repo/.devin/hooks.v1.json" || fail 'devin edit matcher is not anchored'
assertions=$((assertions + 1))
grep -qF '.devin/hooks/star_commit_guard.sh' "$repo/.devin/hooks.v1.json" || fail 'devin guard registration'
hook_path claude star_bash_gate
for command_text in 'rg --files src' 'cp --reflink=auto a b' "$heredoc_plain"; do
    case_ "Claude shell gate allows ordinary command: $command_text"
    payload=$(star_json_new 'r=object(); x=object(); put(x,a(1),string(a(2))); put(r,"tool_input",x); print json(r)' "command" "$command_text")
    run 0 "$payload" "$hook"
    assert_json 'if(!(equal(at(r,".hookSpecificOutput.permissionDecision"),parse("\"allow\"")))) exit 1'
done
heredoc_in_quotes='echo "use cat <<EOF for that"
rm -rf wkdrs/old'
for command_text in 'rm old-file' 'git push origin main' 'sudo make install' 'find . -delete' \
    'if true; then git push origin main; fi' '{ rm -rf build; }' 'for f in a b; do rm -f "$f"; done' \
    'if rm -rf build; then echo ok; fi' '! rm -rf build' "$heredoc_in_quotes" \
    'bash -c "find . -delete"' 'bash -c "mv a b --force"' "$heredoc_bash" "$heredoc_pipe_sh"; do
    case_ "Claude shell gate leaves destructive or privileged command undecided: $command_text"
    payload=$(star_json_new 'r=object(); x=object(); put(x,a(1),string(a(2))); put(r,"tool_input",x); print json(r)' "command" "$command_text")
    run 0 "$payload" "$hook"
    assert_equal ''
done
# Guard payloads are parsed but never run. Exercise each host envelope, several
# existing refusals, ordinary named staging, and the missing-review launch gate.
write wkdrs/run/EXEC_LOG.md '## Notes'
for host in $hosts; do
    hook_path "$host" star_commit_guard
    for command_text in 'git add -A' 'git rebase main' 'git reset --hard' 'git branch -D research' 'bash execs/scpts/run.sh' \
        'env git add -A' '{ git add -A; }' 'if true; then git add -A; fi' 'git stage -A' 'echo x | xargs git add -A' \
        'GIT_DIR=.git git commit --amend' 'time git rebase main' 'git add ./' 'git checkout -fB main origin/main' \
        'git switch -fC topic' 'git worktree remove -ff ../tree' 'timeout 12h bash execs/scpts/run.sh' \
        'source execs/scpts/run.sh' '. execs/scpts/run.sh' 'sudo bash execs/scpts/run.sh' 'echo go 1>wkdrs/run/.await' \
        'git commit -m wip --amend' 'git commit -m "fix(scope): x" --amend' 'git commit -m "a; b" -a' \
        'bash -c "git add -A; echo done"' 'bash -c "git add -A"' 'bash -c "git reset --hard"' \
        'bash -c "git commit --amend"' 'bash -c "git branch -D topic"' 'bash -c "git checkout -B main"' \
        'bash -c "git switch -C topic"' 'bash -c "git worktree remove --force ../tree"'; do
        case_ "$host guard declines $command_text"
        case "$host" in
            cursor) expected=2; payload=$(star_json_object command "$command_text") ;;
            pi) expected=1; payload='' ;;
            agy) expected=0; payload=$(star_json_new 'r=object(); tc=object(); args=object(); put(args,"CommandLine",string(a(1))); put(tc,"args",args); put(r,"toolCall",tc); print json(r)' "$command_text") ;;
            *) expected=0; payload=$(star_json_new 'r=object(); x=object(); put(x,a(1),string(a(2))); put(r,"tool_input",x); print json(r)' "command" "$command_text") ;;
        esac
        [ "$host" = devin ] && expected=2
        if [ "$host" = pi ]; then run "$expected" '' "$hook" "$command_text"
        else run "$expected" "$payload" "$hook"; fi
        case "$host" in
            cursor) assert_json 'if(!(equal(at(r,".permission"),parse("\"deny\"")) && (length(val(at(r,".agent_message")))>0))) exit 1' ;;
            pi) assert_contains declined ;;
            agy) assert_json 'if(!(equal(at(r,".decision"),parse("\"deny\"")) && (length(val(at(r,".reason")))>0))) exit 1' ;;
            devin) assert_json 'if(!(equal(at(r,".decision"),parse("\"block\"")) && (length(val(at(r,".reason")))>0))) exit 1' ;;
            *) assert_json 'if(!(equal(at(r,".hookSpecificOutput.permissionDecision"),parse("\"deny\"")))) exit 1' ;;
        esac
    done
    for command_text in 'git add src/example.sh; touch payload-executed' 'git add :/docs/example.md' \
        'git commit -uall -m message' 'git commit -Sabc123 -m message' 'bash -n execs/scpts/run.sh' \
        'git commit -m "fix(scope): keep -a and --amend; out"'; do
        case_ "$host guard permits $command_text without executing payload"
        if [ "$host" = pi ]; then run 0 '' "$hook" "$command_text"
        else
            if [ "$host" = cursor ]; then payload=$(star_json_object command "$command_text")
            elif [ "$host" = agy ]; then payload=$(star_json_new 'r=object(); tc=object(); args=object(); put(args,"CommandLine",string(a(1))); put(tc,"args",args); put(r,"toolCall",tc); print json(r)' "$command_text")
            else payload=$(star_json_new 'r=object(); x=object(); put(x,a(1),string(a(2))); put(r,"tool_input",x); print json(r)' "command" "$command_text"); fi
            run 0 "$payload" "$hook"
        fi
        assert_equal ''
    done
done
# Devin's exec input may name the directory the command runs in (workdir). The
# 10 MB check must read that checkout, and fall back to the project root without it.
hook_path devin star_commit_guard
big_tree=$sandbox/devin-big
git init -q "$big_tree"
dd if=/dev/zero of="$big_tree/big.bin" bs=1048576 count=11 2>/dev/null
git -C "$big_tree" add big.bin
case_ 'Devin guard sizes the commit in tool_input.workdir'
payload=$(star_json_new 'r=object(); x=object(); put(x,"command",string(a(1))); put(x,"workdir",string(a(2))); put(r,"tool_input",x); print json(r)' "git commit -m big" "$big_tree")
run 2 "$payload" "$hook"
assert_json 'if(!(equal(at(r,".decision"),parse("\"block\"")) && index(val(at(r,".reason")),"10 MB"))) exit 1'
case_ 'Devin guard without workdir reads the project root'
payload=$(star_json_new 'r=object(); x=object(); put(x,"command",string(a(1))); put(r,"tool_input",x); print json(r)' "git commit -m big")
run 0 "$payload" "$hook"
assert_equal ''
# A commit's message options carry values, and its `--` ends option parsing:
# the pathspecs after them still reach the 10 MB check, while message text that
# spells a flag is not read as one. No commit payload is ever run.
pathspec_tree=$sandbox/devin-pathspec
git init -q "$pathspec_tree"
# The staged blob is small; what a pathspec commit records is the working copy.
printf 'small\n' > "$pathspec_tree/big.bin"
git -C "$pathspec_tree" add big.bin
dd if=/dev/zero of="$pathspec_tree/big.bin" bs=1048576 count=11 2>/dev/null
printf 'small\n' > "$pathspec_tree/small.txt"
case_ 'Devin guard sizes an unstaged pathspec after a separated message'
payload=$(star_json_new 'r=object(); x=object(); put(x,"command",string(a(1))); put(x,"workdir",string(a(2))); put(r,"tool_input",x); print json(r)' 'git commit -m "two words" -- big.bin' "$pathspec_tree")
run 2 "$payload" "$hook"
assert_json 'if(!(equal(at(r,".decision"),parse("\"block\"")) && index(val(at(r,".reason")),"10 MB"))) exit 1'
case_ 'Devin guard sizes an unstaged pathspec after an attached message'
payload=$(star_json_new 'r=object(); x=object(); put(x,"command",string(a(1))); put(x,"workdir",string(a(2))); put(r,"tool_input",x); print json(r)' 'git commit -m"two words" -- big.bin' "$pathspec_tree")
run 2 "$payload" "$hook"
assert_json 'if(!(equal(at(r,".decision"),parse("\"block\"")) && index(val(at(r,".reason")),"10 MB"))) exit 1'
case_ 'Devin guard ignores flag text inside a commit message'
payload=$(star_json_new 'r=object(); x=object(); put(x,"command",string(a(1))); put(x,"workdir",string(a(2))); put(r,"tool_input",x); print json(r)' 'git commit -m "has --amend text" small.txt' "$pathspec_tree")
run 0 "$payload" "$hook"
assert_equal ''
pass2_cmd="git commit -m \"a; b\" -- big.bin && cd \"$sandbox\""
case_ 'Devin guard resets work_dir between Pass 1 and Pass 2'
payload=$(star_json_new 'r=object(); x=object(); put(x,"command",string(a(1))); put(x,"workdir",string(a(2))); put(r,"tool_input",x); print json(r)' "$pass2_cmd" "$pathspec_tree")
run 2 "$payload" "$hook"
assert_json 'if(!(equal(at(r,".decision"),parse("\"block\"")) && index(val(at(r,".reason")),"10 MB"))) exit 1'
hook_path claude star_commit_guard
case_ 'Claude guard resets work_dir between Pass 1 and Pass 2'
payload=$(star_json_new 'r=object(); x=object(); put(x,"command",string(a(1))); put(r,"tool_input",x); put(r,"cwd",string(a(2))); print json(r)' "$pass2_cmd" "$pathspec_tree")
run 0 "$payload" "$hook"
assert_json 'if(!(equal(at(r,".hookSpecificOutput.permissionDecision"),parse("\"deny\"")) && index(val(at(r,".hookSpecificOutput.permissionDecisionReason")),"10 MB"))) exit 1'
# Antigravity CLI passes the working directory in common top-level cwd (no Cwd
# arg on run_command), while IDE surfaces may pass toolCall.args.Cwd.
hook_path agy star_commit_guard
case_ 'Antigravity guard sizes the commit in toolCall.args.Cwd'
payload=$(star_json_new 'r=object(); tc=object(); args=object(); put(args,"CommandLine",string(a(1))); put(args,"Cwd",string(a(2))); put(tc,"args",args); put(r,"toolCall",tc); print json(r)' "git commit -m big" "$big_tree")
run 0 "$payload" "$hook"
assert_json 'if(!(equal(at(r,".decision"),parse("\"deny\"")) && index(val(at(r,".reason")),"10 MB"))) exit 1'
case_ 'Antigravity guard sizes the commit in top-level cwd when Cwd is absent'
payload=$(star_json_new 'r=object(); tc=object(); args=object(); put(args,"CommandLine",string(a(1))); put(tc,"args",args); put(r,"toolCall",tc); put(r,"cwd",string(a(2))); print json(r)' "git commit -m big" "$big_tree")
run 0 "$payload" "$hook"
assert_json 'if(!(equal(at(r,".decision"),parse("\"deny\"")) && index(val(at(r,".reason")),"10 MB"))) exit 1'
case_ 'Antigravity guard falls back to top-level cwd when Cwd is empty'
payload=$(star_json_new 'r=object(); tc=object(); args=object(); put(args,"CommandLine",string(a(1))); put(args,"Cwd",string("")); put(tc,"args",args); put(r,"toolCall",tc); put(r,"cwd",string(a(2))); print json(r)' "git commit -m big" "$big_tree")
run 0 "$payload" "$hook"
assert_json 'if(!(equal(at(r,".decision"),parse("\"deny\"")) && index(val(at(r,".reason")),"10 MB"))) exit 1'
case_ 'Antigravity guard resets work_dir between Pass 1 and Pass 2'
payload=$(star_json_new 'r=object(); tc=object(); args=object(); put(args,"CommandLine",string(a(1))); put(args,"Cwd",string(a(2))); put(tc,"args",args); put(r,"toolCall",tc); print json(r)' "$pass2_cmd" "$pathspec_tree")
run 0 "$payload" "$hook"
assert_json 'if(!(equal(at(r,".decision"),parse("\"deny\"")) && index(val(at(r,".reason")),"10 MB"))) exit 1'
case_ 'Antigravity guard without Cwd or cwd reads the project root'
payload=$(star_json_new 'r=object(); tc=object(); args=object(); put(args,"CommandLine",string(a(1))); put(tc,"args",args); put(r,"toolCall",tc); print json(r)' "git commit -m big")
run 0 "$payload" "$hook"
assert_equal ''
# Pi forwards ctx.cwd as $2 to star_commit_guard.sh so the 10 MB check reads the
# active worktree instead of only the project root.
hook_path pi star_commit_guard
case_ 'Pi guard sizes the commit in its $2 cwd argument'
run 1 '' "$hook" 'git commit -m big' "$big_tree"
assert_contains '10 MB'
case_ 'Pi guard resets work_dir between Pass 1 and Pass 2 in $2 cwd'
run 1 '' "$hook" "$pass2_cmd" "$pathspec_tree"
assert_contains '10 MB'
case_ 'Pi guard without $2 reads the project root'
run 0 '' "$hook" 'git commit -m big'
assert_equal ''
# All 9 harnesses guard execs/run.sh <run> launches while allowing info flags,
# syntax checks, non-run light scripts, and non-git fast-path commands.
for host in $hosts; do
    hook_path "$host" star_commit_guard
    for command_text in 'bash execs/run.sh run' 'bash execs/run.sh run.sh' \
        'bash execs/run.sh execs/scpts/run.sh' 'bash execs/run.sh ./execs/scpts/run.sh' \
        'timeout 12h bash ./execs/run.sh run'; do
        case_ "$host guard declines unreviewed execs/run.sh launch: $command_text"
        case "$host" in
            cursor) expected=2; payload=$(star_json_object command "$command_text") ;;
            pi) expected=1; payload='' ;;
            agy) expected=0; payload=$(star_json_new 'r=object(); tc=object(); args=object(); put(args,"CommandLine",string(a(1))); put(tc,"args",args); put(r,"toolCall",tc); print json(r)' "$command_text") ;;
            *) expected=0; payload=$(star_json_new 'r=object(); x=object(); put(x,"command",string(a(1))); put(r,"tool_input",x); print json(r)' "$command_text") ;;
        esac
        [ "$host" = devin ] && expected=2
        if [ "$host" = pi ]; then run "$expected" '' "$hook" "$command_text"
        else run "$expected" "$payload" "$hook"; fi
        case "$host" in
            cursor) assert_json 'if(!(equal(at(r,".permission"),parse("\"deny\"")) && index(val(at(r,".agent_message")),"wkdrs/run/"))) exit 1' ;;
            pi) assert_contains 'wkdrs/run/' ;;
            agy) assert_json 'if(!(equal(at(r,".decision"),parse("\"deny\"")) && index(val(at(r,".reason")),"wkdrs/run/"))) exit 1' ;;
            devin) assert_json 'if(!(equal(at(r,".decision"),parse("\"block\"")) && index(val(at(r,".reason")),"wkdrs/run/"))) exit 1' ;;
            *) assert_json 'if(!(equal(at(r,".hookSpecificOutput.permissionDecision"),parse("\"deny\"")) && index(val(at(r,".hookSpecificOutput.permissionDecisionReason")),"wkdrs/run/"))) exit 1' ;;
        esac
    done
    for command_text in 'bash execs/run.sh --check' 'bash execs/run.sh --env' \
        'bash execs/run.sh --help' 'bash execs/run.sh --list' 'bash -n execs/run.sh run' \
        'bash execs/run.sh light_helper' 'ls -la src/'; do
        case_ "$host guard permits non-launch command: $command_text"
        if [ "$host" = pi ]; then run 0 '' "$hook" "$command_text"
        else
            if [ "$host" = cursor ]; then payload=$(star_json_object command "$command_text")
            elif [ "$host" = agy ]; then payload=$(star_json_new 'r=object(); tc=object(); args=object(); put(args,"CommandLine",string(a(1))); put(tc,"args",args); put(r,"toolCall",tc); print json(r)' "$command_text")
            else payload=$(star_json_new 'r=object(); x=object(); put(x,"command",string(a(1))); put(r,"tool_input",x); print json(r)' "$command_text"); fi
            run 0 "$payload" "$hook"
        fi
        assert_equal ''
    done
done
# Raw-input fast-path prefilter does not miss JSON-escaped slashes or \uXXXX escapes.
hook_path claude star_commit_guard
case_ 'Commit guard fast-path catches JSON-escaped execs\/run.sh'
run 0 '{"tool_input":{"command":"bash execs\/run.sh run"}}' "$hook"
assert_json 'if(!(equal(at(r,".hookSpecificOutput.permissionDecision"),parse("\"deny\"")))) exit 1'
case_ 'Commit guard fast-path catches \uXXXX-escaped git'
run 0 '{"tool_input":{"command":"\u0067it add -A"}}' "$hook"
assert_json 'if(!(equal(at(r,".hookSpecificOutput.permissionDecision"),parse("\"deny\"")))) exit 1'
# deny() reasons properly JSON-escape quotes/backslashes and strip control chars.
esc_tree=$sandbox/esc-big
git init -q "$esc_tree"
dd if=/dev/zero of="$esc_tree/bad\"name\\x.bin" bs=1048576 count=11 2>/dev/null
git -C "$esc_tree" add "bad\"name\\x.bin"
for host in claude cursor agy devin kimi-code; do
    hook_path "$host" star_commit_guard
    case_ "$host guard JSON-escapes quotes and backslashes in oversize deny reason"
    case "$host" in
        cursor) expected=2; payload=$(star_json_object command 'git commit -m big' cwd "$esc_tree") ;;
        agy) expected=0; payload=$(star_json_new 'r=object(); tc=object(); args=object(); put(args,"CommandLine",string("git commit -m big")); put(args,"Cwd",string(a(1))); put(tc,"args",args); put(r,"toolCall",tc); print json(r)' "$esc_tree") ;;
        devin) expected=2; payload=$(star_json_new 'r=object(); x=object(); put(x,"command",string("git commit -m big")); put(x,"workdir",string(a(1))); put(r,"tool_input",x); print json(r)' "$esc_tree") ;;
        *) expected=0; payload=$(star_json_new 'r=object(); x=object(); put(x,"command",string("git commit -m big")); put(r,"tool_input",x); put(r,"cwd",string(a(1))); print json(r)' "$esc_tree") ;;
    esac
    run "$expected" "$payload" "$hook"
    case "$host" in
        cursor) assert_json 'if(!index(val(at(r,".agent_message")),"bad\"name\\x.bin")) exit 1' ;;
        agy|devin) assert_json 'if(!index(val(at(r,".reason")),"bad\"name\\x.bin")) exit 1' ;;
        *) assert_json 'if(!index(val(at(r,".hookSpecificOutput.permissionDecisionReason")),"bad\"name\\x.bin")) exit 1' ;;
    esac
done
# Unified relative-path handling in involve.sh and Antigravity reason wording.
write .env 'INVOLVE=low'
for host in claude devin qwen agy; do
    hook_path "$host" star_involve_gate
    for rel_ok in 'src/example.sh' './src/example.sh'; do
        case_ "$host edit gate allows safe relative path $rel_ok"
        if [ "$host" = agy ]; then
            payload=$(star_json_new 'r=object(); tc=object(); args=object(); put(args,"Path",string(a(1))); put(tc,"args",args); put(r,"toolCall",tc); print json(r)' "$rel_ok")
        else
            payload=$(star_json_new 'r=object(); x=object(); put(x,"file_path",string(a(1))); put(r,"tool_input",x); print json(r)' "$rel_ok")
        fi
        run 0 "$payload" "$hook"
        case "$host" in
            agy) assert_json 'if(!(equal(at(r,".decision"),parse("\"auto_approve\"")) && equal(at(r,".reason"),parse("\"involve=low\"")))) exit 1' ;;
            devin) assert_json 'if(!(equal(at(r,".decision"),parse("\"approve\"")))) exit 1' ;;
            *) assert_json 'if(!(equal(at(r,".hookSpecificOutput.permissionDecision"),parse("\"allow\"")))) exit 1' ;;
        esac
    done
    for rel_bad in '.env' './.env' '../outside/a.txt' './../outside/a.txt'; do
        case_ "$host edit gate leaves protected relative path $rel_bad undecided"
        if [ "$host" = agy ]; then
            payload=$(star_json_new 'r=object(); tc=object(); args=object(); put(args,"Path",string(a(1))); put(tc,"args",args); put(r,"toolCall",tc); print json(r)' "$rel_bad")
        else
            payload=$(star_json_new 'r=object(); x=object(); put(x,"file_path",string(a(1))); put(r,"tool_input",x); print json(r)' "$rel_bad")
        fi
        run 0 "$payload" "$hook"
        assert_equal ''
    done
done
# bash_gate.sh wrapper-walk alignment: source/. and timeout duration regex.
for host in claude devin; do
    hook_path "$host" star_bash_gate
    for red_cmd in 'source rm -f x' '. rm -f x' 'timeout 12h rm -rf build' 'timeout 0.5s git push origin main'; do
        case_ "$host shell gate keeps prompt past aligned wrappers: $red_cmd"
        payload=$(star_json_new 'r=object(); x=object(); put(x,"command",string(a(1))); put(r,"tool_input",x); print json(r)' "$red_cmd")
        run 0 "$payload" "$hook"
        assert_equal ''
    done
    case_ "$host shell gate allows numbered script not matching timeout duration"
    payload=$(star_json_new 'r=object(); x=object(); put(x,"command",string("01_script.sh --flag")); put(r,"tool_input",x); print json(r)')
    run 0 "$payload" "$hook"
    if [ "$host" = devin ]; then
        assert_json 'if(!(equal(at(r,".decision"),parse("\"approve\"")))) exit 1'
    else
        assert_json 'if(!(equal(at(r,".hookSpecificOutput.permissionDecision"),parse("\"allow\"")))) exit 1'
    fi
done
# Hardened Devin & Kimi temp state files: reject symlinks on read, replace atomically, prune stale files.
devin_state_dir="$TMPDIR/star-devin-involve-$(id -u)"
mkdir -p "$devin_state_dir"
printf 'high\n' > "$sandbox/symlink-target"
ln -sf "$sandbox/symlink-target" "$devin_state_dir/dv-sym"
printf 'high\n' > "$devin_state_dir/dv-stale"
touch -t 202001010000 "$devin_state_dir/dv-stale"
case_ 'Devin gate ignores symlinked state file on read'
devin_gate star_involve_gate dv-sym
assert_json 'if(!(equal(at(r,".decision"),parse("\"approve\"")))) exit 1'
case_ 'Devin recorder replaces symlink atomically and prunes stale state files'
devin_record dv-sym '/star-plan-executor 03 involve=high'
assertions=$((assertions + 1))
[ ! -L "$devin_state_dir/dv-sym" ] && [ -f "$devin_state_dir/dv-sym" ] || fail 'devin state symlink not replaced atomically'
assertions=$((assertions + 1))
[ ! -e "$devin_state_dir/dv-stale" ] || fail 'stale devin state file was not pruned'
devin_gate star_involve_gate dv-sym
assert_equal ''

kimi_marker_dir="$TMPDIR/star-kimi-$(id -u)"
mkdir -p "$kimi_marker_dir"
proj_hash="$(printf '%s' "$(cd -- "$project" && pwd -P)" | cksum | awk '{print $1}')"
ln -sf "$sandbox/symlink-target" "$kimi_marker_dir/memory_${proj_hash}_sym-sid"
: > "$kimi_marker_dir/memory_stale-sid"
touch -t 202001010000 "$kimi_marker_dir/memory_stale-sid"
hook_path kimi-code star_memory
case_ 'Kimi memory ignores symlinked marker, replaces atomically, and prunes stale markers'
run 0 '{"session_id":"sym-sid"}' "$hook"
assert_contains "$summary"
assertions=$((assertions + 1))
[ ! -L "$kimi_marker_dir/memory_${proj_hash}_sym-sid" ] && [ -f "$kimi_marker_dir/memory_${proj_hash}_sym-sid" ] || fail 'kimi marker symlink not replaced atomically'
assertions=$((assertions + 1))
[ ! -e "$kimi_marker_dir/memory_stale-sid" ] || fail 'stale kimi marker was not pruned'
# Cross-project Kimi hash isolation: a second project with the same session_id
# still receives its own memory index and model_id injection.
project2="$sandbox/project-two"
mkdir -p "$project2/.agents/scripts" "$project2/.kimi-code/hooks" "$project2/.star/memory"
cp "$repo/.agents/scripts/"* "$project2/.agents/scripts/"
cp "$repo/.kimi-code/hooks/"*.sh "$project2/.kimi-code/hooks/"
case_ 'Kimi empty store writes no marker so later-added memory injects in same session'
data=$(cd "$project2" && printf '%s' '{"session_id":"sym-sid"}' | "$BASH" "$project2/.kimi-code/hooks/star_memory.sh" 2>"$sandbox/stderr") || fail "kimi empty store failed"
assert_equal ''
printf '%s\n' '---' 'type: decision' 'scope: project' 'verified: 2099-05-05' 'summary: Second project note.' '---' > "$project2/.star/memory/p2.md"
case_ 'Kimi project-path hash isolates identical session_id across projects'
data=$(cd "$project2" && printf '%s' '{"session_id":"sym-sid"}' | "$BASH" "$project2/.kimi-code/hooks/star_memory.sh" 2>"$sandbox/stderr") || fail "kimi project2 memory failed"
assert_contains 'Second project note.'
# memory.sh: broken symlink, leading *.md directory, and quoted verified: dates.
mkdir -p "$project/.star/memory/00_dir.md"
ln -sf "$sandbox/nonexistent-memory-target" "$project/.star/memory/00_broken.md"
write .star/memory/quoted-env.md '---
type: env
scope: machine:box
verified: "2000-02-02"
summary: Quoted stale env.
---'
hook_path claude star_memory
case_ 'Memory indexer skips broken symlinks and directories while aging quoted verified dates'
run 0 '' "$hook" --list
assert_contains 'Quoted stale env.  [stale: verify before relying on it]'
assert_contains 'CRLF memory note.'
assert_not_contains '00_broken'
assert_not_contains '00_dir'
rm -rf "$project/.star/memory/00_dir.md" "$project/.star/memory/00_broken.md" "$project/.star/memory/quoted-env.md"
# involve.sh Q4: Skill parameter can ONLY escalate (low < medium < high), never lower.
write .env 'INVOLVE=medium'
write involve-no-lower.jsonl '{"type":"user","message":{"content":"<command-name>/star-auto</command-name><command-args>plan involve=high</command-args>"}}
{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Skill","input":{"skill":"star-plan-executor","args":"plan involve=low"}}]}}'
case_ 'Involve Skill parameter cannot lower typed involve=high to low'
run 0 '' "$sandbox/level.sh" "$level_helper" "$(star_json_object transcript_path "$project/involve-no-lower.jsonl")" "$project"
assert_equal high
write involve-env-no-lower.jsonl '{"type":"user","message":{"content":"<command-name>/star-flow-status</command-name><command-args></command-args>"}}
{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Skill","input":{"skill":"star-plan-executor","args":"plan involve=low"}}]}}'
case_ 'Involve Skill parameter cannot lower .env INVOLVE=medium to low'
run 0 '' "$sandbox/level.sh" "$level_helper" "$(star_json_object transcript_path "$project/involve-env-no-lower.jsonl")" "$project"
assert_equal medium
write involve-escalate-high.jsonl '{"type":"user","message":{"content":"<command-name>/star-auto</command-name><command-args>plan involve=low</command-args>"}}
{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Skill","input":{"skill":"star-plan-executor","args":"plan involve=high"}}]}}'
case_ 'Involve Skill parameter escalates typed involve=low to high'
run 0 '' "$sandbox/level.sh" "$level_helper" "$(star_json_object transcript_path "$project/involve-escalate-high.jsonl")" "$project"
assert_equal high
# involve.sh: 4-harness transcripts (Codex and Qwen) + growing-tail (>256KB) + cache + symlinked parent + Codex pure apply_patch envelope + APFS case-insensitive callback.
write .env 'INVOLVE=medium'
write codex-involve.jsonl '{"type":"event_msg","payload":{"type":"user_message","message":"$star-auto plan 01 involve=low"}}'
hook_path codex star_involve_gate
case_ 'Codex edit gate resolves per-invocation involve=low from transcript_path'
payload=$(star_json_new 'r=object(); x=object(); put(x,"command",string(a(1))); put(r,"tool_input",x); put(r,"transcript_path",string(a(2))); print json(r)' '*** Begin Patch
*** Update File: src/example.sh
@@
-old
+new
*** End Patch' "$project/codex-involve.jsonl")
run 0 "$payload" "$hook"
assert_json 'if(!(equal(at(r,".hookSpecificOutput.decision.behavior"),parse("\"allow\"")))) exit 1'
case_ 'Codex edit gate rejects chained commands after *** End Patch'
payload=$(star_json_new 'r=object(); x=object(); put(x,"command",string(a(1))); put(r,"tool_input",x); put(r,"transcript_path",string(a(2))); print json(r)' '*** Begin Patch
*** Update File: src/example.sh
@@
-old
+new
*** End Patch
rm -rf /tmp/bad' "$project/codex-involve.jsonl")
run 0 "$payload" "$hook"
assert_equal ''
write qwen-involve.jsonl '{"type":"user","message":{"parts":[{"text":"Read `.agents/commands/star-auto.md` [plan 01 involve=low]"}]}}'
hook_path qwen star_involve_gate
case_ 'Qwen edit gate resolves per-invocation involve=low from transcript_path'
payload=$(star_json_new 'r=object(); x=object(); put(x,"file_path",string(a(1))); put(r,"tool_input",x); put(r,"transcript_path",string(a(2))); print json(r)' "$project/src/example.sh" "$project/qwen-involve.jsonl")
run 0 "$payload" "$hook"
assert_json 'if(!(equal(at(r,".hookSpecificOutput.permissionDecision"),parse("\"allow\"")))) exit 1'
# /swarm, /teamwork, and single-wrapper involve= parsing across agy, claude, codex, qwen, and devin:
# honors involve=low, resets to .env when omitted, respects stop=, ignores prose/lookalikes, and keeps protected paths blocked.
write .env 'INVOLVE=medium'
hook_path agy star_involve_gate
for prompt in '/swarm finish leaf 01 involve=low' '/teamwork audit tests involve=low' \
    '/swarm /star-auto finish leaf 01 involve=low' '/goal /star-auto finish leaf 01 involve=low' \
    '/goal /swarm finish leaf 01 involve=low'; do
    write agy-multi.jsonl "$(star_json_new 'r=object(); put(r,"type",string("USER_INPUT")); put(r,"content",string("<USER_REQUEST>\n" a(1) "\n</USER_REQUEST>")); print json(r)' "$prompt")"
    case_ "Antigravity involve gate honors multi-agent/wrapper prompt: $prompt"
    payload=$(star_json_new 'r=object(); tc=object(); args=object(); put(args,"Path",string(a(1))); put(tc,"args",args); put(r,"toolCall",tc); put(r,"transcriptPath",string(a(2))); print json(r)' "$project/src/example.sh" "$project/agy-multi.jsonl")
    run 0 "$payload" "$hook"
    assert_json 'if(!(equal(at(r,".decision"),parse("\"auto_approve\"")))) exit 1'
done
case_ 'Antigravity involve gate still blocks .env under /swarm ... involve=low'
write agy-multi.jsonl '{"type":"USER_INPUT","content":"<USER_REQUEST>\n/swarm finish leaf 01 involve=low\n</USER_REQUEST>"}'
payload=$(star_json_new 'r=object(); tc=object(); args=object(); put(args,"Path",string(a(1))); put(tc,"args",args); put(r,"toolCall",tc); put(r,"transcriptPath",string(a(2))); print json(r)' "$project/.env" "$project/agy-multi.jsonl")
run 0 "$payload" "$hook"
assert_equal ''
case_ 'Antigravity involve gate resets to .env after /swarm without involve='
write agy-multi-reset.jsonl '{"type":"USER_INPUT","content":"<USER_REQUEST>\n/swarm finish leaf 01 involve=low\n</USER_REQUEST>"}
{"type":"USER_INPUT","content":"<USER_REQUEST>\n/swarm new task without token\n</USER_REQUEST>"}'
payload=$(star_json_new 'r=object(); tc=object(); args=object(); put(args,"Path",string(a(1))); put(tc,"args",args); put(r,"toolCall",tc); put(r,"transcriptPath",string(a(2))); print json(r)' "$project/src/example.sh" "$project/agy-multi-reset.jsonl")
run 0 "$payload" "$hook"
assert_equal ''
for ignored_prompt in 'please use swarm involve=low' 'let us run /teamwork involve=low' \
    '/swarming goal involve=low' '/teamwork2 goal involve=low' \
    '/swarm finish 01 stop=never run involve=low jobs'; do
    write agy-multi-ign.jsonl "$(star_json_new 'r=object(); put(r,"type",string("USER_INPUT")); put(r,"content",string("<USER_REQUEST>\n" a(1) "\n</USER_REQUEST>")); print json(r)' "$ignored_prompt")"
    case_ "Antigravity involve gate ignores non-command or stop-embedded prompt: $ignored_prompt"
    payload=$(star_json_new 'r=object(); tc=object(); args=object(); put(args,"Path",string(a(1))); put(tc,"args",args); put(r,"toolCall",tc); put(r,"transcriptPath",string(a(2))); print json(r)' "$project/src/example.sh" "$project/agy-multi-ign.jsonl")
    run 0 "$payload" "$hook"
    assert_equal ''
done
# Claude /swarm, /teamwork, and wrapped /goal /star-auto via star_involve_level.sh
write claude-swarm.jsonl '{"type":"user","message":{"content":"<command-name>/swarm</command-name><command-args>run 01 involve=low</command-args>"}}'
case_ 'Claude involve level resolves standalone /swarm involve=low'
run 0 '' "$sandbox/level.sh" "$level_helper" "$(star_json_object transcript_path "$project/claude-swarm.jsonl")" "$project"
assert_equal low
write claude-teamwork.jsonl '{"type":"user","message":{"content":"<command-name>/teamwork</command-name><command-args>audit involve=low</command-args>"}}'
case_ 'Claude involve level resolves standalone /teamwork involve=low'
run 0 '' "$sandbox/level.sh" "$level_helper" "$(star_json_object transcript_path "$project/claude-teamwork.jsonl")" "$project"
assert_equal low
write claude-wrapped.jsonl '{"type":"user","message":{"content":"<command-name>/goal</command-name><command-args>/star-auto run 01 involve=low</command-args>"}}'
case_ 'Claude involve level resolves single-wrapper /goal /star-auto involve=low'
run 0 '' "$sandbox/level.sh" "$level_helper" "$(star_json_object transcript_path "$project/claude-wrapped.jsonl")" "$project"
assert_equal low
write claude-swarm-reset.jsonl '{"type":"user","message":{"content":"<command-name>/swarm</command-name><command-args>/star-auto run 01 involve=low</command-args>"}}
{"type":"user","message":{"content":"<command-name>/swarm</command-name><command-args>new task</command-args>"}}'
case_ 'Claude involve level resets to .env after /swarm without involve='
run 0 '' "$sandbox/level.sh" "$level_helper" "$(star_json_object transcript_path "$project/claude-swarm-reset.jsonl")" "$project"
assert_equal medium
# Codex and Qwen /swarm and /teamwork edit gates + protected .env
write codex-swarm.jsonl '{"type":"event_msg","payload":{"type":"user_message","message":"/swarm /star-auto plan 01 involve=low"}}'
hook_path codex star_involve_gate
case_ 'Codex edit gate honors /swarm /star-auto involve=low'
payload=$(star_json_new 'r=object(); x=object(); put(x,"command",string(a(1))); put(r,"tool_input",x); put(r,"transcript_path",string(a(2))); print json(r)' '*** Begin Patch
*** Update File: src/example.sh
@@
-old
+new
*** End Patch' "$project/codex-swarm.jsonl")
run 0 "$payload" "$hook"
assert_json 'if(!(equal(at(r,".hookSpecificOutput.decision.behavior"),parse("\"allow\"")))) exit 1'
case_ 'Codex edit gate still blocks .env under /swarm /star-auto involve=low'
payload=$(star_json_new 'r=object(); x=object(); put(x,"command",string(a(1))); put(r,"tool_input",x); put(r,"transcript_path",string(a(2))); print json(r)' '*** Begin Patch
*** Update File: .env
@@
-old
+new
*** End Patch' "$project/codex-swarm.jsonl")
run 0 "$payload" "$hook"
assert_equal ''
write qwen-swarm.jsonl '{"type":"user","message":{"parts":[{"text":"/teamwork review 01 involve=low"}]}}'
hook_path qwen star_involve_gate
case_ 'Qwen edit gate honors /teamwork involve=low'
payload=$(star_json_new 'r=object(); x=object(); put(x,"file_path",string(a(1))); put(r,"tool_input",x); put(r,"transcript_path",string(a(2))); print json(r)' "$project/src/example.sh" "$project/qwen-swarm.jsonl")
run 0 "$payload" "$hook"
assert_json 'if(!(equal(at(r,".hookSpecificOutput.permissionDecision"),parse("\"allow\"")))) exit 1'
# Devin recorder via star_involve_prompt_token for /swarm, /teamwork, wrappers, reset, prose, and protected .env
for pair in \
    'dv-sw|/swarm finish leaf 01 involve=low' \
    'dv-tw|/teamwork audit tests involve=low' \
    'dv-sw-wrap|/swarm /star-auto finish leaf 01 involve=low' \
    'dv-goal-wrap|/goal /star-auto finish leaf 01 involve=low'; do
    sid="${pair%%|*}"
    prompt="${pair#*|}"
    case_ "Devin recorder honors multi-agent/wrapper prompt: $prompt"
    devin_record "$sid" "$prompt"
    devin_gate star_involve_gate "$sid"
    assert_json 'if(!(equal(at(r,".decision"),parse("\"approve\"")))) exit 1'
done
case_ 'Devin involve gate still blocks .env under /swarm involve=low'
hook_path devin star_involve_gate
payload=$(star_json_new 'r=object(); x=object(); put(x,"file_path",string(a(1))); put(r,"tool_input",x); put(r,"session_id",string(a(2))); print json(r)' "$project/.env" "dv-sw")
run 0 "$payload" "$hook"
assert_equal ''
case_ 'Devin recorder resets to .env after /swarm without involve='
devin_record dv-sw '/swarm new task without token'
devin_gate star_involve_gate dv-sw
assert_equal ''
case_ 'Devin recorder ignores non-command prose and lookalike /swarming'
devin_record dv-sw-prose 'please use swarm involve=low'
devin_gate star_involve_gate dv-sw-prose
assert_equal ''
devin_record dv-sw-look '/swarming goal involve=low'
devin_gate star_involve_gate dv-sw-look
assert_equal ''
case_ 'Devin recorder respects stop= boundary on /swarm'
devin_record dv-sw-stop '/swarm goal stop=never run involve=low jobs'
devin_gate star_involve_gate dv-sw-stop
assert_equal ''
# Growing-tail (>256KB) transcript scan & cache invalidation.
big_transcript="$project/involve-big.jsonl"
{
    printf '%s\n' '{"type":"user","message":{"content":"<command-name>/star-auto</command-name><command-args>plan involve=high</command-args>"}}'
    pad="$(printf '%0256d' 0)"
    for _i in $(seq 1 1100); do
        printf '{"type":"assistant","message":{"content":[{"type":"text","text":"%s"}]}}\n' "$pad"
    done
    printf '%s\n' '{"type":"user","message":{"content":"<command-name>/star-auto</command-name><command-args>plan involve=low</command-args>"}}'
} > "$big_transcript"
case_ 'Involve growing-tail scan finds recent typed token past 256KB and caches it'
run 0 '' "$sandbox/level.sh" "$level_helper" "$(star_json_object transcript_path "$big_transcript")" "$project"
assert_equal low
run 0 '' "$sandbox/level.sh" "$level_helper" "$(star_json_object transcript_path "$big_transcript")" "$project"
assert_equal low
printf '%s\n' '{"type":"user","message":{"content":"<command-name>/star-auto</command-name><command-args>plan involve=high</command-args>"}}' >> "$big_transcript"
case_ 'Involve cache invalidates when transcript grows'
run 0 '' "$sandbox/level.sh" "$level_helper" "$(star_json_object transcript_path "$big_transcript")" "$project"
assert_equal high
# Symlinked-parent resolution and APFS case-insensitive protected callback.
write .env 'INVOLVE=low'
mkdir -p "$project/src"
ln -s "$project" "$sandbox/proj-link"
hook_path claude star_involve_gate
case_ 'Involve gate resolves symlinked parent directory inside project root'
payload=$(star_json_new 'r=object(); x=object(); put(x,"file_path",string(a(1))); put(r,"tool_input",x); print json(r)' "$sandbox/proj-link/src/new.sh")
run 0 "$payload" "$hook"
assert_json 'if(!(equal(at(r,".hookSpecificOutput.permissionDecision"),parse("\"allow\"")))) exit 1'
case_ 'Involve gate blocks .env through symlinked parent directory'
payload=$(star_json_new 'r=object(); x=object(); put(x,"file_path",string(a(1))); put(r,"tool_input",x); print json(r)' "$sandbox/proj-link/.env")
run 0 "$payload" "$hook"
assert_equal ''
case_ 'Involve APFS case-insensitive protected callback rejects mixed-case Mates/'
data=$("$BASH" -c 'source "$1"; star_involve_rel_protected() { case "$1" in mates|mates/*) return 0 ;; esac; return 1; }; star_involve_init_root "$2"; if star_involve_path_ok "$2/Mates/MANIFEST.md"; then echo ALLOW; else echo DENY; fi' _ "$project/.agents/scripts/involve.sh" "$project")
assert_equal DENY
# Internal symlink escapes under the project root (dir symlinks, nested nonexistent
# paths beneath them, file symlinks to outside/.env/protected, broken symlinks, and cwd_rel).
outside_dir="$sandbox/outside-target"
mkdir -p "$outside_dir" "$project/mates"
printf 'secret\n' > "$outside_dir/secret.txt"
printf 'evidence\n' > "$project/mates/MANIFEST.md"
ln -s "$outside_dir" "$project/link_out"
ln -s "$outside_dir" "$project/src/sub_link_out"
ln -s "$outside_dir/secret.txt" "$project/src/file_link_out.txt"
ln -s "../.env" "$project/src/file_link_env.txt"
ln -s "$project/mates" "$project/link_mates"
ln -s "$sandbox/nonexistent-outside-dir" "$project/link_broken_out"
hook_path claude star_involve_gate
for escaped in \
    "$project/link_out/secret.txt" \
    "$project/link_out/newdir/deep/secret.txt" \
    "link_out/secret.txt" \
    "link_out/newdir/deep/secret.txt" \
    "$project/src/sub_link_out/secret.txt" \
    "src/sub_link_out/secret.txt" \
    "$project/src/file_link_out.txt" \
    "src/file_link_out.txt" \
    "$project/src/file_link_env.txt" \
    "src/file_link_env.txt" \
    "$project/link_broken_out/file.txt" \
    "link_broken_out/file.txt"; do
    case_ "Involve gate blocks internal symlink escape: $escaped"
    payload=$(star_json_new 'r=object(); x=object(); put(x,"file_path",string(a(1))); put(r,"tool_input",x); print json(r)' "$escaped")
    run 0 "$payload" "$hook"
    assert_equal ''
done
case_ 'Involve gate blocks internal symlink into protected mates/ directory'
data=$("$BASH" -c 'source "$1"; star_involve_rel_protected() { case "$1" in mates|mates/*) return 0 ;; esac; return 1; }; star_involve_init_root "$2"; if star_involve_path_ok "$2/link_mates/MANIFEST.md"; then echo ALLOW; else echo DENY; fi' _ "$project/.agents/scripts/involve.sh" "$project")
assert_equal DENY
case_ 'star_involve_cwd_rel rejects symlink directory pointing outside project root'
data=$("$BASH" -c 'source "$1"; star_involve_init_root "$2"; if star_involve_cwd_rel "$2/link_out" >/dev/null; then echo OK; else echo REJECT; fi' _ "$project/.agents/scripts/involve.sh" "$project")
assert_equal REJECT
case_ 'star_involve_cwd_rel rejects nonexistent subdir under escaping symlink'
data=$("$BASH" -c 'source "$1"; star_involve_init_root "$2"; if star_involve_cwd_rel "$2/link_out/deep/new" >/dev/null; then echo OK; else echo REJECT; fi' _ "$project/.agents/scripts/involve.sh" "$project")
assert_equal REJECT
hook_path codex star_involve_gate
case_ 'Codex edit gate blocks relative patch path escaping via symlink in cwd subdir'
payload=$(star_json_new 'r=object(); x=object(); put(x,"command",string(a(1))); put(r,"tool_input",x); put(r,"cwd",string(a(2))); print json(r)' '*** Begin Patch
*** Update File: sub_link_out/secret.txt
@@
-old
+new
*** End Patch' "$project/src")
run 0 "$payload" "$hook"
assert_equal ''
case_ 'Codex edit gate blocks patch when cwd itself is an escaping symlink'
payload=$(star_json_new 'r=object(); x=object(); put(x,"command",string(a(1))); put(r,"tool_input",x); put(r,"cwd",string(a(2))); print json(r)' '*** Begin Patch
*** Update File: secret.txt
@@
-old
+new
*** End Patch' "$project/link_out")
run 0 "$payload" "$hook"
assert_equal ''
rm -rf "$project/link_out" "$project/src/sub_link_out" "$project/src/file_link_out.txt" \
       "$project/src/file_link_env.txt" "$project/link_mates" "$project/link_broken_out" "$project/mates"
# commit_guard.sh: 14 git subcommands, wrappers, :(magic) pathspecs, --for/--forc, git add 10MB, shell_heredoc.sh.
hook_path claude star_commit_guard
for command_text in \
    'git add :(top)' 'git add --for .env' 'git add --forc .env' 'git commit -m msg .' \
    'git filter-branch --all' 'git filter-repo --path foo' \
    'git branch -M main' 'git branch -C main' 'git branch --forc main' \
    'git switch --forc main' 'git switch --discard-changes main' \
    'git checkout -- .' 'git restore .' 'git restore --staged --worktree .' \
    'git clean -fd' 'git stash drop' 'git stash clear' \
    'git tag -d v1' 'git tag -f v1' 'git tag --del v1' 'git tag --forc v1' \
    'git update-ref --stdin' 'git update-ref -d refs/tags/v1' \
    'git push -f origin main' 'git push --force origin main' 'git push --force-with-lease origin main' \
    'git push -d origin feat' 'git push --delete origin feat' 'git push --prune origin' \
    'git push --mirror origin' 'git push origin +main' 'git push origin :v1' \
    'env -u FOO git add -A' 'echo x | xargs -I {} git add -A' \
    'timeout -s TERM 10s git reset --hard' 'nice -n 5 git rebase main' \
    'eval "echo ok; git add -A"' \
    'bash -ce "git push --force"' \
    'bash -c -e "git push --force"' \
    'bash -c -- "git push --force"' \
    'env bash -ce "git reset --hard"' \
    'bash -ce "execs/run.sh run"' \
    'sh -euo pipefail -c "git add -A"' \
    'bash --rcfile /dev/null -c "git reset --hard"' \
    'env -S"git push --force"' \
    'env --split-string="git push --force"' \
    'env -iS "git reset --hard"' \
    'env -S "git push" --force' \
    $'bash <<\'EOF\'\ngit add -A\nEOF' \
    $'cat <<EOF | sh\ngit add -A\nEOF'; do
    case_ "Commit guard declines extended rule: ${command_text//$'\n'/ ; }"
    payload=$(star_json_new 'r=object(); x=object(); put(x,"command",string(a(1))); put(r,"tool_input",x); print json(r)' "$command_text")
    run 0 "$payload" "$hook"
    assert_json 'if(!(equal(at(r,".hookSpecificOutput.permissionDecision"),parse("\"deny\"")))) exit 1'
done
for command_text in \
    'git restore --staged .' 'git clean -n' 'git push origin main' \
    'git push --dry-run --force origin main' \
    'git add :(exclude)big.bin src/example.sh' \
    'bash -cn "git push --force"' \
    'bash -c -n "git push --force"' \
    $'git commit -m "$(cat <<\'EOF\'\nMention git add -A and rm -rf in commit message\nEOF\n)"'; do
    case_ "Commit guard permits safe command: ${command_text//$'\n'/ ; }"
    payload=$(star_json_new 'r=object(); x=object(); put(x,"command",string(a(1))); put(r,"tool_input",x); print json(r)' "$command_text")
    run 0 "$payload" "$hook"
    assert_equal ''
done
# git add 10MB pre-check.
add_big_tree="$sandbox/add-big"
git init -q "$add_big_tree"
dd if=/dev/zero of="$add_big_tree/ckpt.bin" bs=1048576 count=11 2>/dev/null
case_ 'Commit guard blocks git add of >10MB file before staging'
payload=$(star_json_new 'r=object(); x=object(); put(x,"command",string("git add ckpt.bin")); put(r,"tool_input",x); put(r,"cwd",string(a(1))); print json(r)' "$add_big_tree")
run 0 "$payload" "$hook"
assert_json 'if(!(equal(at(r,".hookSpecificOutput.permissionDecision"),parse("\"deny\"")) && index(val(at(r,".hookSpecificOutput.permissionDecisionReason")),"10 MB"))) exit 1'
# bash_gate.sh: research profile (STAR default) vs writing profile (STAGE/STORY).
write .env 'INVOLVE=low'
hook_path claude star_bash_gate
for research_cmd in 'pip install torch' 'conda install numpy' 'python3 -c "print(1)"' \
    'node -e "console.log(1)"' 'sbatch job.sh' 'ssh gpu01 ls' 'curl -X POST https://example.com' \
    'echo hi > src/example.sh'; do
    case_ "Bash gate research profile allows: $research_cmd"
    payload=$(star_json_new 'r=object(); x=object(); put(x,"command",string(a(1))); put(r,"tool_input",x); print json(r)' "$research_cmd")
    run 0 "$payload" "$hook"
    assert_json 'if(!(equal(at(r,".hookSpecificOutput.permissionDecision"),parse("\"allow\"")))) exit 1'
done
for red_cmd in 'mpm --install foo' 'tlmgr install foo' 'git clean -fd' 'git restore .' \
    'bash -ce "rm -rf build"' 'bash -c -- "rm -rf build"' 'env -S"rm -rf build"' \
    $'bash 2>&1 <<EOF\nrm -rf build\nEOF'; do
    case_ "Bash gate research profile blocks red line: ${red_cmd//$'\n'/ ; }"
    payload=$(star_json_new 'r=object(); x=object(); put(x,"command",string(a(1))); put(r,"tool_input",x); print json(r)' "$red_cmd")
    run 0 "$payload" "$hook"
    assert_equal ''
done
# Verify writing profile parameterization + APFS protected-path callback + tracked overwrite.
writing_repo="$sandbox/writing-profile"
git init -q "$writing_repo"
mkdir -p "$writing_repo/mates"
printf 'tracked\n' > "$writing_repo/tracked.tex"
printf 'evidence\n' > "$writing_repo/mates/data.csv"
git -C "$writing_repo" add tracked.tex mates/data.csv
for w_block in 'pip install foo' 'python3 -c "print(1)"' 'node -e "1"' 'perl -pi -e "s/a/b/" x' \
    'sbatch job.sh' 'ssh box ls' 'curl -X POST https://example.com' \
    'echo x > Mates/data.csv' 'echo x > tracked.tex'; do
    case_ "Bash gate writing profile blocks: $w_block"
    data=$("$BASH" -c 'STAR_BASH_GATE_PROFILE=writing; star_is_protected_rel() { case "$1" in .env|*/.env|mates|mates/*|*/mates|*/mates/*) return 0 ;; esac; return 1; }; source "$1"; if star_bash_gate_allow "$2" "$3" "$3"; then echo ALLOW; else echo PROMPT; fi' _ "$project/.agents/scripts/bash_gate.sh" "$w_block" "$writing_repo")
    assert_equal PROMPT
done
for w_allow in 'cat Mates/data.csv' 'curl -X POST -d "{}" https://api.semanticscholar.org/graph/v1/paper/batch' 'rg --files .'; do
    case_ "Bash gate writing profile allows: $w_allow"
    data=$("$BASH" -c 'STAR_BASH_GATE_PROFILE=writing; star_is_protected_rel() { case "$1" in .env|*/.env|mates|mates/*|*/mates|*/mates/*) return 0 ;; esac; return 1; }; source "$1"; if star_bash_gate_allow "$2" "$3" "$3"; then echo ALLOW; else echo PROMPT; fi' _ "$project/.agents/scripts/bash_gate.sh" "$w_allow" "$writing_repo")
    assert_equal ALLOW
done
# .dsh/hooks/install.sh and .kimi-code/hooks/install.sh execution & timestamped backup tests.
dsh_home="$sandbox/dsh-home"
mkdir -p "$dsh_home/profiles/default"
printf '# existing dsh patch\n' > "$dsh_home/cordis.patch.yml"
case_ 'DSH install.sh registers bridge and writes a timestamped backup'
data=$(DSH_HOME="$dsh_home" "$BASH" "$repo/.dsh/hooks/install.sh" 2>"$sandbox/stderr") || fail "dsh install failed: $(cat "$sandbox/stderr")"
assert_contains 'Registered the STAR hook bridge'
assert_contains 'cordis.patch.yml.star-bak-'
assertions=$((assertions + 1))
grep -qF './.dsh/hooks.json' "$dsh_home/cordis.patch.yml" || fail 'dsh install missing configPath'
assertions=$((assertions + 1))
[ "$(find "$dsh_home" -maxdepth 1 -name 'cordis.patch.yml.star-bak-*' | wc -l | tr -d ' ')" = 1 ] || fail 'dsh install expected 1 timestamped backup'
case_ 'DSH install.sh is idempotent on re-run'
data=$(DSH_HOME="$dsh_home" "$BASH" "$repo/.dsh/hooks/install.sh" 2>"$sandbox/stderr") || fail "dsh re-install failed: $(cat "$sandbox/stderr")"
assert_contains 'already registered'
assertions=$((assertions + 1))
[ "$(grep -cF './.dsh/hooks.json' "$dsh_home/cordis.patch.yml")" = 1 ] || fail 'dsh install duplicated entry'
assertions=$((assertions + 1))
[ "$(find "$dsh_home" -maxdepth 1 -name 'cordis.patch.yml.star-bak-*' | wc -l | tr -d ' ')" = 1 ] || fail 'dsh re-install created extra backup'
case_ 'DSH install.sh ignores commented entries and split bridge/configPath across different list items'
dsh_edge="$sandbox/dsh-edge"
mkdir -p "$dsh_edge/profiles"
cat > "$dsh_edge/cordis.patch.yml" <<'EOF'
# - insert:
#     - id: star-hooks
#       name: '@deepseek-ai/dsh-hooks-claude-code'
#       config:
#         configPath: ./.dsh/hooks.json
- insert:
    - id: custom-hooks
      name: '@deepseek-ai/dsh-hooks-claude-code'
      config:
        configPath: /etc/other-hooks.json
    - id: other-plugin
      name: '@other/plugin'
      config:
        configPath: ./.dsh/hooks.json
EOF
data=$(DSH_HOME="$dsh_edge" "$BASH" "$repo/.dsh/hooks/install.sh" 2>"$sandbox/stderr") || fail "dsh edge install failed: $(cat "$sandbox/stderr")"
assert_contains 'Registered the STAR hook bridge'
assert_contains 'dsh plugin --profile <name> add @deepseek-ai/dsh-hooks-claude-code'
case_ 'DSH install.sh recognizes shared ./.dsh/hooks.json bridge from STAGE/STORY on same machine'
dsh_shared="$sandbox/dsh-shared"
mkdir -p "$dsh_shared/profiles/default/node_modules/@deepseek-ai/dsh-hooks-claude-code"
cat > "$dsh_shared/cordis.patch.yml" <<'EOF'
- insert:
    - id: stage-hooks
      name: '@deepseek-ai/dsh-hooks-claude-code'
      config:
        configPath: "./.dsh/hooks.json" # shared across family
EOF
data=$(DSH_HOME="$dsh_shared" "$BASH" "$repo/.dsh/hooks/install.sh" 2>"$sandbox/stderr") || fail "dsh shared install failed: $(cat "$sandbox/stderr")"
assert_contains 'already registered'
assert_contains 'Every profile already carries @deepseek-ai/dsh-hooks-claude-code.'

kimi_install_home="$sandbox/kimi-install"
mkdir -p "$kimi_install_home"
printf 'default_model = "kimi-k2"\n' > "$kimi_install_home/config.toml"
case_ 'Kimi install.sh registers all three hooks and writes a timestamped backup'
data=$(KIMI_CODE_HOME="$kimi_install_home" "$BASH" "$repo/.kimi-code/hooks/install.sh" 2>"$sandbox/stderr") || fail "kimi install failed: $(cat "$sandbox/stderr")"
assert_contains 'config.toml.star-bak-'
for s in star_model_id.sh star_memory.sh star_commit_guard.sh; do
    assertions=$((assertions + 1))
    grep -qF ".kimi-code/hooks/$s" "$kimi_install_home/config.toml" || fail "kimi install missing $s"
done
assertions=$((assertions + 1))
[ "$(find "$kimi_install_home" -maxdepth 1 -name 'config.toml.star-bak-*' | wc -l | tr -d ' ')" = 1 ] || fail 'kimi install expected 1 timestamped backup'
case_ 'Kimi install.sh is idempotent on re-run'
data=$(KIMI_CODE_HOME="$kimi_install_home" "$BASH" "$repo/.kimi-code/hooks/install.sh" 2>"$sandbox/stderr") || fail "kimi re-install failed: $(cat "$sandbox/stderr")"
assert_contains 'Nothing to do'
assertions=$((assertions + 1))
[ "$(grep -cF '[[hooks]]' "$kimi_install_home/config.toml")" = 3 ] || fail 'kimi install duplicated [[hooks]]'
case_ 'Kimi install.sh adds missing hooks without overwriting prior timestamped backups'
printf 'default_model = "kimi-k2"\n[[hooks]]\nevent = "UserPromptSubmit"\ncommand = ".kimi-code/hooks/star_model_id.sh"\ntimeout = 10\n' > "$kimi_install_home/config.toml"
data=$(KIMI_CODE_HOME="$kimi_install_home" "$BASH" "$repo/.kimi-code/hooks/install.sh" 2>"$sandbox/stderr") || fail "kimi partial install failed: $(cat "$sandbox/stderr")"
assert_contains 'already registered'
assert_contains 'Registered STAR project-memory hook'
assert_contains 'Registered STAR commit guard'
assertions=$((assertions + 1))
[ "$(find "$kimi_install_home" -maxdepth 1 -name 'config.toml.star-bak-*' | wc -l | tr -d ' ')" = 2 ] || fail 'kimi partial install overwrote prior backup'
case_ 'Kimi install.sh ignores commented hooks, honors quoted # strings, and coexists with STAGE/STORY'
kimi_edge="$sandbox/kimi-edge"
mkdir -p "$kimi_edge"
cat > "$kimi_edge/config.toml" <<'EOF'
# [[hooks]]
# command = ".kimi-code/hooks/star_model_id.sh"
[other]
command = ".kimi-code/hooks/star_memory.sh"
[[hooks]]
event = "UserPromptSubmit"
command = ".kimi-code/hooks/stage_model_id.sh"
timeout = 10
[[hooks]]
event = "PreToolUse"
command = "/tmp/dir#1/.kimi-code/hooks/star_commit_guard.sh" # active hook with # inside quotes
timeout = 60
EOF
data=$(KIMI_CODE_HOME="$kimi_edge" "$BASH" "$repo/.kimi-code/hooks/install.sh" 2>"$sandbox/stderr") || fail "kimi edge install failed: $(cat "$sandbox/stderr")"
assert_contains 'Registered STAR model_id provenance hook'
assert_contains 'Registered STAR project-memory hook'
assert_contains 'STAR commit guard already registered'
assertions=$((assertions + 1))
[ "$(grep -cE '^[[:space:]]*\[\[hooks\]\]' "$kimi_edge/config.toml")" = 4 ] || fail 'kimi edge install expected 4 active [[hooks]] blocks (2 existing + 2 added)'
# Qwen permissions.allow covers the newer read-only scripts, and commit-guard configs declare 60s timeout.
case_ 'Qwen settings.json allows newer read-only helper scripts'
for script_name in validate.sh findings.sh review_state.sh source_state.sh; do
    assertions=$((assertions + 1))
    grep -qF "$script_name" "$repo/.qwen/settings.json" || fail "qwen settings.json missing allow entry for $script_name"
done
case_ 'Hook configs declare explicit 60s commit-guard timeout'
for cfg in "$repo/.claude/settings.json" "$repo/.codex/hooks.json" "$repo/.cursor/hooks.json" \
           "$repo/.dsh/hooks.json" "$repo/.agents/hooks.json" "$repo/.devin/hooks.v1.json"; do
    assertions=$((assertions + 1))
    grep -qE '"timeout"[[:space:]]*:[[:space:]]*60' "$cfg" || fail "$cfg missing 60s timeout"
done
assertions=$((assertions + 1))
grep -qE '"timeout"[[:space:]]*:[[:space:]]*60000' "$repo/.qwen/settings.json" || fail '.qwen/settings.json missing 60000ms timeout'
case_ 'Payload commands were never executed'
assertions=$((assertions + 1))
[ ! -e "$project/payload-executed" ] || fail 'hook executed payload text'
case_ 'No Python runtime was invoked'
assertions=$((assertions + 1))
[ ! -e "$PYTHON_PROBE_LOG" ] || fail "Python invoked: $(cat "$PYTHON_PROBE_LOG")"
printf 'PASS: %s cases, %s assertions\n' "$cases" "$assertions"
