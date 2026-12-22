#!/usr/bin/env bash
# Offline regression suite for STAR's canonical unified execs/update.sh.
# Covers: --diff/--dry-run, --ref <sha>, two-pass/three-stage zero-symlink-churn
# extraction, single-pass self-update re-exec, Q7 AGENTS.md/.cursor/rules
# overwrite, Q7 .dsh/hooks.json kept + AST hook_drift + --force, --prune-retired
# (incl. retired *_core.sh), EXTRA_LOCAL reporting, --adopt real git check-ignore
# probing, strict BOM/CRLF .env literal parsing, --harnesses trimming, --skill
# isolation, and PREVIEW_DIR + configure.sh tier stamping.
set -euo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd -P)"
BASH_BIN="${BASH:-bash}"
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/star-update-tests.XXXXXX")"
trap 'rm -rf -- "${WORK_DIR}"' EXIT

UP="${WORK_DIR}/upstream"
DOWN="${WORK_DIR}/project"
mkdir -p "${UP}" "${DOWN}"

fail() {
    printf 'FAIL  test_update: %s\n' "$*" >&2
    exit 1
}

git_q() {
    git -c user.name=STAR -c user.email=star@example.invalid \
        -c init.defaultBranch=main -c core.hooksPath=/dev/null "$@" >/dev/null
}

# Build scratch upstream from the current working tree (preserving symlinks).
(cd "${ROOT_DIR}" && git ls-files -z --cached --others --exclude-standard) |
    while IFS= read -r -d '' rel; do
        if [[ -e "${ROOT_DIR}/${rel}" || -L "${ROOT_DIR}/${rel}" ]]; then
            printf '%s\0' "${rel}"
        fi
    done |
    (cd "${ROOT_DIR}" && COPYFILE_DISABLE=1 tar -cf - --null -T -) | COPYFILE_DISABLE=1 tar -C "${UP}" -xf -
git_q -C "${UP}" init
git_q -C "${UP}" symbolic-ref HEAD refs/heads/main
git_q -C "${UP}" add -A
git_q -C "${UP}" commit -m upstream

# 1. Older downstream project: --diff/--dry-run (exit 2), full update, project
#    files kept, EXTRA_LOCAL reported, plugin arrival/change notices, --diff (exit 0).
KEPT_LOCAL=(
    "execs/scpts/train_baseline.sh"
    "docs/mds/star-workflow/local-note.md"
    ".star/memory/cluster.md"
    ".star/memory/local/host.md"
    ".agents/scripts/obsolete_helper.sh"
)
mkdir -p "${DOWN}/execs"
cp -p "${UP}/execs/run.sh" "${UP}/execs/update.sh" "${DOWN}/execs/"
for rel in "${KEPT_LOCAL[@]}"; do
    [[ ! -e "${UP}/${rel}" ]] || fail "fixture path ${rel} exists upstream"
    mkdir -p "$(dirname -- "${DOWN}/${rel}")"
    printf 'local: %s\n' "${rel}" > "${DOWN}/${rel}"
done
git_q -C "${DOWN}" init
git_q -C "${DOWN}" add -A
git_q -C "${DOWN}" commit -m init

run_upd() {
    local log="$1"; shift
    (cd "${DOWN}" && env -u STAR_HARNESSES -u STAR_PLAN_MODEL -u STAR_EXEC_MODEL -u STAR_READ_MODEL \
        STAR_REPOSITORY="file://${UP}" "${BASH_BIN}" execs/update.sh "$@") > "${log}" 2>&1
}

rc=0
run_upd "${WORK_DIR}/diff1.log" --dry-run || rc=$?
[[ "${rc}" -eq 2 ]] || { cat "${WORK_DIR}/diff1.log" >&2; fail "--dry-run exited ${rc}, expected 2"; }

run_upd "${WORK_DIR}/upd1.log" || { cat "${WORK_DIR}/upd1.log" >&2; fail "initial full update failed"; }
for rel in "${KEPT_LOCAL[@]}"; do
    [[ -f "${DOWN}/${rel}" ]] || fail "full update deleted project file ${rel}"
