#!/usr/bin/env bash
set -euo pipefail

ORIG_ARGS=("$@")
STAR_REF="main"
SKILL_NAME=""
REF_SET=false
ADOPT=false
DIFF=false
FORCE=false
PRUNE_RETIRED=false
HARNESSES_ARG=""
CODEX_HOOKS_CHANGED=false
CODEX_PLUGINS_STATE=""
KIMI_HOOKS_CHANGED=false
KIMI_PLUGINS_CHANGED=false
DSH_HOOKS_CHANGED=false
DSH_COMMANDS_CHANGED=false

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd -P)"

# This script's own path in the project. It is in the sync set below, because an
# updater that never replaces itself keeps updating the path list it was written
# with: every path added upstream afterwards — the slash commands, the Pi
# extensions — is invisible to it, and the project silently never receives them.
SELF_PATH="execs/update.sh"

SKILL_ROOTS=(
    ".agents/skills"
    ".claude/skills"
    ".cursor/skills"
    ".dsh/skills"
    ".kimi-code/skills"
    ".pi/skills"
    ".qwen/skills"
)

# STAR-owned session hook assets — model-id provenance, project memory, commit
# guard, involve gate, and bash gate; overwritten on update like skills.
HOOK_TREES=(
    ".claude/hooks"
    ".codex/hooks"
    ".cursor/hooks"
    ".devin/hooks"
    ".dsh/hooks"
    ".agy/hooks"
    ".kimi-code/hooks"
    # Pi keeps its scripts beside the extension that runs them: .pi/hooks/ is
    # the old name for the extensions directory, and Pi warns whenever it exists.
    ".pi/extensions/star-hooks"
    ".qwen/hooks"
)
# Capability extensions vendored from pi's own examples/extensions (MIT), plus the
# roster star_subagent dispatches to. STAR-owned and overwritten on update like
# skills — a project's own extensions sit beside them and an update keeps those.
EXTENSION_TREES=(
    ".pi/agents"
    ".pi/extensions/star-subagent"
)
# Claude Code, Cursor, Devin and Qwen load named subagents from their project trees.
# These dispatch roles (three per tree; Devin adds two read-only profiles) are
# STAR-owned like Pi's roster: configure.sh stamps their frontmatter from .env
# after an ordinary update replaces their prompt bodies from upstream.
MODEL_AGENT_TREES=(
    ".claude/agents"
    ".cursor/agents"
    ".devin/agents"
    ".qwen/agents"
)
# A Pi skill's whole-run hand-off needs the generic runner and the extension
# that understands its per-dispatch model field. Skill-only sync otherwise
# replaces the prose that calls them without installing either runtime asset.
PI_SKILL_RUNTIME_PATHS=(
    ".pi/agents"
    ".pi/extensions/star-subagent"
)
EXTENSION_FILES=(
    ".pi/extensions/star-permission-gate.ts"
    ".pi/extensions/star-questionnaire.ts"
)
# Non-registration hook companion files overwritten on update.
HOOK_FILES=(
    ".dsh/cordis.patch.yml"
    ".kimi-code/hooks.example.toml"
)
# Hook registration configs a project may have extended with its own settings;
# installed when missing, kept on ordinary updates (with structural JSON AST
# drift checks), and overwritten only with --force.
HOOK_CONFIGS=(
    ".agents/hooks.json"
    ".claude/settings.json"
    ".codex/hooks.json"
    ".cursor/hooks.json"
    ".devin/hooks.v1.json"
    ".dsh/hooks.json"
    ".qwen/settings.json"
)
# Project configs that are not hook registrations, installed on the same terms.
PROJECT_CONFIGS=(
    ".pi/settings.json"
    ".agents/skills.json"
    ".devin/config.json"
    ".cursorignore"
)
# Everything installed when missing and never overwritten unless --force is passed.
INSTALL_CONFIGS=(
    "${HOOK_CONFIGS[@]}"
    "${PROJECT_CONFIGS[@]}"
)
# Known STAR artifacts retired in later releases. Reported in --diff and normal
# updates without deleting them; pass --prune-retired to remove any that remain
# absent from the target upstream ref.
RETIRED_STAR_PATHS=(
    ".agents/scripts/bash_gate_core.sh"
    ".agents/scripts/commit_guard_core.sh"
    ".agents/scripts/involve_core.sh"
    ".agents/scripts/memory_core.sh"
    ".claude/hooks/star_plan_gate.sh"
    ".gemini/antigravity-cli"
    # Files, not the directory: upstream keeps a README.md there for older updaters.
    ".pi/extensions/star-plan-mode/index.ts"
    ".pi/extensions/star-plan-mode/utils.ts"
    "docs/mds/star-workflow/memory_spec.md"
    "docs/mds/star-workflow/model_id_spec.md"
    "docs/mds/star-workflow/harness-adapters.md"
    "docs/mds/star-workflow/human-writing-guide.md"
    "docs/mds/star-workflow/research-workflow-conventions.zh-CN.md"
    "AGENTS.zh-CN.md"
)
# Skill reference *_zh.md files removed in Phase 7 and underscore reference
# filenames renamed to kebab-case (plus moved refs_index_template.md), expanded
# across every skill root so --prune-retired cleans obsolete copies everywhere.
RETIRED_SKILL_SUBPATHS=(
    "star-code-architect/references/branch_a.md"
    "star-code-architect/references/branch_a_zh.md"
    "star-code-architect/references/orchestration_spec.md"
    "star-code-architect/references/orchestration_spec_zh.md"
    "star-code-architect/references/rebrand_checklist.md"
    "star-code-architect/references/rebrand_checklist_zh.md"
    "star-code-architect/references/repo_rubric.md"
    "star-code-architect/references/repo_rubric_zh.md"
    "star-code-architect/references/survey_spec.md"
    "star-code-architect/references/survey_spec_zh.md"
    "star-code-release/references/gather_rubric.md"
    "star-code-release/references/gather_rubric_zh.md"
    "star-code-release/references/readme_map.md"
    "star-code-release/references/readme_map_zh.md"
    "star-code-release/references/release_checklist.md"
    "star-code-release/references/release_checklist_zh.md"
    "star-code-reviewer/references/review_rubric.md"
    "star-code-reviewer/references/review_rubric_zh.md"
    "star-env-builder/references/add_mode.md"
    "star-env-builder/references/add_mode_zh.md"
    "star-env-builder/references/dependency_resolution.md"
    "star-env-builder/references/dependency_resolution_zh.md"
    "star-env-builder/references/installer_policy.md"
    "star-env-builder/references/installer_policy_zh.md"
    "star-env-builder/references/runnable_check_spec.md"
    "star-env-builder/references/runnable_check_spec_zh.md"
    "star-expt-analyst/references/aggregate_spec.md"
    "star-expt-analyst/references/aggregate_spec_zh.md"
    "star-expt-analyst/references/aggregate_step.md"
    "star-expt-analyst/references/aggregate_step_zh.md"
    "star-expt-analyst/references/analysis_rubric.md"
    "star-expt-analyst/references/analysis_rubric_zh.md"
    "star-expt-analyst/references/watch_step.md"
    "star-expt-analyst/references/watch_step_zh.md"
    "star-expt-digest/references/digest_rubric.md"
    "star-expt-digest/references/digest_rubric_zh.md"
    "star-expt-digest/references/ledger_spec.md"
    "star-expt-digest/references/ledger_spec_zh.md"
    "star-expt-digest/references/scope_spec.md"
    "star-expt-digest/references/scope_spec_zh.md"
    "star-flow-status/references/source_state.md"
    "star-flow-status/references/source_state_zh.md"
    "star-flow-status/references/status_spec.md"
    "star-flow-status/references/status_spec_zh.md"
    "star-idea-storm/references/idea_rubric.md"
    "star-idea-storm/references/idea_rubric_zh.md"
    "star-idea-storm/references/question_bank.md"
    "star-idea-storm/references/question_bank_zh.md"
    "star-idea-storm/references/scan_policy.md"
    "star-idea-storm/references/scan_policy_zh.md"
    "star-metd-summarize/references/extract_map.md"
    "star-metd-summarize/references/extract_map_zh.md"
    "star-plan-coach/references/plan_rubric.md"
    "star-plan-coach/references/plan_rubric_zh.md"
    "star-plan-coach/references/question_bank.md"
    "star-plan-coach/references/question_bank_zh.md"
    "star-plan-decomposer/references/decomposition_axes.md"
    "star-plan-decomposer/references/decomposition_axes_zh.md"
    "star-plan-decomposer/references/naming_convention.md"
    "star-plan-decomposer/references/naming_convention_zh.md"
    "star-plan-decomposer/references/subplan_rubric.md"
    "star-plan-decomposer/references/subplan_rubric_zh.md"
    "star-plan-executor/references/agent_dispatch_spec.md"
    "star-plan-executor/references/agent_dispatch_spec_zh.md"
    "star-plan-executor/references/branch_rules.md"
    "star-plan-executor/references/branch_rules_zh.md"
    "star-plan-executor/references/design_check.md"
    "star-plan-executor/references/design_check_zh.md"
    "star-plan-executor/references/exec_rubric.md"
    "star-plan-executor/references/exec_rubric_zh.md"
    "star-plan-executor/references/orient_checklist.md"
    "star-plan-executor/references/orient_checklist_zh.md"
    "star-plan-executor/references/plan_sync_rules.md"
    "star-plan-executor/references/plan_sync_rules_zh.md"
    "star-plan-executor/references/resume_rules.md"
    "star-plan-executor/references/resume_rules_zh.md"
    "star-plan-executor/references/sizing_check.md"
    "star-plan-executor/references/sizing_check_zh.md"
    "star-plan-executor/references/stop_line_rules.md"
    "star-plan-executor/references/stop_line_rules_zh.md"
    "star-plan-reviser/references/drop_rules.md"
    "star-plan-reviser/references/drop_rules_zh.md"
    "star-plan-reviser/references/review_spec.md"
    "star-plan-reviser/references/review_spec_zh.md"
    "star-plan-reviser/references/revision_rules.md"
    "star-plan-reviser/references/revision_rules_zh.md"
    "star-proj-adopt/references/adopt_spec.md"
    "star-proj-adopt/references/adopt_spec_zh.md"
    "star-proj-adopt/references/backfill_zh.md"
    "star-refs-reviewer/references/refs_rubric.md"
    "star-refs-reviewer/references/refs_rubric_zh.md"
    "star-refs-reviewer/references/score_spec.md"
    "star-refs-reviewer/references/score_spec_zh.md"
    "star-refs-reviewer/references/source_policy.md"
    "star-refs-reviewer/references/source_policy_zh.md"
    "star-refs-reviewer/references/survey_spec.md"
    "star-refs-reviewer/references/survey_spec_zh.md"
    "star-refs-reviewer/references/synthesize_spec.md"
    "star-refs-reviewer/references/synthesize_spec_zh.md"
    "star-refs-reviewer/references/venue_tiers.md"
    "star-refs-reviewer/references/venue_tiers_zh.md"
    "star-refs-reviewer/assets/refs_index_template.md"
)
for _retired_root in "${SKILL_ROOTS[@]}"; do
    for _retired_sub in "${RETIRED_SKILL_SUBPATHS[@]}"; do
        RETIRED_STAR_PATHS+=("${_retired_root}/${_retired_sub}")
    done
