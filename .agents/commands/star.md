# Route a STAR request

Use the roster below to route a research-workflow request to exactly one STAR skill.

| Skill | | Purpose |
| --- | --- | --- |
| `star-code-architect` | † | Set up or reorganize the codebase and write `metds/codearc.md` |
| `star-code-release` | † | Prepare the repository for release (`gather`, `polish`, `readme`, `check`); it never publishes one |
| `star-code-reviewer` | | Review code against the conventions and what a plan promised |
| `star-env-builder` | | Build and verify the project's Python runtime from `.env`, or install packages into it (`add <package>…`) |
| `star-expt-analyst` | | Judge a run's results against its done-criteria; build the cross-run results table (`aggregate`); check a still-running job's health (`watch`) |
| `star-expt-digest` | | Summarize recent progress incrementally, over `<N>d` / `<YYYY-MM-DD>` / `all`, for a plan family, or build the model provenance table (`ledger`) |
| `star-flow-status` | | Show the plan tree, progress, and exactly one next action |
| `star-idea-storm` | † | Converge a vague interest into a scored, finalized research topic |
| `star-metd-summarize` | | Compile the finished plan tree into paper-ready method documents |
| `star-plan-coach` | † | Draft or reopen a research plan, one coached question at a time |
| `star-plan-decomposer` | † | Split a finished plan into executable leaf sub-plans |
| `star-plan-executor` | | Execute a leaf sub-plan: plan, code, lightly validate, and record |
| `star-plan-reviser` | † | Revise a plan against execution evidence through one reviewed candidate list; drop, revive, or close a finding (`close <PF-id>`) |
| `star-proj-adopt` | † | Adopt an already-started project into STAR (`backfill` to sync history) without disturbing it |
| `star-refs-reviewer` | | Build per-paper notes, a verified `reference.bib`, or run `add`, `verify`, `organize`, `synthesize`, `survey`, `score` |

The seven skills marked † are explicit-only because each controls a researcher-owned decision. This generic `/star` router never starts one: ask for explicit confirmation, give the exact `/star-<name> <argument>` command, and wait. The other eight may be selected when the request plainly matches.

A request to pursue a goal autonomously — keep running whatever the plan tree needs next until something is reached — is not routed to one skill: give the exact `/star-auto <goal>` command and wait. Typing it is the grant that lets that run start the marked skills itself (conventions §10.7).

If the request is empty, select `star-flow-status`. Otherwise, name the chosen skill, give the one-line reason, and pass through the request as its argument — normalizing any recognized mode intent to the skill's leading mode token first (for example, `add <packages>` for `star-env-builder`, `watch <target>` or `aggregate [plan]` for `star-expt-analyst`, `ledger` or `<N>d` for `star-expt-digest`, `verify` / `organize` / `synthesize` / `survey <topic>` / `score` / `add <papers>` for `star-refs-reviewer`, `backfill` for `star-proj-adopt`, `close <PF-id>` for `star-plan-reviser`, or `gather` / `polish` / `readme` / `check` for `star-code-release`) while preserving the target and remaining constraints verbatim. Start an unmarked skill through the active harness's native skill mechanism and use that harness's owned copy. If two skills are equally plausible, ask one concise question instead of blending their scopes. Never bypass a skill by producing its owned artifact from general knowledge.

A status, explanation or review-only request authorizes only that deliverable. Preserve it through routing: do not start fixes, implementation, installs or another writing successor merely because a report recommends one. Existing explicit execution authorization may permit follow-through within its goal and limits (conventions §10.6).

Write user-facing routing replies in the language resolved under conventions §7.6 (`STAR_LANG` in `.env`, else the dialogue language), keeping skill names and routing decisions unchanged.
