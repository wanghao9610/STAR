#!/usr/bin/env bash
# Offline regression checks for execs/configure.sh and its static consumers.
set -euo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/star-model-routing.XXXXXX")"
PROJECT="${TMP_DIR}/project"
trap 'rm -rf -- "${TMP_DIR}"' EXIT

fail() { printf 'FAIL  %s\n' "$*" >&2; exit 1; }
note() { printf 'ok    %s\n' "$*"; }
harness_adapter() {
	awk -v heading="#### $1" '$0 == heading { active=1; next } active && /^#### / { exit } active' \
		"${ROOT_DIR}/docs/mds/star-workflow/research-workflow-conventions.md"
}
expect_model() { grep -Fqx "model: \"$2\"" "$1" || fail "$1 should have model $2"; }
expect_plain_model() { grep -Fqx "model: $2" "$1" || fail "$1 should have unquoted model $2"; }
expect_effort() { grep -Fqx "effort: \"$2\"" "$1" || fail "$1 should have effort $2"; }
run_models() { (cd "${PROJECT}" && bash execs/configure.sh "$@") >/dev/null; }
models_output() { (cd "${PROJECT}" && bash execs/configure.sh "$@") 2>&1; }
# A literal fixture path exercises .env parsing without any runtime dependency.
test_python_home="${TMP_DIR}/unused interpreter path"
unset STAR_HARNESSES STAR_REPOSITORY STAR_PLAN_MODEL STAR_EXEC_MODEL STAR_READ_MODEL

mkdir -p "${PROJECT}/execs"
cp "${ROOT_DIR}/execs/configure.sh" "${PROJECT}/execs/configure.sh"
cp "${ROOT_DIR}/execs/update.sh" "${PROJECT}/execs/update.sh"
: > "${PROJECT}/execs/run.sh"
for flag in --models --kimi-pool; do
	if output="$(cd "${PROJECT}" && bash execs/update.sh "${flag}" 2>&1)"; then
		fail "update.sh still accepts the removed ${flag} option"
	fi
	grep -Fq "Unknown option: ${flag}" <<<"${output}" || fail "unexpected rejection of ${flag}"
done
note "update.sh rejects model operations; configure.sh owns the offline entry points"
for harness in cursor qwen devin; do
	for tier in plan exec read; do
		mkdir -p "${PROJECT}/.${harness}/agents"
		cp "${ROOT_DIR}/.${harness}/agents/star-${tier}.md" "${PROJECT}/.${harness}/agents/"
	done
	# Devin's two bounded read-only profiles take their tier's stamp too.
	if [[ "${harness}" == devin ]]; then
		cp "${ROOT_DIR}/.devin/agents/star-plan-blind.md" "${ROOT_DIR}/.devin/agents/star-read-local.md" \
			"${PROJECT}/.devin/agents/"
	fi
done
# The two READ manifests take the READ model; the other two stand in for the plan
# and exec tiers, which take a depth and no model.
for skill in star-flow-status star-expt-digest star-plan-executor star-code-reviewer; do
	mkdir -p "${PROJECT}/.claude/skills/${skill}"
	cp "${ROOT_DIR}/.claude/skills/${skill}/SKILL.md" "${PROJECT}/.claude/skills/${skill}/"
done
# The three named delegates Claude Code dispatches a tier through: their frontmatter
# is where a depth becomes a per-dispatch control rather than the run's own setting.
mkdir -p "${PROJECT}/.claude/agents"
for tier in plan exec read; do
	cp "${ROOT_DIR}/.claude/agents/star-${tier}.md" "${PROJECT}/.claude/agents/"
done

write_env() { printf '%s\n' "PYTHON_HOME=${test_python_home}" "$@" > "${PROJECT}/.env"; }
snapshot() {
	(
		cd "${PROJECT}"
		find .claude .cursor .devin .qwen -type f | LC_ALL=C sort | while IFS= read -r file; do cksum "${file}"; done
	)
}

# Quoted values use the same literals as a sourced .env, including spaces and
# backslashes. CRLF and comments after a value do not become part of it.
printf 'PYTHON_HOME="%s"\r\nSTAR_HARNESSES="cursor" # selected tree\r\nSTAR_READ_MODEL='"'"'cursor:quoted\\model'"'"' # literal slash\r\n' \
	"${test_python_home}" > "${PROJECT}/.env"
run_models
expect_plain_model "${PROJECT}/.cursor/agents/star-read.md" 'quoted\model'
write_env 'STAR_HARNESSES=qwen' 'STAR_READ_MODEL="qwen:double\"quote\$dollar"'
run_models
grep -Fqx 'model: "double\"quote$dollar"' "${PROJECT}/.qwen/agents/star-read.md" ||
	fail "double-quoted .env escapes did not match sourced shell literals"
write_env 'STAR_HARNESSES=qwen' 'STAR_READ_MODEL=qwen:space\ model'
run_models
expect_model "${PROJECT}/.qwen/agents/star-read.md" 'space model'
write_env 'STAR_HARNESSES=qwen' 'STAR_READ_MODEL="qwen:literal;(&|<>~)"'
run_models
expect_model "${PROJECT}/.qwen/agents/star-read.md" 'literal;(&|<>~)'
note "quoted .env values, escapes, paths, trailing comments, backslashes and CRLF parse as literals"

# Dynamic shell syntax must fail as configuration and must never run. Malformed
# quoting must also fail instead of becoming an unknown harness or empty value.
expansion_marker="${TMP_DIR}/env-expansion-ran"
printf '%s\n' "PYTHON_HOME=${test_python_home}" \
	"STAR_HARNESSES=\"\$(touch ${expansion_marker})\"" > "${PROJECT}/.env"
if expansion_output="$(models_output)"; then
	fail "configure.sh accepted shell expansion syntax in .env"
fi
[[ ! -e "${expansion_marker}" ]] || fail "configure.sh executed shell expansion syntax in .env"
grep -Fq 'shell expansion is unsupported' <<<"${expansion_output}" ||
	fail "configure.sh did not explain rejected shell expansion syntax"
control_marker="${TMP_DIR}/env-control-ran"
printf '%s\n' "PYTHON_HOME=${test_python_home}" \
	"STAR_HARNESSES=cursor;touch ${control_marker}" > "${PROJECT}/.env"
if control_output="$(models_output)"; then
	fail "configure.sh accepted unquoted shell control syntax in .env"
fi
[[ ! -e "${control_marker}" ]] || fail "configure.sh executed shell control syntax in .env"
grep -Fq 'unquoted shell syntax is unsupported' <<<"${control_output}" ||
	fail "configure.sh did not explain rejected shell control syntax"
write_env 'STAR_HARNESSES=~cursor'
if tilde_output="$(models_output)"; then
	fail "configure.sh accepted unquoted tilde expansion in .env"
fi
grep -Fq 'unquoted tilde expansion is unsupported' <<<"${tilde_output}" ||
	fail "configure.sh did not explain rejected tilde expansion"
plan_before_malformed="$(cksum "${PROJECT}/.cursor/agents/star-plan.md")"
write_env 'STAR_PLAN_MODEL=cursor:must-not-stamp' 'STAR_READ_MODEL="cursor:unterminated'
if malformed_output="$(models_output --harnesses cursor)"; then
	fail "configure.sh accepted an unterminated quoted .env value"
fi
grep -Fq 'unterminated double-quoted value' <<<"${malformed_output}" ||
	fail "configure.sh did not explain an unterminated quoted .env value"
[[ "$(cksum "${PROJECT}/.cursor/agents/star-plan.md")" == "${plan_before_malformed}" ]] ||
	fail "configure.sh stamped a valid tier before rejecting a later malformed value"
write_env 'STAR_HARNESSES="unterminated' 'STAR_READ_MODEL=cursor:flag-override-read'
run_models --harnesses cursor
expect_plain_model "${PROJECT}/.cursor/agents/star-read.md" flag-override-read
write_env 'STAR_HARNESSES="unterminated' 'STAR_READ_MODEL=cursor:env-override-read'
(cd "${PROJECT}" && STAR_HARNESSES=cursor bash execs/configure.sh >/dev/null)
expect_plain_model "${PROJECT}/.cursor/agents/star-read.md" env-override-read
note "invalid active .env syntax fails without execution or partial stamps; flag and environment harness overrides skip the unused file value"

# Tagged values beat the bare fallback; qwen's EXEC value exercises the fallback,
# while its READ value retains a provider-style colon after the qwen tag.
write_env \
	'STAR_PLAN_MODEL=bare-plan,unknown:ignored,cursor:cursor-plan,devin:devin-plan,qwen:qwen-plan' \
	'STAR_EXEC_MODEL=unknown:ignored,bare-exec,cursor:cursor-exec,devin:swe' \
	'STAR_READ_MODEL=bare-read,claude:claude-read,cursor:cursor-read,devin:devin-read,qwen:authType:model-id'
run_models

for tier in plan exec read; do
	expect_plain_model "${PROJECT}/.cursor/agents/star-${tier}.md" "cursor-${tier}"
done
expect_model "${PROJECT}/.devin/agents/star-plan.md" devin-plan
expect_model "${PROJECT}/.devin/agents/star-exec.md" swe
expect_model "${PROJECT}/.devin/agents/star-read.md" devin-read
expect_model "${PROJECT}/.qwen/agents/star-plan.md" qwen-plan
expect_model "${PROJECT}/.qwen/agents/star-exec.md" bare-exec
expect_model "${PROJECT}/.qwen/agents/star-read.md" authType:model-id
for skill in star-flow-status star-expt-digest; do
	expect_model "${PROJECT}/.claude/skills/${skill}/SKILL.md" claude-read
done
note "three tiers route to Cursor, Devin and Qwen; Claude stamps only the READ model"

# A tier entry may end in @<depth>. Claude Code takes the depth into every manifest
# of that tier, Cursor appends it as -<depth> on the named agent's model field —
# the flat one-id-per-depth form its catalog lists — Devin does the same on its
# quoted model field, Qwen keeps a non-depth suffix in the name, and a suffix
# spelling no depth stays part of the name. Devin's READ entry is the untagged
# fallback.
write_env \
	'STAR_PLAN_MODEL=claude:claude-plan@xhigh,devin:devin-plan@high' \
	'STAR_EXEC_MODEL=claude:claude-exec@high,cursor:cursor-exec@high' \
	'STAR_READ_MODEL=bare-read,claude:claude-read@medium,qwen:qwen-read@keep'
devin_log="$(models_output)"

expect_effort "${PROJECT}/.claude/skills/star-plan-executor/SKILL.md" xhigh
expect_effort "${PROJECT}/.claude/skills/star-code-reviewer/SKILL.md" high
for skill in star-flow-status star-expt-digest; do
	expect_model "${PROJECT}/.claude/skills/${skill}/SKILL.md" claude-read
	expect_effort "${PROJECT}/.claude/skills/${skill}/SKILL.md" medium
done
if grep -Fqx 'model: "claude-plan"' "${PROJECT}/.claude/skills/star-plan-executor/SKILL.md"; then
	fail "a plan-tier manifest should take its tier's depth and no model stamp"
fi
expect_effort "${PROJECT}/.claude/agents/star-plan.md" xhigh
expect_effort "${PROJECT}/.claude/agents/star-exec.md" high
expect_effort "${PROJECT}/.claude/agents/star-read.md" medium
expect_plain_model "${PROJECT}/.cursor/agents/star-exec.md" 'cursor-exec-high'
expect_model "${PROJECT}/.qwen/agents/star-read.md" qwen-read@keep
expect_model "${PROJECT}/.devin/agents/star-plan.md" devin-plan-high
expect_model "${PROJECT}/.devin/agents/star-plan-blind.md" devin-plan-high
expect_model "${PROJECT}/.devin/agents/star-read.md" bare-read
expect_model "${PROJECT}/.devin/agents/star-read-local.md" bare-read
if grep -q '^effort:' "${PROJECT}/.devin/agents/star-plan.md"; then
	fail "Devin takes its depth in the model id, not an effort field"
fi
grep -Fq 'STAR_PLAN_MODEL in .env gives Devin: devin-plan-high stamped into .devin/agents/star-plan.md' <<< "${devin_log}" ||
	fail "configure.sh does not report the Devin depth it stamped"
note "a depth suffix reaches Claude Code as effort, Cursor and Devin as a -<depth> id, and leaves other model names clean"

# Codex consumes both halves at dispatch rather than through a static manifest.
# This checks the parsed summary and instruction contracts, not a live dispatch.
write_env \
	'STAR_PLAN_MODEL=codex:gpt-6-astra@xhigh' \
	'STAR_EXEC_MODEL=codex:gpt-6-astra@high' \
	'STAR_READ_MODEL=codex:gpt-6-astra@low'
codex_output="$(models_output --harnesses codex)"
for expected in \
	'STAR_PLAN_MODEL in .env gives Codex at dispatch: model gpt-6-astra, requested reasoning effort xhigh' \
	'STAR_EXEC_MODEL in .env gives Codex at dispatch: model gpt-6-astra, requested reasoning effort high' \
	'STAR_READ_MODEL in .env gives Codex at dispatch: model gpt-6-astra, requested reasoning effort low'; do
	grep -Fq "${expected}" <<<"${codex_output}" || fail "Codex model/depth summary lacks: ${expected}"
done
file="${ROOT_DIR}/.codex/plugins/star/skills/star-auto/SKILL.md"
grep -Fq 'reasoning_effort' "${file}" || fail "${file} does not pass Codex effort per dispatch"
grep -Fq 'fork_turns' "${file}" || fail "${file} does not preserve fresh-context routing"
grep -Fq 'even when the model is unchanged' "${file}" ||
	fail "Codex star-auto does not route an explicit same-model depth"
grep -Fq 'or the harness can apply its depth per dispatch' \
	"${ROOT_DIR}/.agents/skills/star-plan-executor/SKILL.md" ||
	fail "star-plan-executor does not route a same-model EXEC depth"
grep -Fq 'or a depth this harness can apply per dispatch' \
	"${ROOT_DIR}/.agents/skills/star-code-architect/SKILL.md" ||
	fail "star-code-architect does not route a same-model EXEC depth"
grep -Fq 'passes it explicitly as `reasoning_effort`' \
	"${ROOT_DIR}/docs/mds/star-workflow/research-workflow-conventions.md" ||
	fail "harness adapters do not define Codex per-dispatch effort"
grep -Fq 'appends a configured `@<depth>` to the model as `-<depth>` and writes that flat id, unquoted, onto that tier'\''s named agent'\''s `model:`' \
	"${ROOT_DIR}/docs/mds/star-workflow/research-workflow-conventions.md" ||
	fail "harness adapters do not stamp Cursor -<depth> as the model field"
grep -Fq 'scan that list for a slug of the same model family that already carries the wanted depth' \
	"${ROOT_DIR}/docs/mds/star-workflow/research-workflow-conventions.md" ||
	fail "harness adapters do not map Cursor @depth onto a listed variant"
