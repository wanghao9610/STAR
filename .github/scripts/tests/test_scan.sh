#!/usr/bin/env bash
# Offline regressions for the shared STAR flow scanner (.agents/scripts/scan.sh)
# and the six consumer skill shims.
set -euo pipefail
export LC_ALL=C GIT_OPTIONAL_LOCKS=0

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd -P)"
CANONICAL="$ROOT_DIR/.agents/scripts/scan.sh"
SHIMS=(
    "$ROOT_DIR/.agents/skills/star-expt-digest/scripts/scan.sh"
    "$ROOT_DIR/.agents/skills/star-flow-status/scripts/scan.sh"
    "$ROOT_DIR/.agents/skills/star-metd-summarize/scripts/scan.sh"
    "$ROOT_DIR/.agents/skills/star-plan-decomposer/scripts/scan.sh"
    "$ROOT_DIR/.agents/skills/star-plan-executor/scripts/scan.sh"
    "$ROOT_DIR/.agents/skills/star-plan-reviser/scripts/scan.sh"
)

sandbox=$(mktemp -d "${TMPDIR:-/tmp}/star-scan-tests.XXXXXX")
trap 'rm -rf -- "$sandbox"' EXIT
cases=0
fail() { printf 'FAIL scan: %s\n' "$*" >&2; exit 1; }
note() { cases=$((cases + 1)); printf 'ok scan: %s\n' "$*"; }
write() { mkdir -p "$(dirname -- "$project/$1")"; printf '%s' "$2" > "$project/$1"; }
has() { [[ $out == *"$1"* ]] || fail "missing expected text [$1] in output:\n$out"; }
lacks() { [[ $out != *"$1"* ]] || fail "unexpected text [$1] in output:\n$out"; }
snapshot() { (cd "$project" && { find . -print; find . -type f -exec cksum {} +; } | LC_ALL=C sort); }

# 1. Canonical script and all six skill shims are executable and byte-identical.
[[ -x $CANONICAL ]] || fail 'canonical .agents/scripts/scan.sh is not executable'
first_shim=${SHIMS[0]}
for shim in "${SHIMS[@]}"; do
    [[ -x $shim ]] || fail "shim not executable: $shim"
    cmp -s "$first_shim" "$shim" || fail "shim differs from $first_shim: $shim"
done
note 'canonical scan.sh and all six shims are executable and byte-identical'

# 2. Empty project (neither metds/ nor wkdrs/) exits cleanly with guidance.
project="$sandbox/empty"
mkdir -p "$project"
out=$(cd "$project" && bash "$first_shim")
has '(no metds/ or wkdrs/'
note 'empty project exits cleanly'

# 3. Invalid CLI arguments and --bodies-only without sections exit 2.
rc=0
(cd "$project" && bash "$CANONICAL" --unknown >/dev/null 2>&1) || rc=$?
[[ $rc -eq 2 ]] || fail "expected exit 2 on unknown option, got $rc"
rc=0
(cd "$project" && bash "$CANONICAL" --bodies-only >/dev/null 2>&1) || rc=$?
[[ $rc -eq 2 ]] || fail "expected exit 2 on --bodies-only without sections, got $rc"
note 'invalid CLI usage exits 2'

# Build rich fixture exercising plans, runs, dropped/, >6 vs <=6 tables, TBD EN/ZH,
# revision history EN/ZH, trails, bodies, CRLF, and git branches/worktrees.
project="$sandbox/project"
mkdir -p "$project"
git -C "$project" init -q
git -C "$project" config user.name 'Scan Fixture'
git -C "$project" config user.email fixture@example.invalid

