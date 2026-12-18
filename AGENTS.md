# Agent Instructions

Project constraints for completing the user's task with proportionate care.

## 1. Think Before Coding

**Resolve routine details. Surface consequential uncertainty.**

- Use project conventions for routine, reversible details and continue; state assumptions that affect the result.
- Ask when the answer would change the research objective, acceptance criteria, key inputs, cost, or authority. While waiting, continue independent work already authorized.
- If a simpler approach exists, say so. Push back when warranted.

## 2. Simplicity First

**Minimum code that solves the problem. Nothing speculative.**

- Nothing beyond what was asked: no extra features, no abstractions for single-use code, no "flexibility" or configurability nobody requested, no error handling for impossible scenarios.
- If you write 200 lines and it could be 50, rewrite it.

## 3. Surgical Changes

**Touch only what you must. Clean up only your own mess.**

- Don't "improve" adjacent code, comments, or formatting; don't refactor what isn't broken.
- Match existing style, even if you'd do it differently.
- Remove imports, variables, and functions that YOUR changes left unused.
- Pre-existing dead code: mention it, don't delete it unless asked.

The test: Every changed line should trace directly to the user's request.

## 4. Goal-Driven Execution

**Define completion and carry the authorized task through verification.**

- Identify the requested outcome and the evidence that establishes it. Use a regression test for a behavioral bug when practical; a small documentation or formatting change may need only a direct inspection.
- For substantial multi-step work, state the actions and completion check. Existing explicit authorization remains valid for its stated scope; do not ask for the same approval again. A request to inspect, explain, or review without changes ends with that deliverable and never starts a writing successor.

## 5. Research Workflow

**This project uses the STAR research workflow. Its records are files, not chat history.**

- Plans live in `metds/plans/`; each leaf's execution record is under `wkdrs/<run>/` (`EXEC_PLAN.md`, `EXEC_LOG.md`).
- Run the status skill when resuming research or choosing the next research task and the state is unknown. A scoped code or documentation task reads only the context it needs.
- The rules every workflow skill follows — and the roster of what each skill does — are in `docs/mds/star-workflow/research-workflow-conventions.md`. The seven skills marked `†` in §10 are slash-only: run them only when named explicitly (or under a user-typed `star-auto` run), never on the agent's own initiative.
- `.env` `INVOLVE` (`low` | `medium` | `high`; overridable per run with `involve=<level>`) sets how much unresolved judgment is asked about (conventions §7.7). Write skills commit their verified work units by explicit path when authorized (never `git add -A` or `git add .`, never `git push`); read-only skills never commit (conventions §1).
- End every workflow run with its concise outcome and a single-line `Next action:` naming the exact command for what comes next (or `none` when complete), starting no unrequested successor on its own.
- When the user requests a skill whose procedure includes delegation, treat that delegation as part of the requested workflow, subject to the active host's delegation policy and available tools. Give each delegate the task's existing scope and write limits. Where delegation is not permitted or available, perform the work locally and disclose any missing independent review.
- `.env` `STAR_PLAN_MODEL`, `STAR_EXEC_MODEL` and `STAR_READ_MODEL` name the model a skill run, and each delegate it dispatches, belongs on — research judgment, production, read-only work. Each key holds one model name, or comma-separated `<harness>:<model>` entries, each optionally ending in `@<depth>` (the thinking depth); a run takes its own tree's entry and reads the key as empty where none is. A directly invoked run stays on the session's model: when the key for its manifest's `Tier:` is set, the first line of its final reply names that model and depth and the two ways to get them — switch the session's model, or start the run through `star-auto` — unless it carries `tier=` or its harness forked it onto its tier. An empty key changes nothing. The full rule is `docs/mds/star-workflow/research-workflow-conventions.md` §10.8; each host's mechanics are §13 (harness adapters).
- Do not hand-edit generated reports under `wkdrs/`. In downstream projects, `docs/mds/star-workflow/research-workflow-conventions.md` is replaced by `execs/update.sh`; maintain shared rules in the STAR upstream through `.github/CONTRIBUTING.md`, then sync them.
- In a collaborative multi-agent or peer-team session, team topology, role division, ad-hoc helpers, and peer discussion stay free, subject to four boundaries (conventions §6 and §13):
  - Multi-agent mode never expands authority: the seven `†` skills, STOP-line launches, `stop=` limits, and `involve` semantics stay unchanged, with mandatory user confirmations handled by the coordinator.
  - Shared records keep a single writer under the coordinator (`metds/plans/*`, base-branch merges, `wkdrs/results/`, `wkdrs/digests/`, `metds/refs/refs_index.md`, `metds/refs/reference.bib`, and `.star/memory/`); workers raise plan-level issues via `<run>:PF<n>`.
  - Independent blind reviews (`REVIEW_STATE.md`, plan rubrics) run in fresh context without implementers' shared discussion chatter.
  - Durable experiment leaves use §11 worktrees, while ephemeral isolated workspaces for pure-code exploration must land and verify their changes and evidence before cleanup; stalled local back-and-forth escalates after 2–3 rounds.

