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

# STAR-owned session hook assets — model-id provenance and the project-memory
# index; overwritten on update like skills.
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
# roster star_subagent dispatches to. Pi's core ships no sub-agents, no plan mode and
# no structured question tool; these supply all three, and every name they claim is
# prefixed, since pi refuses to start when two extensions claim one tool or flag name
# and these same examples are commonly installed user-level. STAR-owned and
# overwritten on update like skills — a project's own extensions sit beside them and
# an update keeps those.
EXTENSION_TREES=(
    ".pi/agents"
    ".pi/extensions/star-plan-mode"
    ".pi/extensions/star-subagent"
)
# Claude Code, Cursor, Devin and Qwen load named subagents from their project trees.
# These dispatch roles (three per tree; Devin adds two read-only profiles) are
# STAR-owned like Pi's roster: a model or depth stamp can
# change their frontmatter, but a normal update replaces their prompt bodies from
# upstream. Claude Code's copies are what give a delegate a thinking depth of its
# own: the depth is frontmatter, so naming one per dispatch means naming the agent.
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
HOOK_FILES=(
    # DSH reads its hook table through the Claude Code bridge, and the row that
    # loads that bridge lives in the machine's own $DSH_HOME. Both files here are
    # STAR's alone — the table and the reference copy of that row — so neither
    # holds project settings to preserve, and both are overwritten on update.
    ".dsh/hooks.json"
    ".dsh/cordis.patch.yml"
    ".kimi-code/hooks.example.toml"
)
# Hook registration configs a project may have extended with its own settings;
# installed only when missing, never overwritten.
HOOK_CONFIGS=(
    ".agents/hooks.json"
    ".claude/settings.json"
    ".codex/hooks.json"
    ".cursor/hooks.json"
    ".devin/hooks.v1.json"
    ".qwen/settings.json"
)
# Project config that is not a hook registration, installed on the same terms.
# .pi/settings.json keeps Pi's skill discovery off .agents/skills: Pi scans both
# roots, and while .pi/skills always wins the name collision — it is loaded first
# — the loser is still reported on every start. Excluding it silences that and
# leaves the shared root alone for the agents that read it as their own — Codex
# has no other, and any agent following the AGENTS.md convention finds it there.
#
# .agents/skills.json registers .agy/skills with Antigravity,
# which reads skills only from .agents/skills and the folders this file lists. The
# two wrappers there give it /star and /star-auto; keeping them out of
# .agents/skills keeps every other harness that scans that root from loading them.
#
# .devin/config.json keeps Devin's compatibility imports off the other harness
# trees: without it Devin also reads .claude/skills, .codex/skills and
# .claude/settings.json, surfacing duplicate skills and double-firing the
# SessionStart hooks .devin/hooks.v1.json registers its own copy of.
PROJECT_CONFIGS=(
    ".pi/settings.json"
    ".agents/skills.json"
    ".devin/config.json"
    ".cursorignore"
)
# Everything installed when missing and never overwritten, whichever kind it is.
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
    "docs/mds/star-workflow/memory_spec.md"
    "docs/mds/star-workflow/model_id_spec.md"
    "docs/mds/star-workflow/harness-adapters.md"
    "docs/mds/star-workflow/human-writing-guide.md"
    "docs/mds/star-workflow/research-workflow-conventions.zh-CN.md"
    "AGENTS.zh-CN.md"
)
# The agent instructions. agent-instructions.mdc is the AGENTS.md body verbatim,
# so they belong to the project together. Handled like the configs above — a
# project that has written its own keeps them, and one that has none gets them
# from upstream.
INSTRUCTION_FILES=(
    "AGENTS.md"
    ".cursor/rules/agent-instructions.mdc"
)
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
        .agents/skills/star-flow-status/references/source_state*.md) return 0 ;;
        "execs/configure.sh")      return 0 ;;
    esac
    return 1
}
# The harness trees --harnesses and STAR_HARNESSES name, one entry per agent harness. Which paths
# belong to which is decided by path_harness below, not by a list here, so a path added
# upstream reaches the right tree without being registered anywhere.
ALL_HARNESSES=(agy claude codex cursor devin dsh kimi pi qwen)

log() {
    printf '[STAR update] %s\n' "$*"
}

