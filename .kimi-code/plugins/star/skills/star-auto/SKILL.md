---
name: star-auto
description: Drive the STAR workflow toward the goal an explicitly invoked /star-auto request states, starting each next skill itself under that invocation's grant. Do not use unless the user typed /star-auto.
disableModelInvocation: true
---

# Drive the workflow toward a goal

Read `.agents/commands/star-auto.md` from the current project root and follow it as the authoritative procedure.
Write the user-facing wording in the language resolved under conventions §7.6: Chinese when `.env` sets `STAR_LANG=zh`, or when it is unset and the conversation is in Chinese. `.agents/commands/star-auto.md` is the only procedure; its decisions do not change with the language.

Adapt its invocation spelling and model routing for Kimi Code:

- `/star-auto` (shorthand for `/skill:star-auto`) `<goal> [stop=<stop line>] [involve=<level>]` is this command.
- `/skill:star-<name> <argument>` is the spelling where the shared file writes `/star-<name> <argument>`.

For every run this command starts, resolve its tier and any mode exception under conventions §10.8, then resolve the `kimi` entry of that tier key or its untagged fallback, splitting off a recognized final `@<depth>` (unrecognized `@` suffixes stay part of the model name). Kimi exposes no per-dispatch depth parameter: when a depth is configured, target the secondary-model pool alias binding that model at that depth — conventionally `<model>-<depth>`, registered by hand or via `bash execs/configure.sh --kimi-pool`, never by a skill run; a configured depth is a routing difference even when the tier model aliases the active model. When the resolved value is non-empty and the current `Agent` or `AgentSwarm` schema exposes `model`, dispatch the whole selected skill on the target alias only if the configured secondary-model pool accepts it (falling back to bare `<model>` when the depth alias is absent, and stating once that the depth went unapplied); apply this to unmarked and `†` skills alike. The brief is self-contained: the Kimi-owned skill path to read in full, the original invocation, resolved `tier=<name>` and `involve=<level>`, `auto=unattended` when present, and the language resolved from `STAR_LANG` or the dialogue. It inherits every confirmation, STOP-line, sandbox, and approval boundary from the shared procedure; model routing authorizes nothing more. Do not pass the parent session's model provenance as the child's; the delegate records the actual model it runs on (or `unrecorded` if unknown).

With an empty value, no selectable pool, no `model` field, a forced pool choice, an unavailable alias, or a rejected dispatch that has not started work, retain the original route: start an unmarked skill with the Skill tool and follow the Kimi-owned copy from the current project's available skills; for a skill marked †, dispatch the subagent the shared file requires. When a non-empty key cannot route, state one reason and do not edit the user's Kimi configuration.

In an active `AgentSwarm` session or across multiple ready disjoint leaves, coordinate concurrent workers under conventions §6, §11, and §13 (Kimi Code), passing configured secondary-model pool aliases when available, keeping blind reviews isolated from implementation chatter, and keeping shared plans and merges single-writer under the coordinator. Live `waiting` runs do not block advancing or dispatching ready disjoint leaves, and in-flight waiting and monitoring via host-native tools or workers stays free while preserving `launch_state.sh` receipts, review gates, `stop=` limits, and objective-only early-stop boundaries.

If `.agents/commands/star-auto.md` is missing, report that the project does not contain the STAR auto procedure instead of guessing from the plugin package.
