#!/usr/bin/env bash
# STAR upstream consistency check.
#
# Guards the invariants the seven per-tool skill trees (.agents/.claude/.cursor/
# .dsh/.kimi-code/.pi/.qwen) and the shared docs are supposed to keep. Six of the
# trees are generated from .agents/skills by port.sh, which proves byte equality;
# this script holds the invariants port.sh does not — hooks, registrations, docs
# and cross-file contracts. Run from anywhere inside the repo: bash .github/scripts/check_consistency.sh
# Exits non-zero if any check fails. Upstream-maintainer tooling only — this
# directory is not synced to downstream projects by execs/update.sh.
set -uo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
cd "${ROOT_DIR}"
source "${ROOT_DIR}/.agents/scripts/json.sh"
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/star-consistency.XXXXXX")"
trap 'rm -rf -- "${TMP_DIR}"' EXIT

SKILL_ROOTS=(.agents/skills .claude/skills .cursor/skills .dsh/skills .kimi-code/skills .pi/skills .qwen/skills)
FAILURES=0

fail() { printf 'FAIL  %s\n' "$*"; FAILURES=$(( FAILURES + 1 )); }
note() { printf 'ok    %s\n' "$*"; }
section() { printf '\n== %s ==\n' "$*"; }

list_skills() { # $1 = skill root
    find "$1" -mindepth 1 -maxdepth 1 -type d | sed 's|.*/||' | sort
}