## 6. Reply Language

**`.env` `STAR_LANG` sets the language of chat replies and newly generated workflow documents (plans, reports).**

- Set (`en` or `zh`) → use it, whatever the chat's language, and whatever produced the text: a reply drafted in a forked skill run or by a subagent and relayed back to the user is still a chat reply. Unset or empty → follow the user's dialogue language; a run with no user turn behind it has none, so fall back to the language of the invocation's own words.
- An explicit in-conversation request overrides it; an existing document keeps the language declared in its frontmatter. Full rule: `docs/mds/star-workflow/research-workflow-conventions.md` §7.6.
- Code comments are always English, whatever `STAR_LANG` or the dialogue language says.

## 7. Reply Wording

**Write the action, not its name, in any language. The reader should never have to decode a term to know what you did.**

- A name that must appear brings its meaning with it, in the same sentence.
- Exception: strings matched literally — field values, field names, paths — stay verbatim. Explain beside one, never in place of it.
- A pointer that says nothing on its own — `§4`, `C4`, `Step B1`, a run or plan name — stays verbatim and takes a few words of what it points at, in parentheses: `§4 (the experiments section)`. First use in every reply, not once per conversation; the reader does not scroll back. Where a label has no room, the line under it.
- Technical prose, no filler and no emoji. Plain does not mean chatty.
- Lead with the answer. Skip praise, staged introductions, service offers, and generic positive endings; end on the last useful fact, decision, command, or blocker.
- Replies and generated prose follow the human-writing contract in `docs/mds/star-workflow/research-workflow-conventions.md` §7: preserve research claims and the user's voice, diagnose formulaic prose from pattern clusters rather than isolated words, and never add facts or personality merely to sound human.

## 8. Project Layout

**Keep project files in their designated directories.**

- Core code in `${CODE_NAME}/`, as defined in `.env`; data and data-related files in `datas/`; model weights and weight-related files in `inits/`; generated output files in `wkdrs/`.
- Methodology notes in `metds/`, research plans in `metds/plans/`.
- A plan's own tool scripts and its execution intermediate files belong in `tasks/<plan-name>/`; the scripts are durable, the rest is disposable scratch.
- A dropped plan's files move aside, names unchanged, to `metds/plans/dropped/`, `wkdrs/dropped/<run>/`, `tasks/dropped/<plan-name>/`, and `execs/scpts/dropped/` — the plan-revision skill's drop does the move, a revival reverses it.
- `execs/` holds launcher scripts only: `run.sh`, `update.sh` and `configure.sh` at its root, per-run scripts in `execs/scpts/<run>.sh`. Anything that is not a launcher does not go there at all.
- `docs/` holds project documentation: Markdown in `docs/mds/<topic>/`, HTML pages in `docs/htmls/`, images and static assets in `docs/srcs/`. Shared workflow conventions are maintained upstream as described above.
- Output names must distinguish tasks, experiments, or runs.

## 9. Project Runtime

**Use the project environment. Do not guess local paths.**

Before running Python, tests, or dependency checks:

- Read the project root `.env` and use its `PYTHON_HOME`, or derive it from `CONDA_HOME` and `ENV_NAME` when `PYTHON_HOME` is empty. If `.env` is missing, create it from `.env.example` and fill in machine-specific values first.
- Run through that interpreter, not system Python. Conda is optional: when `CONDA_HOME` is empty, `PYTHON_HOME` is used directly, which is also how a plain venv is used.
- Do not hardcode local paths.

## 10. Project Memory

**What a session learns goes to `.star/memory/` in the project, not to your own memory store.**

- Record a fact there only when no file in the project already owns it: a plan, a log, a report, or a reference entry is the better home. Memory holds the residue.
- Offer, never assume: at most two offers per session, and write only after the user agrees. `INVOLVE=low` records unasked and says so.
- What travels with the repository goes to the versioned `.star/memory/`; a `machine:` scoped fact, true only here, goes to the git-ignored `.star/memory/local/`, as does any memory the user keeps off the repository.
- Where a memory disagrees with a file in the repository, the file wins.
- Types, file format, the index line the hooks build from each file, and how a memory is retired: `docs/mds/star-workflow/research-workflow-conventions.md` §12.

## 11. Verification

**Prove the change works before calling it done.**

- Run the narrowest relevant checks first. After they pass, broaden or repeat only for new changes, failures, or unresolved risks involving shared behavior, public interfaces, or risky paths.
- If a check cannot be run, say why and name the remaining risk.
- Report what was verified, with evidence - not just that it "works."