done
grep -qF 'extra/obsolete file(s) under STAR-managed paths' "${WORK_DIR}/upd1.log" || \
    { cat "${WORK_DIR}/upd1.log" >&2; fail "full update omitted EXTRA_LOCAL notice"; }
grep -qF '.agents/scripts/obsolete_helper.sh' "${WORK_DIR}/upd1.log" || \
    { cat "${WORK_DIR}/upd1.log" >&2; fail "EXTRA_LOCAL omitted .agents/scripts/obsolete_helper.sh"; }
! grep -qF 'docs/mds/star-workflow/local-note.md' "${WORK_DIR}/upd1.log" || \
    { cat "${WORK_DIR}/upd1.log" >&2; fail "EXTRA_LOCAL wrongly flagged unmanaged doc local-note.md"; }
grep -qF '.codex/plugins/star arrived.' "${WORK_DIR}/upd1.log" || \
    { cat "${WORK_DIR}/upd1.log" >&2; fail "full update omitted Codex plugin arrival notice"; }
grep -qF 'bash .dsh/hooks/install.sh' "${WORK_DIR}/upd1.log" || \
    { cat "${WORK_DIR}/upd1.log" >&2; fail "full update omitted DSH hooks install notice"; }
grep -qF 'bash .kimi-code/hooks/install.sh' "${WORK_DIR}/upd1.log" || \
    { cat "${WORK_DIR}/upd1.log" >&2; fail "full update omitted Kimi hooks install notice"; }
# The one exception is a placeholder for updaters released before 2026-12-22, which stop
# when this path is missing upstream. It must stay upstream and never reach a project.
PLACEHOLDER=".pi/extensions/star-plan-mode/README.md"
[[ -f "${UP}/${PLACEHOLDER}" ]] || fail "upstream dropped ${PLACEHOLDER}, which older updaters require"
[[ ! -e "${DOWN}/${PLACEHOLDER}" ]] || fail "full update delivered the upstream-only ${PLACEHOLDER}"
# Every tracked harness + .agents file must be present and match upstream bytes.
while IFS= read -r rel; do
    [[ -n "${rel}" ]] || continue
    [[ "${rel}" != "${PLACEHOLDER}" ]] || continue
    [[ -f "${DOWN}/${rel}" ]] || fail "full update omitted ${rel}"
    cmp -s "${UP}/${rel}" "${DOWN}/${rel}" || fail "full update byte mismatch on ${rel}"
done < <(git -C "${UP}" ls-files .agy .claude .codex .cursor .devin .dsh .kimi-code .pi .qwen .agents AGENTS.md)

rc=0
run_upd "${WORK_DIR}/diff2.log" --diff || rc=$?
[[ "${rc}" -eq 0 ]] || { cat "${WORK_DIR}/diff2.log" >&2; fail "--diff after full update exited ${rc}, expected 0"; }

git_q -C "${DOWN}" add -A
git_q -C "${DOWN}" commit -m synced

# No-op update must not spam plugin/hook reinstall notices; editing a Codex plugin file must trigger changed notice.
run_upd "${WORK_DIR}/noop.log" || { cat "${WORK_DIR}/noop.log" >&2; fail "no-op update failed"; }
! grep -qF '.codex/plugins/star' "${WORK_DIR}/noop.log" || fail "no-op update emitted Codex plugin notice"
! grep -qF 'bash .dsh/hooks/install.sh' "${WORK_DIR}/noop.log" || fail "no-op update emitted DSH hooks notice"
printf 'local extra\n' > "${DOWN}/.codex/plugins/star/local_extra.txt"
printf '\n<!-- edit -->\n' >> "${DOWN}/.codex/plugins/star/skills/star/SKILL.md"
git_q -C "${DOWN}" add -A
git_q -C "${DOWN}" commit -m plugin-edit
run_upd "${WORK_DIR}/plug.log" --harnesses codex || { cat "${WORK_DIR}/plug.log" >&2; fail "codex plugin update failed"; }
grep -qF '.codex/plugins/star changed.' "${WORK_DIR}/plug.log" || \
    { cat "${WORK_DIR}/plug.log" >&2; fail "codex plugin update omitted reinstall notice"; }