done
unset _retired_root _retired_sub
# Paths introduced after the harness trees they belong to. A pinned older ref
# may legitimately omit them; both update and adopt skip those paths while
# retaining fatal errors for every other missing managed path.
is_optional_path() {
    case "$1" in
        .*/hooks*)              return 0 ;;
        ".claude/agents")      return 0 ;;
        ".cursor/agents")      return 0 ;;
        ".devin/agents")        return 0 ;;
        ".devin/rules")         return 0 ;;
        ".devin/skills")        return 0 ;;
        # A --skill run asks for .devin/skills/<name>, which only a † skill has.
        .devin/skills/*)        return 0 ;;
        ".dsh/commands")        return 0 ;;
        ".kimi-code/plugins")   return 0 ;;
        ".agy/skills") return 0 ;;
        ".pi/extensions/star-subagent") return 0 ;;
        ".qwen/agents")        return 0 ;;
        ".agents/scripts") return 0 ;;
        ".agents/skills/star-code-reviewer/scripts") return 0 ;;
        ".agents/skills/star-flow-status/scripts/source_state.sh") return 0 ;;
        .agents/skills/star-flow-status/references/source[-_]state*.md) return 0 ;;
        "execs/configure.sh")      return 0 ;;
    esac
    return 1
}
# The harness trees --harnesses and STAR_HARNESSES name, one entry per agent harness.
ALL_HARNESSES=(agy claude codex cursor devin dsh kimi pi qwen)

log() {
    printf '[STAR update] %s\n' "$*"
}

fail() {
    printf '[STAR update] ERROR: %s\n' "$*" >&2
    exit 1
}

trim_ws() {
    local s="$1"
    s="${s#"${s%%[![:space:]]*}"}"
    s="${s%"${s##*[![:space:]]}"}"
    printf '%s' "${s}"
}

# Keep Codex's repo marketplace at the path its host discovers while leaving
# the canonical file under .codex. Filesystems that cannot create symlinks get
# a real copy so the plugin remains usable.
link_codex_marketplace() {
    local dst="${ROOT_DIR}/.agents/plugins/marketplace.json"
    local src="${ROOT_DIR}/.codex/plugins/marketplace.json"

    [[ -f "${src}" ]] || fail "Missing Codex marketplace: .codex/plugins/marketplace.json."
    mkdir -p "$(dirname -- "${dst}")"
    if [[ -L "${dst}" ]] && [[ "$(readlink "${dst}")" == "../../.codex/plugins/marketplace.json" ]]; then
        return 0
    fi
    if [[ -e "${dst}" || -L "${dst}" ]]; then
        rm -f -- "${dst}"
    fi
    if ! ln -s "../../.codex/plugins/marketplace.json" "${dst}" 2>/dev/null; then
        cp -p "${src}" "${dst}"
        log "NOTE: symlinks are unavailable; installed .agents/plugins/marketplace.json as a real file."
    fi
}

# Which harness tree a path belongs to, empty when it belongs to none and every run
# therefore covers it.
path_harness() { # $1 = path relative to the project root
    case "$1" in
        .agents/hooks.json|.agents/skills.json|.agy/*|.gemini/antigravity-cli|.gemini/antigravity-cli/*) printf 'agy' ;;
        # This one .agents entry only exposes Codex's private marketplace. Keep
        # the rest of .agents shared so future harness conventions can grow
        # there without inheriting Codex's plugin tree.
        .agents/plugins/marketplace.json|.codex/*) printf 'codex' ;;
        .agents/*)               printf '' ;;
        .claude/*)               printf 'claude' ;;
        .cursor/*|.cursorignore) printf 'cursor' ;;
        .devin/*)                printf 'devin' ;;
        .dsh/*)                  printf 'dsh' ;;
        .kimi-code/*)            printf 'kimi' ;;
        .pi/*)                   printf 'pi' ;;
        .qwen/*)                 printf 'qwen' ;;
    esac
}

# The directories a harness owns, for the sparse checkout below — path_harness read
# the other way round, kept beside it so the two are edited together.
harness_dirs() { # $1 = harness name
    case "$1" in
        agy)    printf '.agy' ;;
        codex)  printf '.codex' ;;
        claude) printf '.claude' ;;
        cursor) printf '.cursor' ;;
        devin)  printf '.devin' ;;
        dsh)    printf '.dsh' ;;
        kimi)   printf '.kimi-code' ;;
        pi)     printf '.pi' ;;
        qwen)   printf '.qwen' ;;
    esac
}

is_selected() { # $1 = harness name
    local name
    for name in ${SELECTED_HARNESSES[@]+"${SELECTED_HARNESSES[@]}"}; do
        [[ "${name}" == "$1" ]] && return 0
    done
    return 1
}

# True for a path this run covers: one outside the harness trees, or one in a selected
# tree. A path that is neither is left exactly as it is — never written, never removed.
path_selected() { # $1 = path relative to the project root
    local harness
    harness="$(path_harness "$1")"
    [[ -n "${harness}" ]] || return 0
    is_selected "${harness}"
}

# Drops the paths this run does not cover; the result is FILTERED.
FILTERED=()
filter_paths() { # $@ = paths relative to the project root
    local path
    FILTERED=()
    for path in "$@"; do
        if path_selected "${path}"; then
            FILTERED+=("${path}")
        fi
    done
}

# How a log line should name an installed config, so a project config is not
# announced as a hook registration.
config_kind() { # $1 = config path (relative or absolute)
    local entry
    for entry in "${HOOK_CONFIGS[@]}"; do
        [[ "$1" == "${entry}" || "$1" == *"/${entry}" ]] && { printf 'hook registration'; return 0; }
    done
    printf 'project config'
}

star_update_json_helper() {
    if [[ -r "${SOURCE_DIR:-}/.agents/scripts/json.sh" ]]; then
        printf '%s' "${SOURCE_DIR}/.agents/scripts/json.sh"
    elif [[ -r "${ROOT_DIR}/.agents/scripts/json.sh" ]]; then
        printf '%s' "${ROOT_DIR}/.agents/scripts/json.sh"
    fi
}

run_json_eval() { # $1 = json file, $2 = awk program
    local file="$1" prog="$2" helper
    helper="$(star_update_json_helper)"
    [[ -n "${helper}" ]] || return 2
    (
        # shellcheck disable=SC1090
        source "${helper}"
        star_json_eval "${prog}" < "${file}" 2>/dev/null
    )
}

# Grep-based fallback used only when a kept hook registration config cannot be
# parsed as JSON (for example, local JSONC comments or an older ref lacking
# .agents/scripts/json.sh). Valid JSON configs are compared structurally by
# star_hook_drift() below.
missing_hooks() { # $1 = registration config path
    local entry is_hook_config=false
    for entry in "${HOOK_CONFIGS[@]}"; do
        [[ "$1" == *"/${entry}" ]] && is_hook_config=true
    done
    [[ "${is_hook_config}" == true ]] || return 0
    case "$1" in
        */.agents/hooks.json|*/.devin/hooks.v1.json) return 0 ;;
    esac

    local out=""
    grep -q 'star_model_id\.sh' "$1" 2>/dev/null || out="model-id provenance"
    grep -q 'star_memory\.sh' "$1" 2>/dev/null || out="${out:+${out}, }project memory"
    case "$1" in
        */.claude/settings.json|*/.codex/hooks.json|*/.qwen/settings.json)
            grep -q 'star_involve_gate\.sh' "$1" 2>/dev/null || out="${out:+${out}, }involve gate" ;;
    esac
    grep -q 'star_commit_guard\.sh' "$1" 2>/dev/null || out="${out:+${out}, }commit guard"
    case "$1" in
        */.claude/settings.json)
            grep -q 'star_bash_gate\.sh' "$1" 2>/dev/null || \
                out="${out:+${out}, }shell gate"
            grep -q 'SubagentStart' "$1" 2>/dev/null || \
                out="${out:+${out}, }SubagentStart delegate context" ;;
    esac
    printf '%s' "${out}"
}

# A kept .claude/settings.json or .qwen/settings.json can register every hook
# and still lack the allow rule for the model-id resolver a delegate runs.
note_resolver_rule() { # $1 = config path relative to the project root
    local rule="" rc=0
    case "$1" in
        .claude/settings.json) rule='Bash(bash .claude/hooks/star_model_id.sh --resolve:*)' ;;
        .qwen/settings.json)   rule='Bash(bash .qwen/hooks/star_model_id.sh --resolve *)' ;;
        *) return 0 ;;
    esac
    [[ -e "${ROOT_DIR}/$1" ]] || return 0
    run_json_eval "${ROOT_DIR}/$1" '
        arr = at(r, "permissions.allow")
        if (type(arr) != "array") exit 1
        for (i = 0; i < size(arr); i++) {
            if (index(val(get(arr, i)), "star_model_id.sh --resolve")) exit 0
        }
        exit 1
    ' >/dev/null || rc=$?
    if (( rc == 0 )); then
        return 0
    elif (( rc == 2 )); then
        grep -q 'star_model_id\.sh --resolve' "${ROOT_DIR}/$1" 2>/dev/null && return 0
    fi
    log "NOTE: $1 does not allow the model-id resolver, so a delegate's model_id reads unrecorded."
    log "      Copy \"${rule}\" from upstream $1 into its permissions.allow."
}