write metds/plans/0_root_plan.md $'---\nprefix: "0"\nfinalized: 2026-10-01\nmodel_trail:\n  - {date: 2026-10-01, model: m1, skill: star-plan-coach, scope: initial}\n  - {date: 2026-10-02, model: m2, skill: star-plan-decomposer, scope: split}\nchildren:\n  - 00_short_plan.md\n  - 01_long_plan.md\n  - 02_old_plan.md\n---\n# Root\nSeeded from `metds/ideas/demo_idea.md`.\n\n## Sub-plans\n- 00_short_plan.md\n- 01_long_plan.md\n- (outline) later work\n\n## 3. Tasks\n<!-- comment [TBD] ignored -->\nImplement [TBD] module\nReal task line\n\n## 5. Done criteria\n[TBD] metric\n\n## Revision History\n- 2026-10-02: added sub-plans\n'

write metds/plans/00_short_plan.md $'---\nparent: 0_root_plan.md\nprefix: "00"\nexec_status: done\nexec_runs: [00_short]\n---\n## 3. 任务分解\n【待定】完成模型训练\n已确定的步骤\n\n## 5. 完成判据\n<!-- 【待定】模板注释 -->\n准确率 >= 0.9\n\n## 修订历史\n- 2026-10-05：更新判据\n'

write metds/plans/01_long_plan.md $'---\nparent: 0_root_plan.md\nprefix: "01"\nexec_status: in_progress\nexec_runs: [01_long]\n---\n## 3. Tasks\nRun full grid\n\n## 5. Done\nAll 8 steps done\n\n## 7. 修订记录\n- 2026-10-06：补充网格参数\n'

write metds/plans/dropped/02_old_plan.md $'---\nparent: 0_root_plan.md\nprefix: "02"\ndropped: 2026-10-04 — superseded\nexec_runs: [02_old]\n---\n## 3. Tasks\nOld path\n\n## 5. Done\nOld done\n'

# Run with <=6 data rows (4 rows): body_tally keeps rows verbatim.
write wkdrs/00_short/EXEC_LOG.md $'---\nrun: 00_short\nsource_plan: 00_short_plan.md\nstatus: done\n---\n## Steps\n| Step | Task | Status |\n| --- | --- | --- |\n| 1 | prep | done |\n| 2 | train | done |\n| 3 | eval | done |\n| 4 | report | done |\n\n## Awaiting user\n- [x] `bash done.sh`\n\n## Notes\n- **Plan-level finding** `00_short:PF1` — small finding\n- analysis: not applicable — pure engineering\n<!-- hidden comment\n- [ ] `bash hidden.sh`\n-->\nUpdated on 2026-10-03 and 2026-10-04.\n'

# Run with >6 data rows (8 rows): body_tally summarizes into [tally] histogram,
# keeping un-ticked checkboxes and findings verbatim.
write wkdrs/01_long/EXEC_LOG.md $'---\nrun: 01_long\nsource_plan: 01_long_plan.md\nstatus: in_progress\n---\n## Steps\n| Step | Task | Status |\n| --- | --- | --- |\n| 1 | s1 | done |\n| 2 | s2 | done |\n| 3 | s3 | done |\n| 4 | s4 | done |\n| 5 | s5 | done |\n| 6 | s6 | done |\n| 7 | s7 | blocked |\n| 8 | s8 | pending |\n\n## Awaiting user\n- [x] `bash finished.sh`\n- [ ] `bash pending.sh`\n\n## Notes\n- **方向性信号** `01_long:PF1` — 中文信号\nUpdated 2026-10-06.\n'

# Dropped run with CRLF line endings!
mkdir -p "$project/wkdrs/dropped/02_old"
printf '%s\r\n' \
    '---' 'run: 02_old' 'source_plan: 02_old_plan.md' 'status: abandoned' '---' \
    '## Steps' '| Step | Status |' '| --- | --- |' '| 1 | done |' \
    '## Notes' 'Recorded 2026-10-04.' > "$project/wkdrs/dropped/02_old/EXEC_LOG.md"

