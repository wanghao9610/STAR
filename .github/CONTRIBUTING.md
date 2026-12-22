# Maintaining STAR

For people changing STAR itself. **Not** for projects built from STAR — `.github/` is outside
`execs/update.sh`'s sync set, and the Quick Start tells users to delete it.

## The shape of the problem

The fifteen skills have one authored source, `.agents/skills/`, and six generated harness trees:
`.claude/skills/`, `.cursor/skills/`, `.dsh/skills/`, `.kimi-code/skills/`, `.pi/skills/` and
`.qwen/skills/`. `.github/scripts/port.sh` adapts the neutral source through ordered vocabulary rules
and anchored override records. A generated file whose complete bytes equal the source is a relative
link back to `.agents/skills/`; harness-specific output is a real file in that tree. CI runs the
generator in check mode, so a generated tree edited outside this workflow stops matching.

`.agents/skills/` is not one of those tools' private tree. It is where the `AGENTS.md` convention puts
skills, so Codex scans it as its only project root, Cursor scans it as a native root, and Pi and DSH
read it beside their own — any agent following the convention finds the same fifteen skills there.
That is why it is the one tree naming no harness's tools; see "What must differ, and what must not".

So the cost of changing one shared rule is measured in files, not lines. Recent examples:

| Commit | Files | Change |
|---|---|---|
| `78fadc5` | 25 | unify the dial identifier to `involve` |
| `1289ac4` | 26 | advertise the `involve=` token |
| `e9d6d28` | 34 | carry the QA thread across a long question series |

**Before editing seven trees, check whether the rule belongs in
`docs/mds/star-workflow/research-workflow-conventions.md` instead.** Consistency check 6 proves every
`SKILL.md` defers to that document, so a rule stated there reaches all fifteen skills in one file.
`877aaec` fixed the `involve=` token for twelve skills that way, in 2 files
rather than 24. Prefer this whenever the rule is not harness-specific.

The conventions name a specific harness, provider model, hook event or configuration path only in
§13 (harness adapters): invocation spelling, hook registration, per-runtime model-id provenance and
model/depth mechanics live there, and §0–§12 hold the shared rules, tier selection and where a run
executes. Project memory is §12 and the writing rules are §7's human-writing contract; there are no
separate spec files. When moving a mechanism, keep it in §13 and retarget its assertions in
`check_model_routing.sh`.

## `.agents/skills/` is the authoring baseline

Edit neutral semantics there first, then run `bash .github/scripts/port.sh --write`. Do not make a
shared wording change in a generated tree: it will either fail `--check` or be overwritten by the
next write.

All skill `references/*.md` files are English-only and kebab-case (no `references/*_zh.md` files).
Only the 26 output-scaffolding templates under `assets/` carry Chinese `*_zh.md` counterparts so
Chinese documents keep localized section skeletons without duplicating rule specs.

The fused repo-agnostic generator (`.github/scripts/port.sh` + `.github/scripts/port/port.pl` +
`.github/scripts/port/port.conf`) materializes and verifies all five derived target classes in one
pass — the six generated harness skill trees, Codex `agents/openai.yaml` symlinks, `.pi/prompts/`,
`.devin/skills/` explicit-only wrappers, and `.cursor/rules/agent-instructions.mdc` — and prunes
stale files via `prune_stale()`. Harness-specific behavior has two explicit homes under
`.github/scripts/port/`:

- `<tree>.rules` for an ordered vocabulary substitution that applies broadly;
- `<tree>.overrides` for a local structural or behavioral difference anchored to source-derived lines.

To add an override, make the intended change in that harness tree and run
`bash .github/scripts/port.sh --regen --tree <tree>` once, then inspect the recorded span and run
`--check`. `--regen` is a deliberate capture step, never a way to accept unexplained drift.
Frontmatter remains harness-owned and is preserved rather than generated (with Claude frontmatter
keys synced from `port.conf`).

The adapters retain a two-stage implementation so the established mappings remain reviewable:
`claude.rules` and `claude.overrides` first derive Claude wording from the neutral source; a
non-Claude harness then applies its existing Claude-to-harness rules and overrides. This is an
implementation layer only. `.claude/skills/` is generated and has no authoring authority.

## Shared 8-script runtime core (`.agents/scripts/`)

Every hook across all nine harnesses is a thin Bash 3.2 adapter backed by the canonical 8-script
shared core under `.agents/scripts/` (strictly zero `jq`, zero `python`/`python3`, zero `perl` —
Bash 3.2 + POSIX `awk` only; no `_core` suffix):

