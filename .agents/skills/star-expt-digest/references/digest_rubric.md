# Digest Rubric — the two tiers, what moved, and what a digest never does

**Engineering-only records.** Apply the current exemption check before the two evidence tiers below. A current exemption is listed separately as engineering progress with no metrics, not as a provisional experiment or missing-analysis gap. Invalid exemption claims route to the executor. These records never enter numeric comparisons, and a period containing only such work says that no experimental results were produced.

The digest is a **progress record**, not a results table. `wkdrs/results/results.md` is the verified results table; `metds/evaluation.md` is the protocol; this is the narrative of what happened between two dates. This file defines what may enter it, at what level of trust, and where the line is.

## The two tiers

Current engineering exemptions are listed separately; every remaining experimental run belongs to one of the following tiers, which never share a numeric table.

### Tier 1 — report-backed

The newest analysis must first pass source_state with current leaf/ancestor constraints required. Only then read sections 2, 3 and 7 (verdict, scorecard, interpretation). A stale/unknown binding allows a progress note and refresh route, never copied numbers/verdicts or a numeric fallback from the log. The helper checks evidence bytes; metric interpretation and re-verification remain the analyst’s work.

- the run verdict (`met` / `partially met` / `not met` / `inconclusive` / `invalid`);
- the §5 done-criteria scorecard, condensed to one line;
- the headline metrics, each carried over as `{value, source, split, seeds, spread}` exactly as the report records them — a number over one run reads `n=1` here, never blank;
- any blocker or major observation, and any plan-level finding or kill-criterion hit it names.

**Do not open the run's raw logs to supplement a report.** Going behind it to "check" or to add a metric it omitted is per-run analysis, which is `star-expt-analyst`'s job and carries a verification pass this skill does not run. A report that looks wrong is routed (`star-expt-analyst <run dir>` to refresh it), not corrected here.

Numbers are copied **with provenance, not re-verified** (`SKILL.md` Core Principle 3). The digest records the source the report cited so a reader can check it. That is the whole cost difference from an `aggregate`, and why a digest can run weekly.

### Tier 2 — provisional

An experimental run without a current analysis or engineering exemption is provisional. If an existing report has a stale/unknown binding, show progress and its refresh need without numbers.

**Read only `EXEC_LOG.md`.** From it: the log `status`, steps done / total, any `blocked` step, any unchecked "Awaiting user" STOP-line command, any recorded plan-level finding. Only for a run with no analysis report at all, if the log itself names a headline number **and** the file it came from, quote it with `path:line`; otherwise the cell is `not measured`. An existing stale/unknown analysis never uses this numeric fallback.

Hard bounds on this tier:

- **Never hunt for a number.** If the EXEC_LOG does not hand you one, the answer is `not measured`. Grepping the run's metrics files, parsing a results JSON, or reading a TB event file is analysis, out of bounds here.
- **Never render a figure**, never run a parsing script, never compute a derived quantity (a mean over seeds, a delta, a percentage).
- **Never score a provisional run** against a §5 done-criterion. It has no verdict; the frontmatter records `verdict: —` and §4 shows only its `EXEC_LOG` status and routing (`star-expt-analyst <run dir>`).
- **Every provisional value is tagged** `provisional (unverified)` in the table and carries its `path:line`.

A provisional row always carries its routing: `star-expt-analyst <run dir>`.

### The wall between the tiers

A provisional number may **never**:

1. appear in the report-backed table, or in a table that mixes the two;
2. be used to compute or claim a delta in "What Moved";
3. be quoted in the digest's headline, or in the chat reply, as a result or an outcome;
4. enter `wkdrs/results/results.md` or any scoped `wkdrs/results/results_<slug>.md` — a digest writes no results table, and the results table's own trust model re-verifies from source, which a provisional number by definition has not passed;
5. be described with a word that implies a judgment — `improved`, `beat`, `met`, `confirms`, `works`. The neutral verb is "reports": *the log reports 0.41 at `train.log:812` (provisional)*.

The wall is what makes the provisional tier safe. Remove it and the digest becomes a second, unverified analyst producing numbers that contradict the results table.

## What moved

Derived by diffing this digest's run set against the previous digest's `sources:` list. **Report-backed rows only** — a provisional run has no verdict to move.

| Movement | Fires when |
|---|---|
| New run | the run is absent from the previous `sources:` |
| Verdict changed | the same run appears in both with a different `verdict` |
| Newly analyzed | the run was `tier: provisional` there and is `report-backed` here |
| Report refreshed | same run, same tier, but a newer `report:` filename |

State the direction plainly (`not met → met`), name the run and both report dates, and stop there. **Why** it moved is not yours to say (Core Principle 5). A verdict that went `met → not met` is a finding worth leading with, and worth routing to `star-plan-reviser`.

No previous digest → the section is omitted, and §1 says the series starts here. An empty diff against a previous digest is written as "nothing moved", which is itself information: runs happened and no verdict changed.

## What a digest never does

- **Never attributes a delta to a cause.** Inherited verbatim from `aggregate_spec.md`. A variant that won, won; naming the reason needs a controlled comparison no skill in this family runs.
- **Never scores a criterion.** The verdict is quoted from the analysis report or it is absent.
- **Never restates a protocol or a method.** How a benchmark is run is `metds/evaluation.md`; what the method is, `metds/overview.md`. The digest cites and moves on.
- **Never becomes the quotable source.** Every digest says, in its own header, that its numbers are copied from reports and that `wkdrs/results/results.md` is the verified results table. A number quoted into a paper from a digest is a misuse the file warns against.
- **Never fills a gap by running something.** An unexecuted leaf, an unanalyzed run, an awaiting STOP-line command: each is a listed gap with the command that closes it, handed back to the user (conventions §2).
- **Never reports an empty period as an achievement.** No runs in the window is written as "no runs in this period", with the newest run date and the last covered date, and nothing else. Padding an empty digest with the state of the tree is `star-flow-status`'s output, not this one's.

## Writing the headline

With no current experimental analysis, the headline states engineering/provisional progress and pending work, without a scientific claim or numeric comparison.

One short paragraph. It answers *what did we learn in this period* using only report-backed evidence:

- Lead with the finding, not the activity. "The 3-way ablation refutes the shared-head hypothesis at `02_core-method`" beats "three runs completed this week."
- A negative result leads if it is the period's biggest fact. A kill-criterion hit always leads (`analysis_rubric.md`'s stance, carried here): it is the plan working.
- Name what is still unmeasured, in one clause. A period that produced numbers for two of five claims should say which three are still open.
- If every in-scope run is provisional, the headline says exactly that — *N runs completed, none analyzed yet* — and nothing about their numbers. That is the period's honest headline, and it routes straight to `star-expt-analyst`.
