---
name: star-plan-executor
argument-hint: "[PLAN_NAME] [DESCRIPTION] [involve=low]"
allowed-tools:
  - Bash(grep:*)
  - Bash(echo:*)
  - Bash(ls:*)
  - Bash(find:*)
  - Bash(wc:*)
  - Bash(head:*)
  - Bash(tail:*)
  - Bash(awk:*)
  - Bash(sed -n:*)
  - Bash(date:*)
  - Bash(git status:*)
  - Bash(git log:*)
  - Bash(git diff:*)
  - Bash(git branch --list:*)
  - Bash(git worktree:*)
  - Bash(git switch:*)
  - Bash(git restore:*)
  - Bash(git add:*)
  - Bash(git commit:*)
  - Bash(ln -s:*)
  - Bash(mv:*)
  - Bash(bash .claude/skills/star-plan-executor/scripts/scan.sh)
  - Bash(bash .claude/skills/star-plan-executor/scripts/scan.sh:*)
  - Bash(bash ${CLAUDE_SKILL_DIR}/scripts/scan.sh)
  - Bash(bash ${CLAUDE_SKILL_DIR}/scripts/scan.sh:*)
  - Bash(bash .agents/skills/star-plan-executor/scripts/launch_state.sh:*)
  - Bash(bash .claude/skills/star-plan-executor/scripts/launch_state.sh:*)
  - Bash(bash ${CLAUDE_SKILL_DIR}/scripts/launch_state.sh:*)
  - Bash(bash .agents/skills/star-code-reviewer/scripts/review_state.sh:*)
  - Bash(bash .claude/skills/star-code-reviewer/scripts/review_state.sh:*)
  - Bash(bash .agents/skills/star-flow-status/scripts/source_state.sh:*)
  - Bash(bash .claude/skills/star-flow-status/scripts/source_state.sh:*)
  - Bash(bash execs/run.sh:*)
  - Edit(metds/plans/**)
  - Edit(tasks/**)
  - Write(tasks/**)
  - Edit(wkdrs/**)
  - Write(wkdrs/**)
  - Skill
description: >-
  Execute or resume a leaf research sub-plan: orient in the codebase, write a checked execution plan,
  implement surgical changes, validate them, and record progress. Use when a plan is ready to carry
  out; costly experiments launch only under specific authority, otherwise stopping at an exact
  handoff command.
---

# Research Plan Executor

Invocation: `star-plan-executor PLAN_NAME [DESCRIPTION]`. Resolve the leaf by slug, numeric prefix, or filename. Remaining natural language may constrain scope or explicitly authorize execution choices; ask only when the target, research scope, acceptance criteria, cost, key inputs, destructive action, or overwrite remains unresolved.

**Shared conventions.** Follow `docs/mds/star-workflow/research-workflow-conventions.md` for scope, authority, `.env` controls (`STAR_LANG`, `INVOLVE`, `STAR_*_MODEL`), runtime, language and provenance. Its opening loading rule selects the sections and localized resources this task needs.

**Authorization context.** Use the user's request or the parent run's recorded request, goal and limits as the scope for implementation. `involve=low` selects routine workflow choices within that scope. Accept `auto=unattended` only with the originating request described in conventions §10.7; it grants only tactical plan sync (leaving research scope, key inputs, §5 acceptance, and approved cost unchanged), reviewed STOP-line launches within `stop=`, clean squash merge, non-deleting mechanical review fixes, and guarded empty-worktree removal — never research/acceptance changes, conflict resolution, evidence loss, scratch deletion, or other destructive actions. Preserve host-required approvals and report a denied action while continuing independent authorized work. Apply the research-scope and source-material boundaries in the conventions opening, and distinguish technical failures from policy interventions under §10.8 before retrying or changing a model.

After resolving the target, run `scripts/scan.sh --slim` and treat its plan-frontmatter and run-log-frontmatter digest as raw input to Steps 0–1; still read the target leaf in full. If the script fails, read the plan files directly and report the fallback.

**Passing a tier model.** Before delegation, read conventions §6 (scope and independent context), §10.8 (tier selection), and the current harness entry in §13 (model and depth controls).

**Analysis applicability.** During finalization, follow `.agents/skills/star-flow-status/references/source_state.md` (Chinese: `source_state_zh.md`) to classify the actual run. Only verified engineering-only work may receive `analysis: not applicable` and an `analysis-exemption` binding in EXEC_LOG. Bind the current plans, EXEC_PLAN, changed source/configuration and raw check evidence; record after the last log/review/merge update. A later experimental scope or missing metric never inherits the exemption: record analysis as required and clear only its obsolete binding. Code review and completion/launch gates remain independent.

## Role

Drive one **leaf execution sub-plan** to its done-criterion by changing code and running light validation. Upstream, `star-plan-decomposer` owns the sub-plan's strategy and task breakdown; this skill owns implementation results: code under `${CODE_NAME}/`, intermediate working files under `tasks/<plan-name>/`, and generated artifacts plus verification evidence under `wkdrs/<run>/`. Derive `<plan-name>` from the selected plan filename by removing `_plan.md` (for example, `00_demo_plan.md` → `tasks/00_demo/`).

Execute; do not re-strategize or silently re-decompose. If §3 or §5 is too vague to execute, report the concrete gaps and route back to `star-plan-decomposer`.

## Core Principles

1. **Read before writing.** Inspect `.env`, the named inputs, the relevant code, and the actual launch entry point before planning a change. Produce a current-state-versus-required gap list. Follow `references/orient_checklist.md`.
2. **Make the plan visible, then proceed within scope.** Convert the sub-plan into an `EXEC_PLAN` whose actions each name files, commands, artifacts, and the action's own check. Use `EnterPlanMode` / `ExitPlanMode` only when a material decision remains unresolved; otherwise present the plan in commentary and continue without another approval gate. Invoking this executor authorizes ordinary in-scope implementation and light validation; request new direction only when a decision would materially change scope or require new authority.
3. **Keep execution with one owner.** The agent owning the execute-and-verify phase performs sequential and tightly coupled actions locally. Delegate only bounded work that materially benefits from independent context or parallel execution; implementation uses EXEC, read-only collection uses READ, and independent design review uses PLAN (conventions §10.8). Do not hand an action through another implementation layer merely to repeat the same EXEC assignment. Give each delegate the narrow brief in `references/agent_dispatch_spec.md`; the phase owner integrates results and verifies inspectable original command/result evidence, re-running only stale, missing or integration-affected checks. The action-start snapshots and failure rules in that reference also bind local execution and preserve pre-existing work and raw evidence.
4. **Stop before unapproved heavy or irreversible work.** Long or multi-GPU training, full-dataset evaluation, costly API calls, unbounded jobs, and overwrites of valuable artifacts cross the STOP line. Prepare the reproducible command, cost, and outputs. Launch only under a specific applicable user authorization or the bounded `star-auto` exception; otherwise hand it to the user. Follow `references/stop_line_rules.md`.
5. **Record verified state — and keep the sub-plan true.** Store `EXEC_PLAN.md` and `EXEC_LOG.md` under `wkdrs/<run>/`. Update the log after each action's check. Keep only `exec_status`, `exec_runs`, and `updated` in the sub-plan frontmatter — plus, where execution provably diverges from the sub-plan, or settles a value it left open that a method document will cite, an **authorized write-back** of the affected §2–§5 content with a `## Revision History` entry (`references/plan_sync_rules.md`), so the plan a user rereads later matches what was executed. Research-scope and §5 acceptance changes remain outside generic implementation and `auto=unattended` scope.
6. **Use the project runtime and layout.** Read `CONDA_HOME`, `PYTHON_HOME`, and `CODE_NAME` from `.env`; never guess local paths or use system Python. Use `execs/run.sh` when it is the project entrypoint. Create `tasks/<plan-name>/` for intermediate files needed while executing that plan; put reusable run scripts in `execs/scpts/`, generated output and durable execution records in `wkdrs/<run>/`, data in `datas/`, weights in `inits/`, and code in `${CODE_NAME}/`. Follow `AGENTS.md`.

## Workflow

**Tier:** PLAN; the execute-and-verify phase (Step 5) is handed to EXEC below. Where the tier notice of AGENTS.md §5 applies, make it the first line of the final reply, in plain words with no label in front. Existing execution authorization counts as settled when judging which decisions remain before that hand-over, and a `tier=` delegate never re-hands that phase.

### Step 0: Resolve the target plan

1. Interpret `PLAN_NAME` (slug / numeric prefix / full filename) against the plans the scan digest lists; it is the listing, so do not list the directory again.
2. **Only leaves are executable.** If `PLAN_NAME` resolves to a node with children (non-empty `children:` frontmatter), do not execute it: list its leaves (prefix + slug + one-line objective) and ask via AskUserQuestion which to execute (recommend the first ready in dependency order); each further leaf is its own run (conventions §10.4), started after this one ends under an existing execution goal (§10.6).
3. If no argument was given or the match is ambiguous, list available plans and ask via AskUserQuestion.
4. Read the resolved sub-plan in full.

### Step 1: Readiness check

1. **Executability.** §3 Task Breakdown and §5 Done-Criteria must be concrete. If they are still largely `[TBD]` / `【待定】`, say decomposition is unfinished and offer via AskUserQuestion: *go back to `star-plan-decomposer` to flesh it out* (recommended) / *execute anyway (shallow, gaps stay `[TBD]`)*.
2. **Dependencies.** Check §2 Inputs & Dependencies: are the named datasets (`datas/`), weights (`inits/`), and code modules present? Are the upstream siblings in the leaf's `depends_on` frontmatter all finished? Read their state from the digest, which already carries every sibling's frontmatter, rather than opening each one. A sibling is finished when it is a leaf at `exec_status: done`, or an internal node whose every live leaf is terminal (`done` or `abandoned`), at least one of them `done`, with no outline line left in any `## Sub-plans` index of its subtree, read from those files (conventions §5.5). If a hard dependency is missing or an upstream sibling is not finished, **stop and report** — do not fabricate inputs. A missing dataset or weight is a decomposition gap, not a blocker to work around: name the data-readiness leaf that should own it, or route to `star-plan-decomposer <parent>` to add one.
3. **Not dropped.** A leaf carrying `dropped:`, or with a dropped ancestor, is not executed: name the node the drop was written on and stop. Reviving it starts with clearing that field through `star-plan-reviser` — running a direction the user already decided against spends compute on work nothing will count.
4. **Right-sized.** An executable leaf can still be the wrong unit of work, and nothing re-checks that after the split: the plan may have been decomposed weeks ago, or written by hand. Apply the sizing judgement the decomposer applies to its own drafts — one independently checkable chunk (its `references/subplan_rubric.md`, item 8). Every signal is in the text Step 0 already read, so the check costs no call of its own.

   - **Strong, any one is enough**: §5 states more than one independent check; §3 crosses the STOP line more than once, each hand-back a natural leaf boundary; §3 mixes acquiring data, building code, and running experiments in one unit, where a dataset is owed a leaf of its own.
   - **Weak, two together count as one strong**: §3 runs past 12 steps; §4 spreads over unrelated artifact families or more than one run directory.

   A lone weak signal is one sentence in the reply, never a question — interrupting a right-sized leaf costs more than missing an oversized one. Where the check fires, follow `references/sizing_check.md`: the split preview that goes above the question, the question itself and what each answer costs, and where the verdict is recorded.

   **Fresh runs only, and asked once.** A leaf whose `exec_runs` is non-empty, or with a run in flight on a branch or worktree, skips this check outright: splitting mid-run leaves that run's `wkdrs/<run>/` hanging off a node no executor revisits — what `star-plan-decomposer` stops to warn about.

### Step 2: Orient in the codebase

Follow `references/orient_checklist.md`:

1. Read `.env` and resolve `CODE_NAME`, `CONDA_HOME`, `PYTHON_HOME` (conventions §3). If the environment those paths name is missing or cannot run python, recommend building it with `star-env-builder` before executing; a package the run needs but the environment lacks is `star-env-builder add <package>` — this skill installs nothing itself.
2. Map `${CODE_NAME}/` and declare empty codebase when it contains no implementation — or start from a reference codebase first with `star-code-architect`.
3. Trace each §3 step to real files and classify it as exists / modify / create.
4. Identify the actual run and test entrypoints. Before Python execution, confirm the current environment binding and run the leaf's narrow import/entrypoint checks; a matching package fingerprint is not proof of current runtime health. Known failures override an older verified report and route repair to `star-env-builder`.

### Step 3: Build the executable plan

1. Draft EXEC_PLAN in the current mode when target, research scope, acceptance, key inputs, cost, and authority are settled. Use `EnterPlanMode` for material workflow choices still needing the user, and follow any active host approval requirement.
2. Refine §3 plus the gap list into ordered actions. Each action must bind `{files / command through project env / artifact / check}`; the final action binds the §5 done-criterion. Identify work units under conventions §1 (commit scope): one action or adjacent related actions implementing a coherent change with a final check. Record member action numbers and the final check in EXEC_PLAN; preserve each action's own check and split at every STOP-line boundary. A unit may run locally or under one bounded delegation (`references/agent_dispatch_spec.md`).
3. **Draw the STOP line explicitly** (`references/stop_line_rules.md`) and estimate runtime/cost. If the plan exceeds 12 actions or crosses the STOP line more than once and Step 1's sizing check did not fire, carry that forward as one material choice: split before implementation or execute as written. Apply an existing choice; otherwise ask before dependent work.
4. **Collect material divergences** from the sub-plan's §2–§5 into EXEC_PLAN's "Divergences from sub-plan" table, in delta form (ADDED / MODIFIED / REMOVED / ENRICHED). A contradiction at the sub-plan's own granularity is a divergence; extra concreteness is not — except a value the plan left unstated that a method document will cite, an ENRICHED row naming that section — where you cannot name the section that would cite it, it is detail. Read `references/plan_sync_rules.md` where the table comes out non-empty: it is the write-back procedure Steps 4 and 6 run, and an empty table runs neither.
5. **Settle the branch and worktree lines** (conventions §11): modifying an existing tracked `${CODE_NAME}/` file recommends `branch: <run>`; adding files or writing only under `tasks/<plan-name>/` and `wkdrs/<run>/` recommends `branch: none`. Record the current branch as `base:`. Busy signals recommend `worktree: ../<root-dirname>--wt/<run>` and force `branch: <run>`; when job state is uncertain, prefer isolation rather than switching that checkout. Follow an existing choice. Otherwise `low` takes the recommendations, `medium` asks them together with the plan, and `high` asks each unresolved judgment separately. Read `references/branch_rules.md` when either line is not `none`.

### Step 4: Settle remaining decisions and record the plan

1. Present the concrete plan in commentary. If `EnterPlanMode` was used, call `ExitPlanMode` only to settle the material choices displayed with it; existing applicable authorization is reused. One commit per verified work unit is recommended; preserve a recorded choice, including per-action commits, otherwise `low` takes it, `medium` asks with the plan, and `high` asks separately. Resolve divergence rows through `references/plan_sync_rules.md`; `auto=unattended` covers only tactical rows that leave research scope, key inputs, §5 acceptance, and approved cost unchanged.
2. Once all required decisions are settled, create the recorded branch or tree through `references/branch_rules.md`, then `tasks/<plan-name>/`, `wkdrs/<run>/EXEC_PLAN.md` (from `assets/exec_plan_template.md`; Chinese: `assets/exec_plan_template_zh.md`), and `EXEC_LOG.md` (from `assets/exec_log_template.md`; Chinese: `assets/exec_log_template_zh.md`). Append the run to `exec_runs`, preserving earlier runs; migrate a legacy `exec_run:` first. Use a user-supplied suffix when a non-resumable run directory already exists.
3. **Sync authorized divergences into the sub-plan.** Update affected §2–§5 passages in place (including already-known `ENRICHED` rows ahead of any pre-launch review), append `## Revision History`, set `updated` from the system clock, and mark each row `synced`. Unresolved changes to research scope, key inputs, §5 acceptance, or cost remain questions.

**Before implementation, select the applicable design check.** Once EXEC_PLAN is written, follow `references/design_check.md` (Chinese: `references/design_check_zh.md`) for applicability and independent review. Record why the check applies or is unnecessary in EXEC_PLAN; skipping it never skips action checks, code review or launch authority.

**Hand Step 5 to the EXEC tier.** With EXEC_PLAN, EXEC_LOG, and all currently required decisions recorded, dispatch one `Agent` subagent (`subagent_type: star-exec`, `model:` the EXEC value) when that entry names a model that is not an alias of this run's (conventions §10.8) or a depth this run is not already on, and this run is not already `tier=exec`. It reads this manifest and resumes from Step 5 with `involve=<level> tier=exec` and any valid `auto=unattended` grant. It owns sequential execution locally and may delegate only independent work whose parallel execution or separate context materially helps; it never re-hands the same phase or passes a serial action through another EXEC owner. It may not edit EXEC_PLAN or improvise around a plan-level gap. A STOP-line command or unresolved blocked-edit decision is recorded and returned to the user-facing run; an existing applicable decision is reused. Wait for the delegate to finish — its completion, not an interim reply — then re-read EXEC_LOG and continue at Step 6; never begin verification while it may still be writing that log. With no usable model override or `Agent` route, run Step 5 here without asking repeatedly for unavailable machinery.

### Step 5: Execute–verify loop

The phase owner schedules unfinished actions by dependency, executing sequential work locally and delegating independent scopes only when useful (`references/agent_dispatch_spec.md`). A `tier=exec` delegate owns this step and no other: it picks up at the first unfinished action and returns when the step ends, leaving Step 6 to its caller. For each action:

1. Choose local execution or delegation per `references/agent_dispatch_spec.md`; when delegating a work unit, dispatch one `Agent` subagent (`subagent_type: general-purpose`, or `Explore` when the step is read-only orientation; `model:` the EXEC tier value read from `.env`, the READ tier value for that read-only case, omitted when the key is empty) with the brief in `references/agent_dispatch_spec.md`: the unit's goal and member action numbers, the exact files to touch, the resolved interpreter path, each member check and the unit's final check, and "do **only** this scope; return a structured result (changed / ran / check / blockers / handoff / model)".
2. Review the diff and verify the action's check through `references/agent_dispatch_spec.md`. Accept inspectable original evidence tied to the code version; re-run only when provenance is missing/stale or integration changed relevant behavior. On pass, record each action's evidence immediately. Follow the recorded granularity: grouped commits wait for all member checks and the final check; a per-action choice uses its own check and retains later integration checks. Stage only verified paths and associated run records under existing commit authority; incomplete commit units stay uncommitted. On fail, preserve raw evidence and restore only the action-owned delta; retry at most twice with a concrete correction, otherwise mark `blocked`, reuse an applicable edit decision or ask for missing destructive authority, and stop.
3. **If the step is on the STOP line**, write the command as `execs/scpts/<run>.sh` and record `bash execs/run.sh <run>` — the guarded project launch entrypoint — with expected cost, outputs, and code version under `Awaiting user`. A specifically authorized ordinary launch or valid `star-auto` launch proceeds only after review and cost guards; otherwise hand it to the user. A `tier=exec` delegate returns here and never launches it itself. When collecting a launched command, follow `references/resume_rules.md`: verify its matching attempt, exit and outputs, then use `scripts/launch_state.sh acknowledge` to append and flush the collection receipt to the existing EXEC_LOG before removing its markers. An already recorded receipt resumes remaining status/criterion work without collecting twice; a nonzero exit is recorded as failed, never a shortcut to `done`.
4. If a retry or blocker changes the approach at the sub-plan's granularity, record a `Pending amendments` row. Continue independent authorized work, but do not rely on a changed research scope, key input, or done-criterion until specifically authorized at Step 6.

Keep the main agent's reply concise; details live in the log.

### Step 6: Finalize / done-criterion verification

**Amendment sync (tactical signal).** Apply recorded specific decisions first. Put only unresolved rows on the page and ask once via AskUserQuestion under conventions §7.13 (respecting the Authorization context boundary above; a section number or ENRICHED label never broadens it). Write authorized rows through `references/plan_sync_rules.md`. Anything touching §1/§6, a parent plan, or a kill-criterion is a plan-level finding and is never synced here.

**Execution rubric.** Check `references/exec_rubric.md` and fix in-scope failures before claiming completion; report the remaining failures, most important first, with concrete remedies.

**Done criterion.** Verify §5 only after amendments and rubric fixes are settled. Use attributable existing evidence when valid; re-run only if provenance is missing/stale or integration changed relevant behavior. Any later code, key-input, or acceptance change invalidates affected evidence and reopens the status. When met, set the run and sub-plan `exec_status: done`, retaining `tasks/<plan-name>/` scratch and tool scripts by default and naming their location. Delete only files the user specifically requests after promoting durable evidence to `wkdrs/<run>/`. If unmet, follow §6 or report the gap.

**Analysis applicability & source binding.** Follow `.agents/skills/star-flow-status/references/source_state.md` (Chinese: `source_state_zh.md`): for verified engineering-only work, set `analysis: not applicable` in `EXEC_LOG.md` and — after the last log, review, or merge update — run `bash .agents/skills/star-flow-status/scripts/source_state.sh --root "<run_root>" record wkdrs/<run>/EXEC_LOG.md --kind analysis-exemption --plan <leaf-and-ancestor-plans>... --input <EXEC_PLAN-and-changed-files-and-check-evidence>...`. If a run later gains experimental scope or a missing metric, record `analysis: required` and run `source_state.sh --root "<run_root>" clear wkdrs/<run>/EXEC_LOG.md` to clear only the obsolete exemption binding.

**Route it back to the plan (plan-level finding).** If the result contradicts an assumption the parent plan depends on — i.e. it matches a root §5 **kill-criterion**, or an MVP done-criterion the plan called the "cheap early test" came back negative — you do not edit the parent's §1–§6 (that stays with the coach/decomposer). Instead: record it with an immutable `<run>:PF<n>` id and evidence path in the run's `EXEC_LOG.md` "Notes / decisions" (which this skill owns; conventions §8), and in the Step 8 report **point it out explicitly** and recommend feeding it back via `star-plan-reviser <slug>` (audit the evidence and revise the plan), `star-plan-coach <slug>` (revisit risks/method), or `star-plan-decomposer <slug>` (re-scope the sub-plans).

### Step 7: Recorded state & resume rules

- **Source of truth**: `wkdrs/<run>/EXEC_LOG.md` — each step `pending`/`in_progress`/`done`/`blocked` + artifact path + any "Awaiting user" commands.
- **A run already recorded is resumed, not planned again.** A non-empty `exec_runs` in the digest, a branch named for the leaf, or an existing `wkdrs/<run>/` each mean a run is in flight: read `references/resume_rules.md` at Step 0 and follow it — where to pick the run up, what a branch or a worktree changes, how a review's blocker findings reopen steps, and the merge authorization point an execution branch ends at — rather than planning the leaf again. A leaf with none of the three never reads it.

### Step 8: Report

Lead with the outcome. State what was verified and its evidence, where retained task workspace and run artifacts live, which commands await launch authority or results, which amendments were synced, and any remaining risk. Name the independent review this run starts before any awaiting heavy command. Confirmed blocker/major findings and authorized fixes return through `star-plan-executor <leaf>` for affected-action verification. A clean branch review leads to the merge authorization point in `references/branch_rules.md`; reuse specific authority, otherwise ask via AskUserQuestion. Name the unmerged branch and any worktree. Once heavy outputs exist, `star-expt-analyst <leaf>` scores them against §5.

### Step 9: Review and return to the execution goal

The active executor retains responsibility for the user's execution goal. Before a heavy launch or merge, run the shared `review_state.sh --root <run-checkout> check <run>` check (conventions §2). Reuse a passing current receipt; otherwise use the Skill tool to obtain `star-code-reviewer` for this leaf, or remediate a blocked review before recording a new passing receipt. Pass the existing execution goal and authority, and require the reviewer to return its evidence and control here. A standalone review-only request has no continuation.

1. Inspect the returned report whether clean, finding-bearing, or accompanied by authorized fixes. Reopen affected actions and verify changed code; resolve any new material decision before depending on it. Independent review remains required; if the host cannot provide it, perform one local pass and record the limitation.
2. With a current review and no unsettled blocker/major, resume the pending authorized action: the guarded launch and result collection, or the merge once the leaf is done. Missing launch or merge authority is the concrete hand-back. Return to the parent `star-auto` launcher when it owns the launch.
3. Do not start another review merely because control returned or the log changed. Reuse the current review while its code version and coverage remain valid. A log-only change needs no review refresh. A missing legacy receipt needs one source-verified recording; a changed source/configuration or plan constraint needs review of that change. Never bypass a failed content-validity check. This prevents an unbounded reviewer–executor loop over unchanged work.

## State & File Rules

- Treat `wkdrs/<run>/EXEC_LOG.md` as the execution source of truth. On reinvocation — a leaf whose `exec_runs` is non-empty is one — read the run that list ends on and resume from the first unfinished one.
- `.await` and `.await.exit` carry temporary launch identity, not progress. Only the executor's durable `star-launch-receipt` in EXEC_LOG acknowledges collection; the launcher never removes these markers before acknowledgment. Retain legacy or mismatched evidence for explicit reconciliation rather than inventing command/version provenance.
- **A run already recorded is resumed, not planned again.** A non-empty `exec_runs` in the digest, a branch named for the leaf, or an existing `wkdrs/<run>/` each mean a run is in flight: read `references/resume_rules.md` and follow it — where to pick the run up, what a branch or a worktree changes, how a review's blocker findings reopen work, and the merge authorization point an execution branch ends at — rather than planning the leaf again. A leaf with none of the three never reads it.
- `tasks/<plan-name>/` holds this plan's own durable tool scripts and scratch. Retain both by default. Generated artifacts and durable evidence live under `wkdrs/<run>/`; delete task files only on the user's specific request after promotion, and never touch another plan's `tasks/` directory.
- Edit `exec_status`, `exec_runs`, and `updated` in the sub-plan frontmatter freely; edit its §2–§5 **only** through the authorized-once write-back procedure (`references/plan_sync_rules.md`), always in place and paired with a `## Revision History` entry. Never rewrite §1 or §6 and never touch a parent plan — objective- or strategy-level divergence routes to `star-plan-reviser` / `star-plan-coach` / `star-plan-decomposer`.
- Git: follow the recorded commit choice; recommend one commit per verified work unit, with per-action commits as an explicit alternative. Stage only that unit's files and associated run-record updates (conventions §1). Branch/worktree creation is a routine reversible isolation choice; merge, discard, removal, and deletion use existing specific authority or ask as `references/branch_rules.md` states. Never rebase, erase user changes or evidence, delete a branch whose records are not on base, or remove a worktree before artifacts move out or with `--force`.
- Allowed action status: `pending` / `in_progress` / `done` / `blocked` / `skipped`.

## Dialogue Discipline

- In a non-interactive run, continue ordinary authorized implementation and light validation. If a required decision remains and AskUserQuestion is unavailable, present the concrete issue in plain text, stop only its dependent action, and continue independent authorized work; elapsed time or silence is never approval.
- **Material a question is about goes in the text of the same message, above the call** — for example, still-undecided amendments, an acceptance change, or a concrete cost commitment. The options carry answers, not hidden material.
- Reply in the language resolved under conventions §7.6 while preserving the plan body's frontmatter `language`; keep technical terms in English inside Chinese plans.
- Involve (conventions §7.7) controls unresolved judgment calls, never existing authority. For commit, branch, and worktree choices, `low` takes the recommendation, `medium` asks the unresolved choices together, and `high` asks them separately; a prior applicable choice is never asked again. Always settle unresolved research scope, §5 acceptance, key inputs, cost/launch authority, overwrite, discard, removal, deletion, or ambiguous ownership (subject to the `auto=unattended` boundary at the top of this file). Record the effective level, its source, and each decision once in `EXEC_LOG.md`.