# A kept .pi/settings.json that drops the .agents/skills exclusion or
# enableSkillCommands=false causes duplicate skill discovery and colliding
# slash commands in Pi.
note_pi_settings() { # $1 = config path relative to the project root
    [[ "$1" == ".pi/settings.json" && -e "${ROOT_DIR}/$1" ]] || return 0
    local out="" missing="" has_excl=0 has_disable=0
    if out="$(run_json_eval "${ROOT_DIR}/$1" '
        excl = 0
        sk = get(r, "skills")
        if (type(sk) == "array") {
            for (i = 0; i < size(sk); i++) {
                if (val(get(sk, i)) == "!**/.agents/skills/**") { excl = 1; break }
            }
        }
        dis = (field(r, "enableSkillCommands") == "false") ? 1 : 0
        printf "%d\t%d\n", excl, dis
    ')"; then
        IFS=$'\t' read -r has_excl has_disable <<< "${out}"
    else
        grep -qF '!**/.agents/skills/**' "${ROOT_DIR}/$1" 2>/dev/null && has_excl=1
        grep -qE '"enableSkillCommands"[[:space:]]*:[[:space:]]*false' "${ROOT_DIR}/$1" 2>/dev/null && has_disable=1
    fi
    (( has_excl == 1 )) || missing='skills exclusion ("!**/.agents/skills/**")'
    (( has_disable == 1 )) || missing="${missing:+${missing} and }\"enableSkillCommands\": false"
    [[ -n "${missing}" ]] || return 0
    log "NOTE: $1 was kept and is missing ${missing}."
    log "      Merge those entries from upstream $1 to avoid duplicate skill discovery and command collisions in Pi."
}

# A kept .agents/skills.json that does not list STAR's wrapper folder leaves
# Antigravity without /star and /star-auto, and nothing else reports it.
note_agy_skills() { # $1 = config path relative to the project root
    [[ "$1" == ".agents/skills.json" && -e "${ROOT_DIR}/$1" ]] || return 0
    local out="" has_old=0 has_new=0
    if out="$(run_json_eval "${ROOT_DIR}/$1" '
        old = 0; cur = 0
        entries = get(r, "entries")
        if (type(entries) == "array") {
            for (i = 0; i < size(entries); i++) {
                p = field(get(entries, i), "path")
                if (p == ".gemini/antigravity-cli/skills") old = 1
                if (p == ".agy/skills") cur = 1
            }
        }
        printf "%d\t%d\n", old, cur
    ')"; then
        IFS=$'\t' read -r has_old has_new <<< "${out}"
    else
        grep -qF '.gemini/antigravity-cli/skills' "${ROOT_DIR}/$1" 2>/dev/null && has_old=1
        grep -qF '.agy/skills' "${ROOT_DIR}/$1" 2>/dev/null && has_new=1
    fi
    if (( has_old == 1 )); then
        log "NOTE: $1 was kept and still registers the old .gemini/antigravity-cli/skills wrappers."
        log "      Replace that entry with {\"path\": \".agy/skills\"}, as upstream $1 does, then delete .gemini/antigravity-cli/."
        return 0
    fi
    (( has_new == 1 )) && return 0
    log "NOTE: $1 was kept and does not list .agy/skills, so Antigravity has no /star or /star-auto."
    log "      Add {\"path\": \".agy/skills\"} to its entries, as upstream $1 does."
}

# A kept .devin/config.json that does not turn compatibility imports off leaves
# Devin reading .claude/.codex/.cursor beside .devin and .agents.
note_devin_imports() { # $1 = config path relative to the project root
    [[ "$1" == ".devin/config.json" && -e "${ROOT_DIR}/$1" ]] || return 0
    local key rc=0 off=true
    run_json_eval "${ROOT_DIR}/$1" '
        rcf = get(r, "read_config_from")
        if (type(rcf) != "object") exit 1
        if (field(rcf, "claude") != "false") exit 1
        if (field(rcf, "codex") != "false") exit 1
        if (field(rcf, "cursor") != "false") exit 1
        exit 0
    ' >/dev/null || rc=$?
    if (( rc == 0 )); then
        return 0
    elif (( rc == 2 )); then
        grep -qF '"read_config_from"' "${ROOT_DIR}/$1" 2>/dev/null || off=false
        for key in claude codex cursor; do
            grep -q "\"${key}\"[[:space:]]*:[[:space:]]*false" "${ROOT_DIR}/$1" 2>/dev/null || off=false
        done
        [[ "${off}" == true ]] && return 0
    fi
    log "NOTE: $1 was kept and does not disable all of Devin's claude, codex and cursor imports."
    log "      Add the read_config_from entries from upstream $1, or the .claude/ tree's hooks and skills run beside .devin's."
}

# Structural comparison of STAR hook registrations in all 7 kept HOOK_CONFIGS
# against upstream's canonical registrations. Emits one
# "<label> (missing | outdated registration | duplicate or stale entry)" per
# line, nothing when all STAR entries match (preserving custom project hooks
# and formatting), and exits nonzero when either file does not parse.
# $2 = layout:
#   0 = top-level events object (.devin/hooks.v1.json)
#   1 = top-level named groups, each holding events (.agents/hooks.json)
#   2 = top-level "hooks" wrapper holding events (.claude/settings.json,
#       .codex/hooks.json, .cursor/hooks.json, .dsh/hooks.json, .qwen/settings.json)
# $3 = extended regex the command must contain to count as STAR's.
star_hook_drift() { # $1 = config path, $2 = layout (0|1|2), $3 = command regex
    local helper
    helper="$(star_update_json_helper)"
    [[ -n "${helper}" ]] || return 2
    (
        # shellcheck disable=SC1090
        source "${helper}" 2>/dev/null && \
        star_json_awk '
            function hook(ev, matcher, hk, want,    cmd, s, rec, k) {
                cmd = field(hk, "command")
                if (!match(cmd, a(3))) return
                if (!match(cmd, /star_[A-Za-z_]+\.sh/)) return
                s = substr(cmd, RSTART, RLENGTH)
                rec = ev "\t" json(matcher) "\t" json(get(hk, "type")) "\t" json(get(hk, "timeout")) "\t" json(get(hk, "command"))
                if (want == "count") {
                    script_events[s]++
                    if (!((s, ev) in exp_ev)) {
                        exp_ev[s, ev] = rec
                        exp_ev_order[++nev] = s SUBSEP ev
                    }
                } else if (want == "local") {
                    # A hook command naming a star_-looking script the upstream file
                    # does not register belongs to the project.
                    if (!(s in script_events)) return
                    if (script_events[s] == 1) {
                        k = s
                    } else {
                        k = s " [" ev "]"
                        if (!(k in canon)) {
                            if (!(k in bad)) { bad[k] = 1; badlist[++nb] = k }
                            desc[k] = "duplicate or stale entry"
                            return
                        }
                    }
                    seen[k]++
                    if (seen[k] > 1) {
                        if (!(k in bad)) { bad[k] = 1; badlist[++nb] = k }
                        desc[k] = "duplicate or stale entry"
                    } else if (rec != canon[k]) {
                        if (!(k in bad)) { bad[k] = 1; badlist[++nb] = k }
                        desc[k] = "outdated registration"
                    }
                }
            }
            function events(root, want,    e, ev, arr, i, entry, h, j) {
                for (e = 1; e <= size(root); e++) {
                    ev = keys[root, e]; arr = get(root, ev)
                    if (type(arr) != "array") continue
                    for (i = 0; i < size(arr); i++) {
                        entry = get(arr, i); h = get(entry, "hooks")
                        if (type(h) == "array") {
                            for (j = 0; j < size(h); j++) hook(ev, get(entry, "matcher"), get(h, j), want)
                        } else if (has(entry, "command")) {
                            hook(ev, 0, entry, want)
                        }
                    }
                }
            }
            function registrations(root, want,    g, hroot) {
                if (a(2) == "1") {
                    for (g = 1; g <= size(root); g++) if (type(get(root, keys[root, g])) == "object") events(get(root, keys[root, g]), want)
                    return
                }
                if (a(2) == "2") {
                    if (!has(root, "hooks")) {
                        if (want == "count") exit 2
                        return
                    }
                    hroot = get(root, "hooks")
                    if (type(hroot) != "object") exit 2
                    events(hroot, want)
                    return
                }
                events(root, want)
            }
            END {
                r = document()
                expected = parse(a(1))
                if (type(r) != "object" || type(expected) != "object") exit 2
                registrations(expected, "count")
                for (idx = 1; idx <= nev; idx++) {
                    split(exp_ev_order[idx], pair, SUBSEP)
                    s = pair[1]; ev = pair[2]
                    k = (script_events[s] == 1) ? s : (s " [" ev "]")
                    canon[k] = exp_ev[s, ev]
                }
                registrations(r, "local")
                for (k in canon) if (!(k in seen) && !(k in bad)) { bad[k] = 1; badlist[++nb] = k; desc[k] = "missing" }
                for (x = 1; x <= nb; x++) for (y = x + 1; y <= nb; y++) if (badlist[y] < badlist[x]) { t = badlist[x]; badlist[x] = badlist[y]; badlist[y] = t }
                for (x = 1; x <= nb; x++) print badlist[x] " (" desc[badlist[x]] ")"
            }' \
            "$(cat "${SOURCE_DIR}/$1")" "$2" "$3" < "${ROOT_DIR}/$1" 2>/dev/null
    )
}

note_hook_drift() { # $1 = config path relative to the project root
    local layout="" regex="" drift="" fallback=""
    case "$1" in
        .agents/hooks.json)    layout=1; regex='(\.agy|\.gemini/antigravity-cli)/hooks/' ;;
        .devin/hooks.v1.json)  layout=0; regex='\.devin/hooks/' ;;
        .claude/settings.json) layout=2; regex='\.claude/hooks/' ;;
        .codex/hooks.json)     layout=2; regex='\.codex/hooks/' ;;
        .cursor/hooks.json)    layout=2; regex='\.cursor/hooks/' ;;
        .dsh/hooks.json)       layout=2; regex='\.dsh/hooks/' ;;
        .qwen/settings.json)   layout=2; regex='\.qwen/hooks/' ;;
        *) return 0 ;;
    esac
    [[ -e "${ROOT_DIR}/$1" && -e "${SOURCE_DIR}/$1" ]] || return 0
    if [[ "$1" == ".agents/hooks.json" ]] && grep -qF '.gemini/antigravity-cli/hooks/' "${ROOT_DIR}/$1" 2>/dev/null; then
        log "NOTE: $1 was kept and still runs hooks from the old .gemini/antigravity-cli/hooks/ tree."
        log "      Point its commands at ../.agy/hooks/ as upstream $1 does, then delete .gemini/antigravity-cli/."
    fi
    if ! drift="$(star_hook_drift "$1" "${layout}" "${regex}")"; then
        log "NOTE: $1 was kept but could not be parsed; its STAR hook registrations were not validated."
        log "      Compare it against upstream $1 by hand; keep your custom hooks."
        fallback="$(missing_hooks "${ROOT_DIR}/$1")"
        if [[ -n "${fallback}" ]]; then
            log "NOTE: $1 was kept and does not register the STAR ${fallback} hook."
            log "      Merge the missing hook entry from upstream $1 to enable it."
        fi
        return 0
    fi
    [[ -n "${drift}" ]] || return 0
    drift="${drift//$'\n'/, }"
    log "NOTE: $1 was kept; outdated or missing STAR hook registrations: ${drift}."
    log "      Merge the affected STAR entries from upstream $1; keep your custom hooks."
}

