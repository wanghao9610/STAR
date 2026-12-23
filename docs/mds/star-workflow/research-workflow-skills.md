# Research Workflow Skills Guide

**Language:** English | [简体中文](research-workflow-skills.zh-CN.md)

STAR provides fifteen connected research workflow skills that turn a research interest or an existing project into a reproducible experiment record and paper-ready method documents: an adopted repository wired to `.env`, a scored topic, a top-level plan, an auditable literature base, a structured codebase, a verified runtime, executable leaf sub-plans, isolated branch/worktree execution with deterministic launch receipts, content-bound code reviews, evidence-checked experiment analyses and results tables, plan revisions, compiled method documents, a cleaned release repository, plus whole-flow status and time-axis digests.

This guide is one tight paragraph per skill. The rules every skill shares — git, the STOP line, `.env` and the project runtime, real dates, plan resolution, delegation, dialogue, the output table, layout, the skill roster and model tiers, execution branches and worktrees, project memory, and harness adapters — live in [research-workflow-conventions.md](research-workflow-conventions.md); skills cite its § numbers. Prose-heavy skills share its [human-writing contract](research-workflow-conventions.md#human-writing-contract). Only `research-workflow-conventions.md` is synced downstream by `execs/update.sh`; this guide stays in the STAR template repository for human readers.

## The pipeline

```text
an existing project, or a fresh repo
  → star-proj-adopt: wire it into STAR — .env, symlinked data/weights/outputs,
    wrapped launchers, and optional backfill of finished leaves

settle the topic & plan
  → star-idea-storm: narrow an interest → scored directions → metds/ideas/<slug>_idea.md
  → star-plan-coach: staged interview + blind rubric → metds/plans/<digit>_<topic>_plan.md
  → star-refs-reviewer: paper notes + fetched reference.bib + refs_index.md (+ survey/synthesize)

prepare code & runtime
  → star-code-architect: scored reference repo or reorg → ${CODE_NAME}/ + metds/codearc.md
  → star-env-builder: build venv/conda from .env + 3-layer runnable check → ENV_REPORT.md

  ┌─ the per-leaf execution & revision loop ─────────────────────────────────────┐
  │  → star-plan-decomposer: split finalized plan lazily into leaf sub-plans     │
  │  → star-plan-executor: EXEC_PLAN/EXEC_LOG, branch/worktree, light checks     │
  │  → star-code-reviewer: content-bound CODE_REVIEW + REVIEW_STATE.md gate      │
  │  → star-expt-analyst: audit run artifacts/metrics → EXPT_ANALYSIS + results  │
  │  → star-plan-reviser: audit execution evidence → REVIEW + plan Revision      │
  └──────────────────────────────────────────────────────────────────────────────┘

write up & release
  → star-metd-summarize: compile finalized plans → metds/{overview,framework,dataset,training,evaluation}.md
  → star-code-release: promote code, polish, compile README, secret sweep → RELEASE_<date>.md

  ⌾ star-flow-status: read-only whole-flow map + the single next action
  ⌾ star-expt-digest: time-axis or plan-family digest + MODEL_LEDGER.md
```

The flow is iterative rather than strictly linear. `star-proj-adopt` runs once when onboarding an existing codebase. `star-refs-reviewer` can be re-entered to append papers, verify records, refresh impact scores, survey a field, or synthesize related work. `star-plan-decomposer` expands lazily one runnable unit at a time; the execution, review, analysis, and revision loop repeats per leaf until every live leaf is terminal (`done` or `abandoned`) or explicitly dropped. `star-flow-status` is the way back in after any break.

![STAR research workflow: thirteen skills in the order they run in plus two that read across them, what each one writes, and how the per-leaf loop closes](../../srcs/star-research-workflow.png)

## Invoking the skills

| Tool | Skill root | Invocation | Example |
| --- | --- | --- | --- |
| Antigravity | `.agents/skills/` | `/star-<name>` | `/star-plan-coach open-vocabulary detection` |
| Claude Code | `.claude/skills/` | `/star-<name>` | `/star-plan-coach open-vocabulary detection` |
| Codex | `.agents/skills/` | `$star-<name>` | `$star-plan-coach open-vocabulary detection` |
| Cursor | `.cursor/skills/` | `/star-<name>` | `/star-plan-coach open-vocabulary detection` |
| Devin | `.agents/skills/` | `/star-<name>` | `/star-plan-coach open-vocabulary detection` |
| DSH | `.dsh/skills/` | `/skill:star-<name>` | `/skill:star-plan-coach open-vocabulary detection` |
| Kimi Code | `.kimi-code/skills/` | `/skill:star-<name>` | `/skill:star-plan-coach open-vocabulary detection` |
| Pi | `.pi/skills/` | `/star-<name>` | `/star-plan-coach open-vocabulary detection` |
| Qwen Code | `.qwen/skills/` | `/star-<name>` | `/star-plan-coach open-vocabulary detection` |

The nine harnesses carry the same fifteen skills; Antigravity, Codex, and Devin read `.agents/skills/` directly. Tool-neutral shared skill sources live once under `.agents/skills/`; the six named harness trees symlink there when bytes match and keep a real file only for native tool or invocation wording. All skill `references/` are English kebab-case, while output templates under `assets/` ship English and Chinese (`*_zh.md`) pairs. The `/star` command follows the same ownership rule: its roster and routing policy live in `.agents/commands/star.md`, while Claude, Cursor, Pi, and Qwen keep native wrappers, Codex, DSH, and Kimi keep repo-local plugins or command packages, and Antigravity and Devin keep wrapper skills.

Seven skills — `star-proj-adopt`, `star-idea-storm`, `star-plan-coach`, `star-code-architect`, `star-plan-decomposer`, `star-plan-reviser`, `star-code-release` — are slash-only (`†` in conventions §10): they run only when named explicitly (or under a user-typed `star-auto` run), never on the agent's own initiative, because each owns a researcher decision. Named harness manifests carry `disable-model-invocation: true`; Codex sets `allow_implicit_invocation: false` under `.codex/skills/`, symlinked into `.agents/skills/`; Devin shadows each `†` skill with a `triggers: [user]` wrapper under `.devin/skills/`; Antigravity guards `/star` and `/star-auto` under `.agy/skills/` and holds the seven `†` skills by conventions §10.1. Every run ends with its concise outcome and a single-line `Next action:` naming the exact command for what comes next; report-only and read-only requests start no writing successor (conventions §10.6).

Outside the roster, `star-auto <goal> [stop=<stop line>] [involve=<level>]` pursues a stated goal across the fifteen skills (conventions §10.7). It checks `star-flow-status` first, starts each step on its tier's configured model where the host supports per-dispatch selection (conventions §10.8), coordinates multiple ready disjoint leaves concurrently under conventions §6 and §11 when running in a collaborative multi-agent session or on a parallel-capable host, runs non-blocking host-native launch and monitoring backed by deterministic `wkdrs/<run>/.await` receipts (allowing bounded early-stop only on objective fatal signals or explicit kill-criteria within host permissions, never on subjective metric trends), and stops at any `stop=` boundary, missing authority, mandatory researcher decision, or unresolved failure. At `involve=low` (the default for `star-auto` when `.env` sets none), its grant covers the executor chain's routine commits, non-deleting mechanical review fixes, clean reviewed squash merges, and guarded empty worktree cleanup without ever implying `git push`, history rewrites, or arbitrary deletion.

Every skill accepts the shared argument shape `<skill> [TARGET] [DESCRIPTION] [involve=<level>]` (conventions §7.12). Control tokens (`involve=`, `tier=`) are stripped first; `TARGET` resolves plan prefixes, slugs, or filenames against `metds/plans/*_plan.md` (conventions §5); remaining free text carries user intent, limits, and any explicit operation authorization without ever bypassing mandatory confirmation points or STOP-line authority. `.env` `STAR_PLAN_MODEL`, `STAR_EXEC_MODEL`, and `STAR_READ_MODEL` map each skill's `**Tier:**` line to PLAN, EXEC, or READ models and optional `@<depth>` settings (conventions §10.8, §13); directly invoked skills stay on the session's model and note their tier model on the reply's first line when set.

Native collaborative multi-agent sessions require no additional slash command: `AGENTS.md` §5 and conventions §6 leave team topology, role split, ad-hoc helpers, peer discussion, and in-flight job waiting/monitoring strategy free while enforcing single-writer shared state (`metds/plans/*`, base-branch merges, summary tables, `reference.bib`, `.star/memory/`), dual-track workspaces (§11 sibling worktrees for durable experiment leaves; ephemeral isolated workspaces for pure-code exploration landed and verified before cleanup), fresh-context blind reviews, unchanged `†` and STOP-line authority, and a 2–3 round stall fuse. Conventions §13 maps these rules by host tier across Antigravity (`/swarm`, `/teamwork`, on-demand inline `run_workflow`, concrete Gemini `invoke_subagent` selection on `agy 1.6.2+`, concrete `/swarm` model pinning), Claude Code (Agent Teams), Codex (multi-agent `spawn_agent`), Kimi Code (`AgentSwarm`), Pi (`star_subagent` `tasks[]`/`chain[]`), and single-layer subagent hosts (Cursor, Devin, DSH, Qwen Code), with `involve=` hook resolution extending to `/swarm`, `/teamwork`, and single-wrapper prompts.

## The skills

### star-proj-adopt

Slash-only. Surveys an already-started research repository without disturbing it, configures `.env`, reaches existing datasets, weights, and output trees via symlinks rather than moving them, wraps existing launch commands under `execs/scpts/`, and writes `metds/adopt.md`. Once the plan tree exists, `backfill` records confirmed already-finished leaves (`exec_status:` / `exec_runs:`) and reconstructed `EXEC_LOG.md` entries.

### star-idea-storm

Slash-only. Narrows a vague research interest into a defensible topic through staged one-question-at-a-time elicitation: captures motivation and constraints, diverges into candidate directions, scans the literature at abstract level (transcribing every named paper from a fetched record), scores candidates across six dimensions, and writes `metds/ideas/<slug>_idea.md` with parked directions preserved and a first validation experiment framed.

### star-plan-coach

Slash-only. Turns a topic or finalized idea into a structured top-level research plan (`metds/plans/<digit>_<topic>_plan.md`) through six staged interviews covering problem definition, related-work positioning, method, experimental design and compute budget, success/kill criteria, and milestones. Runs a blind rubric review before writing `finalized:`, the signal downstream skills wait on.

### star-refs-reviewer

Builds and maintains an auditable literature base under `metds/refs/`: per-paper analysis notes (`<ABBREV>.md`, with up to three arXiv HTML figures and verified provenance), a classified `reference.bib` whose every field comes from a machine-fetched DBLP/Crossref/Semantic Scholar/arXiv record under `% src:`, and `refs_index.md` with YAML `model_trail` frontmatter, 100% provenance coverage, and deterministic 0–10 impact scores. Standalone modes support `add`, `verify`, `organize`, `score`, `synthesize` (`related_work.md`), and tiered field `survey` (`<slug>_survey.md`). Read-only in git.

### star-code-architect

Slash-only. Builds `${CODE_NAME}/` from a scored reference implementation (recording provenance in `UPSTREAM.md`) or surveys and reorganizes an existing codebase through disjoint, re-verified migration groups. Writes the single architecture specification `metds/codearc.md` plus a concise `## Code Architecture` summary in `AGENTS.md` (and `.cursor/rules/code-codearc.mdc` where present).

### star-env-builder

Creates or repairs the project's Python venv or Conda environment from `.env`, resolving and installing dependencies in `uv > pip > conda` priority order, and validates readiness through a three-layer runnable check (imports, framework and GPU visibility, project entrypoint). Writes `wkdrs/env_<name>_<YYYYMMDD>/ENV_REPORT.md` and `freeze.txt` with a content-bound `star-source-state` marker; `add` installs packages into an existing verified environment.

### star-plan-decomposer

Slash-only. Splits a finalized plan into independently checkable sub-plans (`metds/plans/<prefix>_<task>_plan.md`) along a chosen decomposition axis, expanding lazily by default so only the next runnable unit becomes a file while later units stay `- (outline)` lines in the parent's `## Sub-plans` index. Validates the `depends_on` DAG and index consistency via `validate.sh` before checking the sub-plan rubric.

### star-plan-executor

Implements and lightly validates one executable leaf sub-plan: checks readiness and leaf sizing, writes `wkdrs/<run>/EXEC_PLAN.md` and `EXEC_LOG.md`, isolates edits on an execution branch or sibling worktree (`../<root>--wt/<run>`) when appropriate (conventions §11), commits verified work units by explicit path, syncs confirmed deviations back into the sub-plan, records deterministic launch receipts via `launch_state.sh`, hands STOP-line heavy runs back (or runs them after review and authority), records verified engineering-only analysis exemptions when applicable, and triggers `star-code-reviewer` before launch or merge.

### star-code-reviewer

Reviews a leaf run, git range, path, or full codebase against `AGENTS.md` conventions and the plan's promised implementation using independent read-only collectors where available, re-opening every blocker/major citation before writing `wkdrs/<run>/CODE_REVIEW_<date>.md` (or `wkdrs/reviews/code_<scope>_<date>.md`) and content-bound `REVIEW_STATE.md` via `review_state.sh`. In fix mode, applies authorized behavior-preserving fixes without silently deleting code.

### star-expt-analyst

Audits a finished experiment run's artifacts, log health, and headline metrics against the leaf's §5 done-criteria, re-opening every cited number at its source before writing `wkdrs/<run>/EXPT_ANALYSIS_<date>.md` (with `star-source-state` binding) and `analysis/` figures. Standalone `aggregate` mode compiles `wkdrs/results/results.md` (or `results_<slug>.md`) across runs, keeping current engineering exemptions separate from metrics; `watch` checks in-flight run health chat-only. Read-only in git.

### star-plan-reviser

Slash-only. Audits a plan against its execution logs, artifacts, and analysis evidence to write `wkdrs/<run>/REVIEW_<date>.md` (with structured `finding_id` dispositions closing `<run>:PF<n>` plan-level findings) and revises the target plan in place with a `## Revision History` entry. Also handles dropping a dead-end subtree (`dropped:` + moving files into `dropped/` directories) and reviving a dropped subtree.

### star-metd-summarize

Once every live leaf in scope is terminal and every top-level plan is finalized, compiles the plan tree into five paper-ready method documents (`metds/overview.md`, `dataset.md`, `framework.md`, `training.md`, `evaluation.md`) with `star-source-state` bindings, turning uncovered sections into explicit TODOs rather than inventing detail. Read-only in git.

### star-code-release

Slash-only. Prepares the repository for public release in three phases: promotes scattered code into `${CODE_NAME}/` per `metds/codearc.md`, polishes reader-facing files, compiles a project `README.md` (and `README.zh-CN.md` when requested) from method documents and verified results tables, and sweeps for secrets, machine-local paths, and broken commands into `wkdrs/release/RELEASE_<date>.md` without ever pushing or publishing.

### star-flow-status

Strictly read-only whole-flow map (and `context: fork` on Claude Code): scans `metds/` and `wkdrs/` via `scan.sh`, verifies plan DAGs (`validate.sh`), open plan-level findings (`findings.sh`), review receipts (`review_state.sh`), and content bindings (`source_state.sh`), reports execution branches/worktrees and missing or stale follow-ups, and names the single next action with its exact command.

### star-expt-digest

Read-only progress summarizer (and `context: fork` on Claude Code): compiles recent experiment verdicts and headline metrics on the time axis (`incremental`, `<N>d`, `<YYYY-MM-DD>`, `all`) or across one plan family into `wkdrs/digests/EXPT_DIGEST_<date>.md` (or `EXPT_DIGEST_<slug>_<date>.md`). `ledger` mode aggregates every artifact's `model_trail` into `wkdrs/digests/MODEL_LEDGER.md`. Read-only in git.

## Where everything is defined

- Shared rules and § numbers: [research-workflow-conventions.md](research-workflow-conventions.md) — the output table is §8, layout §9, the skill roster and model tiers §10, harness adapters §13.
- The skills themselves: authored once in tool-neutral form under [.agents/skills/](../../../.agents/skills/) (loaded directly by Antigravity, Codex, and Devin) and ported mechanically into the six named harness trees via `.github/scripts/port.sh`; harness-only behavior lives in `.github/scripts/port/*.rules` and `.overrides`.
- The user-facing overview and quick start: the repository [README](../../../README.md).