grep -Fq 'omit `model` so the file stamp is not overridden' \
	"${ROOT_DIR}/docs/mds/star-workflow/research-workflow-conventions.md" ||
	fail "harness adapters do not leave an unlisted Cursor Task model unpassed"
grep -Fq 'or carries a depth' "${ROOT_DIR}/.claude/commands/star-auto.md" ||
	fail "Claude star-auto does not route an explicit same-model depth"
claude_adapter=$(harness_adapter 'Claude Code')
grep -Fq 'a configured depth is a routing difference even when the tier model aliases the active model' <<<"${claude_adapter}" ||
	fail "Claude shared adapter does not route a same-model depth"
grep -Fq 'subagent_type: star-plan' <<<"${claude_adapter}" ||
	fail "Claude shared adapter does not select a named agent for depth"
for skill in star-flow-status star-expt-digest; do
	grep -Eq '^\*\*Tier:\*\* READ\.' "${ROOT_DIR}/.agents/skills/${skill}/SKILL.md" ||
		fail "${skill} does not name its READ tier"
	if grep -Fq '**READ-tier entry on this harness.**' "${ROOT_DIR}/.agents/skills/${skill}/SKILL.md"; then
		fail "${skill} still hands the whole run to a READ delegate"
	fi
done
note "Codex summaries parse three efforts; auto and EXEC hand-offs carry depth routing; flow-status and digest runs stay where they were started"

# Kimi consumes both halves at dispatch through its secondary-model pool: a depth
# selects the pool alias binding it. This checks the parsed summary and contracts.
write_env \
	'STAR_PLAN_MODEL=kimi:kimi-k3@max' \
	'STAR_EXEC_MODEL=kimi:kimi-k3@high' \
	'STAR_READ_MODEL=kimi:kimi-k3'
kimi_output="$(models_output --harnesses kimi)"
for expected in \
	'STAR_PLAN_MODEL in .env gives Kimi Code at dispatch: model alias kimi-k3-max' \
	'STAR_EXEC_MODEL in .env gives Kimi Code at dispatch: model alias kimi-k3-high' \
	'STAR_READ_MODEL in .env gives Kimi Code at dispatch: model alias kimi-k3;'; do
	grep -Fq "${expected}" <<<"${kimi_output}" || fail "Kimi model/depth summary lacks: ${expected}"
done
kimi_adapter=$(harness_adapter 'Kimi Code')
grep -Fq 'A configured depth is thus a routing difference even when the tier model aliases the active model' <<<"${kimi_adapter}" ||
	fail "Kimi shared adapter does not route a same-model depth"
grep -Fq 'dispatched as the pool alias binding that model at that depth' <<<"${kimi_adapter}" ||
	fail "Kimi shared adapter does not select a pool alias for depth"
note "Kimi summaries name the pool alias per depth; skills route a same-model depth"

# Pi stamps nothing; star-auto passes the bare model at dispatch and ignores @<depth>.
write_env \
	'STAR_PLAN_MODEL=pi:anthropic/claude-opus@high' \
	'STAR_EXEC_MODEL=pi:openai/gpt-5' \
	'STAR_READ_MODEL='
pi_output="$(models_output --harnesses pi)"
for expected in \
	'STAR_PLAN_MODEL in .env gives Pi at dispatch: model anthropic/claude-opus; @high is ignored' \
	'STAR_EXEC_MODEL in .env gives Pi at dispatch: model openai/gpt-5; no file stamp is required.'; do
	grep -Fq "${expected}" <<<"${pi_output}" || fail "Pi model/depth summary lacks: ${expected}"
done
note "Pi summaries report dispatch models and note ignored depth"

# Antigravity accepts built-in tiers, unified slug@<depth> (folded to -<depth>),
# flat slugs, and quoted display names without writing file stamps.
write_env \
	'STAR_PLAN_MODEL=agy:pro@high' \
	'STAR_EXEC_MODEL=agy:flash' \
	'STAR_READ_MODEL=flash_lite'
agy_output="$(models_output --harnesses agy)"
for expected in \
	'STAR_PLAN_MODEL in .env gives Antigravity at dispatch: Model=pro; @high is ignored on built-in tiers (use a concrete Gemini slug such as gemini-4-neon@high for per-depth dispatch); no file stamp is required.' \
	'STAR_EXEC_MODEL in .env gives Antigravity at dispatch: Model=flash; no file stamp is required.' \
	'STAR_READ_MODEL in .env gives Antigravity at dispatch: Model=flash_lite; no file stamp is required.'; do
	grep -Fq "${expected}" <<<"${agy_output}" || fail "Antigravity built-in tier summary lacks: ${expected}"
done

write_env \
	'STAR_PLAN_MODEL=agy:gemini-4-neon@xhigh' \
	'STAR_EXEC_MODEL=agy:gemini-helium-high' \
	'STAR_READ_MODEL=agy:gemini-4-hydrogen@low'
agy_slug_out="$(models_output --harnesses agy)"
for expected in \
	'STAR_PLAN_MODEL in .env gives Antigravity at dispatch: model gemini-4-neon-xhigh (from gemini-4-neon@xhigh); check `agy models` and the active session'\''s invoke_subagent Model enum (or `swarm` models); no file stamp is required.' \
	'STAR_EXEC_MODEL in .env gives Antigravity at dispatch: model gemini-helium-high; check `agy models` and the active session'\''s invoke_subagent Model enum (or `swarm` models); no file stamp is required.' \
	'STAR_READ_MODEL in .env gives Antigravity at dispatch: model gemini-4-hydrogen-low (from gemini-4-hydrogen@low); check `agy models` and the active session'\''s invoke_subagent Model enum (or `swarm` models); no file stamp is required.'; do
	grep -Fq "${expected}" <<<"${agy_slug_out}" || fail "Antigravity slug summary lacks: ${expected}"
done

write_env \
	'STAR_PLAN_MODEL=agy:gemini-pro-orchestrator-neon' \
	'STAR_EXEC_MODEL="agy:Gemini Neon (XHigh)"' \
	'STAR_READ_MODEL="agy:Gemini Hydrogen (Low)@high"'
agy_disp_out="$(models_output --harnesses agy)"
for expected in \
	'STAR_PLAN_MODEL in .env gives Antigravity at dispatch: model gemini-pro-orchestrator-neon; check `agy models` and the active session'\''s invoke_subagent Model enum (or `swarm` models); no file stamp is required.' \
	'STAR_EXEC_MODEL in .env gives Antigravity at dispatch: model '\''Gemini Neon (XHigh)'\'' (display name; verify it appears in the active session'\''s invoke_subagent Model enum or swarm models); no file stamp is required.' \
	'NOTE: STAR_READ_MODEL in .env gives Antigravity display name '\''Gemini Hydrogen (Low)'\'' with @high; @high applies to flat model slugs (e.g. gemini-4-neon@high), so @high is ignored here; no file stamp is required.'; do
	grep -Fq "${expected}" <<<"${agy_disp_out}" || fail "Antigravity display-name summary lacks: ${expected}\n--- output ---\n${agy_disp_out}"
done
! grep -Fq 'Gemini Hydrogen (Low)-high' <<<"${agy_disp_out}" ||
	fail "Antigravity mangled a display name with -<depth>"

write_env \
	'STAR_PLAN_MODEL=agy:claude-opus-5-5@high' \
	'STAR_EXEC_MODEL=agy:gemini-4-neon@max' \
	'STAR_READ_MODEL=agy:gemini-4-neon@2048'
agy_note_out="$(models_output --harnesses agy)"
for expected in \
	'STAR_PLAN_MODEL in .env gives Antigravity at dispatch: model claude-opus-5-5-high (from claude-opus-5-5@high)' \
	"NOTE: STAR_PLAN_MODEL in .env resolves to 'claude-opus-5-5-high' for Antigravity; invoke_subagent exposes only enabled Gemini models" \
	'STAR_EXEC_MODEL in .env gives Antigravity at dispatch: model gemini-4-neon-max (from gemini-4-neon@max)' \
	'NOTE: STAR_EXEC_MODEL in .env uses @max for Antigravity, while Gemini entries in `agy models` use low, medium, high, or xhigh' \
	'STAR_READ_MODEL in .env gives Antigravity at dispatch: model gemini-4-neon-2048 (from gemini-4-neon@2048)' \
	'NOTE: STAR_READ_MODEL in .env uses @2048 for Antigravity, while Gemini entries in `agy models` use low, medium, high, or xhigh'; do
	grep -Fq "${expected}" <<<"${agy_note_out}" || fail "Antigravity gentle NOTE missing: ${expected}\n--- output ---\n${agy_note_out}"
done
! grep -Fq 'accepts only inherit, flash_lite, flash, or pro' <<<"${agy_note_out}" ||
	fail "Antigravity still emits the removed 4-tier-only warning"

agy_adapter=$(harness_adapter Antigravity)
for rule in \
	'strict per-session enum: the four built-in tiers plus exact display names of enabled Gemini models' \
	'run `agy models` once (read-only)' \
	'same-model different-depth' \
	'never guess or silently downgrade' \
	'Use `TypeName: "research"` for codebase-only read-only collection and blind reads' \
	'star-refs-reviewer'; do
	grep -Fq "${rule}" <<<"${agy_adapter}" || fail "Antigravity shared adapter lacks rule: ${rule}"
done
for skill_rule in \
	'strict per-session enum' \
	'agy models' \
	'same-model different-depth' \
	'never guess or silently downgrade' \
	'`run_workflow` stays on the four built-in tiers' \
	'TypeName: "research"' \
	'star-refs-reviewer' \
	'`inherit` means keep the active session'\''s model' \
	'WaitMsBeforeAsync: 500'; do
	grep -Fq "${skill_rule}" "${ROOT_DIR}/.agy/skills/star-auto/SKILL.md" ||
		fail "Antigravity star-auto lacks rule: ${skill_rule}"
done
if grep -Fq 'then end the turn' "${ROOT_DIR}/.agy/skills/star-auto/SKILL.md"; then
	fail "Antigravity star-auto still unconditionally ends the turn immediately after launching a background command"
fi
note "Antigravity summaries fold flat slug@<depth>, preserve display names, emit gentle notes, and document agy 1.6.2+ enum routing"

# --kimi-pool registers the variants and pool keys the kimi tier entries need in
# Kimi Code's own config: additive, idempotent, never over an existing entry, and
# a skipped variant never leaves a dangling pool key behind.
KIMI_HOME="${TMP_DIR}/kimi-home"
mkdir -p "${KIMI_HOME}"
cat > "${KIMI_HOME}/config.toml" <<'EOF'
[models.kimi-k3]
provider = "managed:kimi-code"
model = "k3"
max_context_size = 1048576
capabilities = [ "thinking" ]
support_efforts = [ "low", "high", "max" ]
default_effort = "high"

[models.kimi-k3-low]
provider = "managed:kimi-code"
model = "k3"
max_context_size = 1048576
support_efforts = [ "low", "high", "max" ]

[models.kimi-k3-low.overrides]
default_effort = "low"

[secondary_model]
default_model = "kimi-k3-low"

[secondary_model.models]
kimi-k3-low = "User's own hint, kept."
EOF
write_env \
	'STAR_PLAN_MODEL=kimi:kimi-k3@max' \
	'STAR_EXEC_MODEL=kimi:kimi-k3@high' \
	'STAR_READ_MODEL=kimi:kimi-k3@low'
kimi_pool_out="$(cd "${PROJECT}" && KIMI_CODE_HOME="${KIMI_HOME}" bash execs/configure.sh --kimi-pool)"
! grep -Fq 'Register it with: bash execs/configure.sh --kimi-pool' <<<"${kimi_pool_out}" ||
	fail "--kimi-pool summary told the user to re-run --kimi-pool"
