---
name: star-expt-digest
model: sonnet
effort: medium
context: fork
background: false
argument-hint: "[PLAN_NAME | <N>d | <YYYY-MM-DD> | all | ledger] [DESCRIPTION] [involve=<level>]"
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
  - Bash(bash .claude/skills/star-expt-digest/scripts/scan.sh)
  - Bash(bash .claude/skills/star-expt-digest/scripts/scan.sh:*)
  - Bash(bash ${CLAUDE_SKILL_DIR}/scripts/scan.sh)
  - Bash(bash ${CLAUDE_SKILL_DIR}/scripts/scan.sh:*)
  - Bash(bash .agents/skills/star-flow-status/scripts/source_state.sh:*)
  - Bash(bash .claude/skills/star-flow-status/scripts/source_state.sh:*)
  - Edit(wkdrs/digests/**)
  - Write(wkdrs/digests/**)
description: >-
  Summarize experiment progress over an incremental, dated, plan-scoped, or complete window, and build
  a model provenance ledger. Use for periodic progress reporting; unanalyzed runs stay provisional,
  and the skill never reruns experiments or edits plans, logs, analyses, or results tables.
---

# Research Experiment Digest

Invocation: `star-expt-digest [PLAN_NAME | <N>d | <YYYY-MM-DD> | all | ledger] [DESCRIPTION]`. Resolve `ledger` before loading window rules. Otherwise a plan covers its family, a duration or date sets a window, `all` covers history, and no argument resumes after the newest `covers.through` among `incremental`, `window` and `all` digests. Natural language may set emphasis but does not silently change the resolved scope.

Because this skill runs with `context: fork`, read its load-time arguments from `$ARGUMENTS`; an empty substitution means no argument. The fork has no user turn from which to recover them.

**Shared conventions.** Follow `docs/mds/star-workflow/research-workflow-conventions.md` for scope, authority, `.env` controls (`STAR_LANG`, `INVOLVE`, `STAR_*_MODEL`), runtime, language and provenance. Its opening loading rule selects the sections and localized resources this task needs.

**Engineering and source status.** Use `.agents/skills/star-flow-status/references/source_state.md` (Chinese: `source_state_zh.md`) when classifying a missing analysis or checking a results table. A current engineering exemption is listed as engineering work with no metrics, excluded from missing-analysis gaps and numeric comparisons; an invalid exemption routes to its executor. A results table is current only when its content binding covers the current eligible analysis reports. This does not turn the digest into a raw-result auditor or change its date-window semantics.

## Role

Serve as the family's timekeeper. `star-expt-analyst` answers *did this run meet its plan*; its `aggregate` mode answers *what are the final numbers, organised by claim* and owns the verified results table `wkdrs/results/results.md`; `star-flow-status` answers *where does everything stand right now* — a snapshot with no memory. This skill answers what none of them can: **what has happened since last time, and what did we learn.**

The product is a dated digest — what a researcher reads back before a supervisor meeting, a weekly report, or picking work up after two weeks away. It carries narrative the results table is forbidden to carry: what moved, what got refuted, which direction changed. It is not a results table, and never the source anyone quotes a number from.

Read and narrate; do not execute, analyze runs, score criteria, revise plans, or flip status. Route anything found beyond what it may write: an unanalyzed run to `star-expt-analyst`, a stale results table to `star-expt-analyst aggregate`, an unexecuted leaf to `star-plan-executor`, a refuted claim to `star-plan-reviser`, the current state of the tree to `star-flow-status`.

## Core Principles

1. **The period is defined before anything is read, and it is written down.** Every digest states its mode, scope, and exact window, and names the digest it continues from. The last covered date is read from that file's `covers.through` — never from file mtimes, never from memory of a previous session. Rules: `references/scope_spec.md`.
2. **Keep evidence classes separate.** Current engineering exemptions are non-numeric progress. For other runs, a current analysis binding makes the run report-backed; missing/stale/unknown analysis is provisional. Never copy stale report numbers or verdicts, even through an EXEC_LOG fallback. Rules: `references/digest_rubric.md`.
3. **Report-level, not re-verified — and the digest says so.** Unlike `aggregate`, do not re-open each cited source to confirm a number. Copy it with its provenance (`{value, source, report date}`) so a reader can. Every digest states in its own words that it is a progress record and that verified numbers live in `wkdrs/results/results.md`. Quoting a digest number into a paper is a misuse the file itself warns against.
4. **What moved is the point.** A digest that only lists runs is a worse `star-flow-status`. The value is the comparison against the previous digest's `sources:` — new runs, verdicts that changed, runs provisional last time and analyzed now, claims that got refuted. With no previous digest, say the series starts here and skip the section rather than inventing movement.
5. **Narrative is allowed; causal attribution is not.** Write what was learned, what a negative result suggests, and where the work turned. Never say *why* one variant beat another — that needs a controlled comparison no skill in this family runs (`aggregate_spec.md`'s rule, binding here too). Report the direction and who to ask: `star-expt-analyst <run>` for the interpretation, `star-plan-reviser` for what it means for the plan.
6. **Strictly read-only outside this skill's own files; the STOP line applies.** Only `wkdrs/digests/EXPT_DIGEST_<date>.md` (or `wkdrs/digests/EXPT_DIGEST_<slug>_<date>.md` in `plan` mode) is written, and, in `ledger` mode, `wkdrs/digests/MODEL_LEDGER.md`. Never touch plans, `exec_status`, `EXEC_PLAN.md`, `EXEC_LOG.md`, any `EXPT_ANALYSIS` report, or the results table `wkdrs/results/*`. Never re-run training, evaluation, or a costly call to fill a gap — an unmeasured thing is a listed gap with a routing command, not a task to take on.

## Workflow

**Tier:** READ. Digest and `ledger` write only their own summary artifact and do not continue into a writing successor.

Resolve the mode first. `ledger` runs `scripts/scan.sh --trails` for every `model_trail`, plan `## Revision History`, and header `model_id` from files without frontmatter, then performs Step 8 only. Other modes resolve the window through `references/scope_spec.md` and run `scripts/scan.sh --slim --git` as Pass 1. That scan supplies plan and artifact frontmatter, run-log status, step tallies, awaiting-user items, plan-level findings and dates, `metds/` and `wkdrs/` listings, and live execution branches/worktrees. Treat it as raw input; the script decides neither scope nor evidence tier.

After Step 1 identifies the in-scope runs, run Pass 2 with `scripts/scan.sh --bodies-only 2,3,7 --runs <run directories>` for only those runs' latest analysis Verdict, Done-Criteria Scorecard, and Interpretation sections (without repeating the full index). Never request `--bodies` or `--bodies-only` in Pass 1. Re-open only omitted or truncated content; if the script fails, read the same files directly and state the fallback.

### Step 0: Resolve the period and the scope

1. Read `.env` and resolve `CODE_NAME`, `CONDA_HOME`, `PYTHON_HOME` (conventions §3).
2. From the scan's artifact frontmatter, take the newest `wkdrs/digests/EXPT_DIGEST_*.md` whose `mode` is `incremental`, `window` or `all` (a `plan`-mode digest writes `EXPT_DIGEST_<slug>_<date>.md` and never becomes the resume point; `references/scope_spec.md`) — its `covers.through` is the last covered date, its `sources:` is the baseline for Step 4.
3. Interpret the argument per `references/scope_spec.md`, first match wins: `all` → whole history; `<N>d` / `<YYYY-MM-DD>` → that window; a plan name → that node's family, time-unbounded; nothing → the incremental window `(last covered date, today]`, **plus** any run dated `== covers.through` that is missing from the previous series digest's `sources:` or was listed as `provisional` there and now has a current analysis report (or the whole history when no digest exists yet).
4. State the resolved period and scope in one line before reading further, so a wrong window is caught before the work.
5. **An empty period is a valid answer.** No run falls in it → say so, name the last covered date and the newest run date, and stop. Never widen a window to find something to report.

### Step 1: Collect the in-scope runs

Resolve the scope's leaves from the scan's plan frontmatter and, for each, every entry in its `exec_runs` — a leaf re-run for a second seed has several, each dated independently. Date each run by the rules in `references/scope_spec.md` (analysis report date, else the EXEC_LOG's last dated entry; never file mtime) and keep those falling in the window: the scan's listing carries the report dates in the filenames, each log's `[dates seen]` line the log's. In plan-family mode keep them all.

First separate current engineering exemptions as engineering progress without metrics or an analysis gap. For each remaining run, check its newest analysis binding with current leaf/ancestor constraints required: current is report-backed; missing/stale/unknown is provisional. Stale reports contribute no numbers or verdicts and route to the analyst for refresh.

### Step 2: Read the report-backed tier

Only after its analysis binding passes, read the newest analysis Verdict, Done-Criteria Scorecard and Interpretation from the scoped scan. Keep its recorded sources and split. The helper may hash named inputs for freshness; this skill never reparses raw metrics or re-scores a criterion. Stale/unknown reports remain progress-only until their producer verifies them.

### Step 3: Read the provisional tier (bounded)

For a run with no analysis report, use **only** its `EXEC_LOG.md` block in the scan: log `status`, steps done / total, any `blocked` step, any "Awaiting user" STOP-line command, any recorded plan-level finding. If the log itself names a headline number and the file it came from, quote it with `path:line` and the `provisional` tag; if not, write `not measured` — never hunt through raw logs for a number to fill the cell, and never render a figure. The bounds are in `references/digest_rubric.md`, tight on purpose: this tier exists so a week's work is visible, not so the digest can grade it.

### Step 4: Derive what moved

Compare this run set against the previous digest's `sources:` list: runs appearing for the first time; runs whose verdict changed and in which direction; runs `provisional` there and report-backed here; claims a report now calls refuted or a kill-criterion hit. Report-backed rows only. No previous digest → state that this is the first digest and omit the section.

### Step 5: Gather the surrounding context

- **Plan-tree changes in the period**: plans whose `updated` (or `finalized:`) falls in the window — created, revised, decomposed, finalized. The scan's plan frontmatter is the whole input; do not diff bodies.
- **Gaps and outstanding follow-ups**: in-scope non-exempt runs with no analysis report; leaves with no `exec_runs`; leaves whose EXEC_LOG has an unchecked STOP-line command; execution branches that Pass 1's `--git` section (or `git branch --list '[0-9]*_*'`) shows still unmerged — their records live on the branch, possibly invisible from this checkout, so name the branch, route to `star-plan-executor <leaf>` for its merge confirmation point, and never quote a result across a branch boundary; and whether `wkdrs/results/results.md` (or the scoped `wkdrs/results/results_<slug>.md`) passes its source binding with the current eligible analyses required. The helper may hash its named evidence for freshness; do not parse or re-score raw results.

### Step 6: Write the digest

Before drafting, apply the human-writing contract (`docs/mds/star-workflow/research-workflow-conventions.md` §7). Protect the covered window, source tiers, numbers, verdicts, provisional labels, commands, negative results, and plan findings; the style pass may clarify relationships but may not infer causality or soften an adverse result.

Fill `assets/digest_template.md` (Chinese: `assets/digest_template_zh.md`; the digest's language is `STAR_LANG` where it is set, else the dialogue language, else the language the in-scope plans carry when they agree) and write it to `wkdrs/digests/EXPT_DIGEST_<YYYY-MM-DD>.md` for series modes (`incremental`, `window`, `all`), or `wkdrs/digests/EXPT_DIGEST_<slug>_<YYYY-MM-DD>.md` for `plan` mode (where `<slug>` is the target plan's `<prefix>_<slug>`, so a same-day `plan` digest never overwrites a series digest). Real dates only, from the system clock (conventions §4). A second digest of the same target on the same day overwrites that day's file; a later day writes its own — the directory is the timeline.

**The last covered date is only advanced by a digest that covers a period ending today.** A `plan`-mode digest is a retrospective read of one family: it writes its file but leaves the series' resume point alone. Set its `covers.through` to what it actually covered, so a backward-looking read never makes the next incremental run skip work. `references/scope_spec.md` states this precisely.

### Step 7: Digest & routing

Period first, kept short because the detail lives in the digest file: window and scope, how many runs were report-backed / provisional / engineering-only, the headline of what was learned, what moved since the previous digest, the top gaps. Then the routing: an unanalyzed run → `star-expt-analyst <run dir>`; a stale results table → `star-expt-analyst aggregate`; an unexecuted or awaiting leaf → `star-plan-executor <slug>`; a refuted claim or a kill-criterion hit → `star-plan-reviser <slug>`; the current state of the tree → `star-flow-status`. End with the digest path, and one line saying it is a progress record whose numbers are quoted from reports, not verified here.

### Step 8: Ledger (ledger mode only)

`ledger` runs this step alone: roll every artifact's `model_trail` into one table of who wrote what, mechanically — read, group, count, write, and no verdict from the counts. The procedure is in `references/ledger_spec.md`, read when that is the mode and not before; a digest over a period or a plan reads none of it.

## State & File Rules

- The only writes are `wkdrs/digests/EXPT_DIGEST_<YYYY-MM-DD>.md` (or `wkdrs/digests/EXPT_DIGEST_<slug>_<YYYY-MM-DD>.md` in `plan` mode) and — in `ledger` mode only — `wkdrs/digests/MODEL_LEDGER.md`. Nothing else, anywhere — no figures, no scripts, no subdirectories.
- Never touch: `metds/plans/*` (including `exec_status`, `exec_runs`, `updated`); `wkdrs/<run>/EXEC_PLAN.md` and `EXEC_LOG.md`; any `EXPT_ANALYSIS_<date>.md` (this skill's input, never its output); `wkdrs/results/results.md` and `wkdrs/results/results_<slug>.md` (the results table is `star-expt-analyst aggregate`'s; a digest number must never reach it); `${CODE_NAME}/`; `.env`.
- Never move, rename, or delete a run directory, log, artifact, or an older digest. An older digest is the series' history and the next run's baseline.
- Older digests are read for their frontmatter only — `covers`, `sources`, `previous`. Never rewrite one to reconcile it with what is now known.
- Its scan and source-binding helpers use declared shell tools without Python (conventions §3.4); never install or upgrade packages (conventions §3.5). This skill needs no packages beyond file reads.
- Nothing heavy: no training, no evaluation, no full-dataset passes, no costly API calls (conventions §2).
- Git: read-only; never commit (conventions §1). Under `wkdrs/` only `*.md` escapes the ignore rule, so the digest series **is** versionable — it is markdown under `wkdrs/digests/`. Those files stay unstaged until the user commits them; say so if they ask about sharing.

## Dialogue Discipline

- Ask via AskUserQuestion only where the workflow calls for it (an ambiguous plan name, an argument that parses as neither a window nor a plan). If it is unavailable (headless / scripted), fall back to plain text and require an explicit answer. Since the skill writes nothing outside its own digest, there is no confirmation point — but for the same reason, never state or imply that you changed a plan, a status, a report, or the results table.
- Never present a provisional number as a result in chat either. If the digest tagged it unverified, the reply says so too.
- Reply in the language the paragraph at the top of this file resolved — `STAR_LANG` where it is set, the dialogue otherwise — and load the `*_zh.md` resources when that language is Chinese. This run is forked: its reply reaches the user through whatever invoked it, which changes nothing about the language it is written in. Keep technical terms — metric names, log keys, file paths, run names — in English inside Chinese digests.