# Artifacts inside run directories (live + dropped) and non-run directories.
write wkdrs/00_short/EXPT_ANALYSIS_2026-10-04.md $'---\nrun: 00_short\nverdict: met\n---\n## 1. Summary\nShort run met accuracy target.\n## 2. Metrics\nAcc = 0.92.\n## 3. Details\nNot requested.\n'
write wkdrs/00_short/CODE_REVIEW_2026-10-04.md $'# Code Review\n<!-- model_id: review-model-x\nreview_gate: passed\n-->\n## 1. Verdict\nPassed cleanly.\n'
printf '%s\r\n' \
    '---' 'run: 02_old' 'verdict: abandoned' '---' \
    '## 1. Summary' 'Dropped run summary line.' \
    '## 2. Metrics' 'Acc = 0.51.' > "$project/wkdrs/dropped/02_old/EXPT_ANALYSIS_2026-10-04.md"
write wkdrs/results/results.md $'---\nupdated: 2026-10-06\n---\n# Results\n'
write metds/refs/refs_index.md $'# References\n<!-- model_id: refs-model-z -->\n'
write metds/ideas/demo_idea.md $'---\nfinalized: 2026-10-01\n---\n# Idea\n'

git -C "$project" add .
git -C "$project" commit -qm 'fixture'
git -C "$project" branch 01_long
git -C "$project" branch unrelated-feature
wt="$sandbox/wt_00_short"
git -C "$project" worktree add -qb 00_short "$wt"

# 4. Default scan: model_trail omitted, tbd_counts EN+ZH, idea refs, full body_index, CRLF, read-only.
before=$(snapshot)
out=$(cd "$project" && bash "$CANONICAL")
[[ $(snapshot) == "$before" ]] || fail 'default scan modified fixture'
has '## PLANS —'
has '## RUNS —'
has '## ARTIFACT FRONTMATTER —'
has '## LISTING —'
has '## DIRS —'
has '… (2 model_trail entries omitted)'
has '[idea refs] demo_idea.md '
has '[tbd] §3: 1 TBD / 2 content lines | §5: 1 TBD / 1 content lines'
has '[tbd] §3: 1 TBD / 2 content lines | §5: 0 TBD / 1 content lines'
has '| 7 | s7 | blocked |'
has '[dates seen] 2026-10-03 2026-10-04 '
has '=== wkdrs/dropped/02_old/EXEC_LOG.md'
has 'status: abandoned'
has '=== wkdrs/00_short/EXPT_ANALYSIS_2026-10-04.md'
lacks 'refs-model-z'
lacks '## GIT —'
lacks 'bash hidden.sh'
note 'default scan covers plans, runs, TBD EN/ZH, CRLF, idea refs, and read-only'

# 5. --slim: body_tally (<=6 verbatim, >6 histogram), verbatim un-ticked + findings,
# run-directory artifacts omitted while non-run artifacts kept.
out=$(cd "$project" && bash "$first_shim" --slim)
has '| 4 | report | done |'
has '[tally] 8 data rows | c1: 8 distinct | c2: 8 distinct | c3: blocked×1, done×6, pending×1'
has '[checks] 2 total, 1 un-ticked'
has '- [ ] `bash pending.sh`'
lacks '- [x] `bash finished.sh`'
has '00_short:PF1'
has '01_long:PF1'
has 'analysis: not applicable — pure engineering'
has '=== wkdrs/results/results.md'
has 'artifact(s) inside run directories omitted by --slim'
lacks $'=== wkdrs/00_short/EXPT_ANALYSIS_2026-10-04.md\nrun: 00_short'
note '--slim tallies >6 rows, keeps <=6 rows, preserves checkboxes/findings, omits run artifacts'