[[ -f "${DOWN}/.codex/plugins/star/local_extra.txt" ]] || fail "update deleted local file inside .codex/plugins/star"
git_q -C "${DOWN}" add -A
git_q -C "${DOWN}" commit -m plugin-synced

# 2. Q7 policy: AGENTS.md & .cursor/rules/agent-instructions.mdc overwritten on
#    ordinary update; .dsh/hooks.json kept with AST hook_drift + custom hook
#    preservation and overwritten only with --force.
printf '\n<!-- committed agents edit -->\n' >> "${DOWN}/AGENTS.md"
printf '\n<!-- committed cursor rule edit -->\n' >> "${DOWN}/.cursor/rules/agent-instructions.mdc"
git_q -C "${DOWN}" add AGENTS.md .cursor/rules/agent-instructions.mdc
git_q -C "${DOWN}" commit -m custom-agents
rc=0
run_upd "${WORK_DIR}/q7-diff.log" --diff --harnesses cursor || rc=$?
[[ "${rc}" -eq 2 ]] || { cat "${WORK_DIR}/q7-diff.log" >&2; fail "Q7 AGENTS.md --diff exited ${rc}, expected 2"; }
grep -qF '  differs  AGENTS.md' "${WORK_DIR}/q7-diff.log" || fail "--diff did not flag AGENTS.md as differs"
grep -qF '  differs  .cursor/rules/agent-instructions.mdc' "${WORK_DIR}/q7-diff.log" || fail "--diff did not flag agent-instructions.mdc as differs"

run_upd "${WORK_DIR}/q7-upd.log" --harnesses cursor || { cat "${WORK_DIR}/q7-upd.log" >&2; fail "Q7 cursor update failed"; }
cmp -s "${UP}/AGENTS.md" "${DOWN}/AGENTS.md" || fail "Q7 ordinary update did not overwrite AGENTS.md"
cmp -s "${UP}/.cursor/rules/agent-instructions.mdc" "${DOWN}/.cursor/rules/agent-instructions.mdc" || \
    fail "Q7 ordinary update did not overwrite .cursor/rules/agent-instructions.mdc"
git_q -C "${DOWN}" add AGENTS.md .cursor/rules/agent-instructions.mdc
git_q -C "${DOWN}" commit -m q7-restored

# Uncommitted edit to AGENTS.md must be refused without --force.
printf '\n<!-- dirty agents -->\n' >> "${DOWN}/AGENTS.md"
if run_upd "${WORK_DIR}/q7-dirty.log" --harnesses none; then
    fail "update overwrote uncommitted AGENTS.md without --force"
fi
grep -qF 'uncommitted changes' "${WORK_DIR}/q7-dirty.log" || fail "dirty AGENTS.md missing refusal message"
git_q -C "${DOWN}" checkout -- AGENTS.md

