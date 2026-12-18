---
description: Drive the STAR workflow toward a stated goal, starting each next skill itself
argument-hint: "GOAL [stop=<stop line>] [involve=low]"
---

Read `.agents/commands/star-auto.md` and follow it with this invocation: [$@]

For every run this command starts, resolve its tier and any mode exception under conventions §10.8, then resolve the `pi` entry of that tier key or its untagged fallback using Pi's `provider/model` spelling, splitting off a recognized final `@<depth>` (unrecognized `@` suffixes stay part of the model name). `star_subagent` exposes no per-dispatch thinking-depth parameter: pass only the bare `provider/model` as `model` (never pass `@<depth>`), and state once when a depth was configured that `star_subagent` cannot apply it. With a non-empty model and an installed `star-runner` whose dispatch schema accepts `model`, delegate the whole selected skill to `star-runner` and pass that `model`; it is not a `star-implementer` action dispatch. The brief is self-contained: the Pi-owned skill path to read in full, the original invocation, resolved `tier=<name>` and `involve=<level>`, `auto=unattended` when present, and the language resolved from `STAR_LANG` or the dialogue. It inherits every confirmation, STOP-line, sandbox, and approval boundary from the shared procedure; model routing authorizes nothing more. Do not pass the parent session's injected provenance line as the child's; each `star_subagent` process receives and records its own live session model.

With an empty value, no `star-runner`, no supported `model` field, an unavailable model, or a rejected dispatch that has not started work, retain the original route: for an unmarked skill, read the Pi-owned copy under `.pi/skills/` in full and follow it; for a skill marked †, dispatch the subagent the shared file requires. When a non-empty key cannot route, state one reason and do not change the extension or model configuration from this run.

When multiple ready disjoint leaves or independent audit units can advance in parallel, coordinate them through `star_subagent`'s parallel `tasks[]` or sequential `chain[]` modes across `star-collector`, `star-implementer`, `star-auditor`, and `star-runner` with per-item `model` overrides under conventions §6, §11, and §13 (Pi), keeping shared plans and merges single-writer and preserving every confirmation and STOP-line boundary.
