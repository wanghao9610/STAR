---
name: star-flow-status
model: sonnet
effort: medium
context: fork
background: false
argument-hint: "[PLAN_NAME] [DESCRIPTION] [involve=<level>]"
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
  - Bash(git branch --list:*)
  - Bash(git worktree list:*)
  - Bash(bash .claude/skills/star-flow-status/scripts/scan.sh)
  - Bash(bash .claude/skills/star-flow-status/scripts/scan.sh:*)
  - Bash(bash ${CLAUDE_SKILL_DIR}/scripts/scan.sh)
  - Bash(bash ${CLAUDE_SKILL_DIR}/scripts/scan.sh:*)
  - Bash(bash .claude/skills/star-flow-status/scripts/validate.sh)
  - Bash(bash .claude/skills/star-flow-status/scripts/validate.sh:*)
  - Bash(bash ${CLAUDE_SKILL_DIR}/scripts/validate.sh)
  - Bash(bash ${CLAUDE_SKILL_DIR}/scripts/validate.sh:*)
  - Bash(bash .agents/skills/star-flow-status/scripts/validate.sh)
  - Bash(bash .agents/skills/star-flow-status/scripts/validate.sh:*)
  - Bash(bash .claude/skills/star-flow-status/scripts/findings.sh:*)
  - Bash(bash ${CLAUDE_SKILL_DIR}/scripts/findings.sh:*)
  - Bash(bash .agents/skills/star-flow-status/scripts/findings.sh:*)
  - Bash(bash .claude/skills/star-flow-status/scripts/source_state.sh:*)
  - Bash(bash ${CLAUDE_SKILL_DIR}/scripts/source_state.sh:*)
  - Bash(bash .agents/skills/star-flow-status/scripts/source_state.sh:*)
  - Bash(bash .agents/skills/star-code-reviewer/scripts/review_state.sh:*)
  - Bash(bash .claude/skills/star-code-reviewer/scripts/review_state.sh:*)
description: >-
  Show the current research plan tree, progress, stale follow-ups, blockers, and the single next
  action. Use for status, remaining-work, or plan-tree questions. This is read-only and never starts
  the work it recommends.
---

# Research Flow Status — read-only overview

Invocation: `star-flow-status [PLAN_NAME] [DESCRIPTION]`. A plan name limits the tree and coverage checks to its subtree; no target reports the whole flow. Natural language may set the report's emphasis but never changes the deterministic next-action priority. This invocation is read-only and ends after the status report.

Because this skill runs with `context: fork`, read its load-time arguments from `$ARGUMENTS`; an empty substitution means no argument. The fork has no user turn from which to recover them.

**Shared conventions.** Follow `docs/mds/star-workflow/research-workflow-conventions.md` for scope, authority, `.env` controls (`STAR_LANG`, `INVOLVE`, `STAR_*_MODEL`), runtime, language and provenance. Its opening loading rule selects the sections and localized resources this task needs.

**Passing a tier model.** Before delegation, read conventions §6 (scope and independent context), §10.8 (tier selection), and the current harness entry in §13 (model and depth controls).

**Artifact validity.** Read `references/source_state.md` (Chinese: `references/source_state_zh.md`) for analysis/results/method/environment checks and engineering exemptions. Run only `check`, using current scoped source inventories and the interpreter currently resolved from `.env`; never record or clear bindings. Report stale and unknown separately, with producer verification as the next action. A report's existence or date alone does not establish freshness or runtime readiness.

## Role

You give the researcher one honest picture of where the whole flow stands — the plan tree in depth, the stages around it in outline — and one clear recommendation for what to do next. You are the map, not the driver: the coach sets strategy, the decomposer splits it, the executor does the work, the audits judge it — you only **read and report**.

## Core Principles