cfg="${KIMI_HOME}/config.toml"
expect_pool() { grep -Fq "$2" "${cfg}" || fail "--kimi-pool: $1"; }
expect_toml_field() { # exact canonical header, field name, literal value
	awk -v header="$1" -v key="$2" -v expected="$3" '
		function trim(s) {gsub(/^[ \t]+|[ \t\r]+$/, "",s);return s}
		/^[ \t]*\[/ {inside=(trim($0)==header);next}
		inside {
			at=index($0,"="); name=trim(substr($0,1,at-1)); gsub(/^"|"$/,"",name)
			if(name==key && trim(substr($0,at+1))==expected) found=1
		}
		END {exit !found}
	' "${cfg}" || fail "--kimi-pool: missing $1 $2 = $3"
}
for depth in max high; do
	expect_toml_field "[\"models\".\"kimi-k3-${depth}\"]" provider '"managed:kimi-code"'
	expect_toml_field "[\"models\".\"kimi-k3-${depth}\"]" model '"k3"'
	expect_toml_field "[\"models\".\"kimi-k3-${depth}\".\"overrides\"]" default_effort "\"${depth}\""
done
expect_pool "plan pool key missing"        '"kimi-k3-max" = "STAR plan tier: kimi-k3 at max effort."'
expect_pool "exec pool key missing"        '"kimi-k3-high" = "STAR exec tier: kimi-k3 at high effort."'
expect_pool "user pool key overwritten"    'kimi-k3-low = "User'"'"'s own hint, kept."'
expect_pool "user default_model overwritten" 'default_model = "kimi-k3-low"'
[[ "$(grep -cE '^\[models\."?kimi-k3-low"?\]' "${cfg}")" == 1 ]] ||
	fail "--kimi-pool rewrote the user's own kimi-k3-low variant"
before="$(cksum "${cfg}")"
(cd "${PROJECT}" && KIMI_CODE_HOME="${KIMI_HOME}" bash execs/configure.sh --kimi-pool >/dev/null)
[[ "$(cksum "${cfg}")" == "${before}" ]] || fail "--kimi-pool is not idempotent"
write_env 'STAR_PLAN_MODEL=kimi:ghost@high' 'STAR_EXEC_MODEL=' 'STAR_READ_MODEL='
(cd "${PROJECT}" && KIMI_CODE_HOME="${KIMI_HOME}" bash execs/configure.sh --kimi-pool >/dev/null)
grep -q ghost "${cfg}" && fail "--kimi-pool registered a pool key for a missing base model"
write_env 'STAR_PLAN_MODEL=kimi:ghost' 'STAR_EXEC_MODEL=' 'STAR_READ_MODEL='
before="$(cksum "${cfg}")"
(cd "${PROJECT}" && KIMI_CODE_HOME="${KIMI_HOME}" bash execs/configure.sh --kimi-pool >/dev/null)
[[ "$(cksum "${cfg}")" == "${before}" ]] || fail "--kimi-pool changed the config for a missing plain model"

# Legal indentation must not turn an existing default or pool key into a duplicate.
sed 's/^default_model/  default_model/; s/^kimi-k3-low =/  kimi-k3-low =/' "${cfg}" > "${cfg}.indented"
mv "${cfg}.indented" "${cfg}"
write_env 'STAR_PLAN_MODEL=kimi:kimi-k3' 'STAR_EXEC_MODEL=kimi:kimi-k3@low' 'STAR_READ_MODEL='
(cd "${PROJECT}" && KIMI_CODE_HOME="${KIMI_HOME}" bash execs/configure.sh --kimi-pool >/dev/null)
expect_pool "indented default changed" '  default_model = "kimi-k3-low"'
expect_pool "indented pool key changed" '  kimi-k3-low = "User'"'"'s own hint, kept."'
expect_pool "existing plain model not registered" '"kimi-k3" = "STAR plan tier: kimi-k3."'
before="$(cksum "${cfg}")"
(cd "${PROJECT}" && KIMI_CODE_HOME="${KIMI_HOME}" bash execs/configure.sh --kimi-pool >/dev/null)
[[ "$(cksum "${cfg}")" == "${before}" ]] || fail "--kimi-pool is not idempotent with indented keys"
write_env 'STAR_PLAN_MODEL=kimi:kimi-k3@max' 'STAR_EXEC_MODEL=' 'STAR_READ_MODEL='
cat > "${cfg}" <<'EOF'
[models.kimi-k3]
provider = "managed:kimi-code"
model = "k3"
support_efforts = ["max"]
[secondary_model]
default_model = "kimi-k3"
models = { kimi-k3 = "x" }
EOF
before="$(cksum "${cfg}")"
if (cd "${PROJECT}" && KIMI_CODE_HOME="${KIMI_HOME}" bash execs/configure.sh --kimi-pool >/dev/null 2>&1); then
	fail "--kimi-pool accepted an inline-table pool"
fi
[[ "$(cksum "${cfg}")" == "${before}" ]] || fail "--kimi-pool changed an unsupported config"
note "--kimi-pool registers variants and pool keys, keeps user entries, skips dangling aliases"

# Missing aliases must also leave a config with no pool entirely untouched.
printf '%s\n' '[models.kimi-k3]' 'model = "k3"' > "${cfg}"
write_env 'STAR_PLAN_MODEL=kimi:ghost' 'STAR_EXEC_MODEL=' 'STAR_READ_MODEL='
before="$(cksum "${cfg}")"
(cd "${PROJECT}" && KIMI_CODE_HOME="${KIMI_HOME}" bash execs/configure.sh --kimi-pool >/dev/null)
[[ "$(cksum "${cfg}")" == "${before}" ]] || fail "--kimi-pool created a pool for a missing model"

# Pool registration is independent of the project interpreter configuration.
cp "${cfg}" "${cfg}.expected-backup"
write_env "PYTHON_HOME=${TMP_DIR}/missing-python" 'STAR_PLAN_MODEL=kimi:kimi-k3'
(cd "${PROJECT}" && KIMI_CODE_HOME="${KIMI_HOME}" bash execs/configure.sh --kimi-pool >/dev/null)
expect_toml_field '["secondary_model"]' default_model '"kimi-k3"'
expect_toml_field '["secondary_model"."models"]' kimi-k3 '"STAR plan tier: kimi-k3."'
backup_found=false
for backup in "${cfg}".star-bak-*; do
	if cmp -s "${backup}" "${cfg}.expected-backup"; then backup_found=true; fi
done
[[ "${backup_found}" == true ]] || fail "--kimi-pool did not preserve a complete backup"
note "--kimi-pool handles missing pools without Python and preserves a complete backup"

# A canonical quoted model name containing dots stays one table component;
# cloned variants retain comments, provider fields and nested user overrides.
cat > "${cfg}" <<'EOF'
# User configuration stays.
[models."vendor.k3"]
provider = "managed:kimi-code"
model = "k3"
support_efforts = ["high", "max"]
default_effort = "high"
custom_flag = true # kept in the variant
[models."vendor.k3".overrides]
temperature = 0.25
default_effort = "high"
[secondary_model]
force = true
EOF
write_env 'STAR_PLAN_MODEL=kimi:vendor.k3@max' 'STAR_EXEC_MODEL=' 'STAR_READ_MODEL='
cp "${cfg}" "${cfg}.quoted-original"
pool_output="$(cd "${PROJECT}" && KIMI_CODE_HOME="${KIMI_HOME}" bash execs/configure.sh --kimi-pool 2>&1)"
grep -Fq 'secondary_model.force overrides per-alias routing' <<<"${pool_output}" || fail "missing pool override warning"
expect_toml_field '["models"."vendor.k3-max"]' provider '"managed:kimi-code"'
expect_toml_field '["models"."vendor.k3-max"."overrides"]' temperature '0.25'
expect_toml_field '["models"."vendor.k3-max"."overrides"]' default_effort '"max"'
grep -Fq 'custom_flag = true # kept in the variant' "${cfg}" || fail "variant lost custom field/comment"
sed '/^"default_model" =/d' "${cfg}" | head -n "$(wc -l < "${cfg}.quoted-original" | tr -d ' ')" > "${cfg}.prefix"
cmp -s "${cfg}.prefix" "${cfg}.quoted-original" || fail "original comments or fields changed"
before="$(cksum "${cfg}")"
(cd "${PROJECT}" && KIMI_CODE_HOME="${KIMI_HOME}" bash execs/configure.sh --kimi-pool >/dev/null 2>&1)
[[ "$(cksum "${cfg}")" == "${before}" ]] || fail "quoted model config is not idempotent"
write_env 'STAR_PLAN_MODEL=kimi:vendor.k3@low' 'STAR_EXEC_MODEL=' 'STAR_READ_MODEL='
(cd "${PROJECT}" && KIMI_CODE_HOME="${KIMI_HOME}" bash execs/configure.sh --kimi-pool >/dev/null 2>&1)
[[ "$(cksum "${cfg}")" == "${before}" ]] || fail "unsupported depth changed config"
write_env 'STAR_PLAN_MODEL=kimi:vendor.k3@unknown' 'STAR_EXEC_MODEL=' 'STAR_READ_MODEL='
(cd "${PROJECT}" && KIMI_CODE_HOME="${KIMI_HOME}" bash execs/configure.sh --kimi-pool >/dev/null 2>&1)
[[ "$(cksum "${cfg}")" == "${before}" ]] || fail "unknown depth suffix created a dangling alias"
note "--kimi-pool preserves quoted dotted names, provider fields, nested overrides and comments; unsupported depths leave no aliases"

# Unsupported forms are rejected as a whole, without either a partial update or
# a backup. Lack of a final newline does not change a no-op configuration.
for layout in inline multiline dotted array-table secondary-array-table invalid-number invalid-date; do
	case "${layout}" in
		inline) printf '[models.k3]\nmodel = "k3"\nextra = { enabled = true }\n' > "${cfg}" ;;
		multiline) printf '[models.k3]\nmodel = "k3"\nsupport_efforts = [\n"high"\n]\n' > "${cfg}" ;;
		dotted) printf 'models.k3.model = "k3"\n' > "${cfg}" ;;
		array-table) printf '[[models.k3]]\nmodel = "k3"\n' > "${cfg}" ;;
		secondary-array-table) printf '[models.k3]\nmodel = "k3"\n[[secondary_model]]\ndefault_model = "k3"\n' > "${cfg}" ;;
		invalid-number) printf '[models.k3]\nmodel = "k3"\nsize = 01\n' > "${cfg}" ;;
		invalid-date) printf '[models.k3]\nmodel = "k3"\ncreated = 2026-02-30\n' > "${cfg}" ;;
	esac
	write_env 'STAR_PLAN_MODEL=kimi:k3' 'STAR_EXEC_MODEL=' 'STAR_READ_MODEL='
	before="$(cksum "${cfg}")"
	backup_count="$(find "${KIMI_HOME}" -name 'config.toml.star-bak-*' | wc -l)"
	if (cd "${PROJECT}" && KIMI_CODE_HOME="${KIMI_HOME}" bash execs/configure.sh --kimi-pool >/dev/null 2>&1); then
		fail "--kimi-pool accepted unsupported ${layout} layout"
	fi
	[[ "$(cksum "${cfg}")" == "${before}" ]] || fail "--kimi-pool changed unsupported ${layout} layout"
	[[ "$(find "${KIMI_HOME}" -name 'config.toml.star-bak-*' | wc -l)" == "${backup_count}" ]] || fail "unsupported layout made a backup"
done
printf '[models.k3]\nmodel = "k3"' > "${cfg}"
write_env 'STAR_PLAN_MODEL=kimi:ghost' 'STAR_EXEC_MODEL=' 'STAR_READ_MODEL='
before="$(cksum "${cfg}")"
(cd "${PROJECT}" && KIMI_CODE_HOME="${KIMI_HOME}" bash execs/configure.sh --kimi-pool >/dev/null 2>&1)
[[ "$(cksum "${cfg}")" == "${before}" ]] || fail "no-op added a final newline"
note "--kimi-pool rejects unsupported layouts unchanged and preserves no-op files without a final newline"

# --kimi-pool refuses a missing config rather than inventing one.
if (cd "${PROJECT}" && KIMI_CODE_HOME="${TMP_DIR}/nowhere" bash execs/configure.sh --kimi-pool >/dev/null 2>&1); then
	fail "--kimi-pool ran without a config.toml"
fi
note "--kimi-pool refuses a missing config"

# P0 regression: .kimi-code/hooks/install.sh appends [[hooks]] array-of-tables
# blocks into config.toml; --kimi-pool must preserve non-models/non-secondary_model
# [[...]] blocks verbatim in both installation orders, isolate its summary to kimi,
# and distinguish "already registered" from "skipped as unavailable".
KIMI_ORDER1="${TMP_DIR}/kimi-order1"
KIMI_ORDER2="${TMP_DIR}/kimi-order2"
mkdir -p "${KIMI_ORDER1}" "${KIMI_ORDER2}"
for dir in "${KIMI_ORDER1}" "${KIMI_ORDER2}"; do
	cat > "${dir}/config.toml" <<'EOF'
[models.kimi-k3]
provider = "managed:kimi-code"
model = "k3"
support_efforts = ["low", "high", "max"]
default_effort = "high"

[[custom_plugins]]
name = "keep-opaque"
meta = { nested = true }
EOF
done
write_env \
	'STAR_PLAN_MODEL=kimi:kimi-k3@max,cursor:cursor-ignored,devin:devin-ignored' \
	'STAR_EXEC_MODEL=kimi:kimi-k3@high,qwen:qwen-ignored' \
	'STAR_READ_MODEL=claude:claude-ignored'
# Order 1: install.sh first, then configure.sh --kimi-pool.
KIMI_CODE_HOME="${KIMI_ORDER1}" bash "${ROOT_DIR}/.kimi-code/hooks/install.sh" >/dev/null
order1_out="$(cd "${PROJECT}" && KIMI_CODE_HOME="${KIMI_ORDER1}" bash execs/configure.sh --kimi-pool 2>&1)"
for hook_cmd in '.kimi-code/hooks/star_model_id.sh' '.kimi-code/hooks/star_memory.sh' '.kimi-code/hooks/star_commit_guard.sh' 'meta = { nested = true }'; do
	grep -Fq "${hook_cmd}" "${KIMI_ORDER1}/config.toml" || fail "Order 1 lost opaque array-table content: ${hook_cmd}"
done
grep -Fq '"kimi-k3-max" = "STAR plan tier: kimi-k3 at max effort."' "${KIMI_ORDER1}/config.toml" ||
	fail "Order 1 did not register kimi-k3-max after install.sh"
grep -Fq 'gives Kimi Code at dispatch: model alias kimi-k3-max' <<<"${order1_out}" ||
	fail "--kimi-pool omitted kimi summary"
if grep -Eq 'gives (cursor|Devin|Qwen Code|Claude Code)|stamped into' <<<"${order1_out}"; then
	fail "--kimi-pool printed non-kimi harness summary: ${order1_out}"
fi
order1_again="$(cd "${PROJECT}" && KIMI_CODE_HOME="${KIMI_ORDER1}" bash execs/configure.sh --kimi-pool 2>&1)"
grep -Fq 'all configured Kimi entries are already registered; config unchanged.' <<<"${order1_again}" ||
	fail "--kimi-pool did not report all-already-registered distinctly: ${order1_again}"
# Order 2: configure.sh --kimi-pool first, then install.sh, then --kimi-pool again.
(cd "${PROJECT}" && KIMI_CODE_HOME="${KIMI_ORDER2}" bash execs/configure.sh --kimi-pool >/dev/null)
KIMI_CODE_HOME="${KIMI_ORDER2}" bash "${ROOT_DIR}/.kimi-code/hooks/install.sh" >/dev/null
before_order2="$(cksum "${KIMI_ORDER2}/config.toml")"
order2_again="$(cd "${PROJECT}" && KIMI_CODE_HOME="${KIMI_ORDER2}" bash execs/configure.sh --kimi-pool 2>&1)"
[[ "$(cksum "${KIMI_ORDER2}/config.toml")" == "${before_order2}" ]] ||
	fail "Order 2 --kimi-pool was not idempotent after install.sh"
for hook_cmd in '.kimi-code/hooks/star_model_id.sh' '.kimi-code/hooks/star_memory.sh' '.kimi-code/hooks/star_commit_guard.sh'; do
	grep -Fq "${hook_cmd}" "${KIMI_ORDER2}/config.toml" || fail "Order 2 lost hook block: ${hook_cmd}"
done
grep -Fq 'all configured Kimi entries are already registered; config unchanged.' <<<"${order2_again}" ||
	fail "Order 2 re-run message wrong: ${order2_again}"
# Distinguish all-unavailable vs mixed already-registered + unavailable.
write_env 'STAR_PLAN_MODEL=kimi:ghost@high' 'STAR_EXEC_MODEL=' 'STAR_READ_MODEL='
unavail_out="$(cd "${PROJECT}" && KIMI_CODE_HOME="${KIMI_ORDER1}" bash execs/configure.sh --kimi-pool 2>&1)"
grep -Fq 'all configured Kimi entries were skipped as unavailable; config unchanged.' <<<"${unavail_out}" ||
	fail "--kimi-pool did not distinguish all-skipped unavailable entries: ${unavail_out}"
write_env 'STAR_PLAN_MODEL=kimi:kimi-k3@max' 'STAR_EXEC_MODEL=kimi:ghost' 'STAR_READ_MODEL='
mixed_out="$(cd "${PROJECT}" && KIMI_CODE_HOME="${KIMI_ORDER1}" bash execs/configure.sh --kimi-pool 2>&1)"
grep -Fq 'available Kimi entries are already registered; remaining entries were skipped as unavailable; config unchanged.' <<<"${mixed_out}" ||
	fail "--kimi-pool did not distinguish mixed registered + unavailable entries: ${mixed_out}"
