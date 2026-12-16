# Orchestration Spec

How this skill structures survey and migration work. Sibling spec: the executor's `agent_dispatch_spec.md` — same philosophy, adapted to surveys and migrations. Delegate a bounded area or group whenever collaboration tools are available and delegation materially helps; execute locally when they are not. When delegating, dispatch a read-only sub-agent for a survey area or a writing sub-agent for a migration group. The main agent always owns the confirmation points, verification, commits, and restoring what failed.

## Roles

- **The main agent (the architect)** — plans, asks the user at each confirmation point, partitions work, re-runs checks, commits each verified group, restores what failed.
- **Surveyors** — read-only `Agent` subagents (`subagent_type: Explore`, `model:` the READ tier value read from `.env`, omitted when that key is empty), one area each (`survey_spec.md`).
- **Migrators** — `Agent` subagents (`subagent_type: general-purpose`, `model:` the EXEC tier value read from `.env`, omitted when that key is empty), one per migration group, write access limited to their group's files.

A delegated survey area runs on the READ tier's model and a delegated migration group on the EXEC tier's model, where the harness can name the model a delegate runs on (conventions §10.8); an empty key, or a harness that cannot name one, changes nothing else here.

## Partitioning migrations

1. Take only the items approved at confirmation point 2.
2. Group items so that **file ownership is disjoint**: no file may belong to two groups. Compute it rather than assume it — per candidate item, `grep -rln "<the module's dotted import path>" ${CODE_NAME}`; those hits plus the item's moved files **are** its ownership set, and intersecting sets merge into one group. Use the dotted path, not a bare module name: over-merging costs parallelism, never correctness. A migrator discovers import-fix sites only after dispatch, so this cannot wait — without it two parallel migrators can edit one file and per-group `git restore` stops working.
3. Order groups upstream-first along import chains. When delegation is available, independent groups may run concurrently; otherwise execute them one by one.
4. Precondition per group: its paths are clean in git (nothing unstaged/uncommitted touching them).

## Work brief (per migration group, local or delegated)

Each group's execution binds:

- **Scope** — the group's migration items verbatim, plus: "do **ONLY** these items; no opportunistic edits, no renames beyond the items, no style improvements" (AGENTS.md §3).
- **Files** — the explicit file list it owns (moves + import-fix sites).
- **Mechanics** — moves/renames plus the import/path fixes they force; nothing behavioral.
- **Runtime** — the absolute interpreter path the main agent already resolved, given verbatim; the migrator does not re-read `.env`. `python -m compileall -q` is always available (no deps needed). A missing package is a blocker it returns, never something it installs (conventions §3.5).
- **Boundary** — light validation only. A STOP-line item is **prepared and returned, never run**; never install or modify the environment (§3.5).
- **Return** (structured): `changed` — files, one line each; `ran` — commands + outcomes, or `none`; `check` — the group's bound check result, `pass`/`fail` + evidence; `blockers` — or `none`; `handoff` — any STOP-line command prepared for the user, or `none`.

## After a group completes

**Handoff present** → mark the item `blocked` in `codearc.md` §6, move the command into §6's awaiting-user area, and stop for that item; do not run it.

The **main agent re-runs the verification itself** — never trust a self-reported `pass` (its own included: re-run the check fresh, not from memory):

1. `python -m compileall -q ${CODE_NAME}`; import sweep and quick tests when the env is usable.
2. **Pass** → commit `star-code-architect: migrate <ids> — <summary>`, staging only this skill's paths; update the migration record.
3. **Fail** → feed the failure back, bounded retry (≤2). Still failing → restore the group's paths (`git restore` / `git checkout -- <paths>`), mark its items `blocked` in `codearc.md` §6 with the blocker, continue with other groups.

## Resume

`codearc.md` §6 (the migration record) is written as soon as the migration table is approved, one row per approved item, each `pending`. That file is the resume point: a run picking the work up after an interruption — a new session, or a delegate taking the migration phase — reads §6 and works the items still `pending`, regrouping them by the partitioning rule above rather than trusting a grouping it cannot see. An item already `done` is not re-run; one already `blocked` stays blocked until the blocker it records is answered. A delegate that took the phase updates each item as its group verifies and returns when the last one is settled — the specs and the final verification stay with the run that dispatched it.

## STOP line (this skill's version)

Never run autonomously — prepare the exact command, record it in the report, and hand it to the user:

- Environment builds involving CUDA/C++ compilation (`pip install` of ops with extensions, `conda env create` with such deps).
- Downloads over ~1 GB (weights, datasets).
- Full test suites, benchmarks, or anything that trains.

Installs of any size are prepared and routed to `star-env-builder` (conventions §3.5).