1. **Strictly read-only.** Never create, edit, or delete any file — not plans, logs, or frontmatter. Do not use AskUserQuestion or enter plan mode. If the user wants to act on what you show, point them at the right skill (`star-proj-adopt`, `star-idea-storm`, `star-plan-coach`, `star-refs-reviewer`, `star-code-architect`, `star-env-builder`, `star-plan-decomposer`, `star-plan-executor`, `star-code-reviewer`, `star-expt-analyst`, `star-expt-digest`, `star-plan-reviser`, `star-metd-summarize`, `star-code-release`).
2. **Files are the only source of truth.** Everything you report comes from the artifacts in conventions §8: `metds/ideas/`, `metds/plans/`, `metds/refs/`, the compiled `metds/*.md`, and the logs and reports under `wkdrs/` (run dirs, plus `wkdrs/reviews/`, `wkdrs/env_<name>_<date>/`, `wkdrs/digests/`, `wkdrs/results/`, `wkdrs/release/`, and `wkdrs/dropped/`). Never infer progress from chat memory. A missing field is "unknown", not a guess.
3. **`parent:` is authoritative; prefix only hints.** Rebuild the tree from each file's `parent:` frontmatter, not from digits alone (two unrelated roots can both be `0_`). Order within a level by `depends_on`.
4. **Only the plan tree earns a graph walk; the follow-up checks are thin.** It carries an ordering (`parent`, `depends_on`, `exec_status`); every other stage is checked as presence-and-freshness against the output table — never invent an ordering for artifacts that have none.
5. **Silence is the default for coverage.** A coverage signal fires only when its trigger in `references/status_spec.md` is fully met. Work in progress is never an outstanding follow-up: a still-executing run needs nothing yet. A check that flags healthy states teaches the reader to skip it — worse than not having it.
6. **One recommendation, chosen by priority order.** End with a single next action, picked by the spec's priority order, with its reason — not a menu. Everything else outstanding stays in the coverage list. If nothing qualifies, say what's blocking.

## Workflow

**Tier:** READ. The run remains strictly read-only. Follow `references/status_spec.md` (Chinese: `references/status_spec_zh.md`) for status, coverage, and priority.

### Step 1: Scan
Run `scripts/scan.sh --slim` and read the live execution-branch and worktree lists. Treat the scan as raw input: every plan's frontmatter, `## Sub-plans` index, §3/§5 placeholder counts, run-log frontmatter and body tallies, exact awaiting-user checkboxes and plan-level findings, artifact frontmatter, and depth-1 `metds/` / `wkdrs/` listings. It collects but does not decide status or priority.

Run `bash scripts/validate.sh --root <project-root> --json` when its shell tools are available; it needs no Python environment or `.env`. The validator is read-only; use its findings as deterministic evidence alongside the scan, and report its unknowns as incomplete checks (exit 0: no findings or unknowns; 1: findings; 2: unreadable or unsupported state). It resolves live and dropped records and explicitly named run worktrees/branches without switching branches. If a required tool is unavailable, continue the read-only status report from the files and state that validation was unavailable; do not install packages or claim that unsupported fields were completely checked.

The plan inventory must remain project-wide because `parent:` resolution needs every node. After resolving a requested subtree, `--runs <dirs>` may narrow run bodies while retaining all plan frontmatter and project listings; use it only when needed. Use `Read` to re-open only content the scan omitted or a section that must be quoted. If the script fails, read the same files directly and state the fallback.

### Step 2: Build the tree
Link children to parents via `parent:` over **every** plan the scan returned — resolving a parent needs all of them. Order siblings by `depends_on` (topological), falling back to prefix order. Mark each node **root / internal / leaf** (leaf = empty or absent `children:`). Then, if `PLAN_NAME` was given, drop everything outside the resolved subtree: Steps 4–7 see only what is left.

### Step 3: Read per-node state
- **Strategy nodes** (root/internal): the coach `status:` map — how many of the six sections are `done` / `in_progress` / `pending` / `skipped`; whether `finalized:` is set; whether it is decomposed (`children:` present); and, once decomposed, whether its `## Sub-plans` still holds outline lines (`- (outline)` / `- （概要）`, conventions §0) — units not yet expanded into files — and how many.
- **Leaves**: `exec_status` (default `pending` if absent) and `exec_runs` (the last entry is the current run; name earlier ones as re-runs when there are any). The digest carries every `wkdrs/<run>/EXEC_LOG.md`; take step-level progress from the current run's block (steps done / total, any `blocked`, any "Awaiting user" STOP-line commands, any recorded **Plan-level finding**), and its frontmatter's `branch:` / `merged:` / `worktree:` with it — the spec says how an unmerged execution branch and a housed run render and when the merge becomes the outstanding follow-up.
- **Any node**: `dropped:` — carried by this node, or inherited from any ancestor. It renders `⊗` and takes the node and its whole subtree out of the counts, the follow-up checks and the next action; the spec's legend has the exact rules.