note "--kimi-pool coexists with .kimi-code/hooks/install.sh in both orders, isolates summary to kimi, and distinguishes already-registered vs unavailable"

# Only positive numeric suffixes are depths. Zero and unknown suffixes belong to
# the model name; leading zeros on a positive number do not change its validity.
for suffix in 0 00 keep 1 001 2048; do
	write_env "STAR_PLAN_MODEL=codex:gpt-6-astra@${suffix}" 'STAR_EXEC_MODEL=' 'STAR_READ_MODEL='
	case "${suffix}" in
		0|00|keep) expected="model gpt-6-astra@${suffix}, requested reasoning effort default" ;;
		*) expected="model gpt-6-astra, requested reasoning effort ${suffix}" ;;
	esac
	codex_output="$(models_output --harnesses codex)"
	grep -Fq "${expected}" <<<"${codex_output}" || fail "incorrect Codex suffix parsing: @${suffix}"
done
note "positive integer depths parse; zero and unknown suffixes remain model text"

# An entry with no depth changes no depth: the stamps above stay as they are.
write_env 'STAR_PLAN_MODEL=claude:claude-plan' 'STAR_EXEC_MODEL=' 'STAR_READ_MODEL='
run_models
expect_effort "${PROJECT}/.claude/skills/star-plan-executor/SKILL.md" xhigh
expect_effort "${PROJECT}/.claude/skills/star-code-reviewer/SKILL.md" high
note "an entry without a depth leaves the stamped depth in place"

before="$(snapshot)"
run_models
[[ "$(snapshot)" == "${before}" ]] || fail "a second configure.sh run changed the fixture"
note "configure.sh is idempotent"

write_env 'STAR_PLAN_MODEL=unknown:ignored' 'STAR_EXEC_MODEL=' 'STAR_READ_MODEL='
run_models --harnesses qwen
expect_model "${PROJECT}/.qwen/agents/star-plan.md" qwen-plan
expect_model "${PROJECT}/.qwen/agents/star-exec.md" bare-exec
note "unknown tags and empty values leave existing stamps alone"

write_env 'STAR_PLAN_MODEL=cursor:cursor-only,devin:devin-only,qwen:qwen-only' 'STAR_EXEC_MODEL=' 'STAR_READ_MODEL='
devin_before="$(cat "${PROJECT}/.devin/agents/star-plan.md")"
run_models --harnesses cursor
expect_plain_model "${PROJECT}/.cursor/agents/star-plan.md" cursor-only
expect_model "${PROJECT}/.qwen/agents/star-plan.md" qwen-plan
[[ "$(cat "${PROJECT}/.devin/agents/star-plan.md")" == "${devin_before}" ]] ||
	fail "--harnesses cursor stamped the unselected Devin tree"
expect_model "${PROJECT}/.claude/skills/star-flow-status/SKILL.md" claude-read
note "--harnesses changes only the selected tree"

# Summary & validation coverage: DSH reporting, Claude PLAN/EXEC without @depth,
# Qwen @depth ignored notice, Devin bounded-profile summary names, and warnings
# for unrecognized <tag>: prefixes.
write_env \
	'STAR_PLAN_MODEL=claude:opus,dsh:deepseek-r1@high,qwen:qwen-max@high,devin:devin-plan,cluade:typo-model' \
	'STAR_EXEC_MODEL=claude:sonnet,dsh:deepseek-v3,openai:gpt-5' \
	'STAR_READ_MODEL=devin:devin-read'
summary_out="$(models_output)"
for expected in \
	'STAR_PLAN_MODEL in .env gives Claude Code at dispatch: model opus; no model stamp is required.' \
	'STAR_EXEC_MODEL in .env gives Claude Code at dispatch: model sonnet; no model stamp is required.' \
	"STAR_PLAN_MODEL in .env resolves to deepseek-r1 (@high) for DSH, but DSH's subagent tool exposes no per-dispatch model or depth selector" \
	"STAR_EXEC_MODEL in .env resolves to deepseek-v3 for DSH, but DSH's subagent tool exposes no per-dispatch model selector" \
	'STAR_PLAN_MODEL in .env gives Qwen Code: qwen-max stamped into .qwen/agents/star-plan.md; @high is ignored because Qwen Code exposes no per-agent depth.' \
	'STAR_PLAN_MODEL in .env gives Devin: devin-plan stamped into .devin/agents/star-plan.md and .devin/agents/star-plan-blind.md.' \
	'STAR_READ_MODEL in .env gives Devin: devin-read stamped into .devin/agents/star-read.md and .devin/agents/star-read-local.md.' \
	"WARNING: STAR_PLAN_MODEL in .env contains unrecognized harness prefix 'cluade:' in 'cluade:typo-model'" \
	"WARNING: STAR_EXEC_MODEL in .env contains unrecognized harness prefix 'openai:' in 'openai:gpt-5'"; do
	grep -Fq "${expected}" <<<"${summary_out}" || fail "summary missing expected line: ${expected}\n--- output ---\n${summary_out}"
done
expect_model "${PROJECT}/.qwen/agents/star-plan.md" qwen-max
note "configure.sh summarizes DSH, Claude PLAN/EXEC without depth, Qwen ignored depth, Devin read-only profiles, and unrecognized tag prefixes"

# Stale-stamp warning on ordinary runs (preserving non-clobber) and --reset to
# restore shipped defaults (both per-harness and full).
write_env 'STAR_PLAN_MODEL=' 'STAR_EXEC_MODEL=' 'STAR_READ_MODEL='
stale_out="$(models_output)"
for expected in \
	'WARNING: STAR_READ_MODEL is empty for claude, but .claude/skills/star-flow-status/SKILL.md still has non-default stamp' \
	'WARNING: STAR_PLAN_MODEL sets no depth for claude, but non-default effort stamps remain on disk' \
	'WARNING: STAR_PLAN_MODEL is empty for cursor, but .cursor/agents/star-plan.md still has non-default stamp' \
	'WARNING: STAR_PLAN_MODEL is empty for qwen, but .qwen/agents/star-plan.md still has non-default stamp' \
	'WARNING: STAR_PLAN_MODEL is empty for devin, but .devin/agents/star-plan.md still has non-default stamp' \
	'WARNING: STAR_PLAN_MODEL is empty for devin, but .devin/agents/star-plan-blind.md still has non-default stamp'; do
	grep -Fq "${expected}" <<<"${stale_out}" || fail "stale-stamp warning missing: ${expected}\n--- output ---\n${stale_out}"
done
# Ordinary run must still preserve existing stamps (non-clobber contract).
expect_plain_model "${PROJECT}/.cursor/agents/star-plan.md" cursor-only
expect_model "${PROJECT}/.qwen/agents/star-plan.md" qwen-max
expect_model "${PROJECT}/.devin/agents/star-plan-blind.md" devin-plan
expect_effort "${PROJECT}/.claude/skills/star-plan-executor/SKILL.md" xhigh

# --reset cannot combine with --kimi-pool.
if models_output --reset --kimi-pool >/dev/null 2>&1; then
	fail "configure.sh accepted --reset --kimi-pool"
fi
# Scoped --reset restores only the selected harness.
models_output --reset --harnesses cursor >/dev/null
for tier in plan exec read; do
	expect_plain_model "${PROJECT}/.cursor/agents/star-${tier}.md" inherit
done
expect_model "${PROJECT}/.qwen/agents/star-plan.md" qwen-max
# Full --reset restores all shipped defaults across Claude, Cursor, Qwen, Devin.
models_output --reset >/dev/null
for tier in plan exec read; do
	expect_plain_model "${PROJECT}/.cursor/agents/star-${tier}.md" inherit
	expect_plain_model "${PROJECT}/.qwen/agents/star-${tier}.md" inherit
	! grep -q '^effort:' "${PROJECT}/.claude/agents/star-${tier}.md" ||
		fail "--reset left effort on .claude/agents/star-${tier}.md"
done
for devin_agent in star-plan star-exec star-read star-plan-blind star-read-local; do
	! grep -q '^model:' "${PROJECT}/.devin/agents/${devin_agent}.md" ||
		fail "--reset left model on .devin/agents/${devin_agent}.md"
done
for skill in star-flow-status star-expt-digest; do
	expect_plain_model "${PROJECT}/.claude/skills/${skill}/SKILL.md" sonnet
	grep -Fqx 'effort: medium' "${PROJECT}/.claude/skills/${skill}/SKILL.md" ||
		fail "--reset did not restore effort: medium on .claude/skills/${skill}/SKILL.md"
done
for skill in star-plan-executor star-code-reviewer; do
	! grep -q '^effort:' "${PROJECT}/.claude/skills/${skill}/SKILL.md" ||
		fail "--reset left effort on .claude/skills/${skill}/SKILL.md"
done
# After --reset, an empty .env emits no stale-stamp warnings.
clean_after_reset="$(models_output)"
! grep -Fq 'still has non-default stamp' <<<"${clean_after_reset}" || fail "stale-stamp warning persisted after --reset"
! grep -Fq 'non-default effort stamps remain' <<<"${clean_after_reset}" || fail "stale effort warning persisted after --reset"
note "empty keys warn on stale stamps without clobbering; --reset restores shipped defaults cleanly"