# 6. --trails: full model_trail, EN + ZH revision history, header model_id, metds/refs/, no DIRS.
out=$(cd "$project" && bash "$CANONICAL" --trails)
has '# mode: --trails (provenance)'
has 'model: m1'
has 'model: m2'
lacks 'model_trail entries omitted'
has '- 2026-10-02: added sub-plans'
has '- 2026-10-05：更新判据'
has '- 2026-10-06：补充网格参数'
has 'model_id: review-model-x'
has 'model_id: refs-model-z'
lacks '## DIRS —'
lacks '[tbd]'
note '--trails prints full trails, EN/ZH revision history, header model_id, and metds/refs/'

# 7. --bodies + --runs + dropped/ folding.
out=$(cd "$project" && bash "$CANONICAL" --bodies 1,2 --runs 02_old)
has '=== wkdrs/dropped/02_old/EXPT_ANALYSIS_2026-10-04.md'
has '[bodies: sections 1,2]'
has 'Dropped run summary line.'
has 'Acc = 0.51.'
has '[body and dates omitted — outside --runs scope]'
has '[bodies omitted — outside --runs scope]'
lacks 'Short run met accuracy target.'
note '--bodies with --runs folds dropped/ run names cleanly'

# 8. --bodies-only (both --bodies-only --bodies N,N and shorthand --bodies-only N,N)
# omits PLANS/RUNS/LISTING/DIRS, includes run artifacts even with --slim, and honors --runs.
out=$(cd "$project" && bash "$CANONICAL" --slim --bodies-only --bodies 1,2 --runs 00_short,02_old)
has '# mode: --bodies-only (sections 1,2)'
has '## ARTIFACT BODIES — requested sections (1,2)'
has '=== wkdrs/00_short/EXPT_ANALYSIS_2026-10-04.md'
has 'Short run met accuracy target.'
has 'Acc = 0.92.'
has '=== wkdrs/00_short/CODE_REVIEW_2026-10-04.md'
has 'Passed cleanly.'
has '=== wkdrs/dropped/02_old/EXPT_ANALYSIS_2026-10-04.md'
has 'Dropped run summary line.'
lacks 'Not requested.'
lacks '## PLANS —'
lacks '## RUNS —'
lacks '## ARTIFACT FRONTMATTER —'
lacks '## LISTING —'
lacks '## DIRS —'
out2=$(cd "$project" && bash "$CANONICAL" --bodies-only 1,2 --runs 00_short,02_old)
[[ $out == "$out2" ]] || fail 'shorthand --bodies-only N,N differed from --bodies-only --bodies N,N'
out_scoped=$(cd "$project" && bash "$CANONICAL" --bodies-only 1 --runs 02_old)
out=$out_scoped
has 'Dropped run summary line.'
lacks 'Short run met accuracy target.'
has 'artifact(s) outside --runs scope omitted'
note '--bodies-only suppresses index sections, works with --slim and --runs, supports both flag forms'

# 9. --git lists execution branches ([0-9]*_*) and worktrees without modifying repo,
# and degrades gracefully outside a git repository.
before=$(snapshot)
out=$(cd "$project" && bash "$CANONICAL" --slim --git)
[[ $(snapshot) == "$before" ]] || fail '--git scan modified fixture'
has '## GIT — execution branches and worktrees'
has "[branches: git branch --list '[0-9]*_*']"
has '00_short'
has '01_long'
lacks 'unrelated-feature'
has '[worktrees: git worktree list --porcelain]'
has "branch refs/heads/00_short"

nogit="$sandbox/nogit"
mkdir -p "$nogit/metds/plans"
out=$(cd "$nogit" && bash "$CANONICAL" --git)
has '(not a git repository)'
note '--git reports execution branches and worktrees read-only and handles non-git roots'

# 10. Verify every consumer skill shim executes cleanly from project root.
for shim in "${SHIMS[@]}"; do
    out=$(cd "$project" && bash "$shim" --bodies-only 1 --runs 00_short)
    has 'Short run met accuracy target.'
done
note 'all six skill shims dispatch cleanly to .agents/scripts/scan.sh'

printf 'PASS scan: %s cases\n' "$cases"