# grep over one or more trees, options first, then a lone --, then the roots:
#   mdgrep -n -E "${pattern}" -- .claude/skills .cursor/skills
# The walk is find -L rather than grep's own recursion, because a file a tree
# words the same as .agents is a symlink into it, and the two disagree about
# those: find -L reads them, BSD grep skips them under -r and -R alike, GNU grep
# under -r. A scan that had quietly stopped reading 397 files would still print
# ok. Markdown only, which is what every caller wanted; find runs no grep at all
# when nothing matches, so an empty tree returns empty rather than reading stdin.
mdgrep() {
    local opts=()
    while [[ $# -gt 0 && "$1" != "--" ]]; do opts+=("$1"); shift; done
    shift
    find -L "$@" -type f -name '*.md' -exec grep "${opts[@]}" {} +
}

frontmatter_has_line() { # $1 = file, $2 = exact line expected inside the leading --- block
    awk -v want="$2" 'NR == 1 { next } /^---[ \t]*$/ { exit } $0 == want { found = 1; exit } END { exit !found }' "$1"
}

# Devin's `triggers` list defaults to [user, model]; a skill is user-only when the
# list is written and names user and not model.
devin_user_only() { # $1 = SKILL.md
    [[ -f "$1" ]] && frontmatter_has_line "$1" "triggers:" && \
        frontmatter_has_line "$1" "  - user" && ! frontmatter_has_line "$1" "  - model"
}

# 1. The seven roots carry the same, non-empty set of skill directories.
section "Skill directory sets"
SKILLS="$(list_skills "${SKILL_ROOTS[0]}")"
if [[ -z "${SKILLS}" ]]; then
    fail "${SKILL_ROOTS[0]} contains no skill directories"
else
    for root in "${SKILL_ROOTS[@]:1}"; do
        if [[ "$(list_skills "${root}")" != "${SKILLS}" ]]; then
            fail "${root} skill set differs from ${SKILL_ROOTS[0]}:"
            diff <(printf '%s\n' "${SKILLS}") <(list_skills "${root}") | sed 's/^/      /'
        fi
    done
    note "$(printf '%s\n' "${SKILLS}" | wc -l | tr -d ' ') skills, same set in all ${#SKILL_ROOTS[@]} roots"
fi

# 2. Frontmatter name matches the directory name in every tree.
section "Frontmatter name = directory name"
name_errors=0
for root in "${SKILL_ROOTS[@]}"; do
    while IFS= read -r skill; do
        manifest="${root}/${skill}/SKILL.md"
        if [[ ! -f "${manifest}" ]]; then
            fail "${manifest} is missing"
            name_errors=1
            continue
        fi
        if ! frontmatter_has_line "${manifest}" "name: ${skill}"; then
            fail "${manifest}: frontmatter name does not match directory '${skill}'"
            name_errors=1
        fi
    done < <(printf '%s\n' "${SKILLS}")
done
(( name_errors == 0 )) && note "every SKILL.md name matches its directory"

# 3. Per-skill file inventory is identical across the seven trees, apart from the
#    Codex-only agents/ manifest directory.
section "File inventory parity (ignoring .agents agents/ manifests)"
parity_errors=0
while IFS= read -r skill; do
    baseline="$(cd "${SKILL_ROOTS[0]}/${skill}" && find -L . -type f ! -path './agents/*' | sort)"
    for root in "${SKILL_ROOTS[@]:1}"; do
        listing="$(cd "${root}/${skill}" && find -L . -type f | sort)"
        if [[ "${listing}" != "${baseline}" ]]; then
            fail "${root}/${skill} file set differs from ${SKILL_ROOTS[0]}/${skill}:"
            diff <(printf '%s\n' "${baseline}") <(printf '%s\n' "${listing}") | sed 's/^/      /'
            parity_errors=1
        fi
    done
done < <(printf '%s\n' "${SKILLS}")
(( parity_errors == 0 )) && note "file sets match across all ${#SKILL_ROOTS[@]} trees"

# 4. Slash-only guards: the conventions roster (§10) marks that set with †, and
#    the seven trees enforce it — Codex via its own .codex/skills manifests,
#    which .agents links to at the path Codex scans, the other six via
#    disable-model-invocation frontmatter. Devin loads the shared .agents/skills
#    manifests, so each † skill gets a user-only wrapper of the same name under
#    .devin/skills that shadows it, and no other skill may have one (it would
#    shadow a skill the agent may pick up). Checked both ways: a † whose
#    guard is missing runs unrequested on exactly the harness that forgot it,
#    and a guard carrying no † withholds a skill the roster says the agent may
#    pick up. Both failures are silent in use, which is what this check is for.
#    The conventions roster and the shared /star router are held to the trees:
#    each must list exactly the skills that exist — a † row for a skill that
#    does not is never iterated by the per-skill loop, so without this it passed
#    and was even counted.
section "Slash-only guards match the conventions roster"
guard_errors=0
CONVENTIONS="docs/mds/star-workflow/research-workflow-conventions.md"
# Rows are read from §10 only: §8's output table opens its rows with the same
# backticked skill names, and a file-wide scan drags those in.
roster_rows() { # $1 = conventions file, $2 = row regex -> matching §10 skill names, sorted
    awk '/^## /{k=/^## 10\./} k' "$1" | sed -nE "$2" | sort
}
DAGGER_ROW='s/^\| `(star-[a-z-]+)` † \|.*/\1/p'
ANY_ROW='s/^\| `(star-[a-z-]+)`( †)? \|.*/\1/p'
SLASH_ONLY="$(roster_rows "${CONVENTIONS}" "${DAGGER_ROW}")"
if [[ -z "${SLASH_ONLY}" ]]; then
    fail "${CONVENTIONS}: no skill marked † in the §10 roster; the slash-only set cannot be resolved"
    guard_errors=1
fi
ROSTER_ALL="$(roster_rows "${CONVENTIONS}" "${ANY_ROW}")"
if [[ "${ROSTER_ALL}" != "${SKILLS}" ]]; then
    fail "${CONVENTIONS}: the §10 roster does not list exactly the skills the ${#SKILL_ROOTS[@]} trees carry:"
    diff <(printf '%s\n' "${SKILLS}") <(printf '%s\n' "${ROSTER_ALL}") | sed 's/^/      /'
    guard_errors=1
fi
ROUTER=".agents/commands/star.md"
ROUTER_DAGGER='s/^\| `(star-[a-z-]+)` \| † \|.*/\1/p'
ROUTER_ANY='s/^\| `(star-[a-z-]+)` \|.*$/\1/p'
router_rows() { # $1 = router file, $2 = row regex -> matching skill names, sorted
    sed -nE "$2" "$1" | sort
}
if [[ ! -f "${ROUTER}" ]]; then
    fail "${ROUTER} is missing"
    guard_errors=1
else
    if [[ "$(router_rows "${ROUTER}" "${ROUTER_ANY}")" != "${ROSTER_ALL}" ]]; then
        fail "${ROUTER}: the shared /star router does not list exactly the convention roster"
        guard_errors=1
    fi
    if [[ "$(router_rows "${ROUTER}" "${ROUTER_DAGGER}")" != "${SLASH_ONLY}" ]]; then
        fail "${ROUTER}: the shared /star router's † set differs from the convention roster"
        guard_errors=1
    fi
fi
while IFS= read -r skill; do
    want_guarded=false
    grep -qxF "${skill}" <<< "${SLASH_ONLY}" && want_guarded=true

    manifest=".codex/skills/${skill}/agents/openai.yaml"
    if [[ ! -f "${manifest}" ]]; then
        fail "${manifest} is missing"
        guard_errors=1
    else
        policy="$(sed -nE 's/^[[:space:]]*allow_implicit_invocation:[[:space:]]*(true|false)[[:space:]]*$/\1/p' "${manifest}")"
        if [[ -z "${policy}" ]]; then
            fail "${manifest}: allow_implicit_invocation is absent or not literally true/false"
            guard_errors=1
        elif [[ "${want_guarded}" == true && "${policy}" != "false" ]]; then
            fail "${manifest}: ${skill} is slash-only in the roster but allows implicit invocation"
            guard_errors=1
        elif [[ "${want_guarded}" == false && "${policy}" != "true" ]]; then
            fail "${manifest}: ${skill} carries no † in the roster but forbids implicit invocation"
            guard_errors=1
        fi
    fi

    for root in .claude/skills .cursor/skills .dsh/skills .kimi-code/skills .pi/skills .qwen/skills; do
        has=false
        frontmatter_has_line "${root}/${skill}/SKILL.md" "disable-model-invocation: true" && has=true
        if [[ "${want_guarded}" != "${has}" ]]; then
            if [[ "${want_guarded}" == true ]]; then
                fail "${root}/${skill}/SKILL.md: slash-only in the roster but no 'disable-model-invocation: true'"
            else
                fail "${root}/${skill}/SKILL.md: carries 'disable-model-invocation: true' but no † in the roster"
            fi
            guard_errors=1
        fi
    done

    devin_wrapper=".devin/skills/${skill}/SKILL.md"
    if [[ "${want_guarded}" == true ]]; then
        if ! devin_user_only "${devin_wrapper}" || \
           ! frontmatter_has_line "${devin_wrapper}" "name: ${skill}" || \
           ! grep -qF "Read \`.agents/skills/${skill}/SKILL.md\`" "${devin_wrapper}"; then
            fail "${devin_wrapper}: slash-only in the roster but not a user-only wrapper reading .agents/skills/${skill}/SKILL.md"
            guard_errors=1
        fi
    elif [[ -e ".devin/skills/${skill}" ]]; then
        fail ".devin/skills/${skill} shadows a skill that carries no † in the roster"
        guard_errors=1
    fi
done < <(printf '%s\n' "${SKILLS}")
(( guard_errors == 0 )) && note "conventions and shared /star router list all $(printf '%s\n' "${SKILLS}" | wc -l | tr -d ' ') skills; $(printf '%s\n' "${SLASH_ONLY}" | wc -l | tr -d ' ') slash-only skills guarded identically in all ${#SKILL_ROOTS[@]} trees and by user-only Devin wrappers"

# 4a. The roster's second column, and the one part of the tier mechanism that is
#     static. Conventions §10.8 sends a run to the model named by the tier this
#     column carries, so a row that lost its tier quietly leaves that skill on
#     whichever model happened to be running. That failure prints nothing in
#     use: the run works, on the wrong model. It is checked here because nothing
#     else in this script reads this column.
#     The second half holds a producer/consumer pair. The .claude manifests that
#     fork in frontmatter are exactly the manifests `execs/configure.sh`
#     stamps a `model:` line into; add one to either side alone and it either
#     forks on the model it shipped with and never sees .env, or gets stamped
#     with a model nothing forks it on. There is deliberately no check that
#     `context: fork` implies the read tier — the read tier is strictly larger
#     than those two skills, since §10.8's mode exceptions run `aggregate`,
#     `watch` and `check` there from skills the roster tiers elsewhere, so
#     pinning the two together would assert an invariant the design does not hold.
section "Roster run tiers"
tier_errors=0
TIER_NAME='s/^\| `(star-[a-z-]+)`( †)? \| (plan|exec|read) \|.*/\1/p'
TIER_PAIR='s/^\| `(star-[a-z-]+)`( †)? \| (plan|exec|read) \|.*/\1 \3/p'
TIERED="$(roster_rows "${CONVENTIONS}" "${TIER_NAME}")"
if [[ "${TIERED}" != "${ROSTER_ALL}" ]]; then
    fail "${CONVENTIONS}: not every §10 roster row carries a tier in {plan, exec, read}:"
    diff <(printf '%s\n' "${ROSTER_ALL}") <(printf '%s\n' "${TIERED}") | sed 's/^/      /'
    tier_errors=1
fi
TIERS_EN="$(roster_rows "${CONVENTIONS}" "${TIER_PAIR}")"
FORKED_MANIFESTS="$(grep -l '^context: fork' .claude/skills/*/SKILL.md 2>/dev/null | sort)"
STAMPED_MANIFESTS="$(grep -oE '\.claude/skills/[a-z-]+/SKILL[A-Za-z_]*\.md' execs/configure.sh | sort -u)"
if [[ "${FORKED_MANIFESTS}" != "${STAMPED_MANIFESTS}" ]]; then
    fail "the .claude manifests carrying 'context: fork' are not the ones execs/configure.sh names for its stamp:"
    diff <(printf '%s\n' "${FORKED_MANIFESTS}") <(printf '%s\n' "${STAMPED_MANIFESTS}") | sed 's/^/      /'
    tier_errors=1
fi
(( tier_errors == 0 )) && note "all $(printf '%s\n' "${TIERS_EN}" | wc -l | tr -d ' ') §10 rows carry a tier, and the $(printf '%s\n' "${FORKED_MANIFESTS}" | wc -l | tr -d ' ') forked manifests are the ones execs/configure.sh stamps"

# 4b. Codex, Kimi, DSH, Antigravity and Devin need harness-owned packages for the generic router.
#     Codex alone exposes one marketplace file through .agents; Antigravity registers
#     its wrappers in .agents/skills.json; the others stay inside their harness trees.
section "Harness-owned STAR router packages"
plugin_errors=0
MARKETPLACE=".codex/plugins/marketplace.json"
PLUGIN_ROOT=".codex/plugins/star"
DISCOVERY=".agents/plugins/marketplace.json"
if [[ ! -L "${DISCOVERY}" ]]; then
    fail "${DISCOVERY} is not a file symlink"
    plugin_errors=1
elif [[ "$(readlink "${DISCOVERY}")" != "../../.codex/plugins/marketplace.json" ]]; then
    fail "${DISCOVERY} does not point to ../../.codex/plugins/marketplace.json"
    plugin_errors=1
elif ! cmp -s "${DISCOVERY}" "${MARKETPLACE}"; then
    fail "${DISCOVERY} does not resolve to ${MARKETPLACE}"
    plugin_errors=1
fi
if ! cat "${MARKETPLACE}" "${PLUGIN_ROOT}/.codex-plugin/plugin.json" | star_json_awk 'END { r=stream(input); m=get(r,0); p=get(r,1); plugins=get(m,"plugins"); x=get(plugins,0); src=get(x,"source"); if(size(r)!=2 || field(m,"name")!="star" || size(plugins)!=1 || field(x,"name")!="star" || size(src)!=2 || field(src,"source")!="local" || field(src,"path")!="./.codex/plugins/star" || field(p,"name")!="star" || field(p,"skills")!="./skills/") exit 1 }' >/dev/null; then
    fail "Codex STAR plugin or marketplace metadata is invalid"
    plugin_errors=1
fi
if [[ ! -f "${PLUGIN_ROOT}/skills/star/SKILL.md" ]] || \
   ! frontmatter_has_line "${PLUGIN_ROOT}/skills/star/SKILL.md" "name: star" || \
   ! grep -qF 'Read `.agents/commands/star.md`' "${PLUGIN_ROOT}/skills/star/SKILL.md" || \
   ! grep -qF 'allow_implicit_invocation: false' "${PLUGIN_ROOT}/skills/star/agents/openai.yaml"; then
    fail "${PLUGIN_ROOT}/skills/star is not the explicit-only wrapper around the shared router"
    plugin_errors=1
fi
KIMI_MARKETPLACE=".kimi-code/plugins/marketplace.json"
KIMI_PLUGIN_ROOT=".kimi-code/plugins/star"
if ! cat "${KIMI_MARKETPLACE}" "${KIMI_PLUGIN_ROOT}/.kimi-plugin/plugin.json" | star_json_awk 'END {r=stream(input); m=get(r,0); p=get(r,1); plugins=get(m,"plugins"); x=get(plugins,0); if(size(r)!=2 || type(get(m,"version"))!="string" || field(m,"version")!="2" || size(plugins)!=1 || field(x,"id")!="star" || field(x,"source")!="./.kimi-code/plugins/star" || field(p,"name")!="star" || field(p,"skills")!="./skills/") exit 1 }' >/dev/null; then
    fail "Kimi STAR plugin or marketplace metadata is invalid"
    plugin_errors=1
fi
if [[ ! -f "${KIMI_PLUGIN_ROOT}/skills/star/SKILL.md" ]] || \
   ! frontmatter_has_line "${KIMI_PLUGIN_ROOT}/skills/star/SKILL.md" "name: star" || \
   ! frontmatter_has_line "${KIMI_PLUGIN_ROOT}/skills/star/SKILL.md" "disableModelInvocation: true" || \
   ! grep -qF 'Read `.agents/commands/star.md`' "${KIMI_PLUGIN_ROOT}/skills/star/SKILL.md"; then
    fail "${KIMI_PLUGIN_ROOT}/skills/star is not the explicit-only wrapper around the shared router"
    plugin_errors=1
fi
for skill_file in \
    "${PLUGIN_ROOT}/skills/star/SKILL.md" \
    "${KIMI_PLUGIN_ROOT}/skills/star/SKILL.md"; do
    if ! grep -qF 'STAR_LANG=zh' "${skill_file}" || \
       ! grep -qF 'conventions §7.6' "${skill_file}" || \
       grep -qF 'star.zh-CN.md' "${skill_file}"; then
        fail "${skill_file} must apply conventions §7.6 reply language directly without referencing star.zh-CN.md"
        plugin_errors=1
    fi
done

# The star-auto entry point rides the same two packages: an explicit-only skill
# per host, wrapping the shared .agents/commands/star-auto.md procedure.
if [[ ! -f "${PLUGIN_ROOT}/skills/star-auto/SKILL.md" ]] || \
   ! frontmatter_has_line "${PLUGIN_ROOT}/skills/star-auto/SKILL.md" "name: star-auto" || \
   ! grep -qF 'Read `.agents/commands/star-auto.md`' "${PLUGIN_ROOT}/skills/star-auto/SKILL.md" || \
   ! grep -qF 'allow_implicit_invocation: false' "${PLUGIN_ROOT}/skills/star-auto/agents/openai.yaml"; then
    fail "${PLUGIN_ROOT}/skills/star-auto is not the explicit-only wrapper around the shared auto procedure"
    plugin_errors=1
fi
if [[ ! -f "${KIMI_PLUGIN_ROOT}/skills/star-auto/SKILL.md" ]] || \
   ! frontmatter_has_line "${KIMI_PLUGIN_ROOT}/skills/star-auto/SKILL.md" "name: star-auto" || \
   ! frontmatter_has_line "${KIMI_PLUGIN_ROOT}/skills/star-auto/SKILL.md" "disableModelInvocation: true" || \
   ! grep -qF 'Read `.agents/commands/star-auto.md`' "${KIMI_PLUGIN_ROOT}/skills/star-auto/SKILL.md"; then
    fail "${KIMI_PLUGIN_ROOT}/skills/star-auto is not the explicit-only wrapper around the shared auto procedure"
    plugin_errors=1
fi

DSH_PLUGIN_ROOT=".dsh/commands/star"
if ! star_json_eval 'if(field(r,"name")!="star" || field(r,"main")!="lib/index.js" || val(at(r,"dsh.bundle.patch"))!="./cordis.patch.yml") exit 1' < "${DSH_PLUGIN_ROOT}/package.json" >/dev/null; then
    fail "DSH STAR package metadata is invalid"
    plugin_errors=1
fi
if ! grep -qF -- '- id: star' "${DSH_PLUGIN_ROOT}/cordis.patch.yml" || \
   ! grep -qF "name: 'star'" "${DSH_PLUGIN_ROOT}/cordis.patch.yml" || \
   ! grep -qF 'const name = "star";' "${DSH_PLUGIN_ROOT}/lib/index.js" || \
   ! grep -qF 'const inject = ["commands"];' "${DSH_PLUGIN_ROOT}/lib/index.js" || \
   ! grep -qF 'ctx.commands.register({' "${DSH_PLUGIN_ROOT}/lib/index.js" || \
   ! grep -qF 'agent.followup({' "${DSH_PLUGIN_ROOT}/lib/index.js" || \
   ! grep -qF 'Read `.agents/commands/star.md`' "${DSH_PLUGIN_ROOT}/lib/index.js" || \
   ! grep -qF 'export { apply, inject, name };' "${DSH_PLUGIN_ROOT}/lib/index.js"; then
    fail "${DSH_PLUGIN_ROOT} is not an injected /star command forwarding to the shared router"
    plugin_errors=1
fi
if ! grep -qF 'name: "star-auto",' "${DSH_PLUGIN_ROOT}/lib/index.js" || \
   ! grep -qF 'Read `.agents/commands/star-auto.md`' "${DSH_PLUGIN_ROOT}/lib/index.js"; then
    fail "${DSH_PLUGIN_ROOT} does not also register /star-auto forwarding to the shared auto procedure"
    plugin_errors=1
fi
# Antigravity reads skills only from .agents/skills and the folders
# .agents/skills.json lists, so its two wrappers sit in its own tree and that file
# registers them. Both carry disable-model-invocation: true so only the typed
# command loads them.
AGY_SKILL_ROOT=".agy/skills"
if ! star_json_eval 'e=get(r,"entries"); ok=0; for(i=0;i<size(e);i++) if(field(get(e,i),"path")==".agy/skills") ok=1; if(!ok) exit 1' < .agents/skills.json >/dev/null; then
    fail ".agents/skills.json does not register ${AGY_SKILL_ROOT}"
    plugin_errors=1
fi
if ! grep -Fxq '    ".agents/skills.json"' execs/update.sh; then
    fail "execs/update.sh must install .agents/skills.json"
    plugin_errors=1
fi
for agy_command in star star-auto; do
    agy_file="${AGY_SKILL_ROOT}/${agy_command}/SKILL.md"
    if [[ ! -f "${agy_file}" ]] || \
       ! frontmatter_has_line "${agy_file}" "name: ${agy_command}" || \
       ! frontmatter_has_line "${agy_file}" "disable-model-invocation: true" || \
       ! grep -qF "Do not use unless the user typed /${agy_command}" "${agy_file}" || \
       ! grep -qF "Read \`.agents/commands/${agy_command}.md\`" "${agy_file}"; then
        fail "${agy_file} is not the explicit-only wrapper around .agents/commands/${agy_command}.md"
        plugin_errors=1
    fi
done
if ! grep -qF 'STAR_LANG=zh' "${AGY_SKILL_ROOT}/star/SKILL.md" || \
   ! grep -qF 'conventions §7.6' "${AGY_SKILL_ROOT}/star/SKILL.md" || \
   grep -qF 'star.zh-CN.md' "${AGY_SKILL_ROOT}/star/SKILL.md"; then
    fail "${AGY_SKILL_ROOT}/star/SKILL.md must apply conventions §7.6 reply language directly without referencing star.zh-CN.md"
    plugin_errors=1
fi
# Devin reads .agents/skills natively too, so its tree is the same two wrappers
# under .devin/skills — no registration file at all: skills there are slash
# commands, and `triggers: [user]` keeps each one explicit-only.
DEVIN_SKILL_ROOT=".devin/skills"
for devin_command in star star-auto; do
    devin_file="${DEVIN_SKILL_ROOT}/${devin_command}/SKILL.md"
    if ! devin_user_only "${devin_file}" || \
       ! frontmatter_has_line "${devin_file}" "name: ${devin_command}" || \
       ! grep -qF "Do not use unless the user typed /${devin_command}" "${devin_file}" || \
       ! grep -qF "Read \`.agents/commands/${devin_command}.md\`" "${devin_file}"; then
        fail "${devin_file} is not the explicit-only wrapper around .agents/commands/${devin_command}.md"
        plugin_errors=1
    fi
done
if ! grep -qF 'STAR_LANG=zh' "${DEVIN_SKILL_ROOT}/star/SKILL.md" || \
   ! grep -qF 'conventions §7.6' "${DEVIN_SKILL_ROOT}/star/SKILL.md" || \
   grep -qF 'star.zh-CN.md' "${DEVIN_SKILL_ROOT}/star/SKILL.md"; then
    fail "${DEVIN_SKILL_ROOT}/star/SKILL.md must apply conventions §7.6 reply language directly without referencing star.zh-CN.md"
    plugin_errors=1
fi
# The rest of Devin's tree that is not a hook: the rule naming its skill root, and
# the config that keeps the claude, codex and cursor imports from loading those
# trees' skills, hooks and rules beside .devin's. update.sh must ship both.
if [[ ! -f .devin/rules/skill-roots.md ]] || ! frontmatter_has_line .devin/rules/skill-roots.md "trigger: always_on"; then
    fail ".devin/rules/skill-roots.md is missing or not always_on"
    plugin_errors=1
fi
if ! star_json_eval 'x=get(r,"read_config_from"); if(field(x,"claude")!="false" || field(x,"codex")!="false" || field(x,"cursor")!="false") exit 1' < .devin/config.json >/dev/null; then
    fail ".devin/config.json does not turn off Devin's claude, codex and cursor imports"
    plugin_errors=1
fi
if [[ "$(grep -Fxc '        ".devin/rules"' execs/update.sh)" -ne 2 ]] || \
   ! grep -Fxq '    ".devin/config.json"' execs/update.sh; then
    fail "execs/update.sh must carry .devin/rules in both adopt and full-update paths and install .devin/config.json"
    plugin_errors=1
fi
for router_tree in ".codex/plugins" ".dsh/commands" ".kimi-code/plugins" "${AGY_SKILL_ROOT}" "${DEVIN_SKILL_ROOT}"; do
    if [[ "$(grep -Fxc "        \"${router_tree}\"" execs/update.sh)" -ne 2 ]]; then
        fail "execs/update.sh must carry ${router_tree} in both adopt and full-update paths"
        plugin_errors=1
    fi
done
for optional_tree in ".dsh/commands" ".kimi-code/plugins" "${AGY_SKILL_ROOT}" "${DEVIN_SKILL_ROOT}"; do
    if ! grep -qF "\"${optional_tree}\")" execs/update.sh; then
        fail "execs/update.sh does not allow an older ref to omit ${optional_tree}"
        plugin_errors=1
    fi
done
if ! grep -qF 'if is_optional_path "${tree}"; then' execs/update.sh; then
    fail "execs/update.sh --adopt does not skip router packages absent from an older ref"
    plugin_errors=1
fi
for readme in README.md README.zh-CN.md; do
    for command in \
        'codex plugin marketplace add .' \
        'codex plugin add star@star' \
        '/plugins install ./.kimi-code/plugins/star' \
        '/reload' \
        'dsh plugin --profile YOUR_PROFILE add ./.dsh/commands/star' \
        'dsh --profile YOUR_PROFILE --dump-config'; do
        if ! grep -qF "${command}" "${readme}"; then
            fail "${readme} omits router setup step: ${command}"
            plugin_errors=1
        fi
    done
    for shared_topic in \
        'STAR_LANG' \
        'STAR_HARNESSES' \
        'INVOLVE=low' \
        '.star/memory/' \
        'bash execs/update.sh --diff' \
        'bash execs/update.sh TAG_OR_BRANCH' \
        'bash execs/update.sh --harnesses claude' \
        'bash execs/update.sh --skill star-flow-status' \
        '--adopt' \
        '--force'; do
        if ! grep -qF -- "${shared_topic}" "${readme}"; then
            fail "${readme} omits shared setup or update topic: ${shared_topic}"
            plugin_errors=1
        fi
    done
done
(( plugin_errors == 0 )) && note "Codex, Kimi, DSH, Antigravity and Devin router packages all delegate to the shared /star roster"

# 5. Bilingual twins: every reference and asset .md has its _zh.md counterpart
# and vice versa, because a Chinese run writes its documents from the _zh
# templates. SKILL.md is English only, in the skill trees and in the router
# plugins alike, so a SKILL_zh.md anywhere fails. Deliberately English-only
# files are exempt too: UPSTREAM.md is always English, so star-code-architect's
# upstream_template.md has no _zh version.
section "Bilingual twins in skill trees"
twin_errors=0
while IFS= read -r f; do
    if [[ "${f}" == */star-code-architect/assets/upstream_template.md || "${f}" == */SKILL.md ]]; then
        continue
    fi
    if [[ "${f}" == *_zh.md ]]; then
        [[ -f "${f%_zh.md}.md" ]] || { fail "${f} has no English counterpart"; twin_errors=1; }
    else
        [[ -f "${f%.md}_zh.md" ]] || { fail "${f} has no _zh.md counterpart"; twin_errors=1; }
    fi
done < <(find -L "${SKILL_ROOTS[@]}" -type f -name '*.md')
while IFS= read -r f; do
    fail "${f}: SKILL.md has no Chinese edition; a Chinese run reads SKILL.md and replies in Chinese"
    twin_errors=1
done < <(find -L "${SKILL_ROOTS[@]}" .agy/skills .codex/skills .codex/plugins .devin/skills .kimi-code/plugins -name SKILL_zh.md | sort)
(( twin_errors == 0 )) && note "every reference and asset .md file has its bilingual twin; no tree or plugin carries a SKILL_zh.md"

# 6. Every SKILL.md defers to the shared conventions document.
section "Shared-conventions reference"
conv_errors=0
for root in "${SKILL_ROOTS[@]}"; do
    while IFS= read -r skill; do
        grep -q 'research-workflow-conventions\.md' "${root}/${skill}/SKILL.md" || {
            fail "${root}/${skill}/SKILL.md does not reference research-workflow-conventions.md"
            conv_errors=1
        }
    done < <(printf '%s\n' "${SKILLS}")
done

# Shared policy names capabilities; concrete hosts and their APIs live in §13
# (harness adapters), the one section of the conventions allowed to name them.
if awk '/^## 13\. /{exit} {print}' "${CONVENTIONS}" | grep -niE 'antigravity|claude|codex|cursor|devin|kimi|qwen|(^|[^[:alnum:]_])(agy|pi|dsh)([^[:alnum:]_]|$)|spawn_agent|invoke_subagent|run_subagent|reasoning_effort|AgentSwarm|SessionStart|default_effort'; then
    fail "${CONVENTIONS}: harness-specific wording belongs in §13 (harness adapters)"
    conv_errors=1
fi
if ! awk '/^## 13\. /{f=1;next} f&&NF{print;exit}' "${CONVENTIONS}" | grep -Fq 'This is the one section of this file that names a harness'; then
    fail "${CONVENTIONS}: §13 (harness adapters) no longer opens by claiming the harness names"
    conv_errors=1
fi

human_writing_errors=0
HUMAN_WRITING_SKILLS=(star-idea-storm star-plan-coach star-refs-reviewer star-expt-digest star-metd-summarize star-code-release)
for root in "${SKILL_ROOTS[@]}"; do
    for skill in "${HUMAN_WRITING_SKILLS[@]}"; do
        grep -qi 'human-writing contract' "${root}/${skill}/SKILL.md" || {
            fail "${root}/${skill}/SKILL.md does not cite the human-writing contract (conventions §7)"
            human_writing_errors=1
        }
    done
done
(( conv_errors == 0 && human_writing_errors == 0 )) && note "every SKILL.md references the conventions document"

# 7. Invocation tokens are tree-appropriate: none at all in .agents, which is
#    the root every agent following the AGENTS.md convention reads and so spells
#    no one tool's prefix; /star-* in .claude, .cursor, .pi and .qwen,
#    /skill:star-* in .dsh and .kimi-code.
#    .pi reaches /star-* the long way round: Pi has no per-skill slash command of
#    that shape, so .pi/prompts/ supplies one per skill and .pi/settings.json
#    turns off the /skill: commands that would otherwise duplicate them.
section "Invocation-token hygiene"
token_errors=0
# find -L for the reason mdgrep gives, spelled out here because this scan and the
# two below it read every file in a tree and not only its Markdown.
check_absent() { # $1 = tree, $2 = literal token
    local hits
    # A skill's agents/ directory is Codex's — .agents/skills links there for the
    # manifests, which .codex/skills holds — and its default_prompt is written in
    # Codex's own invocation syntax on purpose. Check 3 excludes it from the
    # inventory baseline for the same reason.
    # Canonical helper/reference paths name files, not slash commands. Remove only those
    # spans before deciding, so a foreign invocation on the same line still fails.
    hits="$(find -L "$1" -type f ! -path '*/agents/*' -exec grep -nHF -- "$2" {} + |
        CHECK_TOKEN="$2" perl -ne '
            $body = $_; $body =~ s/^[^:]*:[0-9]+://;
            $body =~ s{\.agents/skills/star-[a-z-]+/(?:scripts|references)/[A-Za-z0-9_.-]+}{}g;
            print if index($body, $ENV{CHECK_TOKEN}) >= 0;
        ' || true)"
    if [[ -n "${hits}" ]]; then
        fail "$1 contains foreign invocation token '$2':"
        printf '%s\n' "${hits}" | sed 's/^/      /'
        token_errors=1
    fi
}
while IFS= read -r skill; do
    # The neutral root carries the bare name and no prefix at all — not the
    # one Codex uses either, though .agents/skills is the only project root it
    # scans. Every prefix is somebody's, and every agent knows its own.
    check_absent .agents/skills "/${skill}"
    check_absent .agents/skills "skill:${skill}"
    check_absent .agents/skills "\$${skill}"
    for root in .claude/skills .cursor/skills .pi/skills .qwen/skills; do
        check_absent "${root}" "\$${skill}"
        check_absent "${root}" "skill:${skill}"
    done
    # DSH and Kimi share one token, /skill:star-*, so they share these two rows.
    for root in .dsh/skills .kimi-code/skills; do
        check_absent "${root}" "\$${skill}"
        # Bare /star-* is foreign in both; /skill:star-* does not contain it.
        check_absent "${root}" "/${skill}"
    done
done < <(printf '%s\n' "${SKILLS}")

# The complete router is authored once under .agents/commands. These four files
# are the runtime-discovered wrappers; the three package-based hosts are checked
# in section 4b above.
for wrapper in \
    .claude/commands/star.md \
    .cursor/commands/star.md \
    .qwen/commands/star.md \
    .pi/prompts/star.md; do
    if [[ ! -f "${wrapper}" ]]; then
        fail "${wrapper} is missing"
        token_errors=1
    elif ! grep -qF '.agents/commands/star.md' "${wrapper}"; then
        fail "${wrapper} does not delegate to the shared .agents/commands/star.md router"
        token_errors=1
    fi
done

# The star-auto command ships the same way: four wrappers over the shared
# .agents/commands/star-auto.md procedure, and the Claude one stays user-only.
for wrapper in \
    .claude/commands/star-auto.md \
    .cursor/commands/star-auto.md \
    .qwen/commands/star-auto.md \
    .pi/prompts/star-auto.md; do
    if [[ ! -f "${wrapper}" ]]; then
        fail "${wrapper} is missing"
        token_errors=1
    elif ! grep -qF '.agents/commands/star-auto.md' "${wrapper}"; then
        fail "${wrapper} does not delegate to the shared .agents/commands/star-auto.md procedure"
        token_errors=1
    fi
done
for wrapper in .claude/commands/star-auto.md; do
    if [[ -f "${wrapper}" ]] && ! grep -qF 'disable-model-invocation: true' "${wrapper}"; then
        fail "${wrapper} allows implicit invocation; typing the command is the grant, so only the user may start it"
        token_errors=1
    fi
done

# The rewrite that retokenizes a ported skill targets "/star-*", and the one
# repo path carrying that substring is docs/mds/star-workflow/. A hand-run
# rewrite once turned its separator into "docs/mds$star-workflow/" in .agents,
# and the checks above passed it: the token is not foreign to that tree, and
# check 6 matches the filename, not the directory. Every "docs/mds" in the
# skill trees must still be followed by "/star-workflow/".
mangled_paths="$(find -L "${SKILL_ROOTS[@]}" -type f -exec grep -nH 'docs/mds[^/]' {} + || true)"
if [[ -n "${mangled_paths}" ]]; then
    fail "docs/mds/ path separator damaged (token rewrite hit a directory name):"
    printf '%s\n' "${mangled_paths}" | sed 's/^/      /'
    token_errors=1
fi

(( token_errors == 0 )) && note "invocation tokens are consistent per tree; all nine harness entry points delegate to the shared /star router"

# 8. The workflow docs are English, apart from the skills user guide, which
#    ships as an en/zh pair. The workflow reads only the English docs, so no
#    other Chinese edition may come back, here or beside the instruction file,
#    the contributing guide or the shared commands.
section "Bilingual twins in docs/mds/star-workflow"
doc_errors=0
ZH_DOC_PAIRS=(docs/mds/star-workflow/research-workflow-skills)
for base in "${ZH_DOC_PAIRS[@]}"; do
    for f in "${base}.md" "${base}.zh-CN.md"; do
        [[ -f "${f}" ]] || { fail "${f} is missing; the skills user guide ships as an en/zh pair"; doc_errors=1; }
    done
done
while IFS= read -r f; do
    [[ -f "${f%.zh-CN.md}.md" ]] || { fail "${f} has no English counterpart"; doc_errors=1; }
    if [[ " ${ZH_DOC_PAIRS[*]} " != *" ${f%.zh-CN.md} "* ]]; then
        fail "${f}: only the skills user guide has a Chinese edition among the workflow docs"
        doc_errors=1
    fi
done < <(find docs/mds/star-workflow -name '*.zh-CN.md' | sort)
for f in AGENTS.zh-CN.md .github/CONTRIBUTING.zh-CN.md .agents/commands/star.zh-CN.md .agents/commands/star-auto.zh-CN.md; do
    if [[ -e "${f}" || -L "${f}" ]]; then
        fail "${f}: STAR ships no Chinese edition of this file; the English one is the only copy"
        doc_errors=1
    fi
done
(( doc_errors == 0 )) && note "the skills user guide is paired en/zh; no other workflow doc has a Chinese edition, nor do AGENTS.md, CONTRIBUTING.md or the /star and /star-auto commands"

# 9. The always-on Cursor rule body stays in sync with AGENTS.md.
#    AGENTS.md: title + blank line, then the shared body.
#    agent-instructions.mdc: 4 frontmatter lines + blank line, then the same body.
section "Cursor rule mirrors AGENTS.md"
if diff <(tail -n +3 AGENTS.md) <(tail -n +6 .cursor/rules/agent-instructions.mdc) > /dev/null; then
    note ".cursor/rules/agent-instructions.mdc matches the AGENTS.md body"
else
    fail ".cursor/rules/agent-instructions.mdc has drifted from AGENTS.md:"
    diff <(tail -n +3 AGENTS.md) <(tail -n +6 .cursor/rules/agent-instructions.mdc) | sed 's/^/      /'
fi

# 10. Hooks exist, are executable, and are registered.
#     Three STAR hooks — model-id provenance, the project-memory index, and the
#     commit guard — ship one copy per harness, and each harness registers them
#     in its own file. A script added without its registration entry is the
#     silent failure this catches: the hook is present, nothing runs it, and no
#     report says so.
section "Session hooks"
hook_errors=0
for f in .claude/hooks/star_model_id.sh .codex/hooks/star_model_id.sh \
         .cursor/hooks/star_model_id.sh .devin/hooks/star_model_id.sh \
         .kimi-code/hooks/star_model_id.sh \
         .dsh/hooks/star_model_id.sh .pi/extensions/star-hooks/star_model_id.sh \
         .qwen/hooks/star_model_id.sh .agy/hooks/star_model_id.sh \
         .claude/hooks/star_memory.sh .codex/hooks/star_memory.sh \
         .cursor/hooks/star_memory.sh .devin/hooks/star_memory.sh \
         .kimi-code/hooks/star_memory.sh \
         .dsh/hooks/star_memory.sh .pi/extensions/star-hooks/star_memory.sh \
         .qwen/hooks/star_memory.sh .agy/hooks/star_memory.sh \
         .claude/hooks/star_commit_guard.sh .codex/hooks/star_commit_guard.sh \
         .cursor/hooks/star_commit_guard.sh .devin/hooks/star_commit_guard.sh \
         .kimi-code/hooks/star_commit_guard.sh \
         .dsh/hooks/star_commit_guard.sh .pi/extensions/star-hooks/star_commit_guard.sh \
         .qwen/hooks/star_commit_guard.sh .agy/hooks/star_commit_guard.sh \
         .agy/hooks/star_involve_gate.sh \
         .claude/hooks/star_involve_gate.sh .codex/hooks/star_involve_gate.sh \
         .devin/hooks/star_involve_gate.sh .qwen/hooks/star_involve_gate.sh \
         .claude/hooks/star_bash_gate.sh .devin/hooks/star_bash_gate.sh \
         .claude/hooks/star_involve_level.sh \
         .devin/hooks/star_involve_level.sh .devin/hooks/star_involve_record.sh \
         .dsh/hooks/install.sh .kimi-code/hooks/install.sh; do
    [[ -x "${f}" ]] || { fail "${f} is missing or not executable"; hook_errors=1; }
done
#     Pi has no command-hook table: its registration is a TypeScript extension
#     it discovers by itself, so .pi/extensions/star-hooks/index.ts is what has to name
#     all three, and there is nothing for a project to merge after an update.
#     DSH has a table but no place in a project to declare it: .dsh/hooks.json is
#     STAR's own file, and the row that points DSH at it lives in the machine's
#     $DSH_HOME — .dsh/cordis.patch.yml is the reference copy of that row and
#     .dsh/hooks/install.sh is what writes it.
#     Each config must name its own harness's copy: a registration pointing at
#     another tree's guard parses that tree's payload and never decides anything.
#     Pi's extension joins the bare name onto its own directory.
own_hook_dir() { # $1 = registration config
    case "$1" in
        # Antigravity runs .agents/hooks.json commands with .agents/ as cwd, so
        # every command must carry the leading ../ into the project root.
        .agents/hooks.json) printf '../.agy/hooks/' ;;
        .pi/*) printf '' ;;
        *) printf '%s/hooks/' "${1%%/*}" ;;
    esac
}
for f in .agents/hooks.json .claude/settings.json .codex/hooks.json .cursor/hooks.json .devin/hooks.v1.json \
         .dsh/hooks.json .kimi-code/hooks.example.toml .pi/extensions/star-hooks/index.ts .qwen/settings.json; do
    if [[ ! -f "${f}" ]]; then
        fail "${f} is missing"
        hook_errors=1
        continue
    fi
    hooks_here="star_model_id.sh star_memory.sh star_commit_guard.sh"
    case "${f}" in
        .claude/*) hooks_here="${hooks_here} star_involve_gate.sh star_bash_gate.sh" ;;
        .devin/*) hooks_here="${hooks_here} star_involve_gate.sh star_bash_gate.sh star_involve_record.sh" ;;
        .agents/*|.codex/*|.qwen/*) hooks_here="${hooks_here} star_involve_gate.sh" ;;
    esac
    for hook in ${hooks_here}; do
        grep -qF "$(own_hook_dir "${f}")${hook}" "${f}" || { fail "${f} does not register its own ${hook}"; hook_errors=1; }
    done
done
#     Kimi loads no project-level config, so its registration snippet is only a
#     snippet: the installer is what actually writes it, and a hook it does not
#     write reaches no Kimi user however correct the snippet beside it is.
for hook in star_model_id.sh star_memory.sh star_commit_guard.sh; do
    grep -qF "${hook}" .kimi-code/hooks/install.sh || \
        { fail ".kimi-code/hooks/install.sh does not install ${hook}"; hook_errors=1; }
done
#     DSH's installer writes one row instead of three: the row loads the bridge,
#     and the bridge reads .dsh/hooks.json for the hooks themselves. So what has
#     to agree here is the bridge package name and the path it is pointed at —
#     rename either without the other and the hooks reach no DSH user, with the
#     bridge logging a warning nobody reads.
for literal in '@deepseek-ai/dsh-hooks-claude-code' './.dsh/hooks.json'; do
    for f in .dsh/hooks/install.sh .dsh/cordis.patch.yml; do
        grep -qF -- "${literal}" "${f}" || \
            { fail "${f} no longer names ${literal}"; hook_errors=1; }
    done
done
#     The guard is the one hook that decides rather than reports, and each harness
#     spells the decision its own way — a copy carrying another harness's spelling
#     parses, runs, and silently never blocks anything. Claude and Codex answer
#     PreToolUse with permissionDecision, Qwen Code the same, Kimi the same without
#     the event name its documented shape omits, and Cursor blocks on permission
#     plus exit 2.
for f in .claude/hooks/star_commit_guard.sh .codex/hooks/star_commit_guard.sh \
         .dsh/hooks/star_commit_guard.sh .qwen/hooks/star_commit_guard.sh; do
    grep -qF '"hookEventName":"PreToolUse","permissionDecision":"deny"' "${f}" || \
        { fail "${f} no longer emits a PreToolUse deny decision"; hook_errors=1; }
done
grep -qF '"decision":"deny"' .agy/hooks/star_commit_guard.sh || \
    { fail ".agy/hooks/star_commit_guard.sh no longer emits Antigravity's deny shape"; hook_errors=1; }
grep -qF '"decision":"block"' .devin/hooks/star_commit_guard.sh || \
    { fail ".devin/hooks/star_commit_guard.sh no longer emits Devin's block shape"; hook_errors=1; }
grep -qF '"hookSpecificOutput":{"permissionDecision":"deny"' .kimi-code/hooks/star_commit_guard.sh || \
    { fail ".kimi-code/hooks/star_commit_guard.sh no longer emits Kimi's deny shape"; hook_errors=1; }
{ grep -qF '"permission":"deny"' .cursor/hooks/star_commit_guard.sh && \
  grep -qF 'exit 2' .cursor/hooks/star_commit_guard.sh; } || \
    { fail ".cursor/hooks/star_commit_guard.sh lost its deny permission or its exit 2"; hook_errors=1; }
#     Pi's guard is the odd one out and deliberately carries no JSON at all: the
#     extension reads the reason off stdout and the refusal off a non-zero exit,
#     so those two are what pin it, along with the extension's use of the pair.
{ grep -qF 'exit 1' .pi/extensions/star-hooks/star_commit_guard.sh && \
  grep -qF 'declined by .pi/extensions/star-hooks/star_commit_guard.sh' .pi/extensions/star-hooks/star_commit_guard.sh; } || \
    { fail ".pi/extensions/star-hooks/star_commit_guard.sh lost its non-zero refusal or its reason line"; hook_errors=1; }
grep -qF 'block: true' .pi/extensions/star-hooks/index.ts || \
    { fail ".pi/extensions/star-hooks/index.ts no longer blocks a declined bash call"; hook_errors=1; }
#     DSH speaks that same Claude dialect through its bridge, so the deny shape
#     above covers its guard. What is DSH's alone is the matcher: the bridge tests
#     a plain [A-Za-z0-9_|]+ pattern literally against the tool name, and DSH's
#     shell tool is lowercase `bash`. The other trees' "Bash" would parse, load,
#     and match nothing — no error anywhere, just a guard that never fires.
grep -qE '"matcher"[[:space:]]*:[[:space:]]*"bash"' .dsh/hooks.json || \
    { fail ".dsh/hooks.json no longer matches DSH's lowercase bash tool"; hook_errors=1; }
#     The memory index's field separator — space, middle dot, space — is what all
#     nine memory hooks build their lines with, and what the spec documents as
#     the shape a session reads. Reword it in one place and the hooks and the spec
#     describe two different lines: same failure mode as check 15's registry.
for f in .claude/hooks/star_memory.sh .codex/hooks/star_memory.sh \
         .cursor/hooks/star_memory.sh .kimi-code/hooks/star_memory.sh \
         .dsh/hooks/star_memory.sh .pi/extensions/star-hooks/star_memory.sh \
         .qwen/hooks/star_memory.sh .agy/hooks/star_memory.sh \
         .devin/hooks/star_memory.sh \
         docs/mds/star-workflow/research-workflow-conventions.md; do
    grep -qF ' · ' "${f}" 2>/dev/null || \
        { fail "${f} no longer carries the memory index separator ' · '"; hook_errors=1; }
done
#     The aging rule is copied the same way: every memory hook carries
#     both date spellings of the 180-day cutoff (BSD and GNU) and gates the
#     stale mark on the literal type `env` read from the frontmatter, and the
#     spec states the same window. Change one copy and the others keep answering
#     for a rule the store no longer follows.
for f in .claude/hooks/star_memory.sh .codex/hooks/star_memory.sh \
         .cursor/hooks/star_memory.sh .kimi-code/hooks/star_memory.sh \
         .dsh/hooks/star_memory.sh .pi/extensions/star-hooks/star_memory.sh \
         .qwen/hooks/star_memory.sh .agy/hooks/star_memory.sh \
         .devin/hooks/star_memory.sh; do
    { grep -qF -- '-v-180d' "${f}" && grep -qF '180 days ago' "${f}"; } || \
        { fail "${f} lost a spelling of the 180-day cutoff (-v-180d / '180 days ago')"; hook_errors=1; }
    grep -qF 'f["type"] == "env"' "${f}" || \
        { fail "${f} no longer gates the stale mark on the literal type env"; hook_errors=1; }
done
#     What the awk does is shown, not read: every copy is run at its own depth
#     against one store of three memories — an aged `env`, an `insight` of the
#     same date, and a legacy file with no `summary:` — and has to list all three
#     and mark exactly one, so a copy whose parsing breaks fails here rather than
#     silently injecting nothing into every session of that harness.
memory_fixture="${TMP_DIR}/memory-fixture"
mkdir -p "${memory_fixture}/.star/memory/local" "${memory_fixture}/.agents"
# The hooks load the shared JSON helpers, as they would in a real project.
cp -R .agents/scripts "${memory_fixture}/.agents/scripts"
printf -- '---\ntype: env\nscope: machine:box\nsummary: needs driver 535\nverified: 2025-01-01\n---\nbody\n' > "${memory_fixture}/.star/memory/old-driver.md"
printf -- '---\ntype: insight\nscope: plan:03\nsummary: seed 7 is the outlier\nverified: 2025-01-01\n---\nbody\n' > "${memory_fixture}/.star/memory/keep-seed.md"
printf -- '---\ntype: pref\nscope: global\nverified: 2026-09-01\n---\n\nThe first body line stands in.\n' > "${memory_fixture}/.star/memory/local/legacy.md"
for f in .claude/hooks/star_memory.sh .codex/hooks/star_memory.sh \
         .cursor/hooks/star_memory.sh .kimi-code/hooks/star_memory.sh \
         .dsh/hooks/star_memory.sh .pi/extensions/star-hooks/star_memory.sh \
         .qwen/hooks/star_memory.sh .agy/hooks/star_memory.sh \
         .devin/hooks/star_memory.sh; do
    mkdir -p "${memory_fixture}/$(dirname "${f}")"
    cp "${f}" "${memory_fixture}/${f}"
    listed="$(bash "${memory_fixture}/${f}" --list 2>/dev/null)"
    if [[ "$(grep -c '^- ' <<< "${listed}")" != 3 || "$(grep -c '\[stale:' <<< "${listed}")" != 1 || "${listed}" != *"— The first body line stands in."* ]]; then
        fail "${f} --list does not index the fixture store (3 lines, 1 stale mark, legacy summary from the body):"
        printf '%s\n' "${listed:-<nothing>}" | sed 's/^/      /'
        hook_errors=1
    fi
done
rm -rf "${memory_fixture}"
grep -qF '180 days' docs/mds/star-workflow/research-workflow-conventions.md || \
    { fail "conventions §12 no longer states the 180-day aging window"; hook_errors=1; }

#     Codex closes provenance with a write-after check. Three cases pin its
#     precedence and failure boundary; more cases would duplicate the resolver's
#     own simple contract rather than protect another behavior.
model_check_dir="${TMP_DIR}/model-id-check"
mkdir -p "${model_check_dir}" || {
    fail "could not create the model-id check fixture directory"
    hook_errors=1
    model_check_dir=""
}
if [[ -n "${model_check_dir}" ]]; then
    model_rollout="${model_check_dir}/rollout.jsonl"
    model_artifact="${model_check_dir}/report.md"
    printf '%s\n' '{"type":"turn_context","payload":{"model":"gpt-5.6-sol"}}' > "${model_rollout}"

    # 1. Exact rollout, degraded artifact: must fail.
    printf '%s\n' '---' 'model_id: gpt-5' '---' > "${model_artifact}"
    model_check_output="$(bash .codex/hooks/star_model_id.sh --check \
        "${model_artifact}" "${model_rollout}" "gpt-5.6-sol" 2>&1)"
    model_check_rc=$?
    if (( model_check_rc == 0 )); then
        fail "model-id check accepted gpt-5 against rollout gpt-5.6-sol"
        hook_errors=1
    elif ! grep -qF "expected 'gpt-5.6-sol', found 'gpt-5'" <<< "${model_check_output}"; then
        fail "model-id mismatch failed without the expected diagnostic: ${model_check_output}"
        hook_errors=1
    else
        note "model-id check rejects gpt-5 against rollout gpt-5.6-sol"
    fi

    # 2. Exact rollout, exact artifact: must pass.
    printf '%s\n' '---' 'model_id: gpt-5.6-sol' '---' > "${model_artifact}"
    if bash .codex/hooks/star_model_id.sh --check \
        "${model_artifact}" "${model_rollout}" "gpt-5.6-sol"; then
        note "model-id check accepts gpt-5.6-sol against rollout gpt-5.6-sol"
    else
        fail "model-id check rejected gpt-5.6-sol against rollout gpt-5.6-sol"
        hook_errors=1
    fi

    # 3. No rollout and no SessionStart model: unrecorded must pass.
    printf '%s\n' '---' 'model_id: unrecorded' '---' > "${model_artifact}"
    if bash .codex/hooks/star_model_id.sh --check "${model_artifact}" "" ""; then
        note "model-id check accepts unrecorded when rollout and session model are absent"
    else
        fail "model-id check rejected unrecorded with no rollout or session model"
        hook_errors=1
    fi

    rm -rf "${model_check_dir}"
fi
(( hook_errors == 0 )) && note "all three hooks present, executable, registered in all nine harnesses, each guard copy emitting its own harness's deny, and the session hooks agreed on the index separator and the 180-day aging rule"

# 11. Heading structure matches across the six trees that share it.
#     Checks 1-3 compare file *sets*; nothing compared what is inside them, so a
#     section could be dropped from one tree, or reordered, and every check passed.
#     This compares the heading sequence of each file.
#
#     Normalization: a heading is truncated at its first "(" or "（" and stripped of
#     backticks, so harness vocabulary inside a heading is free to differ —
#     "Step 4: Approval gate (`ExitPlanMode`)" and "Step 4：审批门（退出 Plan 模式）"
#     compare equal to their siblings. What remains must match exactly.
#
#     .agents is deliberately excluded because it is the neutral authored source,
#     while the six generated harnesses may add native control structure (7-step
#     executor in the source against the harnesses' 9). Claude is only the
#     comparison baseline inside this six-output invariant; it is not the authoring
#     baseline. See .github/CONTRIBUTING.md, "What the checks do not catch".
section "Heading structure (.claude / .cursor / .dsh / .kimi-code / .pi / .qwen)"
STRUCT_ROOTS=(.claude/skills .cursor/skills .dsh/skills .kimi-code/skills .pi/skills .qwen/skills)

norm_headings() { # $1 = file; prints one normalized heading per line
    awk '
        /^#/ {
            n = 0
            while (substr($0, n + 1, 1) == "#") n++
            if (n < 2 || n > 4) next
            if (substr($0, n + 1, 1) != " ") next
            line = $0
            p = index(line, "(")
            q = index(line, "（")
            if (q > 0 && (p == 0 || q < p)) p = q
            if (p > 0) line = substr(line, 1, p - 1)
            gsub(/`/, "", line)
            gsub(/[ \t]+/, " ", line)
            sub(/^ +/, "", line)
            sub(/ +$/, "", line)
            print tolower(line)
        }
    ' "$1"
}

# Detection is one awk pass over every file in the six trees; the per-file diff
# below runs only for a file that actually differs, which is normally none.
# Before, this loop re-normalized each baseline file once per non-baseline root
# and compared through process substitution: 155 files x 5 roots = 775 diff and
# 1,550 awk processes. That was 3.2 s of the run, and under concurrent load the
# 1,550 process substitutions exhausted file descriptors and reported heading
# differences that were not there.
#
# Rule the pass must keep: register EVERY file it visits, not only the ones that
# emit a heading. Nine files per tree carry no h2-h4 heading; a version that
# records only heading-emitting files never compares them, so a non-baseline
# file that lost all of its headings passes silently, which is the exact drift
# this section exists to catch. Registration therefore runs from the file list in
# BEGIN, before any file is read: an empty file has no first record, so FNR == 1
# never fires for it. awk opens the files itself from that list, so no xargs
# batch can split the comparison into passes that each see only part of it.
struct_errors=0
struct_mismatch="${TMP_DIR}/struct-mismatch"
struct_list="${TMP_DIR}/struct-list"
find -L "${STRUCT_ROOTS[@]}" -type f -name '*.md' > "${struct_list}"
awk -v baseline="${STRUCT_ROOTS[0]}" -v list="${struct_list}" '
    function register(p,    i, t, r) {
        i = index(p, "/skills/")
        t = substr(p, 1, i - 1)
        r = substr(p, i + 8)
        seen[t] = 1
        seq[t SUBSEP r] = ""
        if (t "/skills" == baseline) base[r] = 1
    }
    BEGIN {
        while ((getline p < list) > 0) { register(p); ARGV[ARGC++] = p }
        close(list)
    }
    function flush() {
        if (path != "") seq[tree SUBSEP rel] = acc
    }
    FNR == 1 {
        flush()
        path = FILENAME
        i = index(path, "/skills/")
        tree = substr(path, 1, i - 1)
        rel  = substr(path, i + 8)
        acc = ""
        seen[tree] = 1
        if (tree "/skills" == baseline) base[rel] = 1
    }
    /^#/ {
        n = 0
        while (substr($0, n + 1, 1) == "#") n++
        if (n < 2 || n > 4) next
        if (substr($0, n + 1, 1) != " ") next
        line = $0
        p = index(line, "(")
        q = index(line, "（")
        if (q > 0 && (p == 0 || q < p)) p = q
        if (p > 0) line = substr(line, 1, p - 1)
        gsub(/`/, "", line)
        gsub(/[ \t]+/, " ", line)
        sub(/^ +/, "", line)
        sub(/ +$/, "", line)
        acc = acc tolower(line) "\n"
    }
    END {
        flush()
        b = baseline; sub(/\/skills$/, "", b)
        for (rel in base)
            for (tree in seen) {
                if (tree == b) continue
                k = tree SUBSEP rel
                if (!(k in seq)) continue
                if (seq[k] != seq[b SUBSEP rel]) print tree "/skills/" rel
            }
    }
' | sort > "${struct_mismatch}" || { fail "the heading-structure pass did not run to completion"; struct_errors=1; }
rm -f "${struct_list}"
struct_files="$(cd "${STRUCT_ROOTS[0]}" && find -L . -type f -name '*.md' | wc -l | tr -d " ")"
while IFS= read -r other; do
    [[ -n "${other}" ]] || continue
    rel="${other#*/skills/}"
    baseline_file="${STRUCT_ROOTS[0]}/${rel}"
    fail "${other}: heading structure differs from ${baseline_file}:"
    diff <(norm_headings "${baseline_file}") <(norm_headings "${other}") | sed 's/^/      /'
    struct_errors=1
done < "${struct_mismatch}"
rm -f "${struct_mismatch}"
(( struct_errors == 0 )) && note "heading structure matches across the ${#STRUCT_ROOTS[@]} trees (${struct_files} files)"

# 12. Frontmatter descriptions stay inside the SKILL.md spec limit, in every tree.
#     The limit is 1024 *characters* and it is not one harness's quirk: the
#     agentskills.io SKILL.md spec, Anthropic's Agent Skills docs and the Kimi
#     CLI docs all state 1-1024 for `description`. This once read as a
#     ".kimi-code budget" of 1050 bytes, reverse-engineered from that tree's data
#     because it was the only tree that had ever been condensed — see
#     .github/CONTRIBUTING.md. Two consequences of that guess, both fixed here:
#       - characters, not bytes. These descriptions carry §, — and → , so bytes
#         run up to 8 past characters and a byte check at 1024 rejects valid
#         files. awk's length() is bytes on BWK awk, so the count goes through
#         perl, as check 18's anchors already do.
#       - the folded-block indicator is not part of the value. `description: >-`
#         left ">-" in the measured text and inflated every folded file by 3.
#
#     Not checked, because no repo state can hold it: a harness may truncate the
#     listing well before the spec limit. Cursor cut three .agents descriptions
#     at exactly 1536 characters mid-word, so a description over ~1500 loses its
#     tail in the listing the agent matches against, silently.
desc_length() { # $1 = SKILL.md path -> character length of its frontmatter description
    awk '
        NR == 1 && /^---[ \t]*$/ { fm = 1; next }
        fm && /^---[ \t]*$/ { exit }
        fm && /^description:/ { grab = 1; sub(/^description:[ \t]*/, ""); sub(/^[>|][-+]?[ \t]*$/, "") }
        fm && grab && /^[A-Za-z_-]+:/ && !/^description:/ { exit }
        grab { gsub(/^[ \t]+|[ \t]+$/, ""); if (length($0)) body = body (length(body) ? " " : "") $0 }
        END { print body }
    ' "$1" | perl -CSD -Mutf8 -ne 'chomp; $n += length; END { print $n + 0 }'
}
section "Description length (<= ${DESC_MAX:=1024} characters, SKILL.md spec)"
desc_errors=0
while IFS= read -r manifest; do
    len="$(desc_length "${manifest}")"
    if (( len > DESC_MAX )); then
        fail "${manifest}: description is ${len} characters, over the ${DESC_MAX}-character SKILL.md limit"
        desc_errors=1
    fi
done < <(find "${SKILL_ROOTS[@]}" -name 'SKILL.md' | sort)
(( desc_errors == 0 )) && note "all descriptions within ${DESC_MAX} characters in all ${#SKILL_ROOTS[@]} trees"

#     DSH is stricter than the spec and silent about it. Its model-facing catalog
#     renders `description` through catalogDescriptionMaxLength, default 500, and
#     over that it keeps the first 497 characters and appends "..." — no warning,
#     no log line. STAR descriptions end with the "Use when ..." clause that does
#     the routing, so truncation removes exactly the part the model matches on.
#     Hence a second, tighter bound for that tree alone.
section "Description length in .dsh (<= ${DSH_DESC_MAX:=500}, DSH catalog bound)"
dsh_desc_errors=0
while IFS= read -r manifest; do
    len="$(desc_length "${manifest}")"
    if (( len > DSH_DESC_MAX )); then
        fail "${manifest}: description is ${len} characters; DSH truncates its catalog at ${DSH_DESC_MAX}, cutting the trailing trigger clause"
        dsh_desc_errors=1
    fi
done < <(find .dsh/skills -name 'SKILL.md' | sort)
(( dsh_desc_errors == 0 )) && note "every .dsh description survives DSH's ${DSH_DESC_MAX}-character catalog intact"

# 13. Skill helper scripts are byte-identical across the seven trees, and executable.
#     The .md files are adapted per tree — invocation tokens, harness vocabulary —
#     but a script reads project files and names no harness, so it has nothing to
#     adapt. A copy that has drifted is a bug, not a variant. Check 3 compares file
#     sets only, so without this a script could differ in every tree and pass.
section "Skill script parity"
script_errors=0
while IFS= read -r rel; do
    baseline="${SKILL_ROOTS[0]}/${rel}"
    if [[ "${rel}" == *.sh && ! -x "${baseline}" ]]; then
        fail "${baseline} is not executable"; script_errors=1
    fi
    for root in "${SKILL_ROOTS[@]:1}"; do
        other="${root}/${rel}"
        [[ -f "${other}" ]] || continue   # inventory parity is check 3's job
        if [[ "${rel}" == *.sh && ! -x "${other}" ]]; then
            fail "${other} is not executable"; script_errors=1
        fi
        if ! cmp -s "${baseline}" "${other}"; then
            fail "${other} differs from ${baseline}; skill scripts must be byte-identical"
            script_errors=1
        fi
    done
done < <(cd "${SKILL_ROOTS[0]}" && find -L . -type f \( -name '*.sh' -o -name '*.py' \) | sed 's|^\./||' | sort)

# Same-named scripts are one shared file, not per-skill forks. Collectors stay
# self-contained by shipping in each consumer. The canonical review-validity
# helper is an explicit runtime dependency: update.sh also installs it for a
# status/executor-only update. This check keeps any duplicated helpers honest.
while IFS= read -r base; do
    first=""
    while IFS= read -r path; do
        if [[ -z "${first}" ]]; then
            first="${path}"
        elif ! cmp -s "${first}" "${path}"; then
            fail "${path} differs from ${first}; same-named skill scripts must be one shared file"
            script_errors=1
        fi
    done < <(find -L "${SKILL_ROOTS[@]}" -type f -name "${base}" | sort)
done < <(find -L "${SKILL_ROOTS[@]}" -type f \( -name '*.sh' -o -name '*.py' \) -exec basename {} \; | sort -u)

(( script_errors == 0 )) && note "skill helpers are byte-identical in all ${#SKILL_ROOTS[@]} trees; shell entrypoints are executable"

# 14. Top-level section parity between the authored source and Claude manifests.
#     Check 11 excludes .agents on purpose: it is the neutral source, not a
#     harness output, and its ### sequence and reference-file headings carry neutral vocabulary
#     (7-step executor against the others' 9; "return format per area" for "return format
#     per surveyor"). But a SKILL.md's ## sections are its shape, not its wording
#     — Role, Core Principles, Workflow, State & File Rules, Dialogue Discipline —
#     and those are shared. Nothing compared them, and the gap already cost
#     .agents its "## Dialogue Discipline" in 7 of 15 manifests silently
#     (restored in 042ece5). Manifests only, and the SET rather than the sequence,
#     so ordering and every adaptation below ## stay free.
section "Manifest section parity (.agents vs .claude)"
norm_sections() { # $1 = file; prints the file's normalized ## headings, sorted unique
    awk '
        /^## / {
            line = $0
            p = index(line, "(")
            q = index(line, "（")
            if (q > 0 && (p == 0 || q < p)) p = q
            if (p > 0) line = substr(line, 1, p - 1)
            gsub(/`/, "", line)
            gsub(/[ \t]+/, " ", line)
            sub(/^ +/, "", line)
            sub(/ +$/, "", line)
            print tolower(line)
        }
    ' "$1" | sort -u
}

section_errors=0
section_files=0
while IFS= read -r skill; do
    baseline=".agents/skills/${skill}/SKILL.md"
    other=".claude/skills/${skill}/SKILL.md"
    [[ -f "${baseline}" && -f "${other}" ]] || continue   # checks 2 and 3 own missing files
    section_files=$(( section_files + 1 ))
    if ! diff -q <(norm_sections "${baseline}") <(norm_sections "${other}") > /dev/null; then
        fail "${other}: ## sections differ from ${baseline}:"
        diff <(norm_sections "${baseline}") <(norm_sections "${other}") | sed 's/^/      /'
        section_errors=1
    fi
done < <(printf '%s\n' "${SKILLS}")
(( section_errors == 0 )) && note ".claude manifests carry the same ## sections as the authored .agents source (${section_files} files)"

# 15. The shared scripts parse, and every string they match byte-exactly still has
#     a producer. Check 13 compares the seven copies against each other, so a script
#     that is broken or silently mismatched the same way in all seven passes it: the
#     copies agree, and agreement is all it asks. Two failure modes get through.
#     A syntax error edited into all seven at once — which is how these files are
#     normally edited — stays byte-identical and executable. And a scanner matches
#     on strings some *other* skill's template writes, with nothing linking the two:
#     reword the producer and the scan does not error, it just reports zero, and a
#     rule downstream quietly stops firing. That is what happened to `【待定】`
#     (fixed in 9c25079): star-plan-decomposer wrote it into every Chinese sub-plan,
#     scan.sh counted only `[TBD]`, and the "too coarse to run" rule never fired on
#     a Chinese project from ab4246c until now, with CI green throughout.
#
#     Each row below is a string a shared script matches on, and the files that must
#     still contain it. Both directions are checked, because a row that outlives its
#     scanner is as misleading as a producer that outlives its row. Deliberately
#     absent: `Strategy signal` / `战略信号`, the pre-rename labels body_index still
#     accepts so EXEC_LOG files already on disk keep indexing — they have no producer
#     by design and must not be given one.
section "Grepped literals have a producer"
LITERAL_REGISTRY=(
    "Sub-plans|star-plan-decomposer/SKILL.md"
    "Revision History|star-plan-reviser/references/revision_rules.md"
    "Plan-level finding|star-plan-executor/assets/exec_log_template.md"
    "analysis:|star-plan-executor/assets/exec_log_template.md"
    "star-source-state|star-flow-status/scripts/source_state.sh"
    "方向性信号|star-plan-executor/assets/exec_log_template_zh.md"
    "[TBD]|star-plan-decomposer/SKILL.md"
    "【待定】|star-plan-decomposer/SKILL.md"
    "model_trail:|star-plan-coach/assets/plan_template.md"
    "model_id|star-code-reviewer/assets/code_review_template.md,star-plan-reviser/assets/review_report_template.md,star-refs-reviewer/assets/refs_index_template.md"
)

literal_errors=0
SHARED_SCRIPTS=()
while IFS= read -r path; do
    SHARED_SCRIPTS+=("${path}")
done < <(find -L "${SKILL_ROOTS[@]}" -type f -name '*.sh' | sort)

if (( ${#SHARED_SCRIPTS[@]} == 0 )); then
    fail "no shared skill scripts found; the literal registry has nothing to check against"
    literal_errors=1
fi

for script in "${SHARED_SCRIPTS[@]:-}"; do
    [[ -n "${script}" ]] || continue
    if ! parse_err="$(bash -n "${script}" 2>&1)"; then
        fail "${script} does not parse:"
        printf '%s\n' "${parse_err}" | sed 's/^/      /'
        literal_errors=1
    fi
done

for row in "${LITERAL_REGISTRY[@]}"; do
    (( ${#SHARED_SCRIPTS[@]} > 0 )) || break
    literal="${row%%|*}"
    producers="${row#*|}"

    if ! grep -qF -- "${literal}" "${SHARED_SCRIPTS[@]}"; then
        fail "no shared script matches on '${literal}' any more; drop the registry row or restore the match"
        literal_errors=1
    fi

    for root in "${SKILL_ROOTS[@]}"; do
        found=0
        IFS=',' read -r -a paths <<< "${producers}"
        for rel in "${paths[@]}"; do
            producer="${root}/${rel}"
            [[ -f "${producer}" ]] || continue
            if grep -qF -- "${literal}" "${producer}"; then found=1; break; fi
        done
        if (( found == 0 )); then
            fail "'${literal}' is matched byte-exactly by a shared script but no longer produced in ${root} (expected in: ${producers})"
            literal_errors=1
        fi
    done
done

(( literal_errors == 0 )) && note "${#SHARED_SCRIPTS[@]} shared scripts parse; ${#LITERAL_REGISTRY[@]} grepped literals still produced in all ${#SKILL_ROOTS[@]} trees"

# 16. Numbered citations of AGENTS.md sections still name the section they claim.
#     Around 130 places cite AGENTS.md by number, so renumbering one section
#     invalidates every citation of the ones after it. That has already happened
#     twice: layout and runtime became §8 and §9, while star-code-reviewer and
#     star-expt-analyst went on citing §5 and §6 with CI green, because nothing
#     here looked at citations at all.
#
#     Two guards, since a bare "(AGENTS.md §3)" carries no label and cannot be
#     verified from its own text:
#       16a pins the heading map, so a renumber or retitle fails here first;
#       16b re-checks every citation that does carry a label — "§8 layout",
#           "布局符合度（§8）" — against the live map.
#     Lines naming the conventions document are skipped: it carries its own
#     §1-§9, including its own "project layout".
section "AGENTS.md section citations"

AGENTS_SECTIONS=(
    "1|Think Before Coding"
    "2|Simplicity First"
    "3|Surgical Changes"
    "4|Goal-Driven Execution"
    "5|Research Workflow"
    "6|Reply Language"
    "7|Reply Wording"
    "8|Project Layout"
    "9|Project Runtime"
    "10|Project Memory"
    "11|Verification"
)

# title|regex — every match must contain exactly one §n, and that n must be the
# number AGENTS.md currently gives that title.
CITATION_LABELS=(
    "Project Layout|§[0-9]+ layout"
    "Project Layout|[Ll]ayout (conformance|rules) \((AGENTS\.md )?§[0-9]+\)"
    "Project Layout|布局(符合度|规则)（(AGENTS\.md )?§[0-9]+）"
    "Project Runtime|§[0-9]+ runtime"
    "Project Runtime|§[0-9]+: no hardcoded"
    "Project Runtime|§[0-9]+：禁止硬编码"
    "Simplicity First|§[0-9]+ simplicity"
    "Surgical Changes|§[0-9]+ surgical"
)

CITATION_SCAN=("${SKILL_ROOTS[@]}" docs/mds/star-workflow)
cite_errors=0
cite_checked=0

expected_map="$(printf '%s\n' "${AGENTS_SECTIONS[@]}" | sed 's/|/. /')"
actual_map="$(sed -nE 's/^## ([0-9]+\. .+)$/\1/p' AGENTS.md)"
if [[ "${expected_map}" != "${actual_map}" ]]; then
    fail "AGENTS.md section numbering or titles changed; citations elsewhere are numbered against the old map. Re-audit them, then update AGENTS_SECTIONS in this script:"
    diff <(printf '%s\n' "${expected_map}") <(printf '%s\n' "${actual_map}") | sed 's/^/      /'
    cite_errors=1
fi

for rule in "${CITATION_LABELS[@]}"; do
    title="${rule%%|*}"
    pattern="${rule#*|}"
    want="$(sed -nE "s/^## ([0-9]+)\. ${title}\$/\1/p" AGENTS.md | head -n 1)"
    if [[ -z "${want}" ]]; then
        fail "citation rule names '${title}', which is no longer a heading in AGENTS.md"
        cite_errors=1
        continue
    fi

    rule_hits=0
    while IFS= read -r hit; do
        [[ -n "${hit}" ]] || continue
        file="${hit%%:*}"
        rest="${hit#*:}"
        lineno="${rest%%:*}"
        text="${rest#*:}"
        while IFS= read -r match; do
            [[ -n "${match}" ]] || continue
            rule_hits=$(( rule_hits + 1 ))
            got="$(printf '%s' "${match}" | grep -oE '[0-9]+' | head -n 1)"
            if [[ "${got}" != "${want}" ]]; then
                fail "${file}:${lineno}: \"${match}\" cites §${got}, but '${title}' is AGENTS.md §${want}"
                cite_errors=1
            fi
        done < <(printf '%s\n' "${text}" | grep -oE "${pattern}")
    done < <(mdgrep -nHE "${pattern}" -- "${CITATION_SCAN[@]}" 2>/dev/null \
             | grep -v 'research-workflow-conventions')

    if (( rule_hits == 0 )); then
        fail "citation rule '${pattern}' matches nothing any more; drop the row or restore the citation"
        cite_errors=1
    fi
    cite_checked=$(( cite_checked + rule_hits ))
done

(( cite_errors == 0 )) && note "AGENTS.md heading map pinned; ${cite_checked} labelled citations resolve"

# 17. The conventions document's numbered structure is pinned, and a workflow
#     doc with a Chinese edition stays line-aligned with it.
#     Skills cite this file at sub-section granularity — §7.7 is cited 64 times,
#     §6.3 40 times — so renumbering a section, or inserting an item into the
#     middle of one, silently repoints every citation after it. CONTRIBUTING has
#     said "do not renumber" in prose since the beginning; this is the part of it
#     a script can hold.
#     Item counts are pinned only for the sections whose items are cited as
#     §n.m. §0, §2, §8 and §9 have none, so only their headings are pinned.
section "Conventions document structure"

CONV_EN="docs/mds/star-workflow/research-workflow-conventions.md"
CONV_HEADINGS=(
    '0. Vocabulary'
    '1. Git'
    '2. The STOP line'
    '3. `.env` and the project runtime'
    '4. Real dates'
    '5. Plan-name resolution'
    '6. Delegation'
    '7. Dialogue'
    '8. The output table'
    '9. Project layout'
    '10. The skill roster'
    '11. Execution branches and worktrees'
    '12. Project memory'
    '13. Harness adapters'
)
CONV_ITEMS=("1|6" "3|6" "4|3" "5|6" "6|10" "7|13" "10|8" "11|9")
# The highest section the pinned list carries. Check 18 bounds a §n citation
# against it; adding a section here makes it citable.
CONV_MAX_SECTION="${CONV_HEADINGS[$(( ${#CONV_HEADINGS[@]} - 1 ))]%%.*}"

conv_items() { # $1 = file, $2 = section number -> top-level numbered items in it
    awk -v want="$2" '
        /^## / { n = $2; sub(/\./, "", n); insec = (n == want) }
        insec && /^[0-9]+\. / { c++ }
        END { print c + 0 }
    ' "$1"
}

conv_errors=0

expected_conv="$(printf '%s\n' "${CONV_HEADINGS[@]}")"
actual_conv="$(sed -nE 's/^## (.+)$/\1/p' "${CONV_EN}")"
if [[ "${expected_conv}" != "${actual_conv}" ]]; then
    fail "${CONV_EN} headings changed; skills cite this file as §n and §n.m. Re-audit the citations, then update CONV_HEADINGS in this script:"
    diff <(printf '%s\n' "${expected_conv}") <(printf '%s\n' "${actual_conv}") | sed 's/^/      /'
    conv_errors=1
fi

for row in "${CONV_ITEMS[@]}"; do
    sec="${row%%|*}"
    want="${row#*|}"
    got="$(conv_items "${CONV_EN}" "${sec}")"
    if [[ "${got}" != "${want}" ]]; then
        fail "${CONV_EN}: §${sec} carries ${got} numbered items, pinned at ${want} — every §${sec}.n citation past the change now points at a different item"
        conv_errors=1
    fi
done

while IFS= read -r en_doc; do
    zh_doc="${en_doc%.md}.zh-CN.md"
    [[ -f "${zh_doc}" ]] || continue   # check 8 already reports a missing twin
    en_lines="$(wc -l < "${en_doc}" | tr -d ' ')"
    zh_lines="$(wc -l < "${zh_doc}" | tr -d ' ')"
    if [[ "${en_lines}" != "${zh_lines}" ]]; then
        fail "${en_doc} is ${en_lines} lines and ${zh_doc} is ${zh_lines}; the workflow docs are kept line-aligned so cross-language diffs stay readable"
        conv_errors=1
    fi
done < <(find docs/mds/star-workflow -type f -name '*.md' ! -name '*.zh-CN.md' | sort)

(( conv_errors == 0 )) && note "conventions headings and item counts pinned; workflow docs line-aligned en/zh"

# 18. The skills guide stays tied to the skills it describes.
#     Nothing else connects them: 69% of that guide paraphrases the fifteen
#     SKILL.md files, which are authoritative and change far more often, and a
#     skill added, removed, or renamed leaves the guide silently describing a
#     workflow that no longer exists. This holds the joins a script can see —
#     one section per skill, links that resolve, citations that land, anchors
#     that still point at a heading. What a section *says* is still on you.
section "Skills guide coverage"

# file|mode. guide: one numbered section per skill. readme: the landing page,
# where a skill only has to be named — its shape is a table, not sections.
GUIDES=("docs/mds/star-workflow/research-workflow-skills.md|guide"
        "docs/mds/star-workflow/research-workflow-skills.zh-CN.md|guide"
        "README.md|readme"
        "README.zh-CN.md|readme")
guide_errors=0

for guide_row in "${GUIDES[@]}"; do
    guide="${guide_row%%|*}"
    guide_mode="${guide_row#*|}"
    [[ -f "${guide}" ]] || { fail "${guide} is missing"; guide_errors=1; continue; }

    if [[ "${guide_mode}" == "guide" ]]; then
        # one numbered section per skill, and no numbered skill section beyond them
        while IFS= read -r skill; do
            n="$(grep -E '^## [0-9]+\.' "${guide}" | grep -cF "\`${skill}\`")"
            if (( n != 1 )); then
                fail "${guide}: ${n} sections for ${skill}, expected 1 — a skill was added, removed, or renamed without the guide"
                guide_errors=1
            fi
        done < <(printf '%s\n' "${SKILLS}")
        sections="$(grep -cE '^## [0-9]+\. `star-' "${guide}")"
        expected_sections="$(printf '%s\n' "${SKILLS}" | wc -l | tr -d ' ')"
        if [[ "${sections}" != "${expected_sections}" ]]; then
            fail "${guide} has ${sections} per-skill sections for ${expected_sections} skills"
            guide_errors=1
        fi
    else
        # No prefix is required: the landing page names a skill the way the
        # trees do now, plainly. The name must still end where the skill's name
        # ends — a plain substring match would accept `star-expt-digestx` as a
        # mention of `star-expt-digest`.
        while IFS= read -r skill; do
            if ! grep -qE "${skill}([^A-Za-z0-9_-]|\$)" "${guide}"; then
                fail "${guide} never names ${skill} — a skill was added or renamed without the landing page"
                guide_errors=1
            fi
        done < <(printf '%s\n' "${SKILLS}")
    fi

    # every relative link target exists (the per-section "complete definition"
    # links point into the authored .agents/skills/, four directory levels up)
    while IFS= read -r target; do
        [[ -n "${target}" ]] || continue
        if [[ ! -e "$(dirname "${guide}")/${target}" ]]; then
            fail "${guide}: link target ${target} does not exist"
            guide_errors=1
        fi
    done < <(grep -oE '\]\([^)#][^)]*\)' "${guide}" | sed 's/^](//; s/)$//; s/#.*$//' | grep -vE '^(https?|mailto):' | grep -v '^$' | sort -u)

    # citations of the conventions document land on a section, and on an item
    # that section actually has (CONV_ITEMS is pinned by check 17). Two forms:
    # the guides write "conventions §7.7", while the landing page cites it
    # through a link, putting the name and the § on either side of the target —
    # so that form is matched by the line. Keep both greps free of comments:
    # inside a process substitution bash runs a comment as a command, and the
    # error goes to stderr while the check still reports ok.
    while IFS= read -r cite; do
        [[ -n "${cite}" ]] || continue
        c_sec="${cite%%.*}"
        c_item=""
        [[ "${cite}" == *.* ]] && c_item="${cite#*.}"
        if (( c_sec > CONV_MAX_SECTION )); then
            fail "${guide}: cites conventions §${cite}, which has no such section"
            guide_errors=1
            continue
        fi
        for row in "${CONV_ITEMS[@]}"; do
            [[ "${row%%|*}" == "${c_sec}" ]] || continue
            if [[ -n "${c_item}" ]] && (( c_item > ${row#*|} )); then
                fail "${guide}: cites conventions §${cite}, but §${c_sec} has only ${row#*|} items"
                guide_errors=1
            fi
        done
    done < <({ grep -oE '(conventions|规约) §[0-9]+(\.[0-9]+)?' "${guide}"
               grep -h 'research-workflow-conventions' "${guide}" | grep -oE '§[0-9]+(\.[0-9]+)?'
             } | grep -oE '[0-9]+(\.[0-9]+)?' | sort -u)

    # in-page anchors still match a heading. GitHub lowercases, drops
    # punctuation, and turns spaces into dashes; CJK passes through.
    # perl, not sed/tr: the Chinese guide's headings are multibyte, and a
    # byte-oriented normalizer mangles them into anchors that match nothing.
    anchor_of() { printf '%s' "$1" | perl -CSD -Mutf8 -ne '
        chomp; $_ = lc;
        s/[`\$.,:;?!()\[\]{}"\x27\/\\|<>*#+=~^&%@]//g;
        s/[\x{2014}\x{2013}\x{ff1f}\x{ff01}\x{ff0c}\x{3001}\x{ff1a}\x{ff1b}\x{3002}\x{ff08}\x{ff09}\x{201c}\x{201d}\x{2018}\x{2019}]//g;
        s/ /-/g; print "$_\n"'; }
    headings_file="${TMP_DIR}/headings"
    : > "${headings_file}"
    while IFS= read -r h; do anchor_of "${h#\#* }" >> "${headings_file}"; done < <(grep -E '^#{2,3} ' "${guide}")
    while IFS= read -r anchor; do
        [[ -n "${anchor}" ]] || continue
        if ! grep -qxF "${anchor}" "${headings_file}"; then
            fail "${guide}: in-page link #${anchor} matches no heading"
            guide_errors=1
        fi
    done < <(grep -oE '\]\(#[^)]+\)' "${guide}" | sed 's/^](#//; s/)$//' | sort -u)
    rm -f "${headings_file}"
done

(( guide_errors == 0 )) && note "skills guide covers every skill once, links and anchors resolve, conventions citations land"

# 19. Skills expose shared environment and language controls without prescribing
#     a tool-call itinerary. Routing and authorization behavior are exercised with
#     independent task scenarios; exact prose, call counts and output byte budgets
#     are not contracts. Reference paths and adapters are checked elsewhere.
section "Shared environment and language controls"
control_errors=0
for root in "${SKILL_ROOTS[@]}"; do
    while IFS= read -r skill; do
        path="${root}/${skill}/SKILL.md"
        [[ -f "${path}" ]] || continue
        for key in STAR_LANG INVOLVE STAR_ .env; do
            if ! grep -Fq -- "${key}" "${path}"; then
                fail "${path}: missing shared environment control ${key}"
                control_errors=1
            fi
        done
    done < <(printf '%s\n' "${SKILLS}")
done
(( control_errors == 0 )) && note "all manifests expose language, involvement and model controls"

# 22. Delegation tool names stay native to each harness.
#     The Claude tree already marks every delegation-capable file with
#     subagent_type. Codex has the same component surface, but calls spawn_agent
#     with agent_type. Keep the selective/local-by-default policy in prose while
#     making every actual dispatch site executable rather than tool-shaped prose.
section "Delegation vocabulary"
delegation_errors=0

# .agents/skills is the root every agent following the AGENTS.md convention
# reads, so a delegate there is named by what it does — a read-only sub-agent, a
# writing sub-agent — and never by one product's tool or type key. This is the
# check that keeps it that way; the six named trees keep their own vocabulary.
neutral_delegation="$(mdgrep -nE 'spawn_agent|star_subagent|(^|[^[:alnum:]_])(sub)?agent_type:|`Agent`|`Task`' -- .agents/skills || true)"
if [[ -n "${neutral_delegation}" ]]; then
    fail ".agents/skills names a harness's delegation tool or type key, and it is the neutral root:"
    printf '%s\n' "${neutral_delegation}" | cut -c1-140 | head -5 | sed 's/^/      /'
    delegation_errors=1
fi

foreign_spawn="$(mdgrep -nE 'spawn_agent|(^|[^[:alnum:]_])agent_type:' \
    -- .claude/skills .cursor/skills .kimi-code/skills .qwen/skills || true)"
if [[ -n "${foreign_spawn}" ]]; then
    fail "non-Codex skill tree contains Codex delegation vocabulary:"
    printf '%s\n' "${foreign_spawn}" | sed 's/^/      /'
    delegation_errors=1
fi

(( delegation_errors == 0 )) && note "the neutral tree names no delegation tool or type key, and no tree carries another's"

# 23. Every tree names only its own harness's tools.
#     Check 22 covers the delegation call itself; this one covers the two names a
#     port gets wrong most often — the file reader and the terminal — plus the
#     subagent_type values, which check 22 validates for Codex alone. Both
#     directions have happened: .cursor and .agents kept Claude's Bash unadapted,
#     and .kimi-code was renamed off Read and Bash, which are Kimi Code CLI's own
#     names, onto ReadFile and Shell, which it has never had. Pinned here so
#     neither direction rests on how plausible a name feels.
#
#     All seven now come from a vendor's published list. Cursor's prose pages give
#     capabilities rather than identifiers ("Read files", "Run shell commands", a
#     page titled Terminal), which is why .cursor's Read and Shell began as this
#     repository's descriptive choice; two config surfaces have since published
#     the same two names — the hooks page lists Shell, Read, Write, Grep, Delete
#     and Task as preToolUse matcher values, and the CLI permissions page gives
#     the tokens Shell(...), Read(...), Write(...), WebFetch(...), Mcp(...). The
#     guess matched, so nothing moves; the community-reported read_file /
#     run_terminal_cmd belong to neither surface. What it also publishes is
#     explore, bash and browser as built-in subagents, so explore
#     is the only value .cursor may name: none of the other two is the
#     file-writing migrator generalPurpose used to stand for, and that tree's
#     writing delegates now carry no subagent_type at all. See
#     .github/CONTRIBUTING.md, "What must differ, and what must not".
section "Harness tool vocabulary"
vocab_errors=0

check_vocab() { # $1 = skill root, $2 = expected-present ERE ('' = none), $3 = banned ERE
    local root="$1" want="$2" banned="$3" hits
    hits="$(mdgrep -nE "${banned}" -- "${root}" || true)"
    if [[ -n "${hits}" ]]; then
        fail "${root}: names a tool this harness does not have:"
        printf '%s\n' "${hits}" | cut -c1-140 | head -5 | sed 's/^/      /'
        vocab_errors=1
    fi
    if [[ -n "${want}" ]] && [[ -z "$(mdgrep -lE "${want}" -- "${root}")" ]]; then
        fail "${root}: no file names its file reader (${want})"
        vocab_errors=1
    fi
}

# Claude Code and Kimi Code CLI both publish Read and Bash; Cursor's terminal is
# Shell; Codex has no file-reading tool and writes its terminal lowercase.
#
# Qwen Code is the one harness that publishes two names per tool: the identifier
# the model calls (read_file, run_shell_command) and a display label the UI shows
# (ReadFile, Shell). Its own bundled skills write the identifier and never the
# label — ReadFile and Bash appear zero times in them — so the identifier is what
# this tree writes, and a label in a manifest is a half-finished port rather than
# a second correct spelling. Both are banned here for that reason, alongside
# Claude's Bash and `Read`, which are foreign outright.
check_vocab .claude/skills    '`Read`'      '\bShell\b|\bReadFile\b|\bAskQuestion\b|\bask_user_question\b|\brequest_user_input\b|\bstar_questionnaire\b'
check_vocab .kimi-code/skills '`Read`'      '\bShell\b|\bReadFile\b|\bAskQuestion\b|\bask_user_question\b|\brequest_user_input\b|\bstar_questionnaire\b'
check_vocab .cursor/skills    '`Read`'      '\bBash\b|\bReadFile\b|\bAskUserQuestion\b|\bask_user_question\b|\brequest_user_input\b|\bstar_questionnaire\b'
# The neutral root names none of them — not its own, because it has none.
check_vocab .agents/skills    ''            '\bBash\b|\bShell\b|\bReadFile\b|`Read`|`read`|`read_file`|`run_shell_command`|\bAskUserQuestion\b|\bAskQuestion\b|\bask_user_question\b|\bask_question\b|\brequest_user_input\b|\bstar_questionnaire\b|\bSwitchMode\b|\binvoke_subagent\b|\brun_subagent\b|\bupdate_plan\b|\bEnterPlanMode\b|\bExitPlanMode\b|\benter_plan_mode\b|\bexit_plan_mode\b'
check_vocab .qwen/skills      '`read_file`' '\bBash\b|\bShell\b|\bReadFile\b|`Read`|\bAskUserQuestion\b|\bAskQuestion\b|\brequest_user_input\b|\bstar_questionnaire\b'
# Pi publishes its built-ins lowercase — read, bash, edit, write, grep, find, ls
# — so the capitalized spellings of the other six trees are all foreign here.
check_vocab .pi/skills        '`read`'      '\bBash\b|\bShell\b|\bReadFile\b|`Read`|\bAskUserQuestion\b|\bAskQuestion\b|\bask_user_question\b|\brequest_user_input\b'
# DSH publishes its tools lowercase too — bash, read, write, edit, glob, grep —
# so the capitalized spellings are foreign here for the same reason as in Pi.
check_vocab .dsh/skills       '`read`'      '\bBash\b|\bShell\b|\bReadFile\b|`Read`|\bAskUserQuestion\b|\bAskQuestion\b|\brequest_user_input\b|\bstar_questionnaire\b'

check_subagent_types() { # $1 = skill root, $2 = allowed values as an ERE alternation
    local root="$1" allowed="$2" bad
    bad="$(mdgrep -noE 'subagent_type: [A-Za-z_-]+' -- "${root}" \
        | grep -vE "subagent_type: (${allowed})$" || true)"
    if [[ -n "${bad}" ]]; then
        fail "${root}: subagent_type outside this harness's published types (${allowed}):"
        printf '%s\n' "${bad}" | sed 's/^/      /'
        vocab_errors=1
    fi
}

check_subagent_types .claude/skills    'Explore|general-purpose|star-plan|star-exec|star-read'
# The three star-* values are not built-ins: they are the tier delegates in
# .claude/agents, and a depth is named per dispatch by dispatching as one. A value
# with no file there is rejected when the dispatch runs, like Pi's roster below.
claude_roster="$(grep -h '^name:' .claude/agents/*.md 2>/dev/null | sed 's/^name: *//' | sort -u)"
claude_named="$(mdgrep -hoE 'subagent_type: star-[a-z-]+' -- .claude/skills \
    | sed 's/^subagent_type: //' | sort -u)"
if [[ -n "${claude_named}" ]]; then
    claude_unknown="$(printf '%s\n' "${claude_named}" | grep -vxF "${claude_roster}" || true)"
    if [[ -n "${claude_unknown}" ]]; then
        fail ".claude/skills dispatches to an agent that is not in .claude/agents:"
        printf '%s\n' "${claude_unknown}" | sed 's/^/      /'
        vocab_errors=1
    fi
fi
check_subagent_types .cursor/skills    'explore'
check_subagent_types .kimi-code/skills 'explore|coder'
check_subagent_types .qwen/skills      'Explore|general-purpose|fork'
# Pi delegates through the vendored star_subagent, whose parameter is `agent` and
# whose values are the roster in .pi/agents — there is no type key to name, so the
# other harnesses' spellings of one may not appear here.
pi_types="$(mdgrep -nE 'subagent_type|spawn_agent|agent_type' -- .pi/skills || true)"
if [[ -n "${pi_types}" ]]; then
    fail ".pi/skills: names a delegation type, and Pi's star_subagent takes an agent name instead:"
    printf '%s\n' "${pi_types}" | cut -c1-140 | head -5 | sed 's/^/      /'
    vocab_errors=1
fi
# Every agent .pi/skills dispatches to has to be in the roster it dispatches from.
# A name that is not there fails at run time, inside the tool, with the run already
# under way — nothing upstream of that notices.
pi_roster="$(grep -h '^name:' .pi/agents/*.md 2>/dev/null | sed 's/^name: *//' | sort -u)"
if [[ -z "${pi_roster}" ]]; then
    fail ".pi/agents holds no agent definitions, and .pi/skills dispatches to them."
    vocab_errors=1
else
    pi_unknown="$(mdgrep -hoE 'agent: "[a-z0-9-]+"' -- .pi/skills \
        | sed 's/.*"\(.*\)"/\1/' | sort -u \
        | grep -vxF "${pi_roster}" || true)"
    if [[ -n "${pi_unknown}" ]]; then
        fail ".pi/skills dispatches to an agent that is not in .pi/agents:"
        printf '%s\n' "${pi_unknown}" | sed 's/^/      /'
        vocab_errors=1
    fi
fi
# DSH does ship sub-agents, but its `subagent` tool takes only a description, a
# prompt, and run_in_background — there is no type parameter to name. A ported
# `subagent_type: explore` is therefore an argument the tool rejects, so the key
# may not appear here either, in any spelling.
dsh_types="$(mdgrep -nE 'subagent_type|spawn_agent|agent_type' -- .dsh/skills || true)"
if [[ -n "${dsh_types}" ]]; then
    fail ".dsh/skills: names a delegation type, and DSH's subagent tool takes none:"
    printf '%s\n' "${dsh_types}" | cut -c1-140 | head -5 | sed 's/^/      /'
    vocab_errors=1
fi

(( vocab_errors == 0 )) && note "each tree names only its own harness's file reader, terminal, and question tool"

# 24. The files a skill tells a run to read exist, and every file it ships is
#     told to someone. On-demand loading turned these into load-bearing paths:
#     a step that says "read `references/x.md` when the mode is `add`" is the
#     only thing that ever opens that file, and the seven trees are generated
#     from one source, so a mistyped path is mistyped identically in all of them
#     and every check above stays green. It surfaces at run time, inside a mode
#     the tests never enter, as a read that returns nothing.
#
#     Both directions, because both have already happened in this repository's
#     history in other forms: a path with no file (the read fails), and a file
#     no path names (a section moved out and left its old file behind, shipped
#     to every downstream project forever).
#
#     Two allowances, each for a real form that is not a mistake:
#       - a path may resolve in another skill of the same tree. star-plan-executor
#         cites the decomposer's `references/subplan_rubric.md` by that form, with
#         the prose naming whose it is; nothing here can improve on that.
#       - a `_zh.md` twin rides on its base name being named. The Chinese editions
#         are reached through the language paragraph's "switch every resource to
#         its `_zh` variant", so several are never spelled out anywhere, by design.
#     Paths carrying a `*` or a `<` are patterns, not paths, and are skipped.
section "Reference paths a skill names"
ref_errors=0
ref_checked=0
for root in "${SKILL_ROOTS[@]}"; do
    while IFS= read -r skill; do
        d="${root}/${skill}"
        while IFS= read -r p; do
            [[ -n "${p}" ]] || continue
            ref_checked=$(( ref_checked + 1 ))
            [[ -e "${d}/${p}" ]] && continue
            found=0
            for other in "${root}"/*/; do
                [[ -e "${other}${p}" ]] && { found=1; break; }
            done
            if (( found == 0 )); then
                fail "${d}: names ${p}, which exists in no skill of ${root}"
                ref_errors=1
            fi
        done < <(mdgrep -ohE '`(references|assets|scripts)/[^`[:space:]]+`' -- "${d}" 2>/dev/null \
                 | tr -d '`' | grep -v '[*<]' | sort -u)

        for r in "${d}"/references/*.md; do
            [[ -f "${r}" ]] || continue
            b="$(basename "${r}")"
            base="${b/_zh.md/.md}"
            # find -L rather than grep -r, for the reason mdgrep gives: a file
            # this tree shares with another is a symlink into the store, and a
            # recursive grep walks straight past one — BSD grep needs -S to
            # follow and GNU grep has no such flag, so neither -r nor -R is
            # portable here. Without this the file that names a reference goes
            # unread and a live reference is reported as orphaned. The two
            # ! -name tests are the excludes: a reference naming only itself
            # does not count as named.
            namers="$(find -L "${d}" -type f -name '*.md' \
                          ! -name "${base}" ! -name "${base/.md/_zh.md}" \
                          -exec grep -lF -- "references/${base}" {} + 2>/dev/null || true)"
            [[ -n "${namers}" ]] && continue
            fail "${r}: no file in ${skill} names references/${base}; a moved section left it behind"
            ref_errors=1
        done
    done < <(printf '%s\n' "${SKILLS}")
done
(( ref_errors == 0 )) && note "${ref_checked} reference paths resolve, and every reference file is named by the skill that ships it"

# 25. Every skill names its tier on one "**Tier:**" line at the head of its
#     Workflow, after its heading and before its first step, and that tier is
#     the one the conventions §10 roster gives it. AGENTS.md and conventions
#     §10.8 hold the one-line notice a directly invoked run gives from that
#     tier; no manifest restates it in a paragraph of its own, and none hands a
#     whole run to a READ delegate. Port checks own adaptation parity, while
#     check_model_routing.sh checks installed model consumers.
section "Tier line"
tier_errors=0
roster_tiers="$(sed -nE 's/^\| `(star-[a-z-]+)`( †)? \| (plan|exec|read) \|.*/\1 \3/p' docs/mds/star-workflow/research-workflow-conventions.md)"

lead='^\*\*Tier:\*\* '
for root in "${SKILL_ROOTS[@]}"; do
    while IFS= read -r skill; do
        path="${root}/${skill}/SKILL.md"
        [[ -f "${path}" ]] || continue   # check 2 owns missing files
        if grep -qE '^\*\*(Where this run executes\.|READ-tier entry on this harness\.)\*\*' "${path}"; then
            fail "${path}: restates the run-location notice or hands the whole run to a READ delegate; AGENTS.md and conventions §10.8 hold that rule"
            tier_errors=1
        fi

        n="$(grep -cE "${lead}" "${path}")"
        if (( n != 1 )); then
            fail "${path}: ${n} Tier lines, expected exactly 1"
            tier_errors=1
            continue
        fi
        want="$(awk -v s="${skill}" '$1 == s { print toupper($2) }' <<< "${roster_tiers}")"
        got="$(grep -E "${lead}" "${path}" | sed -E 's/^\*\*Tier:\*\* ([A-Z]+).*/\1/')"
        if [[ -z "${want}" || "${got}" != "${want}" ]]; then
            fail "${path}: Tier line names ${got}, but the conventions §10 roster gives ${want:-no tier}"
            tier_errors=1
        fi

        wf_at="$(grep -nE '^## Workflow' "${path}" | head -n 1 | cut -d: -f1)"
        at="$(grep -nE "${lead}" "${path}" | head -n 1 | cut -d: -f1)"
        first_step="$(awk -v s="${wf_at:-0}" 'NR>s && /^### /{print NR; exit}' "${path}")"
        if [[ -z "${wf_at}" ]] || (( at < wf_at )) || { [[ -n "${first_step}" ]] && (( at > first_step )); }; then
            fail "${path}: the Tier line is not at the head of Workflow (after its heading, before its first step)"
            tier_errors=1
        fi
    done < <(printf '%s\n' "${SKILLS}")
done

(( tier_errors == 0 )) && note "every skill names its roster tier on one Tier line at the head of its Workflow; none restates the run-location notice"

# 26. The versioned memory store ships as its template. STAR is the template
#     every adopting project starts from — a clone or the GitHub template copies
#     .star/memory/ as is — so a memory about developing STAR would arrive in
#     every downstream project as a fact about that project. Upstream's own
#     memories live under the git-ignored .star/memory/local/ whatever their
#     scope (CONTRIBUTING, "Before you commit"); this holds the tracked store to
#     the files the template ships.
section "Upstream memory store ships as its template"
MEMORY_TEMPLATE_FILES='.star/memory/.gitkeep'
tracked_memory="$(git ls-files .star/memory)"
if [[ "${tracked_memory}" == "${MEMORY_TEMPLATE_FILES}" ]]; then
    note ".star/memory/ tracks only the files the template ships"
else
    fail ".star/memory/ tracks more than the template ships; STAR's own memories belong under the git-ignored .star/memory/local/:"
    diff <(printf '%s\n' "${MEMORY_TEMPLATE_FILES}") <(printf '%s\n' "${tracked_memory}") | sed 's/^/      /'
fi

printf '\n'
if (( FAILURES > 0 )); then
    printf '%d check(s) failed.\n' "${FAILURES}"
    exit 1
fi
printf 'All consistency checks passed.\n'