# The tier lists in execs/configure.sh duplicate the roster's Tier column, and a skill
# that changes tier in one and not the other takes the wrong depth with nothing said.
roster_tier_skills() { # $1 = plan, exec, or read
	awk -v want="$1" -F'|' '
		/^\| `star-/ {
			name = $2; tier = $3
			gsub(/\302\240/, "", name); gsub(/[` \t]/, "", name); sub(/†/, "", name)
			gsub(/[ \t]/, "", tier)
			if (tier == want) print name
		}
	' "${ROOT_DIR}/docs/mds/star-workflow/research-workflow-conventions.md" | LC_ALL=C sort
}
script_tier_skills() { # $1 = plan, exec, or read
	awk -v arr="CLAUDE_$(printf '%s' "$1" | tr '[:lower:]' '[:upper:]')_SKILLS=(" '
		index($0, arr) == 1 { inside = 1; next }
		inside && /^\)/ { exit }
		inside { gsub(/["[:space:]]/, ""); if ($0 != "") print }
	' "${ROOT_DIR}/execs/configure.sh" | LC_ALL=C sort
}
for tier in plan exec read; do
	diff <(roster_tier_skills "${tier}") <(script_tier_skills "${tier}") > /dev/null ||
		fail "execs/configure.sh's ${tier}-tier skill list does not match the §10 roster's ${tier} rows"
done
note "the depth-stamp tier lists match the conventions §10 roster"

DELEGATING_SKILLS=(
	star-code-architect
	star-code-reviewer
	star-expt-analyst
	star-idea-storm
	star-metd-summarize
	star-plan-coach
	star-plan-executor
	star-plan-reviser
	star-proj-adopt
	star-refs-reviewer
)
for tree in .agents .claude .cursor .dsh .kimi-code .pi .qwen; do
	for skill in "${DELEGATING_SKILLS[@]}"; do
		file="${ROOT_DIR}/${tree}/skills/${skill}/SKILL.md"
		grep -Fq 'Passing a tier model' "${file}" || fail "${file} lacks the tier-model entry"
		grep -Eq '^\*\*Passing a tier model.*§6.*§10\.8.*§13' "${file}" || fail "${file} does not route delegation to shared scope, tier and harness rules"
	done
	for skill in star-flow-status star-expt-digest; do
		grep -Eq '^\*\*Tier:\*\* READ\.' "${ROOT_DIR}/${tree}/skills/${skill}/SKILL.md" || fail "${tree} ${skill} lacks its READ Tier line"
	done
done
note "seven trees retain tier-model entries on delegating skills, and flow-status and digest name their READ tier"

# Dispatch policy lives once in the harness adapter; manifests link to it above.
cursor_adapter=$(harness_adapter Cursor)
for rule in \
	'pass the stamped id when this session'\''s selectable `Task` `model` list contains it' \
	'scan that list for a slug of the same model family that already carries the wanted depth' \
	'omit `model` so the file stamp is not overridden' \
	'appends a configured `@<depth>` to the model as `-<depth>`'; do
	grep -Fq "${rule}" <<<"${cursor_adapter}" || fail "Cursor shared adapter lacks dispatch rule: ${rule}"
done
grep -Fq 'Pass the stamped id when this session'\''s selectable `Task` `model` list contains it' \
	"${ROOT_DIR}/.cursor/commands/star-auto.md" ||
	fail "Cursor star-auto does not pass the stamped id when Task lists it"
grep -Fq 'scan that list for a slug of the same model family that already carries the wanted depth' \
	"${ROOT_DIR}/.cursor/commands/star-auto.md" ||
	fail "Cursor star-auto does not map @depth onto a listed variant"
grep -Fq 'omit `model` so the file stamp is not overridden' \
	"${ROOT_DIR}/.cursor/commands/star-auto.md" ||
	fail "Cursor star-auto does not leave an unlisted Task model unpassed"
if grep -Fq 'Do not pass an undocumented per-call model parameter' \
	"${ROOT_DIR}/.cursor/commands/star-auto.md"; then
	fail "Cursor star-auto still forbids passing Task model"
fi
if grep -Fq 'they are not the routing' \
	"${ROOT_DIR}/.cursor/commands/star-auto.md"; then
	fail "Cursor star-auto still denies the official Cursor stamp"
fi
note "Cursor skills and star-auto stamp a flat -<depth> id, pass a listed Task slug, and omit model when none matches"

for schema in TaskItem ChainItem SubagentParams; do
	if ! sed -n "/const ${schema} = Type.Object({/,/^});/p" "${ROOT_DIR}/.pi/extensions/star-subagent/index.ts" | grep -Fq 'model: Type.Optional'; then
		fail "Pi ${schema} schema lacks model"
	fi
done
note "Pi single, parallel, and chain schemas expose model"

# Exercise the updater's actual install paths against a local upstream snapshot.
UPSTREAM="${TMP_DIR}/upstream with space"
UPDATE_PROJECT="${TMP_DIR}/update-project"
mkdir -p "${UPSTREAM}" "${UPDATE_PROJECT}"
git -C "${ROOT_DIR}" archive HEAD | tar -x -C "${UPSTREAM}"
cp -p "${ROOT_DIR}/execs/update.sh" "${ROOT_DIR}/execs/configure.sh" "${ROOT_DIR}/execs/run.sh" "${UPSTREAM}/execs/"
cp -p "${ROOT_DIR}/execs/scpts/.gitkeep" "${UPSTREAM}/execs/scpts/"
review_scripts=".agents/skills/star-code-reviewer/scripts"
mkdir -p "${UPSTREAM}/${review_scripts}"
cp -p "${ROOT_DIR}/${review_scripts}/review_state.sh" "${UPSTREAM}/${review_scripts}/"
source_skill=".agents/skills/star-flow-status"
mkdir -p "${UPSTREAM}/${source_skill}/scripts" "${UPSTREAM}/${source_skill}/references"
cp -p "${ROOT_DIR}/${source_skill}/scripts/source_state.sh" "${UPSTREAM}/${source_skill}/scripts/"
rm -f "${UPSTREAM}/${source_skill}/references/source_state.md" "${UPSTREAM}/${source_skill}/references/source_state_zh.md"
cp -p "${ROOT_DIR}/${source_skill}/references/source-state.md" "${UPSTREAM}/${source_skill}/references/"
mkdir -p "${UPSTREAM}/.agents/scripts"
cp -p "${ROOT_DIR}/.agents/scripts/"* "${UPSTREAM}/.agents/scripts/"
cp -p "${ROOT_DIR}/.cursor/hooks/star_model_id.sh" "${UPSTREAM}/.cursor/hooks/"
# The archive is HEAD's tree; the working tree's .devin and .agy configs — like
# execs/ and the shared helpers above — are what the cases below install and compare.
cp -Rp "${ROOT_DIR}/.devin/." "${UPSTREAM}/.devin/"
cp -p "${ROOT_DIR}/.agents/hooks.json" "${ROOT_DIR}/.agents/skills.json" "${UPSTREAM}/.agents/"
mkdir -p "${UPSTREAM}/.agy"
cp -Rp "${ROOT_DIR}/.agy/." "${UPSTREAM}/.agy/"
git -C "${UPSTREAM}" init -q -b main
git -C "${UPSTREAM}" add -f .
git -C "${UPSTREAM}" -c core.hooksPath=/dev/null -c user.name=Test \
	-c user.email=test@example.invalid commit -qm fixture
git -C "${UPDATE_PROJECT}" init -q
run_update() {
	(cd "${UPDATE_PROJECT}" && bash "$@") \
		> "${TMP_DIR}/update.log" 2>&1 || { cat "${TMP_DIR}/update.log"; fail "updater integration"; }
}
check_json_runtime() {
    local file output
    for file in json.sh json.awk launch.awk workflow.awk; do
        cmp -s "${ROOT_DIR}/.agents/scripts/$file" "${UPDATE_PROJECT}/.agents/scripts/$file" || fail "update omitted shared JSON helper $file"
    done
    output=$(printf '%s' '{"model_id":"fixture-runtime"}' | bash "${UPDATE_PROJECT}/.cursor/hooks/star_model_id.sh")
    [[ $output == *fixture-runtime* ]] || fail "installed hook cannot load the shared JSON reader"
}
update_expansion_marker="${TMP_DIR}/update-env-expansion-ran"
printf 'STAR_REPOSITORY="$(touch %s)"\n' "${update_expansion_marker}" > "${UPDATE_PROJECT}/.env"
if (cd "${UPDATE_PROJECT}" && bash "${UPSTREAM}/execs/update.sh" --adopt --harnesses cursor) \
		> "${TMP_DIR}/update.log" 2>&1; then
	fail "update.sh accepted shell expansion syntax in .env"
fi
[[ ! -e "${update_expansion_marker}" ]] || fail "update.sh executed shell expansion syntax in .env"
grep -Fq 'shell expansion is unsupported' "${TMP_DIR}/update.log" ||
	fail "update.sh did not explain rejected shell expansion syntax"
printf 'STAR_REPOSITORY="$(touch %s)"\nSTAR_HARNESSES="unterminated\nSTAR_READ_MODEL=cursor:fixture-read\n' \
	"${update_expansion_marker}" > "${UPDATE_PROJECT}/.env"
if ! (cd "${UPDATE_PROJECT}" && STAR_REPOSITORY="file://${UPSTREAM}" \
		bash "${UPSTREAM}/execs/update.sh" --adopt --harnesses cursor) \
		> "${TMP_DIR}/update.log" 2>&1; then
	cat "${TMP_DIR}/update.log"
	fail "updater overrides did not bypass unused malformed .env values"
fi
[[ ! -e "${update_expansion_marker}" ]] || fail "update.sh evaluated an overridden repository value"
check_json_runtime
[[ -f "${UPDATE_PROJECT}/execs/configure.sh" ]] || fail "adopt omitted configure.sh"
[[ -f "${UPDATE_PROJECT}/execs/scpts/.gitkeep" ]] || fail "adopt omitted the empty experiment directory marker"
[[ ! -e "${UPDATE_PROJECT}/execs/scpts/00_exp.sh" ]] || fail "adopt installed the removed example experiment"
adopt_usage="$(cd "${UPDATE_PROJECT}" && bash execs/run.sh)"
[[ "${adopt_usage}" == *'Usage:'* ]] || fail "fresh adoption does not show launcher help without an experiment"
expect_plain_model "${UPDATE_PROJECT}/.cursor/agents/star-read.md" fixture-read
cmp -s "${UPSTREAM}/docs/mds/star-workflow/research-workflow-conventions.md" \
	"${UPDATE_PROJECT}/docs/mds/star-workflow/research-workflow-conventions.md" ||
	fail "adopt omitted research-workflow-conventions.md"
for omitted in docs/mds/star-workflow/research-workflow-skills.md \
	docs/mds/star-workflow/research-workflow-skills.zh-CN.md \
	docs/srcs; do
	[[ ! -e "${UPDATE_PROJECT}/${omitted}" ]] || fail "adopt installed upstream-only ${omitted}"
done

printf 'STAR_REPOSITORY='"'"'%s'"'"' # local fixture\r\nSTAR_HARNESSES="unterminated\r\nSTAR_READ_MODEL='"'"'cursor:fixture-read'"'"'\r\n' \
	"file://${UPSTREAM}" > "${UPDATE_PROJECT}/.env"
printf '# stale test fixture\n' > "${UPDATE_PROJECT}/execs/configure.sh"
(cd "${UPDATE_PROJECT}" && STAR_HARNESSES=cursor bash execs/update.sh --force) \
	> "${TMP_DIR}/update.log" 2>&1 || { cat "${TMP_DIR}/update.log"; fail "updater environment override"; }
check_json_runtime
cmp -s "${UPSTREAM}/execs/configure.sh" "${UPDATE_PROJECT}/execs/configure.sh" || fail "update omitted configure.sh"
cmp -s "${UPSTREAM}/docs/mds/star-workflow/research-workflow-conventions.md" \
	"${UPDATE_PROJECT}/docs/mds/star-workflow/research-workflow-conventions.md" ||
	fail "update omitted research-workflow-conventions.md"
for omitted in docs/mds/star-workflow/research-workflow-skills.md \
	docs/mds/star-workflow/research-workflow-skills.zh-CN.md \
	docs/srcs; do
	[[ ! -e "${UPDATE_PROJECT}/${omitted}" ]] || fail "update --force installed upstream-only ${omitted}"
done
expect_plain_model "${UPDATE_PROJECT}/.cursor/agents/star-read.md" fixture-read
printf 'STAR_REPOSITORY='"'"'%s'"'"' # local fixture\r\nSTAR_HARNESSES="cursor" # selected tree\r\nSTAR_READ_MODEL='"'"'cursor:fixture-read'"'"'\r\n' \
	"file://${UPSTREAM}" > "${UPDATE_PROJECT}/.env"
rm "${UPDATE_PROJECT}/execs/configure.sh"
rm "${UPDATE_PROJECT}/${review_scripts}/review_state.sh"
rm -rf "${UPDATE_PROJECT}/.agents/scripts"
run_update execs/update.sh --force --skill star-flow-status --harnesses cursor
check_json_runtime
[[ -f "${UPDATE_PROJECT}/execs/configure.sh" ]] || fail "skill update omitted configure.sh"
cmp -s "${ROOT_DIR}/${review_scripts}/review_state.sh" "${UPDATE_PROJECT}/${review_scripts}/review_state.sh" ||
	fail "status-only update omitted its shared review-validity helper"
printf '# local edit\n' >> "${UPDATE_PROJECT}/${source_skill}/scripts/source_state.sh"
skill_diff_rc=0
(cd "${UPDATE_PROJECT}" && bash execs/update.sh --diff --skill star-flow-status --harnesses cursor) > "${TMP_DIR}/update.log" 2>&1 || skill_diff_rc=$?
[[ "${skill_diff_rc}" -eq 2 ]] || fail "expected exit 2 on modified source_state.sh diff, got ${skill_diff_rc}"
[[ "$(grep -Fc '  differs  .agents/skills/star-flow-status/scripts/source_state.sh' "${TMP_DIR}/update.log")" -eq 1 ]] ||
	{ cat "${TMP_DIR}/update.log"; fail "skill diff double-counted source_state.sh"; }
cp -p "${ROOT_DIR}/${source_skill}/scripts/source_state.sh" "${UPDATE_PROJECT}/${source_skill}/scripts/source_state.sh"
expect_plain_model "${UPDATE_PROJECT}/.cursor/agents/star-read.md" fixture-read
rm "${UPDATE_PROJECT}/${review_scripts}/review_state.sh"
run_update execs/update.sh --force --skill star-plan-executor --harnesses cursor
cmp -s "${ROOT_DIR}/${review_scripts}/review_state.sh" "${UPDATE_PROJECT}/${review_scripts}/review_state.sh" ||
	fail "executor-only update omitted its shared review-validity helper"
rm "${UPDATE_PROJECT}/${source_skill}/scripts/source_state.sh" "${UPDATE_PROJECT}/${source_skill}/references/source-state.md"
run_update execs/update.sh --force --skill star-expt-analyst --harnesses cursor
cmp -s "${ROOT_DIR}/${source_skill}/scripts/source_state.sh" "${UPDATE_PROJECT}/${source_skill}/scripts/source_state.sh" ||
	fail "analyst-only update omitted its shared source-validity helper"
cmp -s "${ROOT_DIR}/${source_skill}/references/source-state.md" "${UPDATE_PROJECT}/${source_skill}/references/source-state.md" ||
	fail "analyst-only update omitted its source-validity contract"
note "the updater honors overrides, installs shared validity helpers, and reapplies model settings"

# A stamped project previews as current, and neither an uncommitted stamp nor a
# project-own untracked file blocks the next update.
printf 'STAR_REPOSITORY='"'"'%s'"'"'\n  export STAR_HARNESSES=cursor\nSTAR_READ_MODEL='"'"'cursor:fixture-read'"'"'\n' \
	"file://${UPSTREAM}" > "${UPDATE_PROJECT}/.env"
run_update execs/update.sh --force
expect_plain_model "${UPDATE_PROJECT}/.cursor/agents/star-read.md" fixture-read
git -C "${UPDATE_PROJECT}" add -A
git -C "${UPDATE_PROJECT}" -c core.hooksPath=/dev/null -c user.name=Test -c user.email=test@example.invalid commit -qm stamped
if ! (cd "${UPDATE_PROJECT}" && bash execs/update.sh --diff) > "${TMP_DIR}/update.log" 2>&1; then
	cat "${TMP_DIR}/update.log"; fail "update.sh --diff reports a stamped project as changed"
fi
! grep -q '\.claude/' "${TMP_DIR}/update.log" || fail "an exported STAR_HARNESSES line was ignored"
printf 'STAR_REPOSITORY='"'"'%s'"'"'\nSTAR_HARNESSES=cursor\nSTAR_READ_MODEL='"'"'cursor:fixture-other'"'"'\n' \
	"file://${UPSTREAM}" > "${UPDATE_PROJECT}/.env"
(cd "${UPDATE_PROJECT}" && bash execs/configure.sh) > "${TMP_DIR}/update.log" 2>&1 || fail "configure.sh restamp"
mkdir -p "${UPDATE_PROJECT}/.cursor/skills/project-own"
printf 'own\n' > "${UPDATE_PROJECT}/.cursor/skills/project-own/SKILL.md"
run_update execs/update.sh
expect_plain_model "${UPDATE_PROJECT}/.cursor/agents/star-read.md" fixture-other
[[ -f "${UPDATE_PROJECT}/.cursor/skills/project-own/SKILL.md" ]] || fail "update removed a project-own skill"
note "a stamped project previews as current, and stamps or own files do not block an update"

# Pre-existing downstream copies of the human-facing skills guides and STAR
# images stay untouched across --diff, update, and --force, while
# research-workflow-conventions.md itself is still synced.
printf 'local-guide-en\n' > "${UPDATE_PROJECT}/docs/mds/star-workflow/research-workflow-skills.md"
printf 'local-guide-zh\n' > "${UPDATE_PROJECT}/docs/mds/star-workflow/research-workflow-skills.zh-CN.md"
mkdir -p "${UPDATE_PROJECT}/docs/srcs"
printf 'local-image\n' > "${UPDATE_PROJECT}/docs/srcs/star-research-workflow.png"
if ! (cd "${UPDATE_PROJECT}" && bash execs/update.sh --diff) > "${TMP_DIR}/update.log" 2>&1; then
	cat "${TMP_DIR}/update.log"; fail "update.sh --diff flagged unsynced skills guides or docs/srcs"
fi
run_update execs/update.sh
printf '# stale conventions\n' > "${UPDATE_PROJECT}/docs/mds/star-workflow/research-workflow-conventions.md"
run_update execs/update.sh --force
cmp -s "${UPSTREAM}/docs/mds/star-workflow/research-workflow-conventions.md" \
	"${UPDATE_PROJECT}/docs/mds/star-workflow/research-workflow-conventions.md" ||
	fail "update --force did not restore research-workflow-conventions.md"
[[ "$(cat "${UPDATE_PROJECT}/docs/mds/star-workflow/research-workflow-skills.md")" == "local-guide-en" ]] ||
	fail "update --force overwrote local research-workflow-skills.md"
[[ "$(cat "${UPDATE_PROJECT}/docs/mds/star-workflow/research-workflow-skills.zh-CN.md")" == "local-guide-zh" ]] ||
	fail "update --force overwrote local research-workflow-skills.zh-CN.md"
[[ "$(cat "${UPDATE_PROJECT}/docs/srcs/star-research-workflow.png")" == "local-image" ]] ||
	fail "update --force overwrote local docs/srcs/star-research-workflow.png"
[[ ! -e "${UPDATE_PROJECT}/docs/srcs/star-project-icon.png" ]] ||
	fail "update --force installed upstream docs/srcs/star-project-icon.png"
note "adopt, diff, update, and --force sync only research-workflow-conventions.md and leave skills guides and docs/srcs untouched"

# A malformed tier key is refused before anything is fetched or overwritten.
printf 'STAR_REPOSITORY='"'"'%s'"'"'\nSTAR_HARNESSES=cursor\nSTAR_PLAN_MODEL="$(touch %s)"\n' \
	"file://${UPSTREAM}" "${update_expansion_marker}" > "${UPDATE_PROJECT}/.env"
if (cd "${UPDATE_PROJECT}" && bash execs/update.sh --force) > "${TMP_DIR}/update.log" 2>&1; then
	fail "update.sh accepted a malformed STAR_PLAN_MODEL"
fi
grep -q 'Invalid STAR_PLAN_MODEL' "${TMP_DIR}/update.log" || fail "malformed tier key diagnostic"
! grep -q 'Fetching' "${TMP_DIR}/update.log" || fail "update.sh fetched before validating the tier keys"
expect_plain_model "${UPDATE_PROJECT}/.cursor/agents/star-read.md" fixture-other
note "a malformed tier key is refused before the fetch"

# --adopt never runs a project's own execs/configure.sh.
ADOPT_PROJECT="${TMP_DIR}/adopt-project"
adopt_marker="${TMP_DIR}/project-configure-ran"
mkdir -p "${ADOPT_PROJECT}/execs"
git -C "${ADOPT_PROJECT}" init -q
printf '#!/usr/bin/env bash\ntouch %q\n' "${adopt_marker}" > "${ADOPT_PROJECT}/execs/configure.sh"
(cd "${ADOPT_PROJECT}" && STAR_REPOSITORY="file://${UPSTREAM}" bash "${UPSTREAM}/execs/update.sh" --adopt --harnesses cursor) \
	> "${TMP_DIR}/update.log" 2>&1 || { cat "${TMP_DIR}/update.log"; fail "adopt with a project configure.sh"; }
[[ ! -e "${adopt_marker}" ]] || fail "--adopt ran the project's own execs/configure.sh"
grep -q "execs/configure.sh is the project's own" "${TMP_DIR}/update.log" || fail "--adopt did not report skipped stamping"
note "--adopt never runs a project's own configure.sh"

# Stamping refuses a manifest whose frontmatter never closes and leaves it intact.
printf 'STAR_HARNESSES=cursor\nSTAR_READ_MODEL=cursor:fixture-third\n' > "${UPDATE_PROJECT}/.env"
printf -- '---\nname: star-read\nmodel: fixture-other\n--- \nBody line.\n' > "${UPDATE_PROJECT}/.cursor/agents/star-read.md"
before=$(cat "${UPDATE_PROJECT}/.cursor/agents/star-read.md")
if (cd "${UPDATE_PROJECT}" && bash execs/configure.sh) > "${TMP_DIR}/update.log" 2>&1; then
	fail "configure.sh stamped a manifest with unclosed frontmatter"
fi
[[ "$(cat "${UPDATE_PROJECT}/.cursor/agents/star-read.md")" == "${before}" ]] || fail "configure.sh truncated an unclosed manifest"
note "stamping refuses unclosed frontmatter without truncating"

# A Devin adoption installs the whole .devin tree — the six registered hooks
# plus the sourced level helper, nine user-only wrappers, five dispatch
# profiles and configs that parse — and no sibling harness tree. The two
# read-only profiles take the same stamp their tier's named profile does.
DEVIN_PROJECT="${TMP_DIR}/devin-project"
mkdir -p "${DEVIN_PROJECT}"
git -C "${DEVIN_PROJECT}" init -q
printf 'STAR_REPOSITORY='"'"'file://%s'"'"'\nSTAR_HARNESSES=devin\nSTAR_PLAN_MODEL=devin:devin-plan@high\nSTAR_READ_MODEL=devin:devin-read\n' \
	"${UPSTREAM}" > "${DEVIN_PROJECT}/.env"
(cd "${DEVIN_PROJECT}" && bash "${UPSTREAM}/execs/update.sh" --adopt --harnesses devin) \
	> "${TMP_DIR}/update.log" 2>&1 || { cat "${TMP_DIR}/update.log"; fail "devin adopt"; }
for hook in star_model_id star_memory star_commit_guard star_involve_gate star_bash_gate star_involve_level star_involve_record; do
	[[ -f "${DEVIN_PROJECT}/.devin/hooks/${hook}.sh" ]] || fail "devin adopt omitted .devin/hooks/${hook}.sh"
done
[[ "$(find "${DEVIN_PROJECT}/.devin/skills" -name SKILL.md | wc -l | tr -d ' ')" == 9 ]] ||
	fail "devin adopt did not install the nine user-only wrappers"
for profile in star-plan star-exec star-read star-plan-blind star-read-local; do
	[[ -f "${DEVIN_PROJECT}/.devin/agents/${profile}.md" ]] || fail "devin adopt omitted .devin/agents/${profile}.md"
done
for tree in .claude .codex .cursor .dsh .kimi-code .pi .qwen .agy; do
	[[ ! -e "${DEVIN_PROJECT}/${tree}" ]] || fail "devin adopt installed sibling tree ${tree}"
done
expect_model "${DEVIN_PROJECT}/.devin/agents/star-plan.md" devin-plan-high
expect_model "${DEVIN_PROJECT}/.devin/agents/star-plan-blind.md" devin-plan-high
expect_model "${DEVIN_PROJECT}/.devin/agents/star-read-local.md" devin-read
(cd "${DEVIN_PROJECT}" && source .agents/scripts/json.sh && \
	star_json_eval 'x=1' < .devin/hooks.v1.json && star_json_eval 'x=1' < .devin/config.json) \
	>/dev/null || fail "devin adopt installed a config that does not parse"
note "devin adopt installs the .devin tree, no sibling harnesses, and stamps both read-only profiles"

# A kept hooks.v1.json that drifted — unanchored matcher, old timeout, no shell
# gate — is warned about by script name and preserved byte for byte. Drift is
# generated from the canonical file through the shipped JSON library so the
# kept file stays valid JSON throughout.
git -C "${DEVIN_PROJECT}" add -A
git -C "${DEVIN_PROJECT}" -c core.hooksPath=/dev/null -c user.name=Test \
	-c user.email=test@example.invalid commit -qm devin
kept="${DEVIN_PROJECT}/.devin/hooks.v1.json"
(cd "${DEVIN_PROJECT}" && source .agents/scripts/json.sh && star_json_eval '
	x=at(r,"PreToolUse[0]"); put(x,"matcher",string("exec"))
	h=get(x,"hooks"); nh=array()
	for(i=0;i<size(h);i++) {
		hk=get(h,i)
		if(index(field(hk,"command"),"star_bash_gate")) continue
		put(hk,"timeout",number(10)); add(nh,hk)
	}
	put(x,"hooks",nh); print json(r)' < .devin/hooks.v1.json > .devin/hooks.v1.json.drifted) ||
	fail "could not build the drifted hook config"
mv "${kept}.drifted" "${kept}"
drifted_sum="$(cksum "${kept}")"
(cd "${DEVIN_PROJECT}" && bash execs/update.sh) > "${TMP_DIR}/update.log" 2>&1 ||
	{ cat "${TMP_DIR}/update.log"; fail "devin update over a drifted kept config"; }
grep -q 'outdated or missing STAR hook registrations' "${TMP_DIR}/update.log" ||
	fail "a drifted kept hooks.v1.json drew no warning"
for script in star_bash_gate.sh star_commit_guard.sh; do
	grep -q "${script}" "${TMP_DIR}/update.log" || fail "warning omitted ${script}"
done
[[ "$(cksum "${kept}")" == "${drifted_sum}" ]] || fail "update overwrote the kept hooks.v1.json"
note "a drifted kept hooks.v1.json warns by script name and is preserved"

# A kept file that differs only in formatting, or adds a registration of the
# project's own, warns nothing: neither is a missing or outdated STAR entry.
# Built from upstream's canonical file, since the kept one still holds drift.
(cd "${DEVIN_PROJECT}" && source .agents/scripts/json.sh && star_json_eval '
	x=at(r,"SessionStart[0]"); h=get(x,"hooks")
	hk=object(); put(hk,"type",string("command"))
	put(hk,"command",string("bash .devin/hooks/star_project.sh")); put(hk,"timeout",number(5))
	add(h,hk); print json(r)' < "${UPSTREAM}/.devin/hooks.v1.json" > .devin/hooks.v1.json.custom) ||
	fail "could not build the custom kept config"
mv "${kept}.custom" "${kept}"
custom_sum="$(cksum "${kept}")"
(cd "${DEVIN_PROJECT}" && bash execs/update.sh) > "${TMP_DIR}/update.log" 2>&1 ||
	{ cat "${TMP_DIR}/update.log"; fail "devin update over a custom kept config"; }
! grep -q 'outdated or missing STAR hook registrations' "${TMP_DIR}/update.log" ||
	fail "formatting and a custom registration drew a drift warning"
[[ "$(cksum "${kept}")" == "${custom_sum}" ]] || fail "update overwrote the custom kept config"
note "a custom or reformatted kept hooks.v1.json warns nothing and is preserved"

# Drift inside a canonical command — extra arguments on the same script — is
# flagged for that script alone.
(cd "${DEVIN_PROJECT}" && source .agents/scripts/json.sh && star_json_eval '
	x=at(r,"SessionStart[0]"); h=get(x,"hooks")
	for(i=0;i<size(h);i++) {
		hk=get(h,i)
		if(index(field(hk,"command"),"star_memory"))
			put(hk,"command",string(field(hk,"command") " --changed"))
	}
	print json(r)' < "${UPSTREAM}/.devin/hooks.v1.json" > .devin/hooks.v1.json.cmdchange) ||
	fail "could not build the command-drifted kept config"
mv "${kept}.cmdchange" "${kept}"
cmdchange_sum="$(cksum "${kept}")"
(cd "${DEVIN_PROJECT}" && bash execs/update.sh) > "${TMP_DIR}/update.log" 2>&1 ||
	{ cat "${TMP_DIR}/update.log"; fail "devin update over a command-drifted kept config"; }
grep -q 'star_memory.sh' "${TMP_DIR}/update.log" || fail "a changed canonical command drew no per-script warning"
if grep -qE 'star_bash_gate\.sh|star_commit_guard\.sh' "${TMP_DIR}/update.log"; then
	fail "an unchanged registration was named alongside the changed command"
fi
[[ "$(cksum "${kept}")" == "${cmdchange_sum}" ]] || fail "update overwrote the command-drifted kept config"
note "a changed canonical command warns on that script only and is preserved"

# Antigravity's kept .agents/hooks.json gets the same structural comparison. A
# file whose paths were migrated to ../.agy/hooks/ but whose edit-gate matcher
# and guard timeout are the pre-.agy ones is named per script; one still on the
# old .gemini/antigravity-cli tree gets the legacy note too, in --diff as well;
# a kept .agents/skills.json on the old wrapper folder is told to replace it.
AGY_PROJECT="${TMP_DIR}/agy-project"
mkdir -p "${AGY_PROJECT}"
git -C "${AGY_PROJECT}" init -q
printf 'STAR_REPOSITORY='"'"'file://%s'"'"'\nSTAR_HARNESSES=agy\n' "${UPSTREAM}" > "${AGY_PROJECT}/.env"
(cd "${AGY_PROJECT}" && bash "${UPSTREAM}/execs/update.sh" --adopt --harnesses agy) \
	> "${TMP_DIR}/update.log" 2>&1 || { cat "${TMP_DIR}/update.log"; fail "agy adopt"; }
git -C "${AGY_PROJECT}" add -A
git -C "${AGY_PROJECT}" -c core.hooksPath=/dev/null -c user.name=Test \
	-c user.email=test@example.invalid commit -qm agy
agy_kept="${AGY_PROJECT}/.agents/hooks.json"
(cd "${AGY_PROJECT}" && bash execs/update.sh) > "${TMP_DIR}/update.log" 2>&1 ||
	{ cat "${TMP_DIR}/update.log"; fail "agy update over the canonical config"; }
! grep -qE 'STAR hook registrations|antigravity-cli' "${TMP_DIR}/update.log" ||
	fail "a canonical .agents/hooks.json drew a warning"
(cd "${AGY_PROJECT}" && source .agents/scripts/json.sh && star_json_eval '
	for(g=1;g<=size(r);g++) {
		grp=get(r,keys[r,g]); arr=get(grp,"PreToolUse")
		if(type(arr)!="array") continue
		for(i=0;i<size(arr);i++) {
			x=get(arr,i); h=get(x,"hooks")
			for(j=0;j<size(h);j++) {
				hk=get(h,j)
				if(index(field(hk,"command"),"star_involve_gate")) put(x,"matcher",string("write_to_file|replace_file_content|multi_replace_file_content"))
				if(index(field(hk,"command"),"star_commit_guard")) put(hk,"timeout",number(10))
			}
		}
	}
	print json(r)' < .agents/hooks.json > .agents/hooks.json.migrated) ||
	fail "could not build the path-only-migrated agy config"
mv "${agy_kept}.migrated" "${agy_kept}"
agy_sum="$(cksum "${agy_kept}")"
(cd "${AGY_PROJECT}" && bash execs/update.sh) > "${TMP_DIR}/update.log" 2>&1 ||
	{ cat "${TMP_DIR}/update.log"; fail "agy update over a path-only-migrated config"; }
grep -F 'outdated or missing STAR hook registrations: star_commit_guard.sh (outdated registration), star_involve_gate.sh (outdated registration).' "${TMP_DIR}/update.log" >/dev/null ||
	{ cat "${TMP_DIR}/update.log"; fail "a path-only-migrated .agents/hooks.json drew no per-script warning"; }
[[ "$(cksum "${agy_kept}")" == "${agy_sum}" ]] || fail "update overwrote the kept .agents/hooks.json"
sed 's#\.\./\.agy/hooks/#../.gemini/antigravity-cli/hooks/#g' "${UPSTREAM}/.agents/hooks.json" > "${agy_kept}"
printf '{"entries":[{"path":".gemini/antigravity-cli/skills"}]}\n' > "${AGY_PROJECT}/.agents/skills.json"
git -C "${AGY_PROJECT}" add -A
git -C "${AGY_PROJECT}" -c core.hooksPath=/dev/null -c user.name=Test \
	-c user.email=test@example.invalid commit -qm legacy
(cd "${AGY_PROJECT}" && bash execs/update.sh --diff) > "${TMP_DIR}/update.log" 2>&1 ||
	{ cat "${TMP_DIR}/update.log"; fail "agy --diff over a legacy config"; }
for message in 'still runs hooks from the old .gemini/antigravity-cli/hooks/ tree' \
	'still registers the old .gemini/antigravity-cli/skills wrappers'; do
	grep -qF "${message}" "${TMP_DIR}/update.log" || { cat "${TMP_DIR}/update.log"; fail "--diff omitted: ${message}"; }
done
if grep -q 're-run with --force' "${TMP_DIR}/update.log"; then
	fail "the agy note still suggests --force, which also replaces AGENTS.md"
fi
note "a kept .agents/hooks.json is compared per STAR script, legacy .gemini paths are named, and --diff gives the same notes"

# An empty kept .agents/hooks.json gets only the structural agy warning (no
# duplicate missing_hooks note), while a kept .claude/settings.json missing
# star_bash_gate.sh and the resolver allow-rule warns in both --diff and update.
printf '{}\n' > "${agy_kept}"
(cd "${AGY_PROJECT}" && bash execs/update.sh --diff) > "${TMP_DIR}/update.log" 2>&1 ||
	{ cat "${TMP_DIR}/update.log"; fail "agy --diff over empty hooks.json"; }
grep -Fq 'outdated or missing STAR hook registrations:' "${TMP_DIR}/update.log" ||
	{ cat "${TMP_DIR}/update.log"; fail "empty .agents/hooks.json drew no structural agy warning"; }
! grep -Fq 'does not register the STAR' "${TMP_DIR}/update.log" ||
	{ cat "${TMP_DIR}/update.log"; fail "empty .agents/hooks.json drew a duplicate missing_hooks warning"; }

CLAUDE_PROJECT="${TMP_DIR}/claude-project"
mkdir -p "${CLAUDE_PROJECT}"
git -C "${CLAUDE_PROJECT}" init -q
printf 'STAR_REPOSITORY='"'"'file://%s'"'"'\nSTAR_HARNESSES=claude\n' "${UPSTREAM}" > "${CLAUDE_PROJECT}/.env"
(cd "${CLAUDE_PROJECT}" && bash "${UPSTREAM}/execs/update.sh" --adopt --harnesses claude) \
	> "${TMP_DIR}/update.log" 2>&1 || { cat "${TMP_DIR}/update.log"; fail "claude adopt"; }
git -C "${CLAUDE_PROJECT}" add -A
git -C "${CLAUDE_PROJECT}" -c core.hooksPath=/dev/null -c user.name=Test \
	-c user.email=test@example.invalid commit -qm claude
grep -Ev 'star_bash_gate\.sh|star_model_id\.sh --resolve' "${UPSTREAM}/.claude/settings.json" > "${CLAUDE_PROJECT}/.claude/settings.json"
for mode in '--diff' ''; do
	if [[ -n "${mode}" ]]; then
		(cd "${CLAUDE_PROJECT}" && bash execs/update.sh "${mode}") > "${TMP_DIR}/update.log" 2>&1 ||
			{ cat "${TMP_DIR}/update.log"; fail "claude update ${mode} over drifted settings.json"; }
	else
		(cd "${CLAUDE_PROJECT}" && bash execs/update.sh) > "${TMP_DIR}/update.log" 2>&1 ||
			{ cat "${TMP_DIR}/update.log"; fail "claude update over drifted settings.json"; }
	fi
	grep -Fq 'shell gate' "${TMP_DIR}/update.log" ||
		{ cat "${TMP_DIR}/update.log"; fail "claude ${mode:-update} omitted missing shell gate warning"; }
	grep -Fq 'does not allow the model-id resolver' "${TMP_DIR}/update.log" ||
		{ cat "${TMP_DIR}/update.log"; fail "claude ${mode:-update} omitted missing resolver allow-rule warning"; }
done
note "kept config warnings cover Claude shell gate and resolver rule in --diff and update without duplicating Antigravity"

# Valid-JSON structural hook drift across wrapped configs (.claude/settings.json,
# .codex/hooks.json, .cursor/hooks.json, .qwen/settings.json), preserving custom
# hooks, plus Qwen resolver rule and Pi settings notices.
(cd "${CLAUDE_PROJECT}" && source .agents/scripts/json.sh && star_json_eval '
	h=get(r,"hooks"); delete h_dummy
	pre=get(h,"PreToolUse")
	for(i=0;i<size(pre);i++) {
		x=get(pre,i); arr=get(x,"hooks"); narr=array()
		for(j=0;j<size(arr);j++) {
			hk=get(arr,j)
			if(index(field(hk,"command"),"star_bash_gate")) continue
			add(narr,hk)
		}
		put(x,"hooks",narr)
	}
	# Add a custom user hook and drop SubagentStart.
	ss=at(h,"SessionStart[0]"); ssh=get(ss,"hooks")
	custom=object(); put(custom,"type",string("command")); put(custom,"command",string("bash .claude/hooks/star_custom_local.sh"))
	add(ssh,custom)
	nh=object()
	for(i=1;i<=size(h);i++) { k=keys[h,i]; if(k!="SubagentStart") put(nh,k,get(h,k)) }
	put(r,"hooks",nh); print json(r)' < "${UPSTREAM}/.claude/settings.json" > "${CLAUDE_PROJECT}/.claude/settings.json") ||
	fail "could not build valid drifted Claude settings.json"
(cd "${CLAUDE_PROJECT}" && bash execs/update.sh --diff) > "${TMP_DIR}/update.log" 2>&1 ||
	{ cat "${TMP_DIR}/update.log"; fail "claude --diff over valid drifted settings.json"; }
for expected in 'star_bash_gate.sh (missing)' 'star_memory.sh [SubagentStart] (missing)' 'star_model_id.sh [SubagentStart] (missing)'; do
	grep -Fq "${expected}" "${TMP_DIR}/update.log" || { cat "${TMP_DIR}/update.log"; fail "Claude structural drift omitted ${expected}"; }
done
! grep -Fq 'star_custom_local.sh' "${TMP_DIR}/update.log" || fail "Claude structural drift flagged a custom hook"
! grep -Fq 'does not register the STAR' "${TMP_DIR}/update.log" || fail "Claude valid-JSON drift duplicated grep fallback"
# Canonical Claude settings + custom hook only -> silent.
(cd "${CLAUDE_PROJECT}" && source .agents/scripts/json.sh && star_json_eval '
	ss=at(r,"hooks.SessionStart[0]"); ssh=get(ss,"hooks")
	custom=object(); put(custom,"type",string("command")); put(custom,"command",string("bash .claude/hooks/star_custom_local.sh"))
	add(ssh,custom); print json(r)' < "${UPSTREAM}/.claude/settings.json" > "${CLAUDE_PROJECT}/.claude/settings.json") ||
	fail "could not build custom Claude settings.json"
(cd "${CLAUDE_PROJECT}" && bash execs/update.sh --diff) > "${TMP_DIR}/update.log" 2>&1 ||
	{ cat "${TMP_DIR}/update.log"; fail "claude --diff over custom settings.json"; }
! grep -Fq 'outdated or missing STAR hook registrations' "${TMP_DIR}/update.log" ||
	{ cat "${TMP_DIR}/update.log"; fail "Claude custom-only hook drew drift warning"; }
note "Claude structural hook drift checks SubagentStart and PreToolUse while preserving custom hooks"

# Codex adopt: installs .codex tree, creates .agents/plugins/marketplace.json
# symlink, emits /hooks approval notice on install/update (silent on no-op),
# and detects structural drift in .codex/hooks.json.
CODEX_PROJECT="${TMP_DIR}/codex-project"
mkdir -p "${CODEX_PROJECT}"
git -C "${CODEX_PROJECT}" init -q
printf 'STAR_REPOSITORY='"'"'file://%s'"'"'\nSTAR_HARNESSES=codex\n' "${UPSTREAM}" > "${CODEX_PROJECT}/.env"
(cd "${CODEX_PROJECT}" && bash "${UPSTREAM}/execs/update.sh" --adopt --harnesses codex) \
	> "${TMP_DIR}/update.log" 2>&1 || { cat "${TMP_DIR}/update.log"; fail "codex adopt"; }
[[ -L "${CODEX_PROJECT}/.agents/plugins/marketplace.json" ]] || fail "codex adopt did not create marketplace symlink"
[[ "$(readlink "${CODEX_PROJECT}/.agents/plugins/marketplace.json")" == "../../.codex/plugins/marketplace.json" ]] ||
	fail "codex marketplace symlink target mismatch"
grep -Fq 'Run /hooks in the Codex CLI and approve them' "${TMP_DIR}/update.log" ||
	{ cat "${TMP_DIR}/update.log"; fail "codex adopt omitted /hooks approval notice"; }
git -C "${CODEX_PROJECT}" add -A
git -C "${CODEX_PROJECT}" -c core.hooksPath=/dev/null -c user.name=Test \
	-c user.email=test@example.invalid commit -qm codex
# No-op update must NOT emit /hooks approval notice.
(cd "${CODEX_PROJECT}" && bash execs/update.sh) > "${TMP_DIR}/update.log" 2>&1 ||
	{ cat "${TMP_DIR}/update.log"; fail "codex no-op update"; }
! grep -Fq 'Run /hooks in the Codex CLI' "${TMP_DIR}/update.log" ||
	fail "codex no-op update spammed /hooks approval notice"
# Updating a changed .codex/hooks/* script triggers the /hooks approval notice.
printf '\n# older hook\n' >> "${CODEX_PROJECT}/.codex/hooks/star_model_id.sh"
git -C "${CODEX_PROJECT}" add .codex/hooks/star_model_id.sh
git -C "${CODEX_PROJECT}" -c core.hooksPath=/dev/null -c user.name=Test \
	-c user.email=test@example.invalid commit -qm stale-hook
(cd "${CODEX_PROJECT}" && bash execs/update.sh) > "${TMP_DIR}/update.log" 2>&1 ||
	{ cat "${TMP_DIR}/update.log"; fail "codex hook update"; }
grep -Fq 'Run /hooks in the Codex CLI and approve them' "${TMP_DIR}/update.log" ||
	{ cat "${TMP_DIR}/update.log"; fail "codex hook update omitted /hooks approval notice"; }
# Structural drift on .codex/hooks.json (drifted matcher + custom hook).
(cd "${CODEX_PROJECT}" && source .agents/scripts/json.sh && star_json_eval '
	pre=at(r,"hooks.PreToolUse[0]"); put(pre,"matcher",string("Shell"))
	ss=at(r,"hooks.SessionStart[0]"); ssh=get(ss,"hooks")
	custom=object(); put(custom,"type",string("command")); put(custom,"command",string(".codex/hooks/star_custom.sh"))
	add(ssh,custom); print json(r)' < "${UPSTREAM}/.codex/hooks.json" > "${CODEX_PROJECT}/.codex/hooks.json") ||
	fail "could not build drifted codex hooks.json"
(cd "${CODEX_PROJECT}" && bash execs/update.sh --diff) > "${TMP_DIR}/update.log" 2>&1 ||
	{ cat "${TMP_DIR}/update.log"; fail "codex --diff over drifted hooks.json"; }
grep -Fq 'star_commit_guard.sh (outdated registration)' "${TMP_DIR}/update.log" ||
	{ cat "${TMP_DIR}/update.log"; fail "codex structural drift omitted star_commit_guard.sh"; }
! grep -Fq 'star_custom.sh' "${TMP_DIR}/update.log" || fail "codex structural drift flagged custom hook"
note "codex adopt links marketplace, emits /hooks notice only on install/change, and validates .codex/hooks.json structurally"

# Cursor + Qwen: structural hook drift on .cursor/hooks.json and .qwen/settings.json,
# Qwen resolver-rule notice, .cursorignore in PROJECT_CONFIGS, AGENTS.md vs
# .cursor/rules/agent-instructions.mdc divergence, and dirty-tree refusal.
CQ_PROJECT="${TMP_DIR}/cursor-qwen-project"
mkdir -p "${CQ_PROJECT}"
git -C "${CQ_PROJECT}" init -q
printf 'datas/\ninits/\nwkdrs/\n.star/memory/local/\n' > "${CQ_PROJECT}/.gitignore"
printf 'STAR_REPOSITORY='"'"'file://%s'"'"'\nSTAR_HARNESSES=cursor,qwen\n' "${UPSTREAM}" > "${CQ_PROJECT}/.env"
(cd "${CQ_PROJECT}" && bash "${UPSTREAM}/execs/update.sh" --adopt --harnesses cursor,qwen) \
	> "${TMP_DIR}/update.log" 2>&1 || { cat "${TMP_DIR}/update.log"; fail "cursor,qwen adopt"; }
grep -Fq 'does not ignore .env' "${TMP_DIR}/update.log" ||
	{ cat "${TMP_DIR}/update.log"; fail "adopt .gitignore check did not warn on missing .env"; }
! grep -Fq '.pi/npm/' "${TMP_DIR}/update.log" ||
	fail "non-pi adopt warned about .pi/npm/ in .gitignore"
[[ -f "${CQ_PROJECT}/.cursorignore" ]] || fail "cursor adopt omitted .cursorignore"
git -C "${CQ_PROJECT}" add -A
git -C "${CQ_PROJECT}" -c core.hooksPath=/dev/null -c user.name=Test \
	-c user.email=test@example.invalid commit -qm cq-init

# Dirty-tree refusal on an uncommitted edit to a STAR-managed file, lifted by --force.
printf '# uncommitted local edit\n' >> "${CQ_PROJECT}/docs/mds/star-workflow/research-workflow-conventions.md"
if (cd "${CQ_PROJECT}" && bash execs/update.sh) > "${TMP_DIR}/update.log" 2>&1; then
	fail "update.sh overwrote an uncommitted edit without --force"
fi
grep -Fq 'uncommitted changes' "${TMP_DIR}/update.log" ||
	{ cat "${TMP_DIR}/update.log"; fail "dirty-tree refusal missing diagnostic"; }
grep -Fq '# uncommitted local edit' "${CQ_PROJECT}/docs/mds/star-workflow/research-workflow-conventions.md" ||
	fail "dirty-tree refusal modified the working file"
(cd "${CQ_PROJECT}" && bash execs/update.sh --force) > "${TMP_DIR}/update.log" 2>&1 ||
	{ cat "${TMP_DIR}/update.log"; fail "update.sh --force failed on dirty tree"; }
cmp -s "${UPSTREAM}/docs/mds/star-workflow/research-workflow-conventions.md" \
	"${CQ_PROJECT}/docs/mds/star-workflow/research-workflow-conventions.md" ||
	fail "update.sh --force did not restore dirty managed file"

# .cursorignore as PROJECT_CONFIG: installed when missing, kept when customized.
rm -f "${CQ_PROJECT}/.cursorignore"
git -C "${CQ_PROJECT}" add -u .cursorignore
git -C "${CQ_PROJECT}" -c core.hooksPath=/dev/null -c user.name=Test \
	-c user.email=test@example.invalid commit -qm drop-cursorignore
(cd "${CQ_PROJECT}" && bash execs/update.sh) > "${TMP_DIR}/update.log" 2>&1 ||
	{ cat "${TMP_DIR}/update.log"; fail "update restoring missing .cursorignore"; }
grep -Fq 'Installed .cursorignore (project config)' "${TMP_DIR}/update.log" ||
	{ cat "${TMP_DIR}/update.log"; fail "missing .cursorignore install log"; }
printf 'custom_ignore/\n' >> "${CQ_PROJECT}/.cursorignore"
printf '\n# Local AGENTS addition\n' >> "${CQ_PROJECT}/AGENTS.md"
git -C "${CQ_PROJECT}" add .cursorignore AGENTS.md
git -C "${CQ_PROJECT}" -c core.hooksPath=/dev/null -c user.name=Test \
	-c user.email=test@example.invalid commit -qm custom-docs

# Drifted .cursor/hooks.json (missing star_memory.sh) and .qwen/settings.json
# (drifted timeout + missing resolver rule).
(cd "${CQ_PROJECT}" && source .agents/scripts/json.sh && star_json_eval '
	ss=at(r,"hooks.sessionStart"); nss=array()
	for(i=0;i<size(ss);i++) { hk=get(ss,i); if(!index(field(hk,"command"),"star_memory")) add(nss,hk) }
	custom=object(); put(custom,"command",string("./.cursor/hooks/star_local.sh")); add(nss,custom)
	put(get(r,"hooks"),"sessionStart",nss); print json(r)' < "${UPSTREAM}/.cursor/hooks.json" > "${CQ_PROJECT}/.cursor/hooks.json") ||
	fail "could not build drifted cursor hooks.json"
(cd "${CQ_PROJECT}" && source .agents/scripts/json.sh && star_json_eval '
	pre=at(r,"hooks.PreToolUse")
	for(i=0;i<size(pre);i++) {
		arr=get(get(pre,i),"hooks")
		for(j=0;j<size(arr);j++) { hk=get(arr,j); if(index(field(hk,"command"),"star_commit_guard")) put(hk,"timeout",number(1000)) }
	}
	allow=at(r,"permissions.allow"); nallow=array()
	for(i=0;i<size(allow);i++) { if(!index(val(get(allow,i)),"star_model_id.sh --resolve")) add(nallow,get(allow,i)) }
	put(get(r,"permissions"),"allow",nallow); print json(r)' < "${UPSTREAM}/.qwen/settings.json" > "${CQ_PROJECT}/.qwen/settings.json") ||
	fail "could not build drifted qwen settings.json"

(cd "${CQ_PROJECT}" && bash execs/update.sh) > "${TMP_DIR}/update.log" 2>&1 ||
	{ cat "${TMP_DIR}/update.log"; fail "cursor,qwen update over drifted configs"; }
for expected in \
	'.cursor/hooks.json was kept; outdated or missing STAR hook registrations: star_memory.sh (missing).' \
	'.qwen/settings.json was kept; outdated or missing STAR hook registrations: star_commit_guard.sh (outdated registration).' \
	'.qwen/settings.json does not allow the model-id resolver' \
	'Bash(bash .qwen/hooks/star_model_id.sh --resolve *)'; do
	grep -Fq "${expected}" "${TMP_DIR}/update.log" ||
		{ cat "${TMP_DIR}/update.log"; fail "cursor/qwen update omitted expected notice: ${expected}"; }
done
cmp -s "${UPSTREAM}/AGENTS.md" "${CQ_PROJECT}/AGENTS.md" || fail "ordinary update did not overwrite AGENTS.md (Q7)"
cmp -s "${UPSTREAM}/.cursor/rules/agent-instructions.mdc" "${CQ_PROJECT}/.cursor/rules/agent-instructions.mdc" || fail "ordinary update did not overwrite .cursor/rules/agent-instructions.mdc (Q7)"
grep -Fq 'custom_ignore/' "${CQ_PROJECT}/.cursorignore" || fail "ordinary update overwrote customized .cursorignore"
note "dirty-tree refusal, .cursorignore config handling, Q7 AGENTS/Cursor rule sync, and Cursor/Qwen hook & resolver checks work"

# Pi adopt: .gitignore warns on .env + .pi/{npm,git,sessions}/, note_pi_settings
# checks kept .pi/settings.json, and --skill syncs Pi runtime paths (.pi/agents,
# .pi/extensions/star-subagent).
PI_PROJECT="${TMP_DIR}/pi-project"
mkdir -p "${PI_PROJECT}"
git -C "${PI_PROJECT}" init -q
printf 'datas/\ninits/\nwkdrs/\n.star/memory/local/\n' > "${PI_PROJECT}/.gitignore"
printf 'STAR_REPOSITORY='"'"'file://%s'"'"'\nSTAR_HARNESSES=pi\n' "${UPSTREAM}" > "${PI_PROJECT}/.env"
(cd "${PI_PROJECT}" && bash "${UPSTREAM}/execs/update.sh" --adopt --harnesses pi) \
	> "${TMP_DIR}/update.log" 2>&1 || { cat "${TMP_DIR}/update.log"; fail "pi adopt"; }
for entry in '.env' '.pi/npm/' '.pi/git/' '.pi/sessions/'; do
	grep -Fq "${entry}" "${TMP_DIR}/update.log" ||
		{ cat "${TMP_DIR}/update.log"; fail "pi adopt .gitignore warning omitted ${entry}"; }
done
git -C "${PI_PROJECT}" add -A
git -C "${PI_PROJECT}" -c core.hooksPath=/dev/null -c user.name=Test \
	-c user.email=test@example.invalid commit -qm pi-init
printf '{"skills": []}\n' > "${PI_PROJECT}/.pi/settings.json"
(cd "${PI_PROJECT}" && bash execs/update.sh --dry-run) > "${TMP_DIR}/update.log" 2>&1 ||
	{ cat "${TMP_DIR}/update.log"; fail "pi --dry-run over drifted settings.json"; }
grep -Fq '.pi/settings.json was kept and is missing' "${TMP_DIR}/update.log" ||
	{ cat "${TMP_DIR}/update.log"; fail "note_pi_settings did not warn on missing .pi/settings.json keys"; }
rm -rf "${PI_PROJECT}/.pi/agents" "${PI_PROJECT}/.pi/extensions/star-subagent"
(cd "${PI_PROJECT}" && bash execs/update.sh --force --skill star-flow-status --harnesses pi) \
	> "${TMP_DIR}/update.log" 2>&1 || { cat "${TMP_DIR}/update.log"; fail "pi skill-sync"; }
[[ -d "${PI_PROJECT}/.pi/agents" && -f "${PI_PROJECT}/.pi/extensions/star-subagent/index.ts" ]] ||
	fail "pi --skill update omitted .pi/agents or .pi/extensions/star-subagent"
note "pi adopt .gitignore warning, note_pi_settings, and pi skill-sync runtime paths work"

# Kimi + DSH post-adopt & post-update notices, RETIRED_STAR_PATHS detection &
# --prune-retired, --dry-run alias, and single-pass self-update re-exec.
KD_PROJECT="${TMP_DIR}/kimi-dsh-project"
mkdir -p "${KD_PROJECT}"
git -C "${KD_PROJECT}" init -q
printf 'STAR_REPOSITORY='"'"'file://%s'"'"'\nSTAR_HARNESSES=kimi,dsh,claude,agy\n' "${UPSTREAM}" > "${KD_PROJECT}/.env"
(cd "${KD_PROJECT}" && bash "${UPSTREAM}/execs/update.sh" --adopt --harnesses kimi,dsh,claude,agy) \
	> "${TMP_DIR}/update.log" 2>&1 || { cat "${TMP_DIR}/update.log"; fail "kimi,dsh adopt"; }
for expected in \
	'bash .kimi-code/hooks/install.sh' \
	'/plugins install ./.kimi-code/plugins/star' \
	'bash .dsh/hooks/install.sh' \
	'dsh plugin --profile <name> add ./.dsh/commands/star'; do
	grep -Fq "${expected}" "${TMP_DIR}/update.log" ||
		{ cat "${TMP_DIR}/update.log"; fail "kimi,dsh adopt omitted notice: ${expected}"; }
done
git -C "${KD_PROJECT}" add -A
git -C "${KD_PROJECT}" -c core.hooksPath=/dev/null -c user.name=Test \
	-c user.email=test@example.invalid commit -qm kd-init
# No-op update must NOT emit Kimi/DSH reinstall notices.
(cd "${KD_PROJECT}" && bash execs/update.sh) > "${TMP_DIR}/update.log" 2>&1 ||
	{ cat "${TMP_DIR}/update.log"; fail "kimi,dsh no-op update"; }
! grep -Fq 'bash .kimi-code/hooks/install.sh' "${TMP_DIR}/update.log" || fail "no-op update emitted Kimi hooks notice"
! grep -Fq 'dsh plugin --profile <name> add ./.dsh/commands/star' "${TMP_DIR}/update.log" || fail "no-op update emitted DSH commands notice"
# Updating changed Kimi hooks + DSH commands triggers only those two notices.
printf '\n# older kimi hook\n' >> "${KD_PROJECT}/.kimi-code/hooks/star_model_id.sh"
printf '\n// older dsh command\n' >> "${KD_PROJECT}/.dsh/commands/star/lib/index.js"
git -C "${KD_PROJECT}" add .kimi-code/hooks/star_model_id.sh .dsh/commands/star/lib/index.js
git -C "${KD_PROJECT}" -c core.hooksPath=/dev/null -c user.name=Test \
	-c user.email=test@example.invalid commit -qm stale-kd
(cd "${KD_PROJECT}" && bash execs/update.sh) > "${TMP_DIR}/update.log" 2>&1 ||
	{ cat "${TMP_DIR}/update.log"; fail "kimi,dsh targeted update"; }
grep -Fq 'bash .kimi-code/hooks/install.sh' "${TMP_DIR}/update.log" || fail "updated Kimi hook omitted reinstall notice"
grep -Fq 'dsh plugin --profile <name> add ./.dsh/commands/star' "${TMP_DIR}/update.log" || fail "updated DSH command omitted reinstall notice"
! grep -Fq '/plugins install ./.kimi-code/plugins/star' "${TMP_DIR}/update.log" || fail "unchanged Kimi plugin emitted reinstall notice"
! grep -Fq 'bash .dsh/hooks/install.sh' "${TMP_DIR}/update.log" || fail "unchanged DSH hooks emitted reinstall notice"

# RETIRED_STAR_PATHS: reported in --dry-run and normal update without deleting,
# flagged as exit 2 in --dry-run --prune-retired, and removed by --prune-retired.
mkdir -p "${KD_PROJECT}/.gemini/antigravity-cli/hooks"
printf '# retired\n' > "${KD_PROJECT}/.claude/hooks/star_plan_gate.sh"
printf '# retired\n' > "${KD_PROJECT}/.gemini/antigravity-cli/hooks/old.sh"
printf '# retired\n' > "${KD_PROJECT}/docs/mds/star-workflow/memory_spec.md"
printf '# retired\n' > "${KD_PROJECT}/AGENTS.zh-CN.md"
git -C "${KD_PROJECT}" add -A
git -C "${KD_PROJECT}" -c core.hooksPath=/dev/null -c user.name=Test \
	-c user.email=test@example.invalid commit -qm retired-fixtures
(cd "${KD_PROJECT}" && bash execs/update.sh --dry-run) > "${TMP_DIR}/update.log" 2>&1 ||
	{ cat "${TMP_DIR}/update.log"; fail "--dry-run failed with retired paths only"; }
for retired in '.claude/hooks/star_plan_gate.sh' '.gemini/antigravity-cli' 'docs/mds/star-workflow/memory_spec.md' 'AGENTS.zh-CN.md'; do
	grep -Fq "  retired  ${retired}" "${TMP_DIR}/update.log" ||
		{ cat "${TMP_DIR}/update.log"; fail "--dry-run omitted retired path ${retired}"; }
	[[ -e "${KD_PROJECT}/${retired}" ]] || fail "--dry-run deleted retired path ${retired}"
done
(cd "${KD_PROJECT}" && bash execs/update.sh) > "${TMP_DIR}/update.log" 2>&1 ||
	{ cat "${TMP_DIR}/update.log"; fail "normal update with retired paths"; }
grep -Fq 'retired STAR artifacts are present and were left untouched' "${TMP_DIR}/update.log" ||
	{ cat "${TMP_DIR}/update.log"; fail "normal update omitted retired-paths notice"; }
[[ -e "${KD_PROJECT}/AGENTS.zh-CN.md" && -d "${KD_PROJECT}/.gemini/antigravity-cli" ]] ||
	fail "normal update deleted retired paths without --prune-retired"
prune_diff_rc=0
(cd "${KD_PROJECT}" && bash execs/update.sh --dry-run --prune-retired) > "${TMP_DIR}/update.log" 2>&1 || prune_diff_rc=$?
[[ "${prune_diff_rc}" -eq 2 ]] || { cat "${TMP_DIR}/update.log"; fail "--dry-run --prune-retired expected exit 2, got ${prune_diff_rc}"; }
[[ -e "${KD_PROJECT}/AGENTS.zh-CN.md" ]] || fail "--dry-run --prune-retired deleted files during dry run"
(cd "${KD_PROJECT}" && bash execs/update.sh --prune-retired) > "${TMP_DIR}/update.log" 2>&1 ||
	{ cat "${TMP_DIR}/update.log"; fail "update --prune-retired"; }
for retired in '.claude/hooks/star_plan_gate.sh' '.gemini/antigravity-cli' 'docs/mds/star-workflow/memory_spec.md' 'AGENTS.zh-CN.md'; do
	[[ ! -e "${KD_PROJECT}/${retired}" ]] || fail "--prune-retired did not remove ${retired}"
done
git -C "${KD_PROJECT}" add -A
git -C "${KD_PROJECT}" -c core.hooksPath=/dev/null -c user.name=Test \
	-c user.email=test@example.invalid commit -qm pruned

# Guarded single-pass self-update re-exec (STAR_UPDATE_REEXEC=1): when local
# execs/update.sh differs from upstream (committed cleanly), update.sh replaces
# itself and re-execs once cleanly, also updating other stale files in the run.
printf '\n# local older updater comment\n' >> "${KD_PROJECT}/execs/update.sh"
printf '\n# stale conventions for re-exec test\n' >> "${KD_PROJECT}/docs/mds/star-workflow/research-workflow-conventions.md"
git -C "${KD_PROJECT}" add execs/update.sh docs/mds/star-workflow/research-workflow-conventions.md
git -C "${KD_PROJECT}" -c core.hooksPath=/dev/null -c user.name=Test \
	-c user.email=test@example.invalid commit -qm old-updater
(cd "${KD_PROJECT}" && bash execs/update.sh) > "${TMP_DIR}/update.log" 2>&1 ||
	{ cat "${TMP_DIR}/update.log"; fail "self-update re-exec failed"; }
[[ "$(grep -Fc 'execs/update.sh updated from upstream; re-running once with the new updater.' "${TMP_DIR}/update.log")" -eq 1 ]] ||
	{ cat "${TMP_DIR}/update.log"; fail "self-update did not re-exec exactly once"; }
cmp -s "${UPSTREAM}/execs/update.sh" "${KD_PROJECT}/execs/update.sh" ||
	fail "self-update did not install upstream execs/update.sh"
cmp -s "${UPSTREAM}/docs/mds/star-workflow/research-workflow-conventions.md" \
	"${KD_PROJECT}/docs/mds/star-workflow/research-workflow-conventions.md" ||
	fail "self-update re-exec did not complete syncing managed files"
note "Kimi/DSH notices, RETIRED_STAR_PATHS + --prune-retired + --dry-run, and single-pass self-update re-exec work"