note_kept_config() { # $1 = config path relative to the project root
    note_hook_drift "$1"
    note_resolver_rule "$1"
    note_agy_skills "$1"
    note_devin_imports "$1"
    note_pi_settings "$1"
}

instruction_body() { # $1 = file path, $2 = agents|cursor
    if [[ "$2" == "cursor" ]]; then
        awk '
            NR == 1 && $0 == "---" { fm = 1; next }
            fm && $0 == "---" { fm = 0; skip = 1; next }
            fm { next }
            skip && /^[[:space:]]*$/ { next }
            { skip = 0; print }
        ' "$1"
    else
        awk '
            NR == 1 && /^# / { skip = 1; next }
            skip && /^[[:space:]]*$/ { next }
            { skip = 0; print }
        ' "$1"
    fi
}

note_instruction_pair_drift() {
    path_selected ".cursor/rules/agent-instructions.mdc" || return 0
    [[ -f "${ROOT_DIR}/AGENTS.md" && -f "${ROOT_DIR}/.cursor/rules/agent-instructions.mdc" ]] || return 0
    if ! diff -q <(instruction_body "${ROOT_DIR}/AGENTS.md" agents) \
                 <(instruction_body "${ROOT_DIR}/.cursor/rules/agent-instructions.mdc" cursor) >/dev/null 2>&1; then
        log "NOTE: AGENTS.md and .cursor/rules/agent-instructions.mdc have diverged from each other; keep their instruction bodies in sync."
    fi
}

FOUND_RETIRED=()
detect_retired_paths() {
    local rel
    FOUND_RETIRED=()
    for rel in "${RETIRED_STAR_PATHS[@]}"; do
        [[ -e "${ROOT_DIR}/${rel}" || -L "${ROOT_DIR}/${rel}" ]] || continue
        path_selected "${rel}" || continue
        [[ ! -e "${SOURCE_DIR}/${rel}" && ! -L "${SOURCE_DIR}/${rel}" ]] || continue
        FOUND_RETIRED+=("${rel}")
    done
}

is_retired_match() { # $1 = relative path; true if covered by FOUND_RETIRED
    local p="$1" r
    for r in ${FOUND_RETIRED[@]+"${FOUND_RETIRED[@]}"}; do
        if [[ "${p}" == "${r}" || "${p}" == "${r}/"* ]]; then
            return 0
        fi
    done
    return 1
}

source_tree_differs() { # $@ = relative paths in SOURCE_DIR; returns 0 if any file is new or differs in ROOT_DIR
    local p rel
    for p in "$@"; do
        [[ -e "${SOURCE_DIR}/${p}" ]] || continue
        while IFS= read -r rel; do
            if [[ ! -e "${ROOT_DIR}/${rel}" && ! -L "${ROOT_DIR}/${rel}" ]]; then
                return 0
            elif ! cmp -s "${SOURCE_DIR}/${rel}" "${ROOT_DIR}/${rel}"; then
                return 0
            fi
        done < <(cd "${SOURCE_DIR}" && find -L "${p}" -type f)
    done
    return 1
}

emit_harness_post_notices() {
    if [[ "${CODEX_HOOKS_CHANGED}" == true ]]; then
        log "NOTE: Codex hooks were installed or updated (.codex/hooks*), and Codex runs a project hook only after you approve it."
        log "      Run /hooks in the Codex CLI and approve them — re-approve whenever a hook changes."
        log "      Until then model_id stays unrecorded in every report, with nothing to see."
    fi
    if [[ "${CODEX_PLUGINS_STATE}" == "new" ]]; then
        log "NOTE: .codex/plugins/star arrived."
        log "      In Codex CLI, run 'codex plugin marketplace add .' then 'codex plugin add star@star', and start a new session."
    elif [[ "${CODEX_PLUGINS_STATE}" == "changed" ]]; then
        log "NOTE: .codex/plugins/star changed."
        log "      Codex runs the copy made at install: run 'codex plugin remove star@star' then 'codex plugin add star@star', and start a new session."
    fi
    if [[ "${KIMI_HOOKS_CHANGED}" == true ]]; then
        log "NOTE: Kimi Code hooks were installed or updated (.kimi-code/hooks/)."
        log "      Run 'bash .kimi-code/hooks/install.sh' to register or refresh STAR's global hooks in ~/.kimi-code/config.toml."
    fi
    if [[ "${KIMI_PLUGINS_CHANGED}" == true ]]; then
        log "NOTE: Kimi Code router plugin was installed or updated (.kimi-code/plugins/)."
        log "      In Kimi Code, run '/plugins install ./.kimi-code/plugins/star' and '/reload' (or '/new') to refresh /star and /star-auto."
    fi
    if [[ "${DSH_HOOKS_CHANGED}" == true ]]; then
        log "NOTE: DSH hooks were installed or updated (.dsh/hooks/)."
        log "      Run 'bash .dsh/hooks/install.sh' to register the hook bridge in \$DSH_HOME/cordis.patch.yml (and ensure @deepseek-ai/dsh-hooks-claude-code is in your profile)."
    fi
    if [[ "${DSH_COMMANDS_CHANGED}" == true ]]; then
        log "NOTE: DSH command bundle was installed or updated (.dsh/commands/)."
        log "      Reinstall into each DSH profile with 'dsh plugin --profile <name> add ./.dsh/commands/star' and restart that profile."
    fi
}

usage() {
    cat <<'EOF'
Usage: bash execs/update.sh [REF | --ref REF] [--harnesses LIST] [--skill NAME] [--force] [--prune-retired]
       bash execs/update.sh --diff|--dry-run [REF | --ref REF] [--harnesses LIST] [--skill NAME] [--force] [--prune-retired]
       bash update.sh [REF | --ref REF] [--harnesses LIST] --adopt

Overwrite STAR-managed content — AGENTS.md and .cursor/rules/agent-instructions.mdc,
all skill trees, .agents/scripts/, router plugins/commands/prompts, session hook scripts,
the research workflow conventions, execs/run.sh, execs/configure.sh, and this script itself —
with files from upstream. Every local-only file, the project's own included, is kept (and
extra/obsolete files under managed paths are reported).

The default ref is main; a branch, tag, or 7–40 hex commit SHA may be supplied (positionally
or via --ref REF). Existing symlinks whose target already matches upstream bytes and mode are
left intact without symlink-to-copy churn. When a non-diff update replaces this script, it
replaces itself atomically and re-execs itself once (guarded by STAR_UPDATE_REEXEC=1) so the
updated path list takes effect in the same run.

Hook registration configs (.agents/hooks.json, .claude/settings.json, .codex/hooks.json,
.cursor/hooks.json, .devin/hooks.v1.json, .dsh/hooks.json, .qwen/settings.json) and project
configs (.pi/settings.json, .agents/skills.json, .devin/config.json, .cursorignore) are
installed when missing, kept on ordinary updates (with structural JSON AST drift notes), and
overwritten only when --force is passed. Use --skill to update only one named skill across
the shared root and selected harness trees (leaving AGENTS.md, conventions, and hook configs
untouched).

--harnesses limits the run to the named harness trees, comma separated: agy, claude, codex,
cursor, devin, dsh, kimi, pi or qwen — or all (default), or none for the shared skeleton by
itself. Without the flag the list comes from STAR_HARNESSES (environment first, then .env).
Shared paths — AGENTS.md, .agents/skills, .agents/scripts, .agents/commands, the workflow
conventions, execs/run.sh, execs/configure.sh and this script — are updated whichever trees
are selected.

--diff (alias --dry-run) previews an update without changing anything: exit 0 when everything
matches, 2 when an update would change files, 1 on error.

--prune-retired removes known retired STAR artifacts absent from the target upstream ref.
Without it, retired paths are reported without deleting them.

--force overwrites uncommitted edits under synced paths and replaces kept hook/project
configs. Local-only files upstream does not ship are still kept.

--adopt installs the STAR skeleton into an existing git repository root and never overwrites
any existing file (including AGENTS.md and .gitignore); run /star-proj-adopt afterwards.

Model configuration is handled by execs/configure.sh. After syncing files, an ordinary update
calls it to restore the selected harnesses' tier settings from .env.

Upstream repository: STAR_REPOSITORY (environment first, then .env);
default https://github.com/wanghao9610/STAR.git.

Examples:
  bash execs/update.sh
  bash execs/update.sh TAG_OR_BRANCH
  bash execs/update.sh --ref 0123456789abcdef
  bash execs/update.sh --diff
  bash execs/update.sh --force
  bash execs/update.sh --prune-retired
  bash execs/update.sh --skill star-plan-coach
  bash execs/update.sh --harnesses claude,pi --diff

  cd /path/to/my-existing-project
  curl -fsSL https://raw.githubusercontent.com/wanghao9610/STAR/main/execs/update.sh -o /tmp/star-update.sh
  bash /tmp/star-update.sh --adopt
EOF
}

while (( $# > 0 )); do
    case "$1" in
        -h|--help)
            usage
            exit 0
            ;;
        --ref)
            shift
            (( $# > 0 )) || fail "--ref requires a branch, tag, or commit SHA."
            [[ "${REF_SET}" == false ]] || fail "Only one ref may be supplied."
            STAR_REF="$1"
            REF_SET=true
            ;;
        --ref=*)
            [[ "${REF_SET}" == false ]] || fail "Only one ref may be supplied."
            STAR_REF="${1#*=}"
            [[ -n "${STAR_REF}" ]] || fail "--ref requires a branch, tag, or commit SHA."
            REF_SET=true
            ;;
        --skill)
            shift
            (( $# > 0 )) || fail "--skill requires a skill name."
            [[ -z "${SKILL_NAME}" ]] || fail "--skill may only be specified once."
            SKILL_NAME="$1"
            ;;
        --skill=*)
            [[ -z "${SKILL_NAME}" ]] || fail "--skill may only be specified once."
            SKILL_NAME="${1#*=}"
            [[ -n "${SKILL_NAME}" ]] || fail "--skill requires a skill name."
            ;;
        --harnesses)
            shift
            (( $# > 0 )) || fail "--harnesses requires a list of harnesses."
            [[ -z "${HARNESSES_ARG}" ]] || fail "--harnesses may only be specified once."
            HARNESSES_ARG="$1"
            ;;
        --harnesses=*)
            [[ -z "${HARNESSES_ARG}" ]] || fail "--harnesses may only be specified once."
            HARNESSES_ARG="${1#*=}"
            [[ -n "${HARNESSES_ARG}" ]] || fail "--harnesses requires a list of harnesses."
            ;;
        --adopt)
            ADOPT=true
            ;;
        --diff|--dry-run)
            DIFF=true
            ;;
        --force)
            FORCE=true
            ;;
        --prune-retired)
            PRUNE_RETIRED=true
            ;;
        -*)
            fail "Unknown option: $1"
            ;;
        *)
            [[ "${REF_SET}" == false ]] || fail "Only one ref may be supplied."
            STAR_REF="$1"
            REF_SET=true
            ;;
    esac
    shift