- `json.awk` / `json.sh` — chunked streaming JSON parser, reverse-seek reader, and 4-harness invocation scanner
- `shell_heredoc.sh` — shell quoting-context, heredoc, comment, and git `:(magic)` parser
- `commit_guard.sh` — unified git safety guard (14 subcommands, O(1) blob size check, plus STAR's `launch_gate` & `worktree remove --force` callback)
- `bash_gate.sh` — `INVOLVE=low` shell command gate (`STAR_BASH_GATE_PROFILE=research`)
- `involve.sh` — growing-tail `INVOLVE` resolver (Skill tokens can only escalate), path boundary gate, and Devin atomic `0600` session state
- `memory.sh` — CRLF-safe 9-harness project memory indexer and Kimi dedup injector
- `model_id.sh` — unified 9-harness model provenance engine (`--resolve`, `--subagent`, `--check`)

STAR also keeps its domain-specific helpers beside the shared 8-core: `workflow.awk`, `launch.awk`,
and `scan.sh`. All offline shell tests run under fake `jq`/`python`/`python3` `PATH` traps to prove
the zero-Python / zero-`jq` contract holds.

## What must differ, and what must not

Each of the six named trees names its own harness's tools; the shared root names none, because it
belongs to no one harness. This is deliberate, and it is the single thing most often mistaken for
drift.

| Tree | Tool | Invocation | Gate | Delegation | User questions |
|---|---|---|---|---|---|
| `.agents` | any agent reading the `AGENTS.md` root | `star-*`, no prefix | "your plan tool" | "a read-only sub-agent" / "a writing sub-agent" | "your question tool" |
| `.claude` | Claude Code | `/star-*` | `EnterPlanMode` / `ExitPlanMode` | `Agent`, `subagent_type: Explore` / `general-purpose` | `AskUserQuestion` |
| `.cursor` | Cursor | `/star-*` | `SwitchMode` → `plan` | `Task`, `subagent_type: explore`; writing delegates set no type | `AskQuestion` |
| `.dsh` | DSH | `/skill:star-*` | `exit_plan_mode` only — the human turns plan mode on | `subagent`, no type parameter at all | `ask_user_question` |
| `.kimi-code` | Kimi | `/skill:star-*` | `EnterPlanMode` / `ExitPlanMode` | `Agent`, `subagent_type: explore` / `coder` | `AskUserQuestion` |
| `.pi` | Pi | `/star-*` | none — Pi has no plan tool, so the skill holds the gate itself | `star_subagent`, `agent:` naming a `.pi/agents/` entry | `star_questionnaire` |
| `.qwen` | Qwen Code | `/star-*` | `enter_plan_mode` / `exit_plan_mode` | `agent`, `subagent_type: Explore` / `general-purpose` | `ask_user_question` |

Measured distribution, as a sanity check when you are unsure whether something is adaptation or drift:
the question tool splits by name — `AskUserQuestion` in 19 `.claude` and 19 `.kimi-code` files,
`AskQuestion` in 19 `.cursor` files, `ask_user_question` in 19 `.dsh` and 19 `.qwen` files, and
`star_questionnaire` in 14 `.pi` files; `SwitchMode` appears in 1 `.cursor` file and 0 elsewhere;
the subagent tool is `` `Agent` `` in 16 files each of `.claude` and `.kimi-code`, `` `Task` `` in
16 `.cursor` files, `` `subagent` `` in 16 `.dsh` files, `` `star_subagent` `` in 9 `.pi` files, and
`` `agent` `` in the same 16 `.qwen` files (the 2 `exec_plan` templates in every tree also use bare
`` `agent` `` for the role, so a plain grep returns 18 in `.qwen` and 2 in `.agents`). Four trees
carry `subagent_type` (16 files each in `.claude`, `.cursor`, `.kimi-code` and `.qwen`; 0 in `.dsh`,
`.pi` and `.agents`).
Skill bodies stay tool-neutral for shell calls (0 bodies name `Bash`, `Shell` or `run_shell_command`;
`Bash` appears only in `.claude`'s 15 `SKILL.md` `allowed-tools` frontmatters); the file reader
appears in 1 file per generated tree — `` `Read` `` in `.claude`, `.cursor` and `.kimi-code`,
`read_file` in `.qwen`, and `` `read` `` in `.dsh` and `.pi`. A term concentrated in the trees whose
harness actually has it is almost always correct.

**`.agents` appears in none of those rows, because its count in each of them is zero**, and check 23 is
what holds it there: its banned list is the union of the others' — every harness's file reader,
terminal, question tool and plan tool, Codex's included. A load in that tree says "file read", a
terminal call says
"shell" as the ordinary English word rather than as a name. The active host chooses a file reader
or shell command and its output budget; the neutral skill does not prescribe a fixed call sequence.

Every one of the six named trees' names was checked against its harness's own tool list, not against
how the other trees write it: Anthropic's Agent Skills docs, Cursor's tool surface, the [Kimi Code CLI
built-in tools reference](https://moonshotai.github.io/kimi-code/en/reference/tools.html), and for
Qwen Code its own source and the skills it bundles. Codex's list is the tool handlers in
`openai/codex` (`codex-rs/core/src/tools/`), where the registered names are `shell_command`,
`apply_patch`, `update_plan`, `request_user_input` and `spawn_agent` — the list a change under
`.codex/` is still checked against, and the one `.agents` was checked against while it spoke Codex.
One tree needed correcting: `.cursor` had inherited Claude's `Bash`. `.kimi-code`
needed neither correction — Kimi Code CLI's file tools are `Read`, `Write`, `Edit`, `Grep`, `Glob` and
`ReadMediaFile`, and its terminal is `Bash`, the same names Claude publishes — and the delegation it
does need holds: the `Agent` tool takes `subagent_type`, whose built-in values are `coder` (default),
`explore` and `plan`, and whose questions take `multi_select` where Claude writes `multiSelect`.

**Qwen Code publishes two names per tool, and only one of them belongs in a manifest.** The identifier
the model calls is snake_case — `run_shell_command`, `read_file`, `grep_search`, `edit`, `write_file`,
`glob` — and beside it sits a display label the interface shows: `Shell`, `ReadFile`, `Grep`, `Edit`,
`WriteFile`. Qwen Code's own bundled skills write only the identifiers; `ReadFile` and `Bash` appear
zero times in them. So this tree writes identifiers, and check 23 bans the labels here rather than
accepting them as a second correct spelling — a label in a manifest is a half-finished port. The
distinction is not only editorial: the commit guard's `PreToolUse` matcher is `run_shell_command`, and
a matcher naming `Shell` would match nothing, silently. The rest follows the same rule — plan mode is
`enter_plan_mode` / `exit_plan_mode`, delegation is the `agent` tool with `subagent_type` (`Explore`,
`general-purpose`, `fork`), and structured questions are `ask_user_question`, whose parameter is
`multiSelect`, the same camelCase Claude Code uses and the opposite of Kimi's `multi_select`.

Qwen Code takes all four STAR hooks: model-id provenance and project memory on `SessionStart`, the
commit guard and the involve gate on `PreToolUse`. That makes it one of the five harnesses carrying
the involve gate (alongside Antigravity, Claude Code, Codex and Devin), because its `PreToolUse` can
answer `permissionDecision: "allow"`.
Registration is the project's own `.qwen/settings.json`, loaded automatically, so there is no
global-install step like Kimi's — but a command hook's `timeout` there is in milliseconds, where every
other harness counts seconds.

`.cursor` used to be the tree with nothing to cite, and no longer is. The prose pages still publish
capabilities rather than identifiers — "Read files", "Run shell commands", a page titled
[Terminal](https://cursor.com/docs/agent/tools/terminal) — which is why `Read` and `Shell` began as
descriptive names this repository chose rather than names read off a list. Two config surfaces now
publish them: [hooks](https://cursor.com/docs/hooks) gives the `preToolUse` matcher values as
"`Shell`, `Read`, `Write`, `Grep`, `Delete`, `Task`, and MCP tools using the `MCP:<tool_name>`
format", and [permissions](https://cursor.com/docs/cli/reference/permissions) gives the tokens
`Shell(...)`, `Read(...)`, `Write(...)`, `WebFetch(...)`, `Mcp(...)`. **The guess turned out to match
the published names exactly**, so the two stay as they are — now because they are cited, not because
re-guessing them would only move the guess. The community-reported `read_file` / `run_terminal_cmd`
belong to neither surface; the SDK's own lowercase union (`"read"`, `"shell"`, `"task"`, …) is a third
namespace and not the one these files write in. What is
published there is the `Task` tool, in [Subagents](https://cursor.com/docs/subagents); `subagent_type`
is not, appearing only in community bug reports. Note which word moved where: in Cursor's vocabulary
`Bash` is the name of a subagent, not of its terminal.

Cursor publishes three built-in subagents — `explore`, `bash` and `browser` — so `explore` is the only
type this tree may name, and it is the only one it does. Its ten file-writing dispatch sites carried
`generalPurpose`, which the current docs do not list; none of the three built-ins is the file-writing
migrator it stood for, so those sites now set no type at all and state what they may write, which the dispatch brief
already gave them. Custom subagent manifests are now active for tier model routing: `.cursor/agents/`,
`.claude/agents/`, `.devin/agents/` and `.qwen/agents/` each ship the named tier delegates
(`star-plan.md`, `star-exec.md`, `star-read.md`, plus read-only `star-plan-blind.md` and
`star-read-local.md` under `.devin/agents/`) that `execs/configure.sh` stamps from `.env`. Cursor
loads `.cursor/agents/*.md` first (and `.claude/agents/` / `.codex/agents/` for compatibility, with
`.cursor/` winning a name clash); ordinary unrouted writing `Task` dispatches still omit
`subagent_type` rather than adding a separate built-in replacement.

`.agents` delegation is named by what the delegate does, since that tree can name no call: **a
read-only sub-agent** for collection, **a writing sub-agent** for implementation. What decides whether
one is dispatched is the same everywhere — the bounded / independent / materially helpful test of
conventions §6.1 — so the shared root states the test and leaves the call to whoever reads it. Codex's
own call is `spawn_agent` with `agent_type: explorer` or `worker`; when the current interface exposes
it, STAR also passes the tier's supported `reasoning_effort`, and an explicit depth may therefore
trigger a same-model dispatch. Its built-in `default` type has no use here, because every STAR
delegation is one of those two roles.

**A term appearing in the wrong tree is the actual defect.** One real case: 25 `.cursor` asset
templates told users "Claude Code injects it at session start" (`e149ae0`); every tree, including
`.claude/skills/`, shares `AGENTS.md` as the project rules document and carries only its own harness
vocabulary.

**The names a port forgets to adapt are the ones no reviewer looks at twice.** `Bash` and `Read` were
carried unchanged into `.cursor`, `.kimi-code` and `.agents` for as long as those trees existed, because
a tool name that reads like an ordinary English word does not look like Claude vocabulary — unlike
`AskUserQuestion`, which does. In `.cursor` and `.agents` that was the defect it looks like. `.agents`
also named `ask_user_question`, which is worse than an unadapted name: it is harness-shaped, lowercase and
plausible, so it reads as if someone had checked. Nobody had — Codex calls it `request_user_input`, and
that is the name the tree carried for as long as it was written for Codex. When
you port a tree, check every tool name against that harness's published tool list, not against how
familiar or how plausible the name feels. In `.agents` there is no list to check against, because no
tool name belongs there at all.

**Renaming on that suspicion, unchecked, is the same defect inverted.** `.kimi-code` had `Bash` and
`Read` because Kimi Code CLI calls them `Bash` and `Read`. v0.1.8 read them as unadapted Claude
vocabulary and renamed them to `Shell` and `ReadFile` across 30 files — names that harness has never
had — then wrote the rename into this file and into the change log as a name checked against Kimi's
own list, which is why nothing questioned it for eleven releases. The contradiction was legible from
v0.1.17 on, where `.kimi-code/hooks.example.toml` registers the commit guard against `PreToolUse`
matching `Bash`, the name every manifest beside it had stopped using; nobody read the two together.
A rename carries the same burden an inherited name does:
cite the harness's published list, and where a name is only ever a citation away, pin it. Check 23 now
holds the six trees' file reader, terminal and `subagent_type` values, so neither direction is a
matter of memory.

**A capability the harness has since gained is the same defect, aged.** A tree ported while its harness
lacked a mechanism keeps the workaround long after the mechanism arrives, and no check can see it —
the wording is self-consistent, and it is the platform that moved. `.cursor` carried the plain-text
substitute for structured questions at all 132 of `.claude`'s `AskUserQuestion` sites, and said outright
in 4 files that "Cursor has no structured question tool", which had stopped being true. When you port
a workaround, name the capability it stands in for, so the next reader knows what to re-check.

Everything else — rules, thresholds, step semantics, what each may write, rubrics — must not differ.

## `.pi` is the tree that ships its own mechanisms

Pi's built-in tools are `read`, `bash`, `edit`, `write`, `grep`, `find`, `ls` — lowercase, and that is
how this tree writes them. What matters more is what its own docs say it **intentionally does not
include**: sub-agents, plan mode, permission popups, MCP, to-dos, background bash. Three of those are
mechanisms the other five trees lean on. Rather than substitute for sub-agents and the confirm, `.pi`
vendors them, and a structured question tool, from **pi's own `examples/extensions`** (MIT), under
`.pi/extensions/`. Plan mode is left to the user, who can install one:

| Mechanism | Other trees | `.pi` |
|---|---|---|
| Structured questions | `AskUserQuestion` / `AskQuestion` / `request_user_input` / `ask_user_question` | `star_questionnaire` — one question per call, 2–4 options with the recommendation marked. Headless it returns `UI not available`, which is a stop, not a cue to ask in plain text instead. |
| Plan approval | `EnterPlanMode` / `ExitPlanMode` / `SwitchMode` / `update_plan` | None shipped. A plan mode the user installs is the **user's** switch: pi's own example registers a command and a flag, no tool. So the executor's Step 3 is the mode it imposes on itself — it says out loud that nothing is written or run until Step 4's approval, and holds itself to it. |
| Delegation | `Agent` / `Task` / `spawn_agent` / `agent` | `star_subagent`, dispatching to the roster in `.pi/agents/`: `star-collector` (read-only, §6.4), `star-implementer` (one step under a brief, §6.5), `star-auditor` (blind second read, §6.7), and `star-runner` (complete skill or stage dispatch for `star-auto` and EXEC hand-offs, §10.8). Its scope parameter defaults to `project` so it reaches that roster; upstream defaults to the user's own. |

**The two separators are not a slip.** `star_subagent` and `star_questionnaire` are tool names, and
every tool name in all seven trees is snake or camel — `ask_user_question`, `spawn_agent`,
`update_plan`, `AskUserQuestion` — as is every multi-word tool in pi's own examples
(`structured_output`, `reload_runtime`, `tool_search`). `star-collector` and
`star-code-architect` are things a person types or a file is named, and those are kebab throughout.
Unifying them would make one side the only exception in the repository.

Four consequences worth knowing before you edit it:

- **All of it is gated on project trust.** Untrusted, `.pi/extensions/` does not load and none of those
  tools exists. A skill that names one then falls back to what STAR does on a host without it —
  conventions §6.1's local fill, and plain text for a question. That fallback is stated once, in
  `.pi/APPEND_SYSTEM.md`, rather than in every skill that names a tool.
- **Every vendored name is prefixed, and that is not cosmetic.** pi **refuses to start** — `exit 1`,
  no session at all — when two extensions claim one tool name, flag, or command. These same examples
  are commonly installed user-level, so an unprefixed copy in the repo would brick pi for anyone who
  has them. The prefix covers the status and widget slots, session entries and the injected context
  marker too: an unprefixed marker lets a user-level copy filter out this copy's messages, silently.
  Nothing in `.pi/settings.json` can undo a collision — its `extensions` array only adds paths.
- **The involve gate is still absent.** That hook exists to answer the permission prompt before a file
  edit. The vendored confirm covers `rm -rf`, `sudo` and `chmod 777` — dangerous bash, not edits — so
  there is still nothing for it to answer. `.pi/extensions/star-hooks/` carries three scripts, not four,
  and `execs/update.sh`'s `missing_hooks()` has no Pi row.
- **Registration is code, and the scripts sit beside it.** `.pi/extensions/star-hooks/index.ts` plays the part `.claude/settings.json` plays
  elsewhere, and Pi discovers it by itself once the project is trusted. Its directory is in `HOOK_TREES`,
  not `HOOK_CONFIGS`: it holds no project settings, so an update replaces it rather than keeping it.
  The commit guard is the one hook whose shape genuinely differs — it prints the reason on stdout and
  refuses with a non-zero exit, and the extension turns that pair into Pi's `{ block: true, reason }`.
- **Pi discovers `.agents/skills/` too**, and on a name collision keeps whichever copy it finds first.
  `.pi/settings.json` already excludes `!**/.agents/skills/**` from Pi's skill discovery, backed by
  `.pi/APPEND_SYSTEM.md` (the same always-on guard `.cursor/rules/skill-roots.mdc` provides for Cursor).
  Do not delete `.agents/`: every harness depends on `.agents/scripts/` and `.agents/commands/` at runtime.

## `.agents` is the authored neutral form

The neutral source is not required to mirror one harness's control structure: its executor has 7
steps where the generated harnesses have 9. Its heading structure differs from `.claude` in 4 files — two under `star-plan-executor` (the manifest and
`agent-dispatch-spec.md`), two under `star-code-architect`
(`orchestration-spec.md` and `survey-spec.md`) — and those differences are not simple
omissions: it restructures. `stop-line-rules.md` was another until the tree stopped naming
a harness: it was titled "what **Codex** runs", and now says "what the agent runs", which is what
`.claude` says, so it agrees heading for heading.

It is therefore **exempt from exact heading-sequence parity with the six generated trees**. Claude
remains their internal comparison baseline only because the other five harness adapters preserve its
expanded structure; this does not make Claude an authored source. Check 14 still compares the set of
`##` sections in every `.agents` manifest with its generated Claude manifest, and generation checks
ensure the six outputs reproduce from `.agents/skills/`. Those checks cannot decide whether a section
deleted from the authored source and regenerated everywhere was still required, or whether retained
headings preserve the required meaning; see below.

## Skill frontmatter does not port

`.claude/skills/*/SKILL.md` carries `argument-hint` and `allowed-tools`. **Of the other six trees only
`.qwen` carries `argument-hint`; none carries `allowed-tools`, and none should.** Each key was checked
against its harness's own surface rather than against how plausible it looks there — the discipline the
tool names get above, applied to frontmatter.

| Tree | `argument-hint` | `allowed-tools` | Where tool pre-approval actually lives |
|---|---|---|---|
| `.claude` | supported | supported | the skill, scoped to the turn that invokes it |
| `.cursor` | not a field | not a field | `.cursor/cli.json` `permissions.allow`, session-wide |
| `.dsh` | not a field | not a field | DSH workspace-write sandbox / profile config — not per-skill |
| `.kimi-code` | not a field | not a field | `~/.kimi-code/config.toml` `[[permission.rules]]`, user-level |
| `.qwen` | supported, and carried | read as `allowedTools`, deliberately not ported | `.qwen/settings.json` `permissions.allow`, project-level |
| `.agents` | authoring prose only | authoring prose only | nowhere per-skill — removed on purpose |
| `.pi` | not a skill field (it is a prompt-template one) | read, experimental, deliberately not ported | nowhere — Pi has no permission system; the vendored confirm covers three bash patterns, not edits |

**Cursor's frontmatter table is closed at five keys** — `name`, `description`, `paths`,
`disable-model-invocation`, `metadata` (plus legacy `globs`, and `user-invocable`, documented only in
the [CLI changelog](https://cursor.com/docs/cli/changelog)). Neither key appears anywhere in
[its skills reference](https://cursor.com/docs/skills). Its permission tokens are a different
vocabulary again — `Shell(...)`, `Read(...)`, `Write(...)`, `WebFetch(...)`, `Mcp(...)` in
[`permissions`](https://cursor.com/docs/cli/reference/permissions) — so even the upstream spec's
`allowed-tools: Bash(git:*)` example would name a tool Cursor does not have.

**Kimi keeps unknown keys and ignores them**, so a ported `allowed-tools:` block is inert rather than
an error — the worst failure mode, because nothing reports it. Its parser strips the frontmatter
before the body is sent (`parser.ts`), so a key the runtime does not read never reaches the model
either. Its own `arguments` field is not a hint: it declares positional substitutions for `$NAME`
placeholders in the body, is absent from the `/` menu entry (`tui/commands/skills.ts` sends `name`,
`aliases`, `description` and nothing else), and buys nothing for bodies like ours that carry no
placeholders. The prose `Invocation:` line already in the body is what actually reaches the model.

**Codex removed per-skill permissions on purpose.** Its per-skill manifest — the file carrying the
display name, the default prompt, and the `allow_implicit_invocation` flag that makes a skill
slash-only there — accepted a `permissions:`
block for about six weeks in early 2026 (`5b6911cb`) and lost it again (`0bb152b0`, `b3e069e8`); the
regression test `shell_zsh_fork_skill_scripts_ignore_declared_permissions` now asserts that declared
skill permissions "should not widen script execution beyond the turn sandbox". Both keys survive in
the shipped binary only inside the bundled skill-creator's authoring guide — one occurrence of
`argument-hint`, two of `allowed-tools`, none in a runtime path. Worse, Codex's marketplace validator
pins `allowed_properties = {"name", "description", "license", "allowed-tools", "metadata"}` and
rejects anything else with "Unexpected key(s) in SKILL.md frontmatter", so adding `argument-hint`
there would be inert at runtime *and* a validation failure on publish.

**That manifest is Codex's alone, so it is stored under `.codex/`.** The fifteen files live at
`.codex/skills/<skill>/agents/openai.yaml`, and `.agents/skills/<skill>/agents/openai.yaml` is a
relative symlink to each. The link is not optional: Codex reads a manifest only from inside the skill
directory it belongs to, and `.agents/skills` is the only project root it scans, so there is no
`.codex/skills` discovery to move them to. The checks are written around that split: check 4 reads the
fifteen from `.codex/skills/`, while checks 3 and 7 leave `agents/` out — out of the inventory
baseline, and out of the token scan, since a `default_prompt` is written in Codex's own `$star-*`
syntax on purpose.
`--harnesses codex` selects `.agents` and `.codex` together, and `execs/update.sh` copies what a link
points at, so an installed project gets a real file rather than a link into a directory it did not take.

**Qwen Code reads both keys, and only one of them ports.** Its skill frontmatter takes `name`,
`description`, `argument-hint`, `when_to_use`, `priority`, `paths`, `user-invocable`,
`disable-model-invocation`, `allowedTools`, `model`, `hooks` and `key`; this tree carries four of them
— `name`, `description`, `argument-hint`, `disable-model-invocation` — and stops there. `allowedTools`
(camelCase, unlike Claude's `allowed-tools`) was left out on purpose, because it means the opposite: it
is an additive, session-scoped auto-approval grant and never narrows the tools the model sees. Carrying
Claude's blocks across would have granted auto-approval where they were written to withhold capability.
Pre-approval for this tree lives in `.qwen/settings.json` `permissions.allow` instead — project-level,
shipped with the six `scan.sh` commands.

**Anything a skill needs pre-approved in the other six trees is a project- or user-level config
change, not a skill change** — and it is always broader in scope than the Claude equivalent, which
lasts one turn. Do not port a turn-scoped grant into an always-on config without saying so.

To re-check any of this without guessing: `codex debug prompt-input` renders Codex's model-visible
input as JSON, which is also how the truncation below was measured.

## The description length limit

Keep discovery concise: describe the capability, when it applies, and exclusions that prevent likely misrouting. Put mode syntax, procedures, output schemas and detailed guarantees in the body or references. Preserve real boundaries such as review-only scope or preparing a release without publishing it.

The repository checker enforces a 1024-character description limit and a stricter 500-character limit for DSH. These are ceilings, not targets. Frontmatter remains harness-owned; when changing shared discovery semantics, update the six generated trees' descriptions without replacing their model, context or invocation-policy fields.

Catalog truncation depends on the harness and installed version. Historical measurements are not a permanent prompt budget. Inspect the current model-visible catalog when diagnosing discovery; avoid compensating with more trigger words or moving an essential boundary to the end of a long description.

## What the checks catch

`bash .github/scripts/check_all.sh` runs the five offline verification suites in parallel (`--fast` runs the quick iteration loop of port, consistency, Node tests, port-helper and launcher checks; `--with-equiv` adds `equiv_check.sh --verify-faults`). All unit and regression tests live under `.github/scripts/tests/` (`*.test.mjs` for Node 24+ and `test_*.sh` run under fake `jq`/`python`/`python3` `PATH` traps via `check_workflow.sh`). Enable the repo-local pre-push hook once per clone with `git config core.hooksPath .github/hooks` (skip a single push with `git push --no-verify` or `STAR_SKIP_CHECKS=1`). Individually: `.github/scripts/port.sh --check` proves that all six generated harness trees and derived targets reproduce from
`.agents/skills/` and `AGENTS.md`; `.github/scripts/check_consistency.sh` checks semantic invariants;
`.github/scripts/check_model_routing.sh` checks installed model-routing consumers;
`node --test .github/scripts/tests/*.test.mjs` runs the Node.js 24+ offline behavior suite; and
`bash .github/scripts/check_workflow.sh` covers hooks, updater (`test_update.sh`), port helpers, review validity, launch recovery, finding resolution and plan-state fixtures. CI (`.github/workflows/consistency.yml`, with `permissions: contents: read` and `concurrency`) runs these jobs in parallel on both Ubuntu and macOS for pushes and pull requests, along with `bash .github/scripts/equiv_check.sh --verify-faults`. Repository-owned workflow tools and their regression suites use Bash 3.2 and POSIX `awk` with the shared 8-script core in `.agents/scripts/`; the port generator and consistency checker use core Perl 5. None requires a Python environment. Experiment launchers still select the research runtime from `.env`. The consistency check covers:

1. The authored root and six generated roots carry the same set of skill directories.
2. Frontmatter `name:` matches the directory name.
3. Per-skill file inventory is identical across all seven trees (`.agents`' `agents/` links to Codex's
   manifests aside).
4. Slash-only guards match the conventions §10 roster in both directions, in all seven trees and in
   Devin's user-only wrappers; the shared `.agents/commands/star.md` router lists the same fifteen
   skills and † set, Check 4a pins every §10 roster row's run tier and the two forked `.claude`
   manifests stamped by `execs/configure.sh`, and Check 4b verifies that the Codex, Kimi, DSH,
   Antigravity and Devin router packages point back to that shared source, guards `.agy/skills/` and
   `.devin/skills/` against stray directories, checks `.pi/prompts/` 15-skill parity, and validates
   `.cursor/agents/`, `.devin/agents/`, and `.qwen/agents/` rosters and frontmatter.
5. Every `assets/*.md` template has its bilingual `_zh.md` twin (26 pairs, including `assets/refs_index_template_zh.md` paired with `references/refs-index-template.md`); `references/*.md` files are strictly English kebab-case with zero `references/*_zh.md` files; and `SKILL.md` has no Chinese edition in any skill tree, wrapper folder or router plugin.
   Check 5b verifies `h1`–`h4` heading-level sequence parity across all 26 bilingual template pairs in `.agents/skills/`.
6. Every `SKILL.md` references the conventions document, conventions §0–§12 remain free of concrete
   harness names and APIs (which belong in §13), and the six prose-heavy skills cite §7's human-writing contract.
7. Invocation tokens are tree-appropriate — no prefix at all in `.agents`, `/star-*` in `.claude`,
   `.cursor`, `.pi` and `.qwen`, `/skill:star-*` in `.dsh` and `.kimi-code` — and all nine harnesses'
   `/star` entry points remain thin wrappers around `.agents/commands/star.md`; Codex, Kimi, DSH,
   Antigravity and Devin also have their plugin, command or wrapper metadata checked.
8. Workflow docs are English, except the skills user guide, which ships as an en/zh pair. No other
   workflow doc has a Chinese edition, and neither do `AGENTS.md`, this guide or the `/star` and `/star-auto` commands.
9. `.cursor/rules/agent-instructions.mdc` matches the `AGENTS.md` body byte for byte.
10. All STAR hooks — model-id provenance, project memory and commit guard across all nine harnesses,
    plus involve gates (`.agy`, `.claude`, `.codex`, `.devin`, `.qwen`), shell gates (`.claude`,
    `.devin`), involve helpers/recorders (`.claude`, `.devin`) and the Kimi/DSH installers — exist,
    are executable and are registered in each harness's own config, with every guard copy emitting
    its harness's deny shape and session hooks agreeing on the index separator and 180-day aging rule.
    Check 10b parses all ten harness and project JSON configs via `.agents/scripts/json.sh`.
11. **Heading structure matches across all six generated trees** — `.claude`, `.cursor`, `.dsh`,
    `.kimi-code`, `.pi` and `.qwen` — with headings compared after stripping parentheticals (both
    `(...)` and `（...）`) and
    inline code, so harness vocabulary inside a heading is allowed to differ. Currently exact, with
    no exception list.
12. **Every tree's `SKILL.md` descriptions stay within the 1024-character spec limit** (and `.dsh`
    stays within DSH's stricter 500-character catalog bound) — counted in characters, with the
    folded-block indicator excluded. See above; other harnesses truncating earlier than the spec are
    not checkable here.
13. **Skill helpers are byte-identical across all seven trees.** Shell entrypoints are executable and use the shell tools named in their headers. A script names no
    harness, so it has nothing to adapt; a copy that has drifted is a bug, not a variant.
14. **Claude manifests carry the same `##` sections as the authored `.agents` source** — the set, not
    the sequence, since check 11 compares only generated harnesses and content had already been lost
    through that gap.
15. **Every unique tracked shell script parses (`bash -n`), and the strings shared scripts match byte-exactly still have a producer.**
    Check 13 compares the skill script copies against each other, so a syntax error or drift across
    all copies passes it. Check 15 runs `bash -n` on every unique tracked `.sh` file (hooks, `execs/*.sh`,
    `.agents/scripts/*.sh`, installers, `.github/scripts/*.sh`, skill scripts), and holds a registry of
    literals matched by shared scripts (including `.agents/scripts/`, `review_gate:`, `star-launch-receipt`,
    and `finding_id`) against the templates and manifests that must still produce them.
    `【待定】` is why it exists: `star-plan-decomposer` wrote it into every Chinese sub-plan, `scan.sh`
    counted only `[TBD]`, and the "too coarse to run" rule silently never fired on a Chinese project
    from `ab4246c` to `9c25079` with CI green the whole time.
16. **Numbered citations of `AGENTS.md` sections still name the section they claim.** 16a pins the
    heading map, so renumbering or retitling a section fails here before anything else notices. 16b
    re-checks the citations that carry a label — `§8 layout`, `布局符合度（§8）` — against the live map.
    The drift it exists for shipped twice: layout and runtime moved to §8 and §9, and both
    `star-code-reviewer` and `star-expt-analyst` kept citing §5 and §6 with CI green, because no check
    had ever looked at a citation.
17. **The conventions document's numbered structure is pinned, and a workflow doc with a Chinese
    edition stays line-aligned with it.** Skills cite that file at sub-section granularity — §7.7 113
    times and §6.3 63 times across the seven skill trees — so inserting an item into the middle of a
    section repoints every citation after it. The headings are pinned; item counts are pinned for the
    sections whose items are cited (§1, §3, §4, §5, §6, §7, §10, §11). The line-count parity is the
    "keep them line-aligned" rule below, enforced.
18. **The skills guide, both READMEs, and the HTML landing pages stay tied to the skills they describe.**
    This holds the joins a script can see, across all four markdown documents:
    every relative link target on disk;
    every `conventions §n.m` citation landing on a section and an item that exists; every in-page anchor
    still matching a heading; and both READMEs keeping their `## Change log` / `## 更新日志` as a concise link to `CHANGELOG.md`. On skill coverage the two shapes differ — the streamlined 4-section skills guide owes one `### star-<name>` section per skill and no more, while the READMEs only have to name each skill, since there it is a table
    row. Check 18b verifies that `docs/htmls/star.html` and `docs/htmls/star_zh.html` list all 15 skills
    and 9 harnesses, resolve every local `./srcs/` asset through both `docs/` and `docs/htmls/`, and
    carry no hardcoded `/STAR/` links. What a section *says* about a skill is checked by nobody.
19. **Shared environment controls remain discoverable.** Each manifest names `.env`, `STAR_LANG`, `INVOLVE` and model routing. The checker validates their presence, not an exact paragraph or number of tool calls.
20. *(Retired — removed from `check_consistency.sh`; slot kept so check 22–26 references stay stable.)* Context reads are task-scoped; no fixed excerpt size or mandatory opening itinerary is enforced.
21. *(Retired — removed from `check_consistency.sh`; slot kept so check 22–26 references stay stable.)* Authorization and routing behavior is verified by offline/task-level scenarios rather than static wording checks.
22. **Delegation calls stay native to each harness, and the shared root names none.** `.agents` may
    not carry a delegation tool or type key at all — `spawn_agent`, `star_subagent`, `Agent`, `Task`,
    `agent_type:`, `subagent_type:` — because a delegate there is named by what it does. In the other
    direction, no generated tree carries another harness's delegation tool or Codex's `spawn_agent` /
    `agent_type:`.
23. **Each tree names only its own harness's file reader, terminal, question tool and subagent types —
    and `.agents` names none of them.** Pi and DSH write built-ins lowercase (`read`, `bash`) and may
    name no `subagent_type` at all (Pi dispatches by `agent:` name against `.pi/agents/*.md`, which
    this check verifies against the roster). Claude Code
    and Kimi Code publish `Read` and `Bash`; Cursor's terminal is `Shell`; Qwen Code's are the
    snake_case identifiers `read_file` and `run_shell_command`, with its display labels `ReadFile` and
    `Shell` banned there alongside Claude's names. The shared root's banned list is the union of all of
    them: every harness's file reader, terminal, question tool, delegation tool and plan tool
    (including `SwitchMode`, `invoke_subagent`, `run_subagent`, `ask_question` and Codex's tools).
    The `subagent_type` values are pinned per tree — `Explore` / `general-purpose` / `star-plan` /
    `star-exec` / `star-read` for Claude (with `star-*` verified against `.claude/agents/*.md`),
    `explore` alone for Cursor, `explore` / `coder` for Kimi, `Explore` / `general-purpose` / `fork`
    for Qwen Code — while `.agents` may name no type key,
    which is check 22's half of the job. It exists because the inverse of an unadapted
    name shipped: `.kimi-code` was renamed off `Read` and `Bash` onto names Kimi has never had, and
    every check passed it. `.cursor`'s two began as this repository's descriptive choice and are now
    citable — Cursor's hooks and CLI-permissions pages publish `Shell` and `Read` — so all six trees
    are pinned against a vendor list rather than against a guess.
24. **Every reference, asset or script path named by a skill exists, and every shipped reference file
    is named by its skill.** Paths may resolve in another skill of the same tree (e.g.
    `star-plan-executor` citing `references/subplan-rubric.md`).
25. **Every skill carries one `**Tier:**` line at the head of `## Workflow` matching the conventions
    §10 roster**, and no manifest restates the run-location notice owned by `AGENTS.md` §5 and
    conventions §10.8.
26. **The versioned `.star/memory/` store ships only the template (`.star/memory/.gitkeep`)**, so
    upstream development memories stay under the git-ignored `.star/memory/local/` and never leak
    into adopting projects.

## What the checks do not catch

Be honest with yourself about this list; it is where the real drift lives.

- **Prose content.** Nothing compares the body text of a section. Reversing a rule — "you never publish
  one" to "you may publish one" — passes every check.
- **Synchronized deletion or semantic omission in `.agents`.** Generation checks catch drift in any
  of the six outputs, and check 14 catches a `##` section present in `.agents` but missing from Claude.
  They cannot tell that a section deleted from `.agents` and regenerated everywhere was required, or
  that a retained heading lost a required rule. `## Dialogue Discipline` was once missing from 7 of
  15 `SKILL.md`, taking an honesty rule in `star-refs-reviewer` and the executor's non-interactive
  fallback with it (restored in `042ece5`); preventing that class of semantic omission still requires
  review.
- **Chinese/English divergence in meaning.** Check 5 proves the `_zh.md` file exists and Check 5b
  verifies matching `h1`–`h4` heading-level sequences; nothing proves the Chinese prose says the same thing.
- **`docs/htmls/` prose.** Check 18b verifies the 15 skills, 9 harnesses, local `./srcs/` asset paths,
  and absence of hardcoded `/STAR/` links; prose parity with the READMEs remains human-reviewed.
- **Whether a shortened description still says the important thing.** Check 12 enforces the length
  limit, but nothing checks that what was cut to fit was expendable — see the description-length
  section. Nor does anything catch a harness truncating a description that is inside the limit.
- **Whether the skills guide still describes the skill correctly.** Check 18 proves a section exists
  for each skill and that its links resolve. Rewrite a skill's workflow and leave the guide's "What it
  does" list describing the old one, and every check stays green.
- **A bare `§n` citation.** Most citations of `AGENTS.md` are bare — `(AGENTS.md §3)` says nothing
  about what §3 contains, so check 16b cannot verify it. Only 16a stands behind those: it makes the
  renumber loud, not the citation correct.
- **A newly grepped string that nobody registered.** Check 15 holds a hand-written registry: add a
  byte-exact match to a scanner without adding its row, and the next person to reword the producer
  breaks it silently, exactly as before. When you teach a script to match on a new string, register it
  in the same commit.
- **Whether a pinned tool name is still the harness's.** Check 23 pins six trees' tool vocabulary
  against a table written here, and a table is only as good as the list behind it. All six now
  trace to a vendor's published list, but what the check can prove is that a name has not drifted
  since someone last looked, never that it was right when they looked — `generalPurpose` sat in that
  tree after Cursor's built-in subagents had moved on, and a check written a day earlier would have
  pinned it there. Cursor's case cuts both ways: its identifiers went from unpublished to published
  without anything here noticing, so a re-check can also *gain* a citation, not only lose one.

## Before you commit

- Edit shared skill semantics only under `.agents/skills/`, then run
  `bash .github/scripts/port.sh --write` and `bash .github/scripts/port.sh --check`.
- With Node.js 24 or newer, run `bash .github/scripts/check_all.sh --fast` during iteration and
  `bash .github/scripts/check_all.sh` before committing (or `--with-equiv` when changing
  `check_consistency.sh` or `equiv_faults.tsv`). They are offline checks; CI repeats all suites plus
  `equiv_check.sh --verify-faults` in parallel on Ubuntu and macOS.
- Editing `AGENTS.md` is synced into `.cursor/rules/agent-instructions.mdc` automatically by
  `bash .github/scripts/port.sh --write` — check 9 compares their bodies directly.
- Enable the local pre-push hook once per clone: `git config core.hooksPath .github/hooks` (skip a
  single push with `STAR_SKIP_CHECKS=1` or `git push --no-verify`).
- Editing a numbered section of the conventions document: do not renumber. Section 7.7 alone has 158
  references across tracked files (113 across the seven skill trees). Check 17 holds the section
  headings and the item counts; adding an item to §1, §3, §4, §5, §6, §7, §10 or §11 fails it until
  every `§n.m` citation has been re-audited.
- Same for `AGENTS.md`: renumbering a section means re-auditing every `§n` citation in the skill trees
  and updating `AGENTS_SECTIONS` in the check script. Check 16 fails until both are done.
- Keep the English and Chinese skills user guides line-aligned. They currently match line for line, which
  makes cross-language diffs readable — and check 17 now fails if they stop matching.
- STAR is the template every adopting project starts from, so its own memories never enter the
  versioned `.star/memory/`: record them under the git-ignored `.star/memory/local/` whatever their
  scope. Check 26 fails on any tracked file there beyond the template.