# Q7 .dsh/hooks.json: kept on ordinary update with AST hook_drift, custom hook preserved, overwritten on --force.
(cd "${DOWN}" && source .agents/scripts/json.sh && star_json_eval '
    pre = at(r, "hooks.PreToolUse[0].hooks[0]"); put(pre, "timeout", number(10))
    ss = at(r, "hooks.SessionStart[0].hooks")
    custom = object(); put(custom, "type", string("command")); put(custom, "command", string(".dsh/hooks/my_custom.sh"))
    add(ss, custom); print json(r)' < "${UP}/.dsh/hooks.json" > "${DOWN}/.dsh/hooks.json") || \
    fail "failed to build drifted .dsh/hooks.json"
git_q -C "${DOWN}" add .dsh/hooks.json
git_q -C "${DOWN}" commit -m drifted-dsh-hooks

rc=0
run_upd "${WORK_DIR}/dsh-diff.log" --diff --harnesses dsh || rc=$?
[[ "${rc}" -eq 0 ]] || { cat "${WORK_DIR}/dsh-diff.log" >&2; fail "drifted kept .dsh/hooks.json --diff exited ${rc}, expected 0"; }
grep -qF '  config   .dsh/hooks.json' "${WORK_DIR}/dsh-diff.log" || fail "--diff did not classify .dsh/hooks.json as kept config"
grep -qF 'star_commit_guard.sh (outdated registration)' "${WORK_DIR}/dsh-diff.log" || \
    { cat "${WORK_DIR}/dsh-diff.log" >&2; fail "AST hook_drift did not detect drifted .dsh/hooks.json"; }
! grep -qF 'my_custom.sh' "${WORK_DIR}/dsh-diff.log" || fail "AST hook_drift flagged custom hook in .dsh/hooks.json"

run_upd "${WORK_DIR}/dsh-upd.log" --harnesses dsh || { cat "${WORK_DIR}/dsh-upd.log" >&2; fail "dsh ordinary update failed"; }
grep -qF 'my_custom.sh' "${DOWN}/.dsh/hooks.json" || fail "ordinary update overwrote kept .dsh/hooks.json"
grep -qF 'star_commit_guard.sh (outdated registration)' "${WORK_DIR}/dsh-upd.log" || \
    fail "ordinary update omitted .dsh/hooks.json AST drift warning"
! grep -qF 'bash .dsh/hooks/install.sh' "${WORK_DIR}/dsh-upd.log" || \
    fail "kept drifted .dsh/hooks.json spuriously triggered DSH hooks reinstall notice"

run_upd "${WORK_DIR}/dsh-force.log" --force --harnesses dsh || { cat "${WORK_DIR}/dsh-force.log" >&2; fail "dsh --force update failed"; }
cmp -s "${UP}/.dsh/hooks.json" "${DOWN}/.dsh/hooks.json" || fail "--force did not overwrite .dsh/hooks.json"
grep -qF 'bash .dsh/hooks/install.sh' "${WORK_DIR}/dsh-force.log" || fail "--force overwrite of .dsh/hooks.json omitted DSH hooks notice"
git_q -C "${DOWN}" add .dsh/hooks.json
git_q -C "${DOWN}" commit -m dsh-restored

# Missing .dsh/hooks.json is re-installed on ordinary update.
rm -f "${DOWN}/.dsh/hooks.json"
git_q -C "${DOWN}" add -u .dsh/hooks.json
git_q -C "${DOWN}" commit -m drop-dsh-hooks
run_upd "${WORK_DIR}/dsh-reinstall.log" --harnesses dsh || { cat "${WORK_DIR}/dsh-reinstall.log" >&2; fail "dsh reinstall failed"; }
cmp -s "${UP}/.dsh/hooks.json" "${DOWN}/.dsh/hooks.json" || fail "missing .dsh/hooks.json was not installed"
grep -qF 'Installed .dsh/hooks.json (hook registration)' "${WORK_DIR}/dsh-reinstall.log" || \
    fail "missing .dsh/hooks.json install log absent"
git_q -C "${DOWN}" add .dsh/hooks.json
git_q -C "${DOWN}" commit -m dsh-reinstalled

# 3. --prune-retired with Phase 1 retired *_core.sh AND Phase 7 retired *_zh / underscore refs (no duplicate EXTRA_LOCAL noise).
rm -f "${DOWN}/.agents/scripts/obsolete_helper.sh"
printf '# retired core\n' > "${DOWN}/.agents/scripts/commit_guard_core.sh"
printf '# retired core\n' > "${DOWN}/.agents/scripts/memory_core.sh"
printf '# retired zh ref\n' > "${DOWN}/.agents/skills/star-flow-status/references/status_spec_zh.md"
printf '# retired underscore ref\n' > "${DOWN}/.agents/skills/star-flow-status/references/status_spec.md"
git_q -C "${DOWN}" add -A
git_q -C "${DOWN}" commit -m retired-core
run_upd "${WORK_DIR}/ret-upd.log" --harnesses none || { cat "${WORK_DIR}/ret-upd.log" >&2; fail "update with retired core failed"; }
grep -qF 'commit_guard_core.sh' "${WORK_DIR}/ret-upd.log" || fail "retired commit_guard_core.sh not reported"
grep -qF 'status_spec_zh.md' "${WORK_DIR}/ret-upd.log" || fail "retired status_spec_zh.md not reported"
grep -qF 'status_spec.md' "${WORK_DIR}/ret-upd.log" || fail "retired status_spec.md not reported"
! grep -qF 'extra/obsolete file(s)' "${WORK_DIR}/ret-upd.log" || \
    { cat "${WORK_DIR}/ret-upd.log" >&2; fail "retired paths were double-reported in EXTRA_LOCAL"; }
[[ -f "${DOWN}/.agents/scripts/commit_guard_core.sh" ]] || fail "ordinary update deleted retired path without --prune-retired"
rc=0
run_upd "${WORK_DIR}/ret-diff.log" --dry-run --prune-retired --harnesses none || rc=$?
[[ "${rc}" -eq 2 ]] || fail "--dry-run --prune-retired exited ${rc}, expected 2"
run_upd "${WORK_DIR}/ret-prune.log" --prune-retired --harnesses none || { cat "${WORK_DIR}/ret-prune.log" >&2; fail "--prune-retired failed"; }
[[ ! -e "${DOWN}/.agents/scripts/commit_guard_core.sh" && ! -e "${DOWN}/.agents/scripts/memory_core.sh" && \
   ! -e "${DOWN}/.agents/skills/star-flow-status/references/status_spec_zh.md" && \
   ! -e "${DOWN}/.agents/skills/star-flow-status/references/status_spec.md" ]] || \
    fail "--prune-retired did not delete retired Phase 1 / Phase 7 artifacts"
git_q -C "${DOWN}" add -A
git_q -C "${DOWN}" commit -m pruned-core

# 4. Zero-symlink-churn staged extraction, --ref <sha> commit pinning/rollback,
#    whitespace-trimmed --harnesses, and single-pass self-update re-exec.
UP2="${WORK_DIR}/upstream2"
SYM="${WORK_DIR}/sym-project"
mkdir -p "${UP2}" "${SYM}"
(cd "${UP}" && COPYFILE_DISABLE=1 tar -cf - .) | COPYFILE_DISABLE=1 tar -C "${UP2}" -xf -
(cd "${UP}" && COPYFILE_DISABLE=1 tar -cf - .) | COPYFILE_DISABLE=1 tar -C "${SYM}" -xf -
SHA1="$(git -C "${UP2}" rev-parse HEAD)"

[[ -L "${SYM}/.cursor/skills/star-flow-status/references/status-spec.md" ]] || fail "fixture missing .cursor symlink"
[[ -L "${SYM}/.agents/skills/star-flow-status/agents/openai.yaml" ]] || fail "fixture missing openai.yaml symlink"

# Clean update on symlink clone: 0 git diff, symlinks preserved.
(cd "${SYM}" && env -u STAR_HARNESSES STAR_REPOSITORY="file://${UP2}" "${BASH_BIN}" execs/update.sh) > "${WORK_DIR}/sym-clean.log" 2>&1 || \
    { cat "${WORK_DIR}/sym-clean.log" >&2; fail "clean symlink update failed"; }
[[ -L "${SYM}/.cursor/skills/star-flow-status/references/status-spec.md" ]] || fail "clean update broke .cursor symlink"
[[ -L "${SYM}/.agents/skills/star-flow-status/agents/openai.yaml" ]] || fail "clean update broke openai.yaml symlink"
[[ -z "$(git -C "${SYM}" status --porcelain)" ]] || { git -C "${SYM}" status --porcelain >&2; fail "clean symlink update caused git churn"; }

# Whitespace-trimmed --harnesses and STAR_HARNESSES.
for spec in " all " " none " " claude , pi "; do
    rc=0
    (cd "${SYM}" && env -u STAR_HARNESSES STAR_REPOSITORY="file://${UP2}" "${BASH_BIN}" execs/update.sh --diff --harnesses "${spec}") \
        > "${WORK_DIR}/ws.log" 2>&1 || rc=$?
    [[ "${rc}" -eq 0 ]] || { cat "${WORK_DIR}/ws.log" >&2; fail "whitespace --harnesses '${spec}' exited ${rc}"; }
done
rc=0
(cd "${SYM}" && STAR_HARNESSES=" cursor " STAR_REPOSITORY="file://${UP2}" "${BASH_BIN}" execs/update.sh --diff) > "${WORK_DIR}/ws-env.log" 2>&1 || rc=$?
[[ "${rc}" -eq 0 ]] || { cat "${WORK_DIR}/ws-env.log" >&2; fail "whitespace STAR_HARNESSES exited ${rc}"; }

# Upstream commit v2 modifies AGENTS.md, .agents/skills/star-flow-status/references/status-spec.md,
# AND .codex/skills/star-flow-status/agents/openai.yaml.
printf '\n<!-- upstream v2 agents -->\n' >> "${UP2}/AGENTS.md"
printf '\n<!-- upstream v2 ref -->\n' >> "${UP2}/.agents/skills/star-flow-status/references/status-spec.md"
printf '# upstream v2 yaml\n' >> "${UP2}/.codex/skills/star-flow-status/agents/openai.yaml"
git_q -C "${UP2}" add AGENTS.md .agents/skills/star-flow-status/references/status-spec.md .codex/skills/star-flow-status/agents/openai.yaml
git_q -C "${UP2}" commit -m 'upstream v2'
SHA2="$(git -C "${UP2}" rev-parse HEAD)"
SHA2_SHORT="${SHA2:0:10}"

(cd "${SYM}" && env -u STAR_HARNESSES STAR_REPOSITORY="file://${UP2}" "${BASH_BIN}" execs/update.sh --ref "${SHA2_SHORT}") \
    > "${WORK_DIR}/sha2.log" 2>&1 || { cat "${WORK_DIR}/sha2.log" >&2; fail "--ref <short-sha2> update failed"; }
grep -qF '<!-- upstream v2 agents -->' "${SYM}/AGENTS.md" || fail "--ref <sha2> did not pull v2 AGENTS.md"
grep -qF '<!-- upstream v2 ref -->' "${SYM}/.cursor/skills/star-flow-status/references/status-spec.md" || fail "--ref <sha2> did not pull v2 ref through symlink"
grep -qF '# upstream v2 yaml' "${SYM}/.codex/skills/star-flow-status/agents/openai.yaml" || fail "--ref <sha2> did not pull v2 openai.yaml"
[[ -L "${SYM}/.cursor/skills/star-flow-status/references/status-spec.md" ]] || fail "update broke .cursor symlink when target ref changed"
[[ -L "${SYM}/.agents/skills/star-flow-status/agents/openai.yaml" ]] || fail "update broke openai.yaml symlink when .codex manifest changed"
git_q -C "${SYM}" add -A
git_q -C "${SYM}" commit -m synced-v2

# Rollback to SHA1 via positional SHA.
(cd "${SYM}" && env -u STAR_HARNESSES STAR_REPOSITORY="file://${UP2}" "${BASH_BIN}" execs/update.sh "${SHA1}") \
    > "${WORK_DIR}/sha1.log" 2>&1 || { cat "${WORK_DIR}/sha1.log" >&2; fail "positional <sha1> rollback failed"; }
! grep -qF '<!-- upstream v2 agents -->' "${SYM}/AGENTS.md" || fail "<sha1> rollback did not restore v1 AGENTS.md"
! grep -qF '<!-- upstream v2 ref -->' "${SYM}/.cursor/skills/star-flow-status/references/status-spec.md" || fail "<sha1> rollback did not restore v1 ref"
[[ -L "${SYM}/.cursor/skills/star-flow-status/references/status-spec.md" ]] || fail "rollback broke .cursor symlink"
[[ -L "${SYM}/.agents/skills/star-flow-status/agents/openai.yaml" ]] || fail "rollback broke openai.yaml symlink"

# Single-pass self-update re-exec (STAR_UPDATE_REEXEC=1).
SELF_PROJ="${WORK_DIR}/self-project"
mkdir -p "${SELF_PROJ}"
(cd "${UP}" && COPYFILE_DISABLE=1 tar -cf - .) | COPYFILE_DISABLE=1 tar -C "${SELF_PROJ}" -xf -
printf '\n# older local updater\n' >> "${SELF_PROJ}/execs/update.sh"
git_q -C "${SELF_PROJ}" add execs/update.sh
git_q -C "${SELF_PROJ}" commit -m old-updater
(cd "${SELF_PROJ}" && env -u STAR_HARNESSES STAR_REPOSITORY="file://${UP2}" "${BASH_BIN}" execs/update.sh --ref "${SHA2}" --harnesses none) \
    > "${WORK_DIR}/self.log" 2>&1 || { cat "${WORK_DIR}/self.log" >&2; fail "self-update re-exec failed"; }
[[ "$(grep -Fc 'execs/update.sh updated from upstream; re-running once with the new updater.' "${WORK_DIR}/self.log")" -eq 1 ]] || \
    { cat "${WORK_DIR}/self.log" >&2; fail "self-update did not re-exec exactly once"; }
cmp -s "${UP2}/execs/update.sh" "${SELF_PROJ}/execs/update.sh" || fail "self-update did not replace execs/update.sh"
cmp -s "${UP2}/AGENTS.md" "${SELF_PROJ}/AGENTS.md" || fail "self-update re-exec did not finish syncing AGENTS.md"

# 5. --adopt real git check-ignore probe, kept AGENTS.md note, UTF-8 BOM/CRLF
#    .env parsing, and strict shell-injection refusal.
ADOPT_DIR="${WORK_DIR}/adopt-project"
mkdir -p "${ADOPT_DIR}"
git_q -C "${ADOPT_DIR}" init
printf '# Custom Project Rules\n\nKeep these during adopt.\n' > "${ADOPT_DIR}/AGENTS.md"
# Negation !datas/* fools naive regex greps, while real git check-ignore catches it!
printf 'datas/*\n!datas/*\ninits/\nwkdrs/\n.star/memory/local/\n' > "${ADOPT_DIR}/.gitignore"
# UTF-8 BOM + CRLF .env.
printf '\357\273\277STAR_REPOSITORY=\x27file://%s\x27\r\nSTAR_HARNESSES=pi\r\n' "${UP}" > "${ADOPT_DIR}/.env"

(cd "${ADOPT_DIR}" && env -u STAR_HARNESSES -u STAR_REPOSITORY "${BASH_BIN}" "${UP}/execs/update.sh" --adopt) \
    > "${WORK_DIR}/adopt.log" 2>&1 || { cat "${WORK_DIR}/adopt.log" >&2; fail "--adopt with BOM/CRLF .env failed"; }
grep -qF 'Keep these during adopt.' "${ADOPT_DIR}/AGENTS.md" || fail "--adopt overwrote existing AGENTS.md"
grep -qF "Adopt keeps it, but a later 'bash execs/update.sh' overwrites it." "${WORK_DIR}/adopt.log" || \
    { cat "${WORK_DIR}/adopt.log" >&2; fail "--adopt omitted Q7 AGENTS.md future-overwrite note"; }
for miss in '.env' 'datas/' '.pi/npm/' '.pi/git/' '.pi/sessions/'; do
    grep -qF "${miss}" "${WORK_DIR}/adopt.log" || \
        { cat "${WORK_DIR}/adopt.log" >&2; fail "--adopt real git check-ignore missed unignored ${miss}"; }
done
[[ ! -d "${ADOPT_DIR}/.claude" ]] || fail "--adopt ignored BOM/CRLF STAR_HARNESSES=pi from .env"

# Strict .env literal parser must reject command substitution without executing it.
BAD_ENV="${WORK_DIR}/bad-env"
mkdir -p "${BAD_ENV}/execs"
cp -p "${UP}/execs/run.sh" "${UP}/execs/update.sh" "${BAD_ENV}/execs/"
printf 'STAR_REPOSITORY=$(touch "%s/pwned")\n' "${WORK_DIR}" > "${BAD_ENV}/.env"
if (cd "${BAD_ENV}" && env -u STAR_REPOSITORY "${BASH_BIN}" execs/update.sh --diff) > "${WORK_DIR}/badenv.log" 2>&1; then
    fail "update.sh accepted shell expansion in .env"
fi
[[ ! -e "${WORK_DIR}/pwned" ]] || fail "update.sh executed shell code from .env"
grep -qF 'shell expansion is unsupported' "${WORK_DIR}/badenv.log" || fail "bad .env missing expected diagnostic"

# 6. PREVIEW_DIR + configure.sh tier stamping & --skill isolation (leaves AGENTS.md untouched).
TIER_DIR="${WORK_DIR}/tier-project"
mkdir -p "${TIER_DIR}"
git_q -C "${TIER_DIR}" init
printf 'STAR_REPOSITORY=\x27file://%s\x27\nSTAR_HARNESSES=claude,pi\nSTAR_READ_MODEL=claude:haiku\n' "${UP}" > "${TIER_DIR}/.env"
(cd "${TIER_DIR}" && env -u STAR_HARNESSES -u STAR_REPOSITORY "${BASH_BIN}" "${UP}/execs/update.sh" --adopt) \
    > "${WORK_DIR}/tier-adopt.log" 2>&1 || { cat "${WORK_DIR}/tier-adopt.log" >&2; fail "tier adopt failed"; }
grep -Eq '^model: "?haiku"?$' "${TIER_DIR}/.claude/skills/star-flow-status/SKILL.md" || \
    fail "adopt + configure.sh did not stamp model: haiku"
git_q -C "${TIER_DIR}" add -A
git_q -C "${TIER_DIR}" commit -m tier-init
# --diff must exit 0 even though upstream has model: sonnet (PREVIEW_DIR stamps model: haiku).
rc=0
(cd "${TIER_DIR}" && env -u STAR_HARNESSES -u STAR_REPOSITORY "${BASH_BIN}" execs/update.sh --diff) \
    > "${WORK_DIR}/tier-diff.log" 2>&1 || rc=$?
[[ "${rc}" -eq 0 ]] || { cat "${WORK_DIR}/tier-diff.log" >&2; fail "tier-stamped --diff exited ${rc}, expected 0"; }

# --skill leaves AGENTS.md untouched while updating the named skill + Pi prompt/runtime + re-stamping tier.
printf '\n<!-- local agents note -->\n' >> "${TIER_DIR}/AGENTS.md"
rm -f "${TIER_DIR}/.pi/prompts/star-flow-status.md"
git_q -C "${TIER_DIR}" add -A
git_q -C "${TIER_DIR}" commit -m skill-prep
(cd "${TIER_DIR}" && env -u STAR_HARNESSES -u STAR_REPOSITORY "${BASH_BIN}" execs/update.sh --skill star-flow-status) \
    > "${WORK_DIR}/skill-upd.log" 2>&1 || { cat "${WORK_DIR}/skill-upd.log" >&2; fail "--skill update failed"; }
grep -qF '<!-- local agents note -->' "${TIER_DIR}/AGENTS.md" || fail "--skill overwrote AGENTS.md"
[[ -f "${TIER_DIR}/.pi/prompts/star-flow-status.md" ]] || fail "--skill did not restore .pi/prompts/star-flow-status.md"
grep -Eq '^model: "?haiku"?$' "${TIER_DIR}/.claude/skills/star-flow-status/SKILL.md" || \
    fail "--skill did not re-stamp model: haiku via configure.sh"

echo 'PASS test_update: Q7 AGENTS/Cursor overwrite, .dsh/hooks.json AST drift, --ref <sha>, zero symlink churn, self-update re-exec, --prune-retired, --adopt check-ignore, BOM/CRLF .env, --skill & configure.sh'