done

# The project this run targets: --adopt installs into the current directory, every
# other mode updates the project this script lives in.
ENV_DIR="${ROOT_DIR}"
[[ "${ADOPT}" == false ]] || ENV_DIR="$(pwd -P)"

parse_env_literal() { # $1 = key, $2 = raw value; print a literal without evaluating shell code
    local key="$1" raw="$2" value="" state=unquoted char next i
    if [[ "${raw}" == "'"* ]]; then
        state=single
        raw="${raw:1}"
    elif [[ "${raw}" == '"'* ]]; then
        state=double
        raw="${raw:1}"
    fi

    for (( i = 0; i < ${#raw}; i++ )); do
        char="${raw:i:1}"
        case "${state}" in
            single)
                if [[ "${char}" == "'" ]]; then state=closed; else value+="${char}"; fi ;;
            double)
                case "${char}" in
                    '"') state=closed ;;
                    '$'|'`')
                        fail "Invalid ${key} in ${ENV_DIR}/.env: shell expansion is unsupported; use single quotes for a literal value." ;;
                    $'\\')
                        (( ++i < ${#raw} )) || fail "Invalid ${key} in ${ENV_DIR}/.env: trailing backslash in a double-quoted value."
                        next="${raw:i:1}"
                        case "${next}" in
                            '$'|'`'|'"'|$'\\') value+="${next}" ;;
                            *) value+="\\${next}" ;;
                        esac ;;
                    $'\r'|$'\n')
                        fail "Invalid ${key} in ${ENV_DIR}/.env: values must stay on one line." ;;
                    *) value+="${char}" ;;
                esac ;;
            unquoted)
                case "${char}" in
                    '$'|'`')
                        fail "Invalid ${key} in ${ENV_DIR}/.env: shell expansion is unsupported; use single quotes for a literal value." ;;
                    '~')
                        if [[ -z "${value}" || "${value}" == *: ]]; then
                            fail "Invalid ${key} in ${ENV_DIR}/.env: unquoted tilde expansion is unsupported; quote or escape the literal value."
                        fi
                        value+="${char}" ;;
                    ';'|'&'|'|'|'<'|'>'|'('|')')
                        fail "Invalid ${key} in ${ENV_DIR}/.env: unquoted shell syntax is unsupported; quote or escape the literal value." ;;
                    "'"|'"')
                        fail "Invalid ${key} in ${ENV_DIR}/.env: quotes must enclose the whole value." ;;
                    $'\\')
                        (( ++i < ${#raw} )) || fail "Invalid ${key} in ${ENV_DIR}/.env: trailing backslash in an unquoted value."
                        value+="${raw:i:1}" ;;
                    ' '|$'\t') state=after ;;
                    $'\r'|$'\n')
                        fail "Invalid ${key} in ${ENV_DIR}/.env: values must stay on one line." ;;
                    *) value+="${char}" ;;
                esac ;;
            closed)
                case "${char}" in
                    ' '|$'\t') state=after ;;
                    *) fail "Invalid ${key} in ${ENV_DIR}/.env: unexpected text after the quoted value." ;;
                esac ;;
            after)
                case "${char}" in
                    ' '|$'\t') ;;
                    '#') break ;;
                    *) fail "Invalid ${key} in ${ENV_DIR}/.env: unexpected text after the literal value." ;;
                esac ;;
        esac
    done
    case "${state}" in
        single|double)
            fail "Invalid ${key} in ${ENV_DIR}/.env: unterminated ${state}-quoted value." ;;
    esac
    printf '%s' "${value}"
}

env_value() { # $1 = key; its last assignment in the target .env, empty when it has none
    local key="$1" line="" current found=false first=true
    local bom
    bom="$(printf '\357\273\277')"
    [[ -f "${ENV_DIR}/.env" ]] || return 0
    while IFS= read -r current || [[ -n "${current}" ]]; do
        current="${current%$'\r'}"
        if [[ "${first}" == true ]]; then
            first=false
            current="${current#"${bom}"}"
        fi
        current="${current#"${current%%[![:space:]]*}"}"
        case "${current}" in
            export[[:space:]]*) current="${current#export}"; current="${current#"${current%%[![:space:]]*}"}" ;;
        esac
        if [[ "${current}" == "${key}="* ]]; then
            line="${current#*=}"
            found=true
        fi
    done < "${ENV_DIR}/.env"
    [[ "${found}" == true ]] || return 0
    parse_env_literal "${key}" "${line}"
}

# Reject malformed effective file values before fetching or writing.
if [[ -z "${HARNESSES_ARG}" && -z "${STAR_HARNESSES:-}" ]]; then
    env_value STAR_HARNESSES >/dev/null
fi
if [[ -z "${STAR_REPOSITORY:-}" ]]; then
    env_value STAR_REPOSITORY >/dev/null
fi
# The tier keys are read by configure.sh after the extract; a malformed one found
# only then would leave the stamps the extract just reset unrestored.
for env_key in STAR_PLAN_MODEL STAR_EXEC_MODEL STAR_READ_MODEL; do
    env_value "${env_key}" >/dev/null
done

# Which harness trees this run covers: the flag first, then the environment, then .env,
# then every one of them.
HARNESSES_SPEC="${HARNESSES_ARG}"
HARNESSES_SOURCE="--harnesses"
if [[ -z "${HARNESSES_SPEC}" ]]; then
    HARNESSES_SPEC="${STAR_HARNESSES:-}"
    HARNESSES_SOURCE="the STAR_HARNESSES environment variable"
fi
if [[ -z "${HARNESSES_SPEC}" ]]; then
    HARNESSES_SPEC="$(env_value STAR_HARNESSES)"
    HARNESSES_SOURCE="STAR_HARNESSES in .env"
fi
HARNESSES_SPEC="$(trim_ws "${HARNESSES_SPEC}")"
if [[ -z "${HARNESSES_SPEC}" ]]; then
    HARNESSES_SPEC="all"
    HARNESSES_SOURCE="the default"
fi

SELECTED_HARNESSES=()
if [[ "${HARNESSES_SPEC}" == "all" ]]; then
    SELECTED_HARNESSES=("${ALL_HARNESSES[@]}")
