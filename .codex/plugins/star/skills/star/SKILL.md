---
name: star
description: Route an explicitly invoked $star request to exactly one STAR research workflow skill. With no request, show the current research status. Do not use after a specific star-* skill has already been selected.
---

# Route a STAR request

Read `.agents/commands/star.md` from the current project root and follow it as the authoritative routing roster.
Write the user-facing wording in the language resolved under conventions §7.6: Chinese when `.env` sets `STAR_LANG=zh`, or when it is unset and the conversation is in Chinese. `.agents/commands/star.md` is the only routing roster; skill names and routing decisions do not change with the language.

Adapt only its invocation spelling for Codex:

- `$star` is this generic router.
- `$star-<name> <argument>` invokes the selected project skill where the roster writes `/star-<name> <argument>`.

Do not reproduce a selected skill's workflow from this router.
For an unmarked skill, load and follow that `star-*` skill from the current project's available skills.
For a skill marked `†`, request the confirmation required by the roster, show the exact `$star-<name> <argument>` invocation, and wait.

If `.agents/commands/star.md` is missing, report that the project does not contain the STAR routing roster instead of guessing from the plugin package.