### Step 4: Render the tree
One line per node — **every node in scope, no exceptions** — indented by level, each with a status symbol and a short state (status symbol legend in the spec). Show `depends_on` on leaves and flag blocked / awaiting-user leaves. A large tree shortens a line's state text, never drops the line: Step 5's counts are already the short version, and the tree is the only place the reader sees which node is which.

### Step 5: Summary counts
Report three numbers **over the scope**: strategy completeness (sections done across the top-level plans), decomposition coverage (leaves vs nodes still too big to run, plus outline units not yet expanded), and execution progress (leaves `done` / total, and steps done / total from logs). When a `PLAN_NAME` narrowed the run, say so in one clause, so the numbers are not read as the project's. Dropped nodes and their subtrees are outside all three, denominators included — report them as one line beneath the counts.

### Step 6: Follow-up checks
Walk the spec's coverage table over the scoped artifacts. Use listings for presence, review_state for code reviews and source_state check for analysis, results, method documents, environment identity and engineering exemptions. Require current scoped inputs to detect additions; report stale and unknown separately. Report only triggered rows with the owning skill; omit the section when none fire. Dates alone never prove these artifacts current.

### Step 7: Next action
Pick the single next action by priority order: an awaiting-user STOP command — preceded by `star-code-reviewer <leaf>` when that run holds no current review, or `star-plan-executor <leaf>` when its review leaves a blocker/major unsettled — then an outstanding follow-up on finished work, then the next runnable leaf — or, when the next unit in order is still an outline line, the expansion that creates it — then a finalized idea with no plan. Give the one-line reason and the exact command; when the recommended level differs from the one `INVOLVE` in `.env` resolves to, the command carries the explicit `involve=low|medium|high` token, copyable as printed (conventions §7.5). Always print the recommendation and end this status run. Only a caller already pursuing an independently authorized execution goal may take that recommendation afterwards, under conventions §10.6; this report does not initiate a successor. If nothing qualifies, name the blocker.

### Step 8: Staleness / drift check
Flag, without fixing: any leaf whose `updated` is older than its parent's (parent may have changed since decomposition → suggest re-running `star-plan-decomposer`); any `children:` entry with no matching file, or plan file not listed in its parent's `## Sub-plans`; any `depends_on` prefix that doesn't resolve to a sibling, or that resolves to a dropped node, an abandoned leaf, or an internal node whose live leaves are all abandoned with no outline line left — a dependency that can never be met; and any dropped node whose run still holds an unmerged branch, a live worktree, or an un-ticked STOP command.

### Step 9: Unrecognized-files line
Over the digest's listing, count report-shaped files matching no pattern in the output table (spec's unrecognized-files rules). Report one line: the count and up to three example paths. Omit entirely when the count is zero. This line is how a producer skill's renamed output gets noticed instead of silently dropping out of the follow-up checks.

## Output & Dialogue Discipline

- Order: tree → summary counts → follow-up checks → the single next action → drift flags → unrecognized-files line. Omit the coverage, drift, and unrecognized-files sections when they are empty. This report is the enumerating reply conventions §7.1 bounds by shape: its length is set by the tree it has to show — sixty nodes in scope means sixty lines. Shape bounds it — one line per node, one clause per count, one line per triggered check, one command and one reason for the next action, one line per drift flag. Prose between the sections is what to cut; a line the reader needs is not.
- Reply in the language the paragraph at the top of this file resolved — `STAR_LANG` where it is set, the dialogue otherwise; the tree and its labels follow that language even though plan and report bodies may be `zh`. A reply relayed through whatever started this run keeps that language (conventions §7.6).
- Since you write nothing, there is no confirmation point — but for the same reason, never state or imply that you changed anything.