elif [[ "${HARNESSES_SPEC}" != "none" ]]; then
    while IFS= read -r name; do
        name="${name//[[:space:]]/}"
        [[ -n "${name}" ]] || continue
        known=false
        for harness in "${ALL_HARNESSES[@]}"; do
            [[ "${name}" == "${harness}" ]] && known=true
        done
        [[ "${known}" == true ]] || \
            fail "Unknown harness '${name}' in ${HARNESSES_SOURCE}. Valid: ${ALL_HARNESSES[*]}, all, none."
        is_selected "${name}" || SELECTED_HARNESSES+=("${name}")
    done < <(tr ',' '\n' <<<"${HARNESSES_SPEC}")
    (( ${#SELECTED_HARNESSES[@]} > 0 )) || \
        fail "${HARNESSES_SOURCE} names no harness. Use 'none' to cover the shared paths by themselves."
fi

# What a narrowed run leaves behind, said once here rather than path by path below.
if (( ${#SELECTED_HARNESSES[@]} < ${#ALL_HARNESSES[@]} )); then
    untouched=()
    for harness in "${ALL_HARNESSES[@]}"; do
        is_selected "${harness}" || untouched+=("${harness}")
    done
    selected_label="none"
    (( ${#SELECTED_HARNESSES[@]} == 0 )) || selected_label="${SELECTED_HARNESSES[*]}"
    log "Harnesses (${HARNESSES_SOURCE}): ${selected_label}."
    log "Left alone, neither written nor deleted: ${untouched[*]}."
fi

if [[ "${ADOPT}" == true ]]; then
    [[ -z "${SKILL_NAME}" ]] || fail "--adopt cannot be combined with --skill."
    [[ "${DIFF}" == false ]] || fail "--adopt cannot be combined with --diff/--dry-run."
    [[ "${FORCE}" == false ]] || fail "--adopt cannot be combined with --force."
    [[ "${PRUNE_RETIRED}" == false ]] || fail "--adopt cannot be combined with --prune-retired."

    ROOT_DIR="$(pwd -P)"
    git -C "${ROOT_DIR}" rev-parse --git-dir >/dev/null 2>&1 || \
        fail "--adopt must run inside a git repository. Run 'git init' first."
    [[ -e "${ROOT_DIR}/.git" ]] || \
        fail "--adopt must run at the repository root, not in a subdirectory."

    # Directories merged file by file, and single files, all copy-if-absent.
    ADOPT_TREES=(
        ".agents/skills"
        ".agents/scripts"
        ".agents/commands"
        ".codex/skills"
        ".codex/plugins"
        ".dsh/commands"
        ".kimi-code/plugins"
        ".agy/skills"
        ".devin/skills"
        "${SKILL_ROOTS[@]:1}"
        "${MODEL_AGENT_TREES[@]}"
        "${HOOK_TREES[@]}"
        "${EXTENSION_TREES[@]}"
        ".claude/commands"
        ".cursor/commands"
        ".qwen/commands"
        ".pi/prompts"
        ".cursor/rules"
        ".devin/rules"
    )
    ADOPT_FILES=(
        "AGENTS.md"
        ".agents/plugins/marketplace.json"
        ".pi/APPEND_SYSTEM.md"
        ".star/memory/.gitkeep"
        ".env.example"
        ".gitignore"
        "docs/mds/star-workflow/research-workflow-conventions.md"
        "execs/run.sh"
        "execs/update.sh"
        "execs/configure.sh"
        "execs/scpts/.gitkeep"
        "${EXTENSION_FILES[@]}"
        "${HOOK_FILES[@]}"
        "${INSTALL_CONFIGS[@]}"
    )
    ADOPT_DIRS=(
        "datas"
        "inits"
        "metds/ideas"
        "metds/plans"
        "metds/refs"
        "tasks"
        "wkdrs"
        "execs/scpts"
    )
    filter_paths "${ADOPT_TREES[@]}"
    ADOPT_TREES=("${FILTERED[@]}")
    filter_paths "${ADOPT_FILES[@]}"
    ADOPT_FILES=("${FILTERED[@]}")

    SPARSE_PATHS=(docs/mds/star-workflow execs .agents .codex/skills .star/memory)
    for harness in ${SELECTED_HARNESSES[@]+"${SELECTED_HARNESSES[@]}"}; do
        read -ra harness_roots <<<"$(harness_dirs "${harness}")"
        SPARSE_PATHS+=("${harness_roots[@]}")
    done
elif [[ -n "${SKILL_NAME}" ]]; then
    [[ "${PRUNE_RETIRED}" == false ]] || fail "--prune-retired cannot be combined with --skill."
    [[ "${SKILL_NAME}" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || \
        fail "Invalid skill name '${SKILL_NAME}'."

    SYNC_PATHS=(".agents/scripts")
    for root in "${SKILL_ROOTS[@]}"; do
        SYNC_PATHS+=("${root}/${SKILL_NAME}")
    done
    SYNC_PATHS+=(".codex/skills/${SKILL_NAME}")
    SYNC_PATHS+=(".devin/skills/${SKILL_NAME}")
    SYNC_PATHS+=(".pi/prompts/${SKILL_NAME}.md")
    SYNC_PATHS+=("${MODEL_AGENT_TREES[@]}")
    SYNC_PATHS+=("${PI_SKILL_RUNTIME_PATHS[@]}" "execs/configure.sh")
    case "${SKILL_NAME}" in
        star-flow-status|star-plan-executor)
            SYNC_PATHS+=(".agents/skills/star-code-reviewer/scripts") ;;
    esac
    case "${SKILL_NAME}" in
        star-plan-executor|star-expt-analyst|star-expt-digest|star-metd-summarize|star-env-builder|star-code-release)
            SYNC_PATHS+=(".agents/skills/star-flow-status/scripts/source_state.sh" \
                ".agents/skills/star-flow-status/references/source-state.md") ;;
    esac
    filter_paths "${SYNC_PATHS[@]}"
    SYNC_PATHS=("${FILTERED[@]}")

    SPARSE_PATHS=()
    for path in "${SYNC_PATHS[@]}"; do
        case "${path}" in *.sh|*.md) path="${path%/*}" ;; esac
        SPARSE_PATHS+=("${path}")
    done
    SPARSE_PATHS+=(".agents/skills/${SKILL_NAME}" ".codex/skills/${SKILL_NAME}")

    if [[ "${DIFF}" == true ]]; then
        log "Diffing skill: ${SKILL_NAME}"
    else
        log "Updating skill: ${SKILL_NAME}"
    fi
else
    SYNC_PATHS=(
        # Agent instructions (Q7: overwritten on ordinary update; mirrored to Cursor rule).
        "AGENTS.md"
        ".cursor/rules/agent-instructions.mdc"
        # The shared root first: every run syncs it, whichever harnesses were named.
        ".agents/skills"
        ".agents/scripts"
        ".agents/commands"
        ".codex/skills"
        ".codex/plugins"
        ".agents/plugins/marketplace.json"
        ".dsh/commands"
        ".kimi-code/plugins"
        ".agy/skills"
        ".devin/skills"
        ".cursor/rules/skill-roots.mdc"
        ".devin/rules"
        ".pi/APPEND_SYSTEM.md"
        ".claude/commands"
        ".cursor/commands"
        ".qwen/commands"
        ".pi/prompts"
        "${SKILL_ROOTS[@]:1}"
        "${MODEL_AGENT_TREES[@]}"
        "${EXTENSION_TREES[@]}"
        "${EXTENSION_FILES[@]}"
        "${HOOK_TREES[@]}"
        "${HOOK_FILES[@]}"
        "docs/mds/star-workflow/research-workflow-conventions.md"
        "execs/run.sh"
        "${SELF_PATH}"
        "execs/configure.sh"
    )
    filter_paths "${SYNC_PATHS[@]}"
    SYNC_PATHS=("${FILTERED[@]}")

    SPARSE_PATHS=(docs/mds/star-workflow execs .agents .codex/skills)
    for harness in ${SELECTED_HARNESSES[@]+"${SELECTED_HARNESSES[@]}"}; do
        read -ra harness_roots <<<"$(harness_dirs "${harness}")"
        SPARSE_PATHS+=("${harness_roots[@]}")
    done
fi

# Without --adopt this script rewrites the project it lives in, derived from its
# own location. A copy run from somewhere else would target that other tree.
if [[ "${ADOPT}" == false ]]; then
    [[ -f "${ROOT_DIR}/execs/run.sh" ]] || \
        fail "${ROOT_DIR} is not a STAR project (no execs/run.sh). This script updates the project it lives in: copy it to <project>/execs/update.sh and run it there, or pass --adopt to install STAR into the current directory."
fi

# Upstream resolution: environment wins, then .env, then the public default.
if [[ -z "${STAR_REPOSITORY:-}" ]]; then
    STAR_REPOSITORY="$(env_value STAR_REPOSITORY)"
fi
STAR_REPOSITORY="${STAR_REPOSITORY:-https://github.com/wanghao9610/STAR.git}"

command -v git >/dev/null 2>&1 || fail "git is required."
command -v tar >/dev/null 2>&1 || fail "tar is required."

TEMP_DIR="$(mktemp -d)"
SELF_TMP=""
cleanup() {
    rm -rf -- "${TEMP_DIR}"
    [[ -z "${SELF_TMP}" ]] || rm -f -- "${SELF_TMP}"
}
trap cleanup EXIT

SOURCE_DIR="${TEMP_DIR}/repository"
ARCHIVE_FILE="${TEMP_DIR}/star-content.tar"

log "Fetching ${STAR_REF} from ${STAR_REPOSITORY}"

# Fetch a branch, tag, or 7–40 hex commit SHA with core.symlinks=true so shared
# skill symlinks always check out as real symlinks even on Windows configs.
fetch_upstream() {
    if [[ "${STAR_REF}" =~ ^[0-9a-fA-F]{7,40}$ ]]; then
        git -c core.symlinks=true init -q "${SOURCE_DIR}"
        git -C "${SOURCE_DIR}" remote add origin "${STAR_REPOSITORY}"
        git -C "${SOURCE_DIR}" config core.sparseCheckout true
        git -C "${SOURCE_DIR}" sparse-checkout init --cone
        git -C "${SOURCE_DIR}" sparse-checkout set "${SPARSE_PATHS[@]}"
        if ! git -C "${SOURCE_DIR}" -c core.symlinks=true fetch --quiet --depth 1 origin "${STAR_REF}" 2>/dev/null; then
            git -C "${SOURCE_DIR}" -c core.symlinks=true fetch --quiet origin || return 1
        fi
        git -C "${SOURCE_DIR}" -c core.symlinks=true checkout --quiet --detach "${STAR_REF}" || return 1
        return 0
    fi
    local clone_args=(-c core.symlinks=true --quiet --depth 1 --branch "${STAR_REF}" --single-branch --filter=blob:none --sparse)
    git clone "${clone_args[@]}" "${STAR_REPOSITORY}" "${SOURCE_DIR}" || return 1
    git -C "${SOURCE_DIR}" sparse-checkout set "${SPARSE_PATHS[@]}"
}

fetch_upstream || fail "Unable to fetch ref '${STAR_REF}' from ${STAR_REPOSITORY}. Check that the branch, tag, or commit SHA exists, that the network is reachable, and that git is 2.25 or newer — currently $(git --version 2>/dev/null || echo 'unknown')."

if [[ "${ADOPT}" == false ]]; then
    SYNCED=()
    for path in "${SYNC_PATHS[@]}"; do
        if [[ -e "${SOURCE_DIR}/${path}" ]]; then
            SYNCED+=("${path}")
        elif is_optional_path "${path}"; then
            [[ "${path}" == .devin/skills/* ]] || \
            log "Skipping ${path}: not present in ref '${STAR_REF}'."
        else
            fail "Upstream ref is missing ${path}."
        fi
    done

    # -h stores what each symlink points at instead of the link itself, so a
    # file the trees share arrives in the project as a real file when copied.
    # --hard-dereference avoids EPERM on GNU tar hard-link deduplication.
    TAR_CREATE_ARGS=(-ch)
    TAR_HELP="$(tar --help 2>/dev/null || true)"
    case "${TAR_HELP}" in
        *--hard-dereference*) TAR_CREATE_ARGS+=(--hard-dereference) ;;
    esac

    # Dereferenced scratch copy of synced upstream paths, stamped with the
    # project's tier models from its .env so --diff and dirty-tree checks do not
    # treat stamped manifests as drifted. Built lazily.
    PREVIEW_DIR="${TEMP_DIR}/preview"
    PREVIEW_BUILT=false
    build_preview() {
        mkdir -p "${PREVIEW_DIR}"
        (cd "${SOURCE_DIR}" && COPYFILE_DISABLE=1 tar "${TAR_CREATE_ARGS[@]}" -f - "${SYNCED[@]}") | \
            (cd "${PREVIEW_DIR}" && COPYFILE_DISABLE=1 tar -xf -) || \
            fail "Could not stage the upstream preview."
        if [[ -f "${SOURCE_DIR}/execs/configure.sh" ]]; then
            mkdir -p "${PREVIEW_DIR}/execs"
            cp "${SOURCE_DIR}/execs/configure.sh" "${PREVIEW_DIR}/execs/configure.sh"
            STAR_ENV_DIR="${ROOT_DIR}" STAR_HARNESSES="${HARNESSES_SPEC}" \
                bash "${PREVIEW_DIR}/execs/configure.sh" >/dev/null || \
                fail "Could not apply the project's tier models to the upstream preview."
        fi
    }
    ensure_preview() {
        [[ "${PREVIEW_BUILT}" == false ]] || return 0
        build_preview
        PREVIEW_BUILT=true
    }

    if [[ "${DIFF}" == true ]]; then
        ensure_preview
        changed=0
        added=0
        kept=0

        while IFS= read -r rel; do
            if [[ ! -e "${ROOT_DIR}/${rel}" && ! -L "${ROOT_DIR}/${rel}" ]]; then
                printf '  new      %s\n' "${rel}"
                added=$(( added + 1 ))
            elif ! cmp -s "${PREVIEW_DIR}/${rel}" "${ROOT_DIR}/${rel}"; then
                printf '  differs  %s\n' "${rel}"
                changed=$(( changed + 1 ))
            fi
        done < <(cd "${SOURCE_DIR}" && find -L "${SYNCED[@]}" -type f | LC_ALL=C sort -u)

        while IFS= read -r rel; do
            if [[ ! -e "${SOURCE_DIR}/${rel}" ]]; then
                printf '  extra    %s (not in upstream ref; update keeps it)\n' "${rel}"
                kept=$(( kept + 1 ))
            fi
        done < <(cd "${ROOT_DIR}" && find -L "${SYNCED[@]}" -type f 2>/dev/null | LC_ALL=C sort -u)

        # Hook registration and project configs: installed when missing, kept unless --force.
        if [[ -z "${SKILL_NAME}" ]]; then
            for cfg in "${INSTALL_CONFIGS[@]}"; do
                path_selected "${cfg}" || continue
                [[ -e "${SOURCE_DIR}/${cfg}" ]] || continue
                if [[ ! -e "${ROOT_DIR}/${cfg}" && ! -L "${ROOT_DIR}/${cfg}" ]]; then
                    printf '  new      %s (%s)\n' "${cfg}" "$(config_kind "${cfg}")"
                    added=$(( added + 1 ))
                elif ! cmp -s "${SOURCE_DIR}/${cfg}" "${ROOT_DIR}/${cfg}"; then
                    if [[ "${FORCE}" == true ]]; then
                        printf '  differs  %s (%s; --force overwrites it)\n' "${cfg}" "$(config_kind "${cfg}")"
                        changed=$(( changed + 1 ))
                    else
                        printf '  config   %s (differs from upstream; update never overwrites it)\n' "${cfg}"
                        note_kept_config "${cfg}"
                    fi
                fi
            done
            detect_retired_paths
            for rel in ${FOUND_RETIRED[@]+"${FOUND_RETIRED[@]}"}; do
                if [[ "${PRUNE_RETIRED}" == true ]]; then
                    printf '  retired  %s (retired STAR artifact; --prune-retired removes it)\n' "${rel}"
                    changed=$(( changed + 1 ))
                else
                    printf '  retired  %s (retired STAR artifact; remove manually or re-run with --prune-retired)\n' "${rel}"
                fi
            done
        fi

        if (( changed + added > 0 )); then
            hint="bash execs/update.sh"
            [[ "${REF_SET}" == false ]] || hint="${hint} ${STAR_REF}"
            [[ -z "${SKILL_NAME}" ]] || hint="${hint} --skill ${SKILL_NAME}"
            [[ -z "${HARNESSES_ARG}" ]] || hint="${hint} --harnesses ${HARNESSES_ARG}"
            [[ "${FORCE}" == false ]] || hint="${hint} --force"
            [[ "${PRUNE_RETIRED}" == false ]] || hint="${hint} --prune-retired"
            log "${changed} differ, ${added} new upstream, ${kept} extra local."
            log "'differs' is direction-blind: it includes files you edited yourself."
            log "Run '${hint}' to apply the upstream versions."
            exit 2
        fi
        log "Everything STAR manages matches upstream ref '${STAR_REF}'. Nothing to update."
        exit 0
    fi

    # Refuse to overwrite uncommitted local edits under synced paths (or kept
    # configs under --force) unless --force is supplied.
    if git -C "${ROOT_DIR}" rev-parse --git-dir >/dev/null 2>&1; then
        DIRTY_PATHS=("${SYNCED[@]}")
        if [[ "${FORCE}" == true && -z "${SKILL_NAME}" ]]; then
            filter_paths "${INSTALL_CONFIGS[@]}"
            DIRTY_PATHS+=(${FILTERED[@]+"${FILTERED[@]}"})
        fi
        DIRTY=""
        while IFS= read -r -d '' entry; do
            dirty_status="${entry:0:2}"; dirty_path="${entry:3}"
            case "${dirty_status}" in R*|C*) IFS= read -r -d '' _ || true ;; esac
            [[ -e "${SOURCE_DIR}/${dirty_path}" || -L "${SOURCE_DIR}/${dirty_path}" ]] || continue
            if [[ -f "${ROOT_DIR}/${dirty_path}" ]]; then
                ensure_preview
                if [[ -f "${PREVIEW_DIR}/${dirty_path}" ]]; then
                    cmp -s "${PREVIEW_DIR}/${dirty_path}" "${ROOT_DIR}/${dirty_path}" && continue
                else
                    cmp -s "${SOURCE_DIR}/${dirty_path}" "${ROOT_DIR}/${dirty_path}" && continue
                fi
            fi
            DIRTY="${DIRTY}${dirty_status} ${dirty_path}"$'\n'
        done < <(git -C "${ROOT_DIR}" status --porcelain -z --untracked-files=all -- "${DIRTY_PATHS[@]}" 2>/dev/null || true)
        DIRTY="${DIRTY%$'\n'}"
        if [[ -n "${DIRTY}" ]]; then
            printf '%s\n' "${DIRTY}" | sed 's/^/      /' >&2
            if [[ "${FORCE}" == true ]]; then
                log "--force: the uncommitted changes above are being overwritten with no way back."
            else
                fail "The paths above have uncommitted changes and would be overwritten with no way back. Commit or stash them first, or preview with 'bash execs/update.sh --diff'."
            fi
        fi
    else
        log "NOTE: not a git repository, so an update cannot be undone. Back up the STAR-managed paths first if you have local edits."
    fi

    # Self-update atomically first and re-exec once (STAR_UPDATE_REEXEC=1) so any
    # newly added upstream paths take effect in the same run.
    TAR_PATHS=()
    SELF_SYNCED=false
    for path in "${SYNCED[@]}"; do
        if [[ "${path}" == "${SELF_PATH}" ]]; then
            SELF_SYNCED=true
        elif [[ "${path}" == ".agents/plugins/marketplace.json" ]]; then
            # Keep the narrow symlink rather than dereferencing via tar -h.
            continue
        else
            TAR_PATHS+=("${path}")
        fi
    done

    SELF_REPLACED=false
    if [[ "${SELF_SYNCED}" == true ]] && \
       ! cmp -s "${SOURCE_DIR}/${SELF_PATH}" "${ROOT_DIR}/${SELF_PATH}"; then
        SELF_TMP="${ROOT_DIR}/${SELF_PATH}.new.$$"
        cp -p "${SOURCE_DIR}/${SELF_PATH}" "${SELF_TMP}"
        mv -f "${SELF_TMP}" "${ROOT_DIR}/${SELF_PATH}"
        SELF_TMP=""
        SELF_REPLACED=true
        if [[ "${STAR_UPDATE_REEXEC:-0}" != "1" ]]; then
            log "${SELF_PATH} updated from upstream; re-running once with the new updater."
            rm -rf -- "${TEMP_DIR}"
            trap - EXIT
            exec env STAR_UPDATE_REEXEC=1 "${BASH:-bash}" "${ROOT_DIR}/${SELF_PATH}" ${ORIG_ARGS[@]+"${ORIG_ARGS[@]}"}
        fi
    fi

    if [[ -z "${SKILL_NAME}" ]]; then
        if is_selected codex; then
            if source_tree_differs ".codex/hooks"; then
                CODEX_HOOKS_CHANGED=true
            fi
            if [[ -d "${SOURCE_DIR}/.codex/plugins/star" ]]; then
                if [[ ! -d "${ROOT_DIR}/.codex/plugins/star" ]]; then
                    CODEX_PLUGINS_STATE="new"
                elif source_tree_differs ".codex/plugins/star"; then
                    CODEX_PLUGINS_STATE="changed"
                fi
            fi
        fi
        if is_selected kimi; then
            if source_tree_differs ".kimi-code/hooks" ".kimi-code/hooks.example.toml"; then
                KIMI_HOOKS_CHANGED=true
            fi
            if source_tree_differs ".kimi-code/plugins"; then
                KIMI_PLUGINS_CHANGED=true
            fi
        fi
        if is_selected dsh; then
            if source_tree_differs ".dsh/hooks" ".dsh/cordis.patch.yml"; then
                DSH_HOOKS_CHANGED=true
            fi
            if source_tree_differs ".dsh/commands"; then
                DSH_COMMANDS_CHANGED=true
            fi
        fi
    fi

    # Staged delta extraction with zero symlink-to-copy churn:
    #   Pass 0: .codex/skills (target of .agents/skills/*/agents/openai.yaml symlinks)
    #   Pass 1: shared paths (.agents/*, AGENTS.md, docs/*, execs/*)
    #   Pass 2: remaining harness trees
    # Any existing symlink whose resolved bytes and executable bit already match
    # upstream is skipped untouched; a differing symlink is unlinked first so tar
    # never writes through a stale link.
    files_match() {
        local src="$1" dst="$2"
        [[ -f "${dst}" ]] || return 1
        cmp -s "${src}" "${dst}" || return 1
        if [[ -x "${src}" ]]; then
            [[ -x "${dst}" ]] || return 1
        else
            [[ ! -x "${dst}" ]] || return 1
        fi
        return 0
    }

    extract_changed_list() {
        local list_file="$1" rel
        [[ -s "${list_file}" ]] || return 0
        while IFS= read -r rel; do
            [[ -n "${rel}" ]] || continue
            if [[ -L "${ROOT_DIR}/${rel}" ]]; then
                rm -f -- "${ROOT_DIR}/${rel}"
            fi
        done < "${list_file}"
        COPYFILE_DISABLE=1 tar -C "${SOURCE_DIR}" "${TAR_CREATE_ARGS[@]}" -f "${ARCHIVE_FILE}" -T "${list_file}"
        COPYFILE_DISABLE=1 tar -C "${ROOT_DIR}" -xf "${ARCHIVE_FILE}"
        rm -f -- "${ARCHIVE_FILE}"
    }

    sync_path_stage() {
        local list_file="$1" rel
        shift
        (( $# > 0 )) || return 0
        : > "${list_file}"
        while IFS= read -r rel; do
            [[ -n "${rel}" ]] || continue
            files_match "${SOURCE_DIR}/${rel}" "${ROOT_DIR}/${rel}" || printf '%s\n' "${rel}" >> "${list_file}"
        done < <(cd "${SOURCE_DIR}" && find -L "$@" -type f | LC_ALL=C sort -u)
        extract_changed_list "${list_file}"
    }

    CODEX_SKILL_PATHS=()
    SHARED_TAR_PATHS=()
    OTHER_TAR_PATHS=()
    for path in ${TAR_PATHS[@]+"${TAR_PATHS[@]}"}; do
        case "${path}" in
            .codex/skills|.codex/skills/*) CODEX_SKILL_PATHS+=("${path}") ;;
            .agents/*|AGENTS.md|docs/*|execs/*) SHARED_TAR_PATHS+=("${path}") ;;
            *) OTHER_TAR_PATHS+=("${path}") ;;
        esac
    done

    sync_path_stage "${TEMP_DIR}/codex-skills.list" ${CODEX_SKILL_PATHS[@]+"${CODEX_SKILL_PATHS[@]}"}
    sync_path_stage "${TEMP_DIR}/shared.list" ${SHARED_TAR_PATHS[@]+"${SHARED_TAR_PATHS[@]}"}
    sync_path_stage "${TEMP_DIR}/other.list" ${OTHER_TAR_PATHS[@]+"${OTHER_TAR_PATHS[@]}"}

    if [[ -z "${SKILL_NAME}" ]] && is_selected codex; then
        link_codex_marketplace
    fi

    if [[ -z "${SKILL_NAME}" ]]; then
        for cfg in "${INSTALL_CONFIGS[@]}"; do
            path_selected "${cfg}" || continue
            [[ -e "${SOURCE_DIR}/${cfg}" ]] || continue
            if [[ ! -e "${ROOT_DIR}/${cfg}" && ! -L "${ROOT_DIR}/${cfg}" ]]; then
                mkdir -p "$(dirname -- "${ROOT_DIR}/${cfg}")"
                cp -p "${SOURCE_DIR}/${cfg}" "${ROOT_DIR}/${cfg}"
                log "Installed ${cfg} ($(config_kind "${cfg}"))"
                [[ "${cfg}" != ".codex/hooks.json" ]] || CODEX_HOOKS_CHANGED=true
                [[ "${cfg}" != ".dsh/hooks.json" ]] || DSH_HOOKS_CHANGED=true
            elif [[ "${FORCE}" == true ]]; then
                if ! cmp -s "${SOURCE_DIR}/${cfg}" "${ROOT_DIR}/${cfg}"; then
                    [[ "${cfg}" != ".codex/hooks.json" ]] || CODEX_HOOKS_CHANGED=true
                    [[ "${cfg}" != ".dsh/hooks.json" ]] || DSH_HOOKS_CHANGED=true
                fi
                cp -p "${SOURCE_DIR}/${cfg}" "${ROOT_DIR}/${cfg}"
                log "Overwrote ${cfg} ($(config_kind "${cfg}"); --force), including any settings you added to it."
            elif ! cmp -s "${SOURCE_DIR}/${cfg}" "${ROOT_DIR}/${cfg}"; then
                note_kept_config "${cfg}"
            fi
        done

        detect_retired_paths
        if (( ${#FOUND_RETIRED[@]} > 0 )); then
            if [[ "${PRUNE_RETIRED}" == true ]]; then
                for rel in "${FOUND_RETIRED[@]}"; do
                    rm -rf -- "${ROOT_DIR:?}/${rel:?}"
                    log "Removed retired STAR path: ${rel}"
                done
            else
                log "NOTE: retired STAR artifacts are present and were left untouched: ${FOUND_RETIRED[*]}."
                log "      Remove them manually or re-run with 'bash execs/update.sh --prune-retired'."
            fi
        fi
    fi

    # Report extra/obsolete local files under managed trees (never deleted automatically;
    # retired paths already reported/pruned above are excluded to avoid duplicate noise).
    EXTRA_LOCAL=()
    while IFS= read -r rel; do
        [[ -n "${rel}" ]] || continue
        if [[ ! -e "${SOURCE_DIR}/${rel}" ]]; then
            is_retired_match "${rel}" && continue
            EXTRA_LOCAL+=("${rel}")
        fi
    done < <(cd "${ROOT_DIR}" && find -L "${SYNCED[@]}" -type f 2>/dev/null | LC_ALL=C sort -u)
    if (( ${#EXTRA_LOCAL[@]} > 0 )); then
        log "NOTE: ${#EXTRA_LOCAL[@]} extra/obsolete file(s) under STAR-managed paths are not in upstream ref '${STAR_REF}' (kept; remove manually if obsolete):"
        for rel in "${EXTRA_LOCAL[@]}"; do
            log "      ${rel}"
        done
    fi

    # After the extract, not before: an update replaces manifests with the upstream
    # copies, so configure.sh re-stamps the project's .env tier settings afterwards.
    if [[ -f "${ROOT_DIR}/execs/configure.sh" ]]; then
        STAR_HARNESSES="${HARNESSES_SPEC}" bash "${ROOT_DIR}/execs/configure.sh"
    fi

    log "Updated: ${SYNCED[*]}"
    emit_harness_post_notices
    if [[ "${SELF_REPLACED}" == true ]]; then
        log "NOTE: ${SELF_PATH} itself changed again during the re-run."
        log "      Run it once more if upstream moved during this update."
    fi
    log "Review the changes with git status and git diff before committing them."
    exit 0
fi

# --adopt: install into an existing project, never overwriting what is already there.
installed=0
skipped=0

install_file() {
    local rel="$1"
    local src="${SOURCE_DIR}/${rel}"
    local dst="${ROOT_DIR}/${rel}"

    [[ -e "${src}" ]] || return 0
    if [[ -e "${dst}" || -L "${dst}" ]]; then
        printf '  kept    %s (already present)\n' "${rel}"
        skipped=$(( skipped + 1 ))
        return 0
    fi
    if [[ "${rel}" == ".agents/plugins/marketplace.json" ]]; then
        link_codex_marketplace
        if [[ -L "${dst}" ]]; then
            printf '  added   %s -> %s\n' "${rel}" "../../.codex/plugins/marketplace.json"
        else
            printf '  added   %s\n' "${rel}"
        fi
        installed=$(( installed + 1 ))
        return 0
    fi
    mkdir -p "$(dirname -- "${dst}")"
    cp -p "${src}" "${dst}"
    printf '  added   %s\n' "${rel}"
    installed=$(( installed + 1 ))
    case "${rel}" in
        .codex/hooks/*|.codex/hooks.json) CODEX_HOOKS_CHANGED=true ;;
        .codex/plugins/star/*) CODEX_PLUGINS_STATE="new" ;;
        .kimi-code/hooks/*|.kimi-code/hooks.example.toml) KIMI_HOOKS_CHANGED=true ;;
        .kimi-code/plugins/*) KIMI_PLUGINS_CHANGED=true ;;
        .dsh/hooks/*|.dsh/hooks.json|.dsh/cordis.patch.yml) DSH_HOOKS_CHANGED=true ;;
        .dsh/commands/*) DSH_COMMANDS_CHANGED=true ;;
    esac
}

for tree in "${ADOPT_TREES[@]}"; do
    if [[ ! -d "${SOURCE_DIR}/${tree}" ]]; then
        if is_optional_path "${tree}"; then
            log "Skipping ${tree}: not present in ref '${STAR_REF}'."
            continue
        fi
        fail "Upstream ref is missing ${tree}."
    fi
    while IFS= read -r rel; do
        install_file "${rel}"
    done < <(cd "${SOURCE_DIR}" && find -L "${tree}" -type f | LC_ALL=C sort)
done

for file in "${ADOPT_FILES[@]}"; do
    install_file "${file}"
done

for dir in "${ADOPT_DIRS[@]}"; do
    if [[ -e "${ROOT_DIR}/${dir}" || -L "${ROOT_DIR}/${dir}" ]]; then
        printf '  kept    %s/ (already present)\n' "${dir}"
        skipped=$(( skipped + 1 ))
    else
        mkdir -p "${ROOT_DIR}/${dir}"
        printf '  added   %s/\n' "${dir}"
        installed=$(( installed + 1 ))
    fi
done

if [[ -f "${ROOT_DIR}/execs/configure.sh" ]]; then
    if cmp -s "${SOURCE_DIR}/execs/configure.sh" "${ROOT_DIR}/execs/configure.sh"; then
        STAR_HARNESSES="${HARNESSES_SPEC}" bash "${ROOT_DIR}/execs/configure.sh"
    else
        log "Skipped tier-model stamping: execs/configure.sh is the project's own, not STAR's."
    fi
fi

log "Adopted into ${ROOT_DIR}: ${installed} added, ${skipped} left alone."
if (( skipped > 0 )); then
    log "Nothing that was already there was modified. Review the kept lines above."
fi

# Kept instruction and ignore files have consequences worth naming rather than leaving for the user to discover.
if [[ -e "${ROOT_DIR}/AGENTS.md" ]] && \
   ! cmp -s "${SOURCE_DIR}/AGENTS.md" "${ROOT_DIR}/AGENTS.md"; then
    log "NOTE: your AGENTS.md was kept, so STAR's project conventions are not in it."
    log "      Compare against ${STAR_REPOSITORY} AGENTS.md and merge what you want."
    log "      Adopt keeps it, but a later 'bash execs/update.sh' overwrites it."
fi
if path_selected ".cursor/rules/agent-instructions.mdc" && \
   [[ -e "${ROOT_DIR}/.cursor/rules/agent-instructions.mdc" && -e "${SOURCE_DIR}/.cursor/rules/agent-instructions.mdc" ]] && \
   ! cmp -s "${SOURCE_DIR}/.cursor/rules/agent-instructions.mdc" "${ROOT_DIR}/.cursor/rules/agent-instructions.mdc"; then
    log "NOTE: your .cursor/rules/agent-instructions.mdc was kept and differs from upstream."
    log "      Compare against upstream .cursor/rules/agent-instructions.mdc and merge what you want."
    log "      Adopt keeps it, but a later 'bash execs/update.sh' overwrites it."
fi
note_instruction_pair_drift

# Real git check-ignore probe using an isolated temporary bare repo (ignores
# global ~/.gitignore and .git/info/exclude so only this project's .gitignore rules apply).
if [[ -e "${ROOT_DIR}/.gitignore" ]] && \
   ! cmp -s "${SOURCE_DIR}/.gitignore" "${ROOT_DIR}/.gitignore"; then
    git init -q --bare --template= "${TEMP_DIR}/ignore-probe.git"
    kept_rules_ignore() {
        GIT_DIR="${TEMP_DIR}/ignore-probe.git" GIT_WORK_TREE="${ROOT_DIR}" \
            git -C "${ROOT_DIR}" -c core.excludesFile=/dev/null check-ignore -q --no-index -- "$1"
    }
    unignored=()
    kept_rules_ignore ".env" || unignored+=(".env")
    gitignore_trees=(datas inits wkdrs .star/memory/local)
    if is_selected pi; then
        gitignore_trees+=(.pi/npm .pi/git .pi/sessions)
    fi
    for tree in "${gitignore_trees[@]}"; do
        kept_rules_ignore "${tree}/probe" || unignored+=("${tree}/")
    done
    if (( ${#unignored[@]} > 0 )); then
        log "NOTE: your .gitignore was kept and does not ignore ${unignored[*]}."
        log "      Add them before committing: local secrets (.env), datasets, checkpoints, Pi runtime files, or machine-local notes may enter history."
    fi
fi

for cfg in "${INSTALL_CONFIGS[@]}"; do
    if ! path_selected "${cfg}" || [[ ! -e "${ROOT_DIR}/${cfg}" ]]; then
        continue
    fi
    if [[ -e "${SOURCE_DIR}/${cfg}" ]] && ! cmp -s "${SOURCE_DIR}/${cfg}" "${ROOT_DIR}/${cfg}"; then
        note_kept_config "${cfg}"
    fi
done
emit_harness_post_notices

log "Next: copy .env.example to .env, then run /star-proj-adopt to wire the project up."