fail() {
    printf '[STAR update] ERROR: %s\n' "$*" >&2
    exit 1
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
# therefore covers it. .agents belongs to none on purpose, except for Codex's
# single marketplace discovery file: it is where the AGENTS.md convention puts
# skills, so every agent that follows the convention reads it — Codex has no
# other project root, Cursor scans it natively, Pi and DSH read it beside their
# own — and a project that has it can be handed to a harness STAR ships no tree
# for at all. It is part of the shared skeleton now, updated whichever trees
# --harnesses names, and updated first. .codex stays Codex's: its hooks,
# per-skill manifests, and plugins. Four paths sit outside their harness's own
# directory and are listed here by name: .cursorignore (Cursor), .agents/hooks.json
# and .agents/skills.json (Antigravity, whose tree is .agy/) and
# .agents/plugins/marketplace.json (Codex). Every other path starts with its
# harness's own directory, so one added upstream is classified without being
# listed here.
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
        .devin/*)               printf 'devin' ;;
        .dsh/*)                  printf 'dsh' ;;
        .kimi-code/*)            printf 'kimi' ;;
        .pi/*)                   printf 'pi' ;;
        .qwen/*)                 printf 'qwen' ;;
    esac
}

# The directories a harness owns, for the sparse checkout below — path_harness read the
# other way round, and kept beside it so the two are edited together. A directory
# missing here is a path the checkout does not have, which stops the command.
harness_dirs() { # $1 = harness name
    case "$1" in
        # .agents is not here: it is in the unconditional sparse set below,
        # because every run syncs it.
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

# Grep-based fallback used only when a kept hook registration config cannot be
# parsed as JSON (for example, local JSONC comments or an older ref lacking
# .agents/scripts/json.sh). Valid JSON configs are compared structurally by
# star_hook_drift() below.
#
# Pi and DSH have no row here on purpose. Pi registers hooks in code
# (.pi/extensions/star-hooks/index.ts) and DSH in a STAR-owned table (.dsh/hooks.json),
# both in HOOK_FILES above, which an update always replaces — so no kept file can
# fall behind. Neither carries an involve gate: that hook answers the permission
# prompt before a file edit, and neither raises one — Pi ships no prompts at all,
# and DSH's default workspace-write sandbox lets an in-project edit run unasked.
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
# and still lack the allow rule for the command the provenance hook hands a
# delegate. A delegate cannot answer a permission prompt, so that command is
# denied and the delegate records "unrecorded". A missing permission is not a
# missing hook, so it gets a note of its own.
note_resolver_rule() { # $1 = config path relative to the project root
    local rule=""
    case "$1" in
        .claude/settings.json) rule='Bash(bash .claude/hooks/star_model_id.sh --resolve:*)' ;;
        .qwen/settings.json)   rule='Bash(bash .qwen/hooks/star_model_id.sh --resolve *)' ;;
        *) return 0 ;;
    esac
    [[ -e "${ROOT_DIR}/$1" ]] || return 0
    grep -q 'star_model_id\.sh --resolve' "${ROOT_DIR}/$1" 2>/dev/null && return 0
    log "NOTE: $1 does not allow the model-id resolver, so a delegate's model_id reads unrecorded."
    log "      Copy \"${rule}\" from upstream $1 into its permissions.allow."
}

# A kept .pi/settings.json that drops the .agents/skills exclusion or
# enableSkillCommands=false causes duplicate skill discovery and colliding
# slash commands in Pi.
note_pi_settings() { # $1 = config path relative to the project root
    [[ "$1" == ".pi/settings.json" && -e "${ROOT_DIR}/$1" ]] || return 0
    local missing=""
    grep -qF '!**/.agents/skills/**' "${ROOT_DIR}/$1" 2>/dev/null || \
        missing='skills exclusion ("!**/.agents/skills/**")'
    grep -qE '"enableSkillCommands"[[:space:]]*:[[:space:]]*false' "${ROOT_DIR}/$1" 2>/dev/null || \
        missing="${missing:+${missing} and }\"enableSkillCommands\": false"
    [[ -n "${missing}" ]] || return 0
    log "NOTE: $1 was kept and is missing ${missing}."
    log "      Merge those entries from upstream $1 to avoid duplicate skill discovery and command collisions in Pi."
}

# A kept .agents/skills.json that does not list STAR's wrapper folder leaves
# Antigravity without /star and /star-auto, and nothing else reports it.
note_agy_skills() { # $1 = config path relative to the project root
    [[ "$1" == ".agents/skills.json" && -e "${ROOT_DIR}/$1" ]] || return 0
    if grep -qF '.gemini/antigravity-cli/skills' "${ROOT_DIR}/$1" 2>/dev/null; then
        log "NOTE: $1 was kept and still registers the old .gemini/antigravity-cli/skills wrappers."
        log "      Replace that entry with {\"path\": \".agy/skills\"}, as upstream $1 does, then delete .gemini/antigravity-cli/."
        return 0
    fi
    grep -qF '.agy/skills' "${ROOT_DIR}/$1" 2>/dev/null && return 0
    log "NOTE: $1 was kept and does not list .agy/skills, so Antigravity has no /star or /star-auto."
    log "      Add {\"path\": \".agy/skills\"} to its entries, as upstream $1 does."
}

# A kept .devin/config.json that does not turn the compatibility imports off
# leaves Devin reading .claude/skills beside .agents/skills, firing the
# .claude/settings.json SessionStart hooks beside .devin/hooks.v1.json's, and
# applying .cursor/rules/skill-roots.mdc, which points it at .cursor/skills —
# duplicate skills, the memory index injected twice, and a wrong skill root.
note_devin_imports() { # $1 = config path relative to the project root
    [[ "$1" == ".devin/config.json" && -e "${ROOT_DIR}/$1" ]] || return 0
    local key off=true
    grep -qF '"read_config_from"' "${ROOT_DIR}/$1" 2>/dev/null || off=false
    for key in claude codex cursor; do
        grep -q "\"${key}\"[[:space:]]*:[[:space:]]*false" "${ROOT_DIR}/$1" 2>/dev/null || off=false
    done
    [[ "${off}" == true ]] && return 0
    log "NOTE: $1 was kept and does not disable all of Devin's claude, codex and cursor imports."
    log "      Add the read_config_from entries from upstream $1, or the .claude/ tree's hooks and skills run beside .devin's."
}

# Structural comparison of STAR hook registrations in any of the 6 kept
# HOOK_CONFIGS against upstream's canonical registrations. Emits one
# "<label> (missing | outdated registration | duplicate or stale entry)" per
# line, nothing when all STAR entries match (preserving custom project hooks
# and formatting), and exits nonzero when either file does not parse.
# $2 = layout:
#   0 = top-level events object (.devin/hooks.v1.json)
#   1 = top-level named groups, each holding events (.agents/hooks.json)
#   2 = top-level "hooks" wrapper holding events (.claude/settings.json,
#       .codex/hooks.json, .cursor/hooks.json, .qwen/settings.json)
# $3 = extended regex the command must contain to count as STAR's.
star_hook_drift() { # $1 = config path, $2 = layout (0|1|2), $3 = command regex
    source "${SOURCE_DIR}/.agents/scripts/json.sh" 2>/dev/null && \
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
            # Deterministic order for a handful of registration labels.
            for (x = 1; x <= nb; x++) for (y = x + 1; y <= nb; y++) if (badlist[y] < badlist[x]) { t = badlist[x]; badlist[x] = badlist[y]; badlist[y] = t }
            for (x = 1; x <= nb; x++) print badlist[x] " (" desc[badlist[x]] ")"
        }' \
        "$(cat "${SOURCE_DIR}/$1")" "$2" "$3" < "${ROOT_DIR}/$1" 2>/dev/null
}

note_hook_drift() { # $1 = config path relative to the project root
    local layout="" regex="" drift="" fallback=""
    case "$1" in
        .agents/hooks.json)    layout=1; regex='(\.agy|\.gemini/antigravity-cli)/hooks/' ;;
        .devin/hooks.v1.json)  layout=0; regex='\.devin/hooks/' ;;
        .claude/settings.json) layout=2; regex='\.claude/hooks/' ;;
        .codex/hooks.json)     layout=2; regex='\.codex/hooks/' ;;
        .cursor/hooks.json)    layout=2; regex='\.cursor/hooks/' ;;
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
        path_selected "${rel}" || continue
        [[ ! -e "${SOURCE_DIR}/${rel}" && ! -L "${SOURCE_DIR}/${rel}" ]] || continue
        [[ -e "${ROOT_DIR}/${rel}" || -L "${ROOT_DIR}/${rel}" ]] || continue
        FOUND_RETIRED+=("${rel}")
    done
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
Usage: bash execs/update.sh [ref] [--harnesses LIST] [--skill NAME] [--force] [--prune-retired]
       bash execs/update.sh --diff|--dry-run [ref] [--harnesses LIST] [--skill NAME] [--force] [--prune-retired]
       bash update.sh [ref] [--harnesses LIST] --adopt

Overwrite STAR-managed skills, the Codex $star plugin, session hooks (model-id provenance, project
memory), the slash commands each harness tree defines, the research workflow conventions, the stock
experiment launcher execs/run.sh, and this script itself with files from upstream. Every
local-only file, the project's own included, is kept.
The default ref is main; a branch or tag may be supplied instead. By default all of them are
updated, so local edits to execs/run.sh are replaced along with everything else; the experiment
scripts run.sh launches, under execs/scpts/, are the project's own and are never touched.
This script is in that set so a project keeps receiving paths added upstream after it was created:
an updater that never replaced itself would keep updating the path list it shipped with. When a
non-diff update replaces this script, it automatically re-execs itself once (guarded by
STAR_UPDATE_REEXEC=1) so the updated path list takes effect in the same run.
The agent instructions (AGENTS.md and .cursor/rules/agent-instructions.mdc, which carries its
body), the hook registration configs (.agents/hooks.json, .claude/settings.json, .codex/hooks.json,
.cursor/hooks.json, .devin/hooks.v1.json, .qwen/settings.json) and the project configs
.pi/settings.json, .agents/skills.json, .devin/config.json and .cursorignore are installed only when missing and never overwritten,
so a project that has written its own keeps them and one that has none gets them. Use --skill
to update only the named skill across the shared root and the Claude, Cursor, DSH, Kimi, Pi and
Qwen Code skill directories, plus Codex's per-skill manifest and, for a skill marked † in the
conventions roster, Devin's user-only wrapper in .devin/skills/.

--harnesses limits the run to the named harness trees, comma separated: agy, claude, codex, cursor, devin,
dsh, kimi, pi or qwen — or all, which is the default, or none for the shared skeleton by itself. A
tree left out is not touched at all: not installed, not updated, and never deleted, so a project
keeps whatever it already has there. Without the flag the list comes from STAR_HARNESSES
(environment first, then .env), and from every harness when that is unset too. The shared paths —
.agents/skills, .agents/scripts, .agents/commands, the workflow conventions,
execs/run.sh, execs/configure.sh and this script — are updated whichever trees are selected
(AGENTS.md is installed when missing, never overwritten), and .agents/skills is written first. It is in that list rather
than behind codex because it is where the AGENTS.md convention puts skills: every agent that
follows the convention reads it, so a project has it whatever harness it runs today, including one
STAR ships no tree for. Deleting it is therefore undone by the next update, unlike a harness tree.
The generic router packages live under .codex/plugins, .dsh/commands, .kimi-code/plugins,
.agy/skills and .devin/skills; each is updated only when its harness is selected. Codex's one discovery link under
.agents/plugins follows the same selection.

--diff (alias --dry-run) previews an update without changing anything: it lists upstream files that
are new or differ from the local copies, retired STAR artifacts still present, and project-local
files an update would keep. It exits 0 when everything already matches, 2 when an update would
change files, and 1 on error — so a script can tell "an update is available" from "the check itself
failed".

--prune-retired removes known retired STAR artifacts (such as .claude/hooks/star_plan_gate.sh,
.gemini/antigravity-cli, or retired workflow docs) that no longer exist in the target upstream ref.
Without it, retired paths are reported without deleting them.

--force updates the same paths with both refusals lifted: uncommitted changes under them
are overwritten instead of stopping the command, and the agent instructions and hook
registration configs above are overwritten instead of kept. It widens nothing — the path list
is unchanged, and a file of the project's own that upstream does not have is still left alone.
Combined with --diff it previews that scope without changing anything.

--adopt installs the STAR skeleton into an already-started project instead of updating one.
It runs against the current working directory, which must be a git repository root, and
never overwrites a file that is already there: every existing path is left alone and
reported. Run /star-proj-adopt afterwards to wire the project up.

Model configuration is handled by execs/configure.sh. After syncing files, an ordinary
update calls it to restore the selected harnesses' settings from .env.

The upstream repository is STAR_REPOSITORY (environment first, then .env);
default https://github.com/wanghao9610/STAR.git.

Examples:
  bash execs/update.sh
  bash execs/update.sh TAG_OR_BRANCH
  bash execs/update.sh --diff
  bash execs/update.sh --force
  bash execs/update.sh --skill star-plan-coach
  bash execs/update.sh TAG_OR_BRANCH --skill star-plan-coach
  bash execs/update.sh --harnesses claude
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
# other mode updates the project this script lives in. Its .env supplies the keys
# resolved here and further down.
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
    local key="$1" line="" current found=false
    [[ -f "${ENV_DIR}/.env" ]] || return 0
    while IFS= read -r current || [[ -n "${current}" ]]; do
        current="${current%$'\r'}"
        # Indented and `export KEY=` assignments count, as run.sh's `source` reads them.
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

# Reject malformed effective file values before fetching or writing. Explicit
# flags and environment variables outrank .env, so their unused file values do
# not block the requested update.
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
    # Adopt's whole contract is that it never touches an existing file, which is
    # the opposite of what --force and --prune-retired ask for.
    [[ "${FORCE}" == false ]] || fail "--adopt cannot be combined with --force."
    [[ "${PRUNE_RETIRED}" == false ]] || fail "--adopt cannot be combined with --prune-retired."

    ROOT_DIR="$(pwd -P)"
    git -C "${ROOT_DIR}" rev-parse --git-dir >/dev/null 2>&1 || \
        fail "--adopt must run inside a git repository. Run 'git init' first."
    [[ -e "${ROOT_DIR}/.git" ]] || \
        fail "--adopt must run at the repository root, not in a subdirectory."

    # Directories merged file by file, and single files, all copy-if-absent.
    ADOPT_TREES=(
        # The shared root first: every project gets it, whichever harnesses it picks.
        ".agents/skills"
        ".agents/scripts"
        ".agents/commands"
        # Codex's own half of it — the per-skill manifests .agents/skills links
        # to upstream — installed with the rest of the Codex tree and only then.
        ".codex/skills"
        # The Codex-only $star router plugin. Its .agents discovery entry is a
        # single file in ADOPT_FILES, not a link over the whole directory.
        ".codex/plugins"
        # Kimi and DSH also need host-owned packages for their generic /star
        # entry points; installation into the host remains a per-machine step.
        ".dsh/commands"
        ".kimi-code/plugins"
        # Antigravity's /star and /star-auto wrapper skills, which
        # .agents/skills.json registers; no install step.
        ".agy/skills"
        # Devin's same two wrappers, discovered natively under .devin/skills.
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
    # Layout directories the workflow expects to exist.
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
    # The layout directories above belong to no harness and are always created; the
    # two lists before them lose the trees this run does not cover.
    filter_paths "${ADOPT_TREES[@]}"
    ADOPT_TREES=("${FILTERED[@]}")
    filter_paths "${ADOPT_FILES[@]}"
    ADOPT_FILES=("${FILTERED[@]}")
elif [[ -n "${SKILL_NAME}" ]]; then
    [[ "${PRUNE_RETIRED}" == false ]] || fail "--prune-retired cannot be combined with --skill."
    [[ "${SKILL_NAME}" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || \
        fail "Invalid skill name '${SKILL_NAME}'."

    SYNC_PATHS=(".agents/scripts")
    for root in "${SKILL_ROOTS[@]}"; do
        SYNC_PATHS+=("${root}/${SKILL_NAME}")
    done
    # Codex's per-skill manifest; filter_paths below drops it unless codex is selected.
    SYNC_PATHS+=(".codex/skills/${SKILL_NAME}")
    # Devin's user-only wrapper, present upstream only for a † skill.
    SYNC_PATHS+=(".devin/skills/${SKILL_NAME}")
    # A skill-only update still needs the named model agent the harness will
    # dispatch for its complete run or phase.
    SYNC_PATHS+=("${MODEL_AGENT_TREES[@]}")
    SYNC_PATHS+=("${PI_SKILL_RUNTIME_PATHS[@]}" "execs/configure.sh")
    # These consumers share the review-validity helper even in a skill-only update.
    case "${SKILL_NAME}" in
        star-flow-status|star-plan-executor)
            SYNC_PATHS+=(".agents/skills/star-code-reviewer/scripts") ;;
    esac
    case "${SKILL_NAME}" in
        star-plan-executor|star-expt-analyst|star-expt-digest|star-metd-summarize|star-env-builder|star-code-release)
            SYNC_PATHS+=(".agents/skills/star-flow-status/scripts/source_state.sh" \
                ".agents/skills/star-flow-status/references/source_state.md" \
                ".agents/skills/star-flow-status/references/source_state_zh.md") ;;
    esac
    filter_paths "${SYNC_PATHS[@]}"
    SYNC_PATHS=("${FILTERED[@]}")

    if [[ "${DIFF}" == true ]]; then
        log "Diffing skill: ${SKILL_NAME}"
    else
        log "Updating skill: ${SKILL_NAME}"
    fi
else
    SYNC_PATHS=(
        # The shared root first: every run syncs it, whichever harnesses were named.
        ".agents/skills"
        ".agents/scripts"
        # The one neutral /star router every harness-owned command delegates to.
        ".agents/commands"
        # Codex's own half of it, installed and updated with the Codex tree.
        ".codex/skills"
        # Codex's $star plugin stays private to its tree. Only the marketplace
        # file is exposed through the exact .agents path the host discovers.
        ".codex/plugins"
        ".agents/plugins/marketplace.json"
        # Kimi's /star skill plugin and DSH's /star command bundle stay private
        # to their own trees and are installed into each host separately.
        ".dsh/commands"
        ".kimi-code/plugins"
        # Antigravity's /star and /star-auto wrapper skills, registered by
        # .agents/skills.json (PROJECT_CONFIGS above).
        ".agy/skills"
        # Devin's /star and /star-auto wrapper skills: skills are slash
        # commands there, so the two shared procedures need no command files.
        # Beside them, one user-only wrapper per † skill, which shadows the
        # shared manifest of the same name so Devin never starts it unasked.
        ".devin/skills"
        # Which skill root each harness owns, for the three hosts that discover more
        # than one and need telling which copy to act on. Only these: the other
        # Cursor rule, agent-instructions.mdc, is in INSTRUCTION_FILES above,
        # installed when missing rather than overwritten.
        ".cursor/rules/skill-roots.mdc"
        ".devin/rules"
        ".pi/APPEND_SYSTEM.md"
        # /star, which routes a described request to a skill, and /star-auto,
        # which drives the workflow toward a typed goal, in the three hosts
        # that read commands from project files. These two and no more: all
        # three already expose every skill as /star-<name>, so unlike Pi
        # there is nothing per-skill left to supply. Kimi and DSH use the
        # harness-owned packages listed above; Codex uses its $star plugin.
        ".claude/commands"
        ".cursor/commands"
        ".qwen/commands"
        # Pi prompt templates: /star-<name> for each skill, plus /star routing a
        # request to one. They carry the argument hints a Pi skill cannot, since
        # argument-hint is a prompt-template field there and not a skill field.
        ".pi/prompts"
        "${SKILL_ROOTS[@]:1}"
        "${MODEL_AGENT_TREES[@]}"
        "${EXTENSION_TREES[@]}"
        "${EXTENSION_FILES[@]}"
        "${HOOK_TREES[@]}"
        "${HOOK_FILES[@]}"
        # Only the conventions file skills read at runtime: the human-facing
        # skills guides (research-workflow-skills*.md) and STAR's own images
        # under docs/srcs/ stay in the upstream repository.
        "docs/mds/star-workflow/research-workflow-conventions.md"
        # The stock experiment launcher. Only this one file: the experiment
        # scripts it launches, under execs/scpts/, are the project's own.
        "execs/run.sh"
        # The updater itself, replaced by rename rather than extracted — see the
        # extract step below.
        "${SELF_PATH}"
        "execs/configure.sh"
    )
    filter_paths "${SYNC_PATHS[@]}"
    SYNC_PATHS=("${FILTERED[@]}")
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
trap 'rm -rf -- "${TEMP_DIR}"' EXIT

SOURCE_DIR="${TEMP_DIR}/repository"
ARCHIVE_FILE="${TEMP_DIR}/star-content.tar"

log "Fetching ${STAR_REF} from ${STAR_REPOSITORY}"

# core.symlinks is set on the clone rather than left to the host's git: where it is
# off — the usual configuration on Windows — a symlink checks out as a small text
# file holding its target path. A file identical across the harness trees is stored
# once under .agents/skills and carried in the other trees as a link to it, so
# every one of them would arrive as that path text and install as garbage. Clone's
# own -c writes it into the new repository's config before anything is checked out,
# so the sparse checkout below reads it too.
CLONE_ARGS=(-c core.symlinks=true --quiet --depth 1 --branch "${STAR_REF}" --single-branch --filter=blob:none --sparse)

git clone \
    "${CLONE_ARGS[@]}" \
    "${STAR_REPOSITORY}" \
    "${SOURCE_DIR}" || fail "Unable to fetch ref '${STAR_REF}' from ${STAR_REPOSITORY}. Check the ref exists (a branch or tag, not a commit SHA), that the network is reachable, and that git is 2.25 or newer — currently $(git --version 2>/dev/null || echo 'unknown')."

if [[ "${ADOPT}" == true ]]; then
    SPARSE_PATHS=(docs/mds/star-workflow execs .agents .codex/skills .star/memory)
    for harness in ${SELECTED_HARNESSES[@]+"${SELECTED_HARNESSES[@]}"}; do
        read -ra harness_roots <<<"$(harness_dirs "${harness}")"
        SPARSE_PATHS+=("${harness_roots[@]}")
    done
    git -C "${SOURCE_DIR}" sparse-checkout set "${SPARSE_PATHS[@]}"
fi

if [[ "${ADOPT}" == false ]]; then
    if [[ -n "${SKILL_NAME}" ]]; then
        # Both .agents/skills/<skill> and .codex/skills/<skill> come along
        # whichever harnesses are selected: .agents/skills holds the stored copy
        # of every shared file the other trees link to, and .codex/skills holds
        # Codex's per-skill manifests that .agents/skills links to. SYNC_PATHS
        # above is what gets copied out, so .codex/skills is still written to
        # the project only when codex is selected.
        SPARSE_PATHS=()
        for path in "${SYNC_PATHS[@]}"; do
            # Cone-mode checkout takes directories; sync still copies only named files.
            case "${path}" in *.sh|*.md) path="${path%/*}" ;; esac
            SPARSE_PATHS+=("${path}")
        done
        git -C "${SOURCE_DIR}" sparse-checkout set "${SPARSE_PATHS[@]}" \
            ".agents/skills/${SKILL_NAME}" ".codex/skills/${SKILL_NAME}"
    else
        # Directory-only patterns keep sparse-checkout correct in both cone and
        # non-cone mode, so a single file in SYNC_PATHS arrives through its
        # directory — .cursor covers .cursor/rules/skill-roots.mdc. A whole harness
        # directory rather than its skill root, because the configs installed when
        # missing are read from here too. The tar below still copies only
        # SYNC_PATHS: execs brings execs/scpts/ along here, and none of it is
        # copied out. .agents is listed unconditionally because .agents/skills
        # is part of the shared skeleton synced on every run and holds the stored
        # copy of every skill file the harness trees link to. .codex/skills is
        # checked out unconditionally so links from .agents/skills to Codex's
        # per-skill manifests resolve, and is copied out only when codex is
        # selected.
        SPARSE_PATHS=(docs/mds/star-workflow execs .agents .codex/skills)
        for harness in ${SELECTED_HARNESSES[@]+"${SELECTED_HARNESSES[@]}"}; do
            read -ra harness_roots <<<"$(harness_dirs "${harness}")"
            SPARSE_PATHS+=("${harness_roots[@]}")
        done
        git -C "${SOURCE_DIR}" sparse-checkout set "${SPARSE_PATHS[@]}"
    fi

    SYNCED=()
    for path in "${SYNC_PATHS[@]}"; do
        if [[ -e "${SOURCE_DIR}/${path}" ]]; then
            SYNCED+=("${path}")
        elif is_optional_path "${path}"; then
            # Only a † skill has a Devin wrapper, so its absence is expected, not news.
            [[ "${path}" == .devin/skills/* ]] || \
            log "Skipping ${path}: not present in ref '${STAR_REF}'."
        else
            fail "Upstream ref is missing ${path}."
        fi
    done

    # -h stores what each symlink points at instead of the link itself, so a
    # file the trees share arrives in the project as a real file. Under -h, GNU
    # tar stores the second path it meets to one file as a hard link to the
    # first — .codex/skills/*/agents/openai.yaml to its .agents twin — and
    # extracting that calls link(2), which some filesystems refuse with EPERM.
    # --hard-dereference makes it a full copy instead. GNU tar only: bsdtar
    # rejects the option and already stores full copies. Shared by build_preview
    # and the extract step below.
    TAR_CREATE_ARGS=(-ch)
    if tar --help 2>/dev/null | grep -q -- --hard-dereference; then
        TAR_CREATE_ARGS+=(--hard-dereference)
    fi

    # A dereferenced scratch copy of the synced upstream paths, stamped with the
    # project's tier models from its .env the way the update leaves them. Comparing
    # against it rather than the raw checkout keeps a stamped project from reading
    # as changed. SOURCE_DIR itself stays unstamped: the extract copies its links.
    # Built lazily so clean non---diff runs skip the extra tar + configure pass.
    PREVIEW_DIR="${TEMP_DIR}/preview"
    PREVIEW_BUILT=false
    build_preview() {
        mkdir -p "${PREVIEW_DIR}"
        (cd "${SOURCE_DIR}" && tar "${TAR_CREATE_ARGS[@]}" -f - "${SYNCED[@]}") | (cd "${PREVIEW_DIR}" && tar -xf -) || \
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

        # Upstream files that an update would overwrite or add. -L so the walk
        # follows symlinks: a file identical across the harness trees is stored once
        # under .agents/skills and linked from the others, and a link is type l,
        # not type f — without it every shared file would go uncounted and an
        # update that changes one would preview as nothing to do.
        while IFS= read -r rel; do
            if [[ ! -e "${ROOT_DIR}/${rel}" && ! -L "${ROOT_DIR}/${rel}" ]]; then
                printf '  new      %s\n' "${rel}"
                added=$(( added + 1 ))
            elif ! cmp -s "${PREVIEW_DIR}/${rel}" "${ROOT_DIR}/${rel}"; then
                printf '  differs  %s\n' "${rel}"
                changed=$(( changed + 1 ))
            fi
        done < <(cd "${SOURCE_DIR}" && find -L "${SYNCED[@]}" -type f | sort -u)

        # Project-local files under the same paths; an update keeps them. -L here
        # too, so both sides count a file the same way — a project that is itself
        # a STAR checkout has the same links, and they are its files.
        while IFS= read -r rel; do
            if [[ ! -e "${SOURCE_DIR}/${rel}" ]]; then
                printf '  extra    %s (not in upstream ref; update keeps it)\n' "${rel}"
                kept=$(( kept + 1 ))
            fi
        done < <(cd "${ROOT_DIR}" && find -L "${SYNCED[@]}" -type f 2>/dev/null | sort -u)

        # Agent instructions: installed when missing, never overwritten.
        if [[ -z "${SKILL_NAME}" ]]; then
            for doc in "${INSTRUCTION_FILES[@]}"; do
                # These two lists are not the synced paths and were not filtered
                # with them, so each entry is checked against the selection here.
                path_selected "${doc}" || continue
                [[ -e "${SOURCE_DIR}/${doc}" ]] || continue
                if [[ ! -e "${ROOT_DIR}/${doc}" && ! -L "${ROOT_DIR}/${doc}" ]]; then
                    printf '  new      %s (agent instructions)\n' "${doc}"
                    added=$(( added + 1 ))
                elif ! cmp -s "${SOURCE_DIR}/${doc}" "${ROOT_DIR}/${doc}"; then
                    if [[ "${FORCE}" == true ]]; then
                        printf '  differs  %s (agent instructions; --force overwrites it)\n' "${doc}"
                        changed=$(( changed + 1 ))
                    else
                        printf '  yours    %s (differs from upstream; update never overwrites it)\n' "${doc}"
                    fi
                fi
            done
            if [[ "${FORCE}" == false ]]; then
                note_instruction_pair_drift
            fi
        fi

        # Hook registration configs: installed when missing, never overwritten.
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
            # Only the flag: a selection from STAR_HARNESSES is already in the plain command.
            [[ -z "${HARNESSES_ARG}" ]] || hint="${hint} --harnesses ${HARNESSES_ARG}"
            [[ "${FORCE}" == false ]] || hint="${hint} --force"
            [[ "${PRUNE_RETIRED}" == false ]] || hint="${hint} --prune-retired"
            log "${changed} differ, ${added} new upstream, ${kept} extra local."
            log "'differs' is direction-blind: it includes files you edited yourself."
            log "Run '${hint}' to apply the upstream versions."
            # 2, not 1: fail() uses 1 for every hard error, so a caller could not
            # distinguish "an update is available" from "the check broke".
            exit 2
        fi
        log "Everything STAR manages matches upstream ref '${STAR_REF}'. Nothing to update."
        exit 0
    fi

    # The extract below overwrites in place and cannot be rolled back. Git is the
    # only safety net, so refuse to run when it would not hold: uncommitted edits
    # under a synced path would be destroyed with no copy anywhere.
    if git -C "${ROOT_DIR}" rev-parse --git-dir >/dev/null 2>&1; then
        # --force also overwrites the agent instructions and the hook registration
        # configs, so they belong in what gets reported as about to be lost.
        DIRTY_PATHS=("${SYNCED[@]}")
        if [[ "${FORCE}" == true && -z "${SKILL_NAME}" ]]; then
            filter_paths "${INSTRUCTION_FILES[@]}" "${INSTALL_CONFIGS[@]}"
            DIRTY_PATHS+=(${FILTERED[@]+"${FILTERED[@]}"})
        fi
        # Only what the extract would actually destroy: a path upstream has, whose
        # content differs from what the update leaves. An untracked file of the
        # project's own is never written, and an uncommitted tier stamp is put back
        # by configure.sh, so neither stops the update.
        DIRTY=""
        while IFS= read -r -d '' entry; do
            dirty_status="${entry:0:2}"; dirty_path="${entry:3}"
            # A rename or copy carries its source path as the next field.
            case "${dirty_status}" in R*|C*) IFS= read -r -d '' _ || true ;; esac
            [[ -e "${SOURCE_DIR}/${dirty_path}" || -L "${SOURCE_DIR}/${dirty_path}" ]] || continue
            if [[ -f "${ROOT_DIR}/${dirty_path}" ]]; then
                ensure_preview
                cmp -s "${PREVIEW_DIR}/${dirty_path}" "${ROOT_DIR}/${dirty_path}" && continue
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

    # Everything but this script is extracted in place. This script is not: bash
    # reads a running script from the file as it goes, by byte offset, so
    # extracting over it would leave the shell resuming inside whatever the new
    # bytes put at that offset. Copy-then-rename instead — the rename swaps the
    # directory entry while the running copy keeps the file it was started from.
    # Replace this script first and re-exec it once (guarded by
    # STAR_UPDATE_REEXEC=1) so any newly added upstream paths take effect in the
    # same run without extracting twice.
    TAR_PATHS=()
    SELF_SYNCED=false
    for path in "${SYNCED[@]}"; do
        if [[ "${path}" == "${SELF_PATH}" ]]; then
            SELF_SYNCED=true
        elif [[ "${path}" == ".agents/plugins/marketplace.json" ]]; then
            # tar -h intentionally dereferences shared skill links, but this
            # link must remain the one narrow .agents discovery entry.
            continue
        else
            TAR_PATHS+=("${path}")
        fi
    done

    SELF_REPLACED=false
    if [[ "${SELF_SYNCED}" == true ]] && \
       ! cmp -s "${SOURCE_DIR}/${SELF_PATH}" "${ROOT_DIR}/${SELF_PATH}"; then
        cp -p "${SOURCE_DIR}/${SELF_PATH}" "${ROOT_DIR}/${SELF_PATH}.new"
        mv -f "${ROOT_DIR}/${SELF_PATH}.new" "${ROOT_DIR}/${SELF_PATH}"
        SELF_REPLACED=true
        if [[ "${STAR_UPDATE_REEXEC:-0}" != "1" ]]; then
            log "${SELF_PATH} updated from upstream; re-running once with the new updater."
            rm -rf -- "${TEMP_DIR}"
            trap - EXIT
            exec env STAR_UPDATE_REEXEC=1 bash "${ROOT_DIR}/${SELF_PATH}" ${ORIG_ARGS[@]+"${ORIG_ARGS[@]}"}
        fi
    fi

    if [[ -z "${SKILL_NAME}" ]]; then
        if is_selected codex && source_tree_differs ".codex/hooks"; then
            CODEX_HOOKS_CHANGED=true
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
            if source_tree_differs ".dsh/hooks" ".dsh/hooks.json" ".dsh/cordis.patch.yml"; then
                DSH_HOOKS_CHANGED=true
            fi
            if source_tree_differs ".dsh/commands"; then
                DSH_COMMANDS_CHANGED=true
            fi
        fi
    fi

    if (( ${#TAR_PATHS[@]} > 0 )); then
        # Uses TAR_CREATE_ARGS prepared above (-ch, plus --hard-dereference on GNU tar).
        tar -C "${SOURCE_DIR}" "${TAR_CREATE_ARGS[@]}" -f "${ARCHIVE_FILE}" "${TAR_PATHS[@]}"
        tar -C "${ROOT_DIR}" -xf "${ARCHIVE_FILE}"
    fi

    if [[ -z "${SKILL_NAME}" ]] && is_selected codex; then
        link_codex_marketplace
    fi

    if [[ -z "${SKILL_NAME}" ]]; then
        for doc in "${INSTRUCTION_FILES[@]}"; do
            path_selected "${doc}" || continue
            [[ -e "${SOURCE_DIR}/${doc}" ]] || continue
            if [[ ! -e "${ROOT_DIR}/${doc}" && ! -L "${ROOT_DIR}/${doc}" ]]; then
                mkdir -p "$(dirname -- "${ROOT_DIR}/${doc}")"
                cp -p "${SOURCE_DIR}/${doc}" "${ROOT_DIR}/${doc}"
                log "Installed ${doc} (agent instructions)"
            elif [[ "${FORCE}" == true ]]; then
                cp -p "${SOURCE_DIR}/${doc}" "${ROOT_DIR}/${doc}"
                log "Overwrote ${doc} (agent instructions; --force), including any changes you made to it."
            elif ! cmp -s "${SOURCE_DIR}/${doc}" "${ROOT_DIR}/${doc}"; then
                log "NOTE: ${doc} was kept and differs from upstream; review upstream ${doc} for new STAR instructions (or pass --force to overwrite)."
            fi
        done
        note_instruction_pair_drift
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
            elif [[ "${FORCE}" == true ]]; then
                if [[ "${cfg}" == ".codex/hooks.json" ]] && ! cmp -s "${SOURCE_DIR}/${cfg}" "${ROOT_DIR}/${cfg}"; then
                    CODEX_HOOKS_CHANGED=true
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
                    rm -rf -- "${ROOT_DIR}/${rel}"
                    log "Removed retired STAR path: ${rel}"
                done
            else
                log "NOTE: retired STAR artifacts are present and were left untouched: ${FOUND_RETIRED[*]}."
                log "      Remove them manually or re-run with 'bash execs/update.sh --prune-retired'."
            fi
        fi
    fi

    # After the extract, not before: an update replaces the manifests with the
    # upstream copies, which carry the shipped value, so a stamp made earlier
    # would be undone by the very run that made it.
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
        printf '  added   %s -> %s\n' "${rel}" "../../.codex/plugins/marketplace.json"
        installed=$(( installed + 1 ))
        return 0
    fi
    mkdir -p "$(dirname -- "${dst}")"
    cp -p "${src}" "${dst}"
    printf '  added   %s\n' "${rel}"
    installed=$(( installed + 1 ))
    case "${rel}" in
        .codex/hooks/*|.codex/hooks.json) CODEX_HOOKS_CHANGED=true ;;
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
    # -L for the same reason as the diff walks above: the shared skill files are
    # links to the one copy under .agents/skills, and this walk has to list them
    # to install them. The cp in install_file follows the link and writes a real
    # file, so what lands in the project is self-contained.
    while IFS= read -r rel; do
        install_file "${rel}"
    done < <(cd "${SOURCE_DIR}" && find -L "${tree}" -type f | sort)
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

# The project may have no .env yet — the last line below is what tells the user to
# make one — in which case this reads no key and stamps nothing. Only STAR's own
# configure.sh runs: a project's pre-existing execs/configure.sh was kept above,
# and adopt modifies nothing that was already there.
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
    log "      An update keeps yours too — it installs AGENTS.md only when missing; --force replaces it."
fi
if path_selected ".cursor/rules/agent-instructions.mdc" && \
   [[ -e "${ROOT_DIR}/.cursor/rules/agent-instructions.mdc" && -e "${SOURCE_DIR}/.cursor/rules/agent-instructions.mdc" ]] && \
   ! cmp -s "${SOURCE_DIR}/.cursor/rules/agent-instructions.mdc" "${ROOT_DIR}/.cursor/rules/agent-instructions.mdc"; then
    log "NOTE: your .cursor/rules/agent-instructions.mdc was kept and differs from upstream."
    log "      Compare against upstream .cursor/rules/agent-instructions.mdc and merge what you want."
fi
note_instruction_pair_drift
if [[ -e "${ROOT_DIR}/.gitignore" ]]; then
    # Checked per entry, and tolerant of the glob forms (datas/*, wkdrs/**)
    # that a carve-out rule needs: one combined grep would let a .gitignore
    # naming only datas/ silence the warning about inits/ and wkdrs/ too.
    unignored=()
    grep -qE '^/?(\*\*/)?\.env[[:space:]]*$' "${ROOT_DIR}/.gitignore" 2>/dev/null || \
        unignored+=(".env")
    gitignore_trees=(datas inits wkdrs .star/memory/local)
    if is_selected pi; then
        gitignore_trees+=(.pi/npm .pi/git .pi/sessions)
    fi
    for tree in "${gitignore_trees[@]}"; do
        tree_re="${tree//./\\.}"
        grep -qE "^/?${tree_re}(/|/\*|/\*\*)?[[:space:]]*$" "${ROOT_DIR}/.gitignore" 2>/dev/null || \
            unignored+=("${tree}/")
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
