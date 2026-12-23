<div align="center">
  <img src="docs/srcs/star-project-icon.png" alt="STAR project icon" width="128">
  <h1>STAR</h1>
  <p><strong>Systematic Toolchain for AI Research</strong></p>
  <p><em>STAR takes the STAGE to tell a STORY.</em></p>
  <p><a href="https://wanghao9610.github.io/STAR/"><strong>Documentation site</strong></a></p>
</div>

**Language:** English | [简体中文](README.zh-CN.md)

STAR is the working infrastructure for one AI research project, covering the whole chain: settle a topic, read the related work, write the idea down as a plan, set up the code and the environment, split that plan into sub-problems each of which can be checked on its own, run the experiments, judge what came back, take that judgment back to the plan, see at any point where the whole thing stands, and compile the finished plans into paper-ready method documents. It leaves a traceable experiment record — for each run, the question it was meant to answer, the sub-problems it depends on, the command and configuration that produced the numbers, the criteria those numbers were judged against, and the decision taken as a result. Researchers and AI coding agents work from one shared set of instructions, and because that record lives in project files rather than a chat window, the work resumes in the next session and can be audited long afterwards.

STAR is intentionally framework-agnostic: the research workflow defines only the process, file locations, and validation records, so you can still bring your own model stack, dependency manager, and experiment tracker.

When the research is ready to be written up, [STAGE](https://github.com/wanghao9610/STAGE) (*Systematic Toolchain for Authoring, Guiding, and Editing*, [documentation site](https://wanghao9610.github.io/STAGE/)) is the writing-side companion: STAR produces the method documents, results, and digests; STAGE imports them as read-only, fingerprinted evidence and writes the paper on top, so every number in the manuscript traces back to the run that produced it. The pairing is optional — STAR does not depend on it.

## Contents

- [Contents](#contents)
- [STAR · STAGE · STORY](#star-·-stage-·-story)
- [What STAR provides](#what-star-provides)
- [Requirements](#requirements)
- [Project structure](#project-structure)
- [Quick start](#quick-start)
  - [1. Start a project with STAR](#1-start-a-project-with-star)
  - [1b. Or adopt a project that already exists](#1b-or-adopt-a-project-that-already-exists)
  - [2. Configure the local runtime](#2-configure-the-local-runtime)
  - [3. Add an experiment](#3-add-an-experiment)
  - [4. Run it](#4-run-it)
  - [5. Start the research workflow](#5-start-the-research-workflow)
- [Research workflow](#research-workflow)
  - [Model selection](#model-selection)
- [Agent harnesses](#agent-harnesses)
  - [Multi-agent sessions](#multi-agent-sessions)
  - [Session hooks](#session-hooks)
  - [Pre-approve the status collector](#pre-approve-the-status-collector)
- [Project memory](#project-memory)
- [Updating STAR skills and workflow guides](#updating-star-skills-and-workflow-guides)
- [Project conventions](#project-conventions)
- [Adapting STAR to a new project](#adapting-star-to-a-new-project)
- [Change log](#change-log)
- [Citation](#citation)
- [License](#license)

## STAR · STAGE · STORY

The three projects cover successive scales of a researcher's work. Use any one independently, or connect them through fingerprinted evidence.

| Project | Scope | Links |
| --- | --- | --- |
| **STAR** — Systematic Toolchain for AI Research | Runs one research project from idea through reproducible experiments and paper-ready evidence. | **Current project** · [Website](https://wanghao9610.github.io/STAR/) · [GitHub](https://github.com/wanghao9610/STAR) |
| **STAGE** — Systematic Toolchain for Authoring, Guiding, and Editing | Turns one research contribution into a traceable paper, review cycle, and submission package. | [Website](https://wanghao9610.github.io/STAGE/) · [GitHub](https://github.com/wanghao9610/STAGE) |
| **STORY** — Systematic Toolchain for Organizing Research over Years | Shapes graduate research into a defensible master's thesis or doctoral dissertation, defense, and deposit. | [Website](https://wanghao9610.github.io/STORY/) · [GitHub](https://github.com/wanghao9610/STORY) |

## What STAR provides

- **A consistent project layout** for code, data, weights, outputs, and research notes.
- **A runtime that travels with the project**: machine-specific paths live in a local `.env` file rather than in scripts.
- **A single experiment entrypoint** through `execs/run.sh`.
- **One skill per step of the research** — fifteen of them: thirteen in the order the research goes, and two you can reach for at any moment.
- **A research process you can retrace and resume**: plans under `metds/plans/`, each plan's execution intermediates under `tasks/`, and what a run generated under `wkdrs/` — so picking the work back up reads files rather than chat history.
- **A memory the project owns**: what a session learns that no plan or report holds — an environment quirk, a standing preference, a dead end — is recorded under `.star/memory/` and put in front of the next session by a hook, in whichever harness you drive STAR with.
- **AI-friendly project guidance and research workflows** shared across Antigravity, Codex, Claude, Devin, DSH, Kimi Code, Cursor, Pi, and Qwen Code, with support for both English and Chinese.
- **Native multi-agent collaboration under hard boundaries**: works passively inside host peer-team sessions and parallel `star-auto` runs without adding new slash commands — keeping team topology and internal coordination free while enforcing single-writer shared records, dual-track worktree/isolated workspaces, fresh-context blind reviews, and unchanged `†` / STOP-line authority.
- **Evidence-bound natural prose** in replies, plans, literature notes, digests, method documents, and release README files: formulaic patterns are revised without changing facts, citations, numbers, uncertainty, or negative results.
- **What is too big or too local to commit stays out of Git**: local data, weights, outputs, and environment settings are excluded from version control.

See [Research workflow](#research-workflow) for the fifteen skills grouped by research stage — what each is responsible for, what it writes, and how to invoke it in your harness. The [Research Workflow Skills Guide](docs/mds/star-workflow/research-workflow-skills.md) gives a concise one-paragraph reference per skill alongside the pipeline map and invocation table. The [human-writing contract](docs/mds/star-workflow/research-workflow-conventions.md#human-writing-contract) defines the shared prose standard and its evidence-preservation boundary.

## Requirements

- **Core tools:** `git` (2.25+ for sparse updates), Bash 3.2+, and standard POSIX Unix utilities including `awk`, `tar`, and `curl` (for downloading the updater).
- **Zero `jq` / Python runtime dependency:** session hooks, workflow helpers, and `execs/update.sh` run solely on the bundled Bash/awk core in `.agents/scripts/` (`json.awk`, `json.sh`, `shell_heredoc.sh`, `commit_guard.sh`, `bash_gate.sh`, `involve.sh`, `memory.sh`, `model_id.sh`). Experiment code still uses whichever Python venv or Conda environment you configure in `.env`.
- **Optional per-feature tools:** `flock` (Linux) or `shlock` (macOS) for recoverable detached launches; `zstd` for DSH model-id recovery; `pnpm` on `PATH` when installing DSH's repo-local `/star` command package via `dsh plugin`. See [Agent harnesses](#agent-harnesses) for per-harness setup.

## Project structure

```text
STAR/
├── ${CODE_NAME}/           # Core project source code, named by CODE_NAME in .env
├── docs/                   # Project documentation site
│   ├── index.html          # Documentation entrypoint for GitHub Pages
│   ├── htmls/              # HTML documentation pages
│   ├── mds/                # Markdown documentation grouped by topic
│   └── srcs/               # Documentation images and other static assets
├── datas/                  # Datasets and data-related files
├── inits/                  # Model weights, checkpoints, and initialization files
├── tasks/                  # Plan-specific execution-process intermediate files
├── wkdrs/                  # Generated outputs and run-specific artifacts
├── metds/
│   ├── ideas/              # Idea-storm topic explorations and finalized topic statements
│   ├── plans/              # Research plans and executable sub-plans
│   ├── refs/               # Related-work analyses and the verified reference.bib
│   └── overview.md …       # Method documents compiled from the plans
├── execs/
│   ├── run.sh              # Main experiment launcher
│   ├── configure.sh        # Sync model and depth settings from .env
│   ├── update.sh           # Sync upstream STAR skills and workflow conventions
│   └── scpts/              # Experiment-specific shell scripts
├── .agents/skills/         # Research workflow skills for any agent that follows AGENTS.md
├── .agents/scripts/        # Shared Bash/awk JSON, workflow, and launch helpers
├── .agents/hooks.json      # Lifecycle hook registrations for Antigravity
├── .agents/skills.json     # Registers Antigravity's /star and /star-auto wrappers
├── .claude/skills/         # Research workflow skills for Claude
├── .cursor/skills/         # Research workflow skills for Cursor
├── .devin/skills/          # Devin's /star and /star-auto wrappers, and user-only wrappers for the seven † skills; Devin reads the shared skills natively
├── .dsh/skills/            # Research workflow skills for DeepSeek Harness
├── .dsh/commands/star/     # DSH's repo-local /star and /star-auto command package
├── .agy/                   # Antigravity's /star and /star-auto wrappers and lifecycle hooks
├── .kimi-code/skills/      # Research workflow skills for Kimi Code
├── .kimi-code/plugins/     # Kimi Code's repo-local /star and /star-auto plugin and marketplace
├── .pi/skills/             # Research workflow skills for Pi
├── .qwen/skills/           # Research workflow skills for Qwen Code
├── .codex/skills/          # Codex's per-skill manifests, linked from .agents/skills/
├── .codex/plugins/         # Codex's $star / $star-auto plugin and canonical marketplace
├── .claude/hooks/          # Hooks for Claude: model-id provenance, project memory, commit guard, involve/bash gates
├── .codex/hooks/           # Hooks for Codex: model-id provenance, project memory, commit guard, involve gate
├── .cursor/hooks/          # Hooks for Cursor: model-id provenance, project memory, commit guard
├── .devin/hooks/           # Hooks for Devin (provenance, memory, commit guard, involve/bash gates), listed in .devin/hooks.v1.json
├── .devin/config.json      # Turns off Devin's Claude, Codex, and Cursor compatibility imports
├── .dsh/hooks/             # Session hooks for DSH, listed in .dsh/hooks.json (see Agent harnesses)
├── .kimi-code/hooks/       # Session hooks for Kimi Code (see Agent harnesses)
├── .pi/extensions/         # Pi extensions: STAR's session hooks, plus sub-agents, questions
├── .qwen/hooks/            # Hooks for Qwen Code: model-id provenance, project memory, commit guard, involve gate
├── .star/memory/           # Project memory: what earlier sessions learned (local/ is git-ignored)
├── .agents/commands/       # Shared /star router and /star-auto procedure, read by each harness-owned command
├── .agents/plugins/        # Codex marketplace discovery: one file link into .codex/plugins/
├── .claude/commands/       # Claude Code slash commands: /star to route a request, /star-auto to pursue a goal
├── .cursor/commands/       # The same /star and /star-auto commands for Cursor
├── .qwen/commands/         # The same /star and /star-auto commands for Qwen Code
├── .cursor/rules/          # Always-on project rules for Cursor
├── .devin/rules/           # Always-on project rules for Devin
├── .claude/agents/         # Claude Code's named tier delegates: star-plan, star-exec, star-read
├── .cursor/agents/         # Cursor's named tier agents: star-plan, star-exec, star-read
├── .devin/agents/          # Devin's named tier agents: star-plan, star-exec, star-read (+ read-only star-read-local, star-plan-blind)
├── .qwen/agents/           # Qwen Code's named tier agents: star-plan, star-exec, star-read
├── .pi/agents/             # Roster star_subagent dispatches to: collector, implementer, auditor, runner
├── .pi/prompts/            # Pi slash commands: /star-<name> per skill, /star to route, /star-auto to pursue a goal
├── .pi/settings.json       # Pi project settings: keeps skill discovery off .agents/skills
├── .pi/APPEND_SYSTEM.md    # Always-on project rule for Pi: which skill root to follow
├── .vscode/                # Editor and debugging defaults
├── .github/                # STAR's own maintainer CI; delete it in your project
├── .env.example            # Portable environment configuration example
├── AGENTS.md               # Shared project rules for all AI coding agents (including Claude Code)
└── README.md
```

The abbreviated directory names are deliberate:

| Directory | Meaning | Contents |
| --- | --- | --- |
| `datas/` | Data | Raw, processed, or generated datasets |
| `inits/` | Initializations | Pretrained weights and checkpoints |
| `metds/` | Methodologies | Research plans, design notes, and methodology records |
| `execs/` | Executions | Launchers and experiment scripts |
| `scpts/` | Scripts | Individual runnable experiment definitions |
| `tasks/` | Tasks | Each plan's own tool scripts plus the intermediate files produced while executing it, grouped by plan name |
| `wkdrs/` | Work directories | Run logs, metrics, predictions, and other generated outputs |
| `mds/` | Markdowns | Markdown documentation, grouped by topic |
| `htmls/` | HTMLs | Rendered HTML documentation pages |
| `srcs/` | Static sources | Images and other static assets the docs embed |

For example, executing `metds/plans/00_demo_plan.md` creates `tasks/00_demo/`, holding the plan's own tool scripts — a verification or indexing script its done-criterion runs — and its intermediate execution files. Generated experiment artifacts still go to the applicable `wkdrs/<run-name>/` directory.

## Quick start

### 1. Start a project with STAR

Use this repository as a GitHub template, or clone/copy it into a new project:

```bash
git clone https://github.com/wanghao9610/STAR
cd STAR
rm -rf .git
rm -rf .github        # Upstream maintainer CI; it checks STAR's own skill mirrors.
cd ..
mv STAR YOUR_PROJ_NAME
cd YOUR_PROJ_NAME
mkdir YOUR_CODE_NAME  # Create your source directory, or copy/clone an existing codebase into YOUR_CODE_NAME.
git init
git add .
git commit -m "First commit."
```

`.github/` holds the generator that writes six harness skill trees from the neutral authored source in `.agents/skills/`, and the consistency check that keeps all seven roots in step — for maintaining STAR itself, not your project. Harness-only behavior is recorded in that tree's adapter rules or anchored overrides. Left in place, the checks run on every push to your `main` and fail the first time you edit a generated tree directly, edit `AGENTS.md` without its mirror, or delete a harness directory you do not use. The adopt path in step 1b never installs `.github/`.

If `YOUR_CODE_NAME/` was cloned from another Git repository and its files belong directly in this project, remove its nested Git metadata with `rm -rf YOUR_CODE_NAME/.git` before `git add .`.

### 1b. Or adopt a project that already exists

If the project is already underway — real code, a working environment, months of commits, results
already in hand — install the skeleton into it instead of moving it into STAR. Run this at the root
of that repository:

```bash
curl -fsSL https://raw.githubusercontent.com/wanghao9610/STAR/main/execs/update.sh -o /tmp/star-update.sh
bash /tmp/star-update.sh --adopt
```

Nothing already there is overwritten: every existing file is left alone and reported. Add
`--harnesses claude` — or any comma-separated set of `agy`, `claude`, `codex`, `cursor`, `devin`, `dsh`, `kimi`,
`pi` and `qwen` — to install only the trees for the agents you use; without it all nine arrive. Then
run `/star-proj-adopt` inside that repository. It surveys the layout and writes `.env`, reaches
your existing data, weights, and output trees by symlink rather than moving them, wraps your
existing launch commands, and records what is already built and run. Steps 2–4 below then apply
unchanged.

### 2. Configure the local runtime

See [Requirements](#requirements) for the minimal host tool prerequisites (`git`, Bash 3.2+, POSIX `awk` — no `jq` or Python required by STAR's own hooks and helpers).

Copy the example environment file:

```bash
cp .env.example .env
```

Then edit `.env` — fill in `CODE_NAME`, then **either** `PYTHON_HOME` alone **or** `CONDA_HOME` + `ENV_NAME`, leaving the unused route's keys empty:

```dotenv
CODE_NAME=YOUR_CODE_NAME

# Option A: point directly at a venv or Conda environment (leave CONDA_HOME and ENV_NAME empty)
PYTHON_HOME=/path/to/your-venv-or-env
CONDA_HOME=
ENV_NAME=

# Option B: derive PYTHON_HOME from Conda (leave PYTHON_HOME empty)
# CONDA_HOME=/path/to/conda
# ENV_NAME=your-env
# PYTHON_HOME=
```

- `CODE_NAME` is the source directory relative to the project root.
- `PYTHON_HOME` selects the runtime: either the environment directory or its Python executable.
- `CONDA_HOME` is the root of the local Conda installation, `ENV_NAME` the environment name inside it.

`PYTHON_HOME` is authoritative, so leave the unused route's keys empty (a leftover placeholder is read as a real path and fails):

- **Set `PYTHON_HOME` alone.** It is used as given, with `CONDA_HOME` and `ENV_NAME` left empty. Without `CONDA_HOME`, the interpreter runs directly instead of through `conda activate` — this is also how a plain `.venv` is used.
- **Leave `PYTHON_HOME` empty and set both `CONDA_HOME` and `ENV_NAME`.** `PYTHON_HOME` is then derived as `$CONDA_HOME/envs/$ENV_NAME` (or `$CONDA_HOME` for `base`).

Setting neither is an error.

Optionally, add `INVOLVE=low|medium|high` to control unresolved judgment calls. `low` takes the safe recommendation and records it, including in-scope commits; `medium` (the default) asks as documented; `high` asks about unresolved choices individually. Existing authorization remains valid at every level. Material changes to the research objective, acceptance criteria, inputs or cost, ambiguous targets, and deletion or overwrite without specific authority still need a decision. Host approval requirements apply independently; the supported hook behavior is described under [Session hooks](#session-hooks). For one run, add the token to the invocation, such as `star-plan-executor 00 involve=low`, with your harness’s prefix. Full rule: [research workflow conventions](docs/mds/star-workflow/research-workflow-conventions.md#7-dialogue) §7.7 (involvement and existing authority).

`star-auto <goal> involve=low` carries an invocation-scoped grant for implementation within that goal: the recommended execution plan and branch or worktree, commits of named paths after each work unit is verified, non-deleting mechanical review fixes, and a clean reviewed squash merge. After the required code review, prepared heavy commands may run within the goal and its stop boundary. A worktree is removed only after its durable artifacts have moved out and its porcelain status is empty; the squash-merged branch is retained. Missing authority, material research decisions, unresolved collisions and merge conflicts stop the affected action; broader deletion, overwrite, forced Git, history rewriting, `push` and discarding unmerged work are not implied. Calling `star-plan-executor … involve=low` directly does not receive this wider grant.

A second optional key, `STAR_LANG=en|zh`, fixes one language for both the agents' replies and newly generated workflow documents (plans, reports). Left unset, both follow the conversation's language. An explicit request in the conversation wins either way, and existing documents keep the language declared in their frontmatter. Full rule: [research workflow conventions](docs/mds/star-workflow/research-workflow-conventions.md#7-dialogue) §7.6 (reply and document language).

A third, `STAR_REPOSITORY`, names the repository `execs/update.sh` pulls later skill and workflow guide releases from; change it only to update from a fork. See [Updating STAR skills and workflow guides](#updating-star-skills-and-workflow-guides).

A fourth, `STAR_HARNESSES`, names the agent harness trees that same updater installs and keeps current. Same section as `STAR_REPOSITORY` above.

`STAR_PLAN_MODEL`, `STAR_EXEC_MODEL` and `STAR_READ_MODEL` select models for research judgment, implementation and production, and read-only work. Each accepts one model name or comma-separated `<harness>:<model>` entries using the `STAR_HARNESSES` tags. A run uses its tagged entry, then an untagged fallback; with neither, it keeps the harness default. An optional `@<depth>` (`low`, `medium`, `high`, `xhigh`, `max`, or a positive integer) requests thinking depth where supported. A skill you type stays on your session's model and says in one line when its tier names another; `star-auto` starts each run on its tier's model.

After editing these keys, run `bash execs/configure.sh` and reload sessions whose static definitions changed. For Kimi pool registration, use `bash execs/configure.sh --kimi-pool`. See [harness adapters](docs/mds/star-workflow/research-workflow-conventions.md#13-harness-adapters) for dispatch mechanics and [workflow conventions §10.8](docs/mds/star-workflow/research-workflow-conventions.md#10-the-skill-roster) for tier selection and where a run executes.

The local `.env` file is ignored by Git, so machine-specific paths are not committed.

### 3. Add an experiment

Put reusable project code under the directory named by `CODE_NAME`, then add an experiment script under `execs/scpts/`. For example, save this as `execs/scpts/baseline.sh`:

```bash
#!/usr/bin/env bash
set -euo pipefail

RUN_DIR="${WORK_DIR}/baseline"
mkdir -p "${RUN_DIR}"

python "${CODE_DIR}/train.py" \
    --data-dir "${DATA_DIR}" \
    --output-dir "${RUN_DIR}" \
    "$@"
```

The launcher resolves the interpreter from `.env` — activating Conda when `CONDA_HOME` is set, otherwise using `PYTHON_HOME` directly — and exports these path variables (plus `PYTHON_BIN`) for experiment scripts:

```text
ROOT_DIR  CODE_DIR  DATA_DIR  INIT_DIR  WORK_DIR  SCPT_DIR  PYTHON_BIN
```

### 4. Run it

```bash
# Show available experiment scripts
bash execs/run.sh --list

# Show usage and available experiment scripts
bash execs/run.sh

# Run a named experiment and forward additional arguments
bash execs/run.sh baseline --config config.yaml
```

`execs/scpts/` starts empty; add your own experiment scripts there. Showing usage or listing scripts needs no runtime setup. Launching a named experiment uses the runtime configured in `.env`. Run names and output directories should distinguish tasks, experiments, or repetitions, and generated artifacts belong under `wkdrs/<run-name>/`.

### 5. Start the research workflow

The skeleton above stands on its own — the layout, `.env`, and `execs/run.sh` are useful without any of the skills. To pick up the workflow, start at whichever of these describes you, using your harness's prefix from [Research workflow](#research-workflow):

| Where you are | Start with |
| --- | --- |
| An interest, but no defined topic yet | `star-idea-storm <your interest>` |
| A topic in hand, ready to plan | `star-plan-coach <your topic>` |
| A project you just adopted with step 1b | `star-proj-adopt` |
| Returning to a project already under way | `star-flow-status` |

`star-flow-status` is the one to remember: it reads the plan tree and the reports on disk and names the single next action.

## Research workflow

STAR ships fifteen skills covering the way from a vague interest to a written-up method: thirteen at a definite point in that sequence, two runnable at any time. They are listed below by stage — each stage opens with what it corresponds to in the research, then names its skills and what each one writes.

**How to invoke them.** The skill tables below name each skill without a prefix; the prefix is your harness's, and each harness spells it its own way:

| Tool | Invocation | Example |
| --- | --- | --- |
| Antigravity | `/star-<name>` | `/star-plan-coach open-vocabulary detection` |
| Codex | `$star-<name>` | `$star-plan-coach open-vocabulary detection` |
| Claude Code | `/star-<name>` | `/star-plan-coach open-vocabulary detection` |
| Cursor | `/star-<name>` | `/star-plan-coach open-vocabulary detection` |
| Devin | `/star-<name>` | `/star-plan-coach open-vocabulary detection` |
| DSH | `/skill:star-<name>` | `/skill:star-plan-coach open-vocabulary detection` |
| Kimi Code | `/skill:star-<name>` | `/skill:star-plan-coach open-vocabulary detection` |
| Pi | `/star-<name>` | `/star-plan-coach open-vocabulary detection` |
| Qwen Code | `/star-<name>` | `/star-plan-coach open-vocabulary detection` |

Antigravity, Claude Code, Cursor, Devin, Pi, and Qwen Code expose `/star [what you want to do]` directly from project files — Antigravity's through the two wrapper skills in `.agy/skills/` (registered by `.agents/skills.json`), Devin's through `.devin/skills/`, and the rest through command files. The command sends the request through `.agents/commands/star.md`; an empty request selects `star-flow-status`, and a match to one of the seven explicit-only skills returns the exact `/star-<name> <argument>` command and waits. The same trees expose `/star-auto <goal> [stop=<stop line>]`, which pursues the typed goal autonomously under the grant [conventions §10.7](docs/mds/star-workflow/research-workflow-conventions.md) (autonomous workflow runs) defines and coordinates multiple ready disjoint leaves concurrently under [conventions §6](docs/mds/star-workflow/research-workflow-conventions.md#6-delegation) and [§11](docs/mds/star-workflow/research-workflow-conventions.md#11-execution-branches-and-worktrees) when running in a collaborative multi-agent session or on a host with parallel dispatch. Native peer-team sessions inherit STAR's boundaries automatically from `AGENTS.md` and the conventions with no extra slash command.

Codex packages the shared router as the repo-local `star` plugin. Register and install it once from the repository root, then start a new session:

```bash
codex plugin marketplace add .
codex plugin add star@star
```

Use `$star` with no argument for the current research status, or pass a request such as `$star review the implementation for plan 030`. The plugin reads the same `.agents/commands/star.md` roster as the other harnesses' `/star` wrappers; it adds no second copy of that routing table. `$star-auto <goal>` from the same plugin pursues a typed goal autonomously.

Kimi Code packages the same router as a user-installed plugin under `.kimi-code/plugins/star/`. Start Kimi Code from the repository root and run these commands in its prompt; `/new` may replace `/reload`:

```text
/plugins install ./.kimi-code/plugins/star
/reload
```

Use `/star` with no argument for the current research status, or pass a described task; `/skill:star` is the explicit spelling of the same external skill, and `/star-auto <goal>` (`/skill:star-auto`) pursues a typed goal autonomously. Kimi copies a local plugin into its user-level managed directory, so repeat the install command after STAR updates this plugin — picking up `/star-auto` needs that reinstall once.

DSH packages the same router under `.dsh/commands/star/`; installation requires `pnpm` on `PATH`. From the repository root, install it once into every profile that will run STAR, inspect the composed configuration, then restart that profile:

```bash
dsh plugin --profile YOUR_PROFILE add ./.dsh/commands/star
dsh --profile YOUR_PROFILE --dump-config
```

Use `/star` with no argument for the current research status, or pass a request such as `/star review the implementation for plan 030`. The command starts one follow-up turn against the shared `.agents/commands/star.md` roster, so DSH and the other harnesses route from the same source; `/star-auto <goal>` from the same package pursues a typed goal autonomously.

Seven skills are slash-only — `star-proj-adopt`, `star-idea-storm`, `star-plan-coach`, `star-code-architect`, `star-plan-decomposer`, `star-plan-reviser`, `star-code-release`: they run only when named, because each sits on a decision that belongs to you. Every harness but Antigravity enforces this; Antigravity enforces `disable-model-invocation: true` on its `/star` and `/star-auto` wrappers, while the seven skills loaded from shared `.agents/skills/` hold by convention. The agent may start the other eight itself when the task plainly matches and the target is unambiguous; naming any skill explicitly always works. Which seven, and why, is [conventions §10](docs/mds/star-workflow/research-workflow-conventions.md) (the skill roster); that table is the source of truth and this list follows it.

<div align="center">
  <img src="docs/srcs/star-research-workflow.png" alt="STAR research workflow: thirteen skills in the order they run in plus two that read across them, what each one writes, and how the per-leaf loop closes" width="100%">
</div>

**Settle the topic, and write it down as a plan.** Research starts from an interest too vague to test. This stage narrows it to a question that can come out false, writes that question into a plan saying what result would support it and what would not, and reads the closest work until you can state where your method differs. A project already under way starts at the first row below, which brings its existing code, data, weights, and finished runs into the same records.

| Skill | Purpose | Main output |
| --- | --- | --- |
| `star-proj-adopt` | Adopt an already-started project without disturbing it: survey the repository, wire `.env`, reach existing data / weights / output trees by symlink, wrap existing launch commands, and record what is already built and run. Once the plan tree exists, backfill the leaves already finished | `metds/adopt.md`, plus `exec_status:` / `exec_runs:` on confirmed leaves |
| `star-idea-storm` | Converge a vague interest into a defensible research topic: diverge into candidate directions, scan the landscape at abstract level, score on six dimensions, and frame the winner with a first validation experiment. Every paper it names is transcribed from a fetched record | `metds/ideas/<slug>_idea.md` |
| `star-plan-coach` | Turn a research idea into a written plan through staged questions | `metds/plans/<digit>_<topic>_plan.md` |
| `star-refs-reviewer` | Survey the work related to the method: read the closest papers into analysis notes, and build a classified bibliography whose entries are each transcribed from a fetched record. `survey` reads a whole field in tiers and writes a standalone survey of it | `metds/refs/<ABBREV>.md`, `metds/refs/reference.bib`, `metds/refs/refs_index.md`, and `metds/refs/<slug>_survey.md` |

**Get the code and the environment to where an experiment can actually run.** This stage starts the codebase from a reference implementation scored rather than picked, installs what it needs, and treats the environment as ready only once the imports pass, the framework sees the GPU, and the project's own entrypoint runs.

A verified environment report binds to the checked interpreter and dependency state. A changed runtime or package set requires verification or repair of the existing environment; an old report does not establish readiness, and a matching fingerprint does not replace the execution task’s required import or entrypoint check.

| Skill | Purpose | Main output |
| --- | --- | --- |
| `star-code-architect` | Set up `${CODE_NAME}/` from a scored reference implementation, or organize existing code, and record the architecture | `${CODE_NAME}/` with `UPSTREAM.md`, plus `metds/codearc.md` |
| `star-env-builder` | Build the conda env or venv from `.env`, resolve and install dependencies in the uv > pip > conda install order, and run the three-layer runnable check — imports, then framework and GPU, then the entrypoint. `add` installs new packages into the existing env and records them | Environment plus `wkdrs/env_<name>_<date>/ENV_REPORT.md` and `freeze.txt` |

**Split the plan into sub-problems that can each be checked on their own, and build them one at a time.** A plan as a whole cannot be run; a piece carrying its own done-criterion can. This stage implements and checks one piece, then reviews the code against the project conventions and the sub-plan’s promise. Heavy runs (long or multi-GPU training, costly API calls) launch only with the required review and applicable authority; otherwise the executor returns the exact handoff command. Related actions may form one verified commit unit, while each action keeps its own check and execution record; an existing per-action commit choice is preserved.

Pure engineering work may skip experimental design review. Once its checks pass, the executor may also record why experimental analysis is not applicable and bind that decision to the plans, changed files and verification evidence. Experiments, research conclusions, data splits or changes to evaluation still require the corresponding review and analysis; a changed input invalidates the engineering exemption.

| Skill | Purpose | Main output |
| --- | --- | --- |
| `star-plan-decomposer` | Split a top-level plan into sub-plans that can each be verified on their own | `metds/plans/<prefix>_<task>_plan.md` |
| `star-plan-executor` | Implement and lightly validate one executable leaf plan | The plan's own tool scripts and intermediate working files under `tasks/<plan-name>/`; code plus `wkdrs/<run>/EXEC_PLAN.md`, `EXEC_LOG.md`, and generated artifacts; confirmed deviations synced back into the plan with a Revision History entry |
| `star-code-reviewer` | Review code against project conventions and a plan's promised implementation, then, when asked to fix, apply mechanical behavior-preserving fixes | `wkdrs/<run>/CODE_REVIEW_<date>.md` or `wkdrs/reviews/code_<scope>_<date>.md` |

**Read what the run produced, and take it back to the plan.** A finished run is evidence, not a conclusion. This stage checks artifacts and log against what the plan expected and scores the metrics against the done-criteria and the baseline — every number re-opened at its source before it counts, what does not hold up downgraded or dropped — then revises the plan against that evidence: the assumption that did not survive, the criterion that was wrong, what to do next.

| Skill | Purpose | Main output |
| --- | --- | --- |
| `star-expt-analyst` | Audit what a run produced against what the plan expected: artifacts, log health, metrics scored against the done-criteria, and what the result means for the claim | `wkdrs/<run>/EXPT_ANALYSIS_<date>.md` plus `wkdrs/<run>/analysis/` figures; `wkdrs/results/results.md` (or `wkdrs/results/results_<slug>.md` when scoped) in `aggregate` mode |
| `star-plan-reviser` | Review one plan against its execution evidence and revise it in place | `wkdrs/<run>/REVIEW_<date>.md` plus the plan revised with a Revision History entry |

Analysis reports, results tables and method documents use content fingerprints of their verified sources to determine whether they are still current, including changes made on the same day. Records without this metadata remain unknown until their producer verifies them. Results tables and digests keep current engineering exemptions separate from experimental metrics and missing-analysis gaps; stale analyses must be refreshed before their numbers are reused.

**Write it up, and leave the repository runnable by someone else.** By this point the plans are the record of the method, and the repository is what a reader will actually try to run. This stage compiles the one into paper-ready text and cleans up the other.

| Skill | Purpose | Main output |
| --- | --- | --- |
| `star-metd-summarize` | Once every experiment is finished and the plans are finalized, compile the plan tree into paper-ready method documents, turning what no plan covers into TODOs | `metds/overview.md`, `dataset.md`, `framework.md`, `training.md`, and `evaluation.md` |
| `star-code-release` | Prepare the repository for release: promote scattered code into `${CODE_NAME}/` by the recorded placement rules, polish the files a reader will open, compile the README from the method documents and the results table, and sweep for secrets, machine-local paths, and commands that do not resolve | `README.md` plus `wkdrs/release/RELEASE_<date>.md` |

**Two that belong to no stage.** These read across all of the above and answer the two questions that come up at any moment: where the work stands and what to do next, and what the last stretch of experiments produced. Neither writes into a plan or a run's own directory.

| Skill | Purpose | Main output |
| --- | --- | --- |
| `star-flow-status` | Report progress across the whole flow — the plan tree, plus finished work whose review, analysis, or write-up is missing or stale — and the single next action | Read-only status summary |
| `star-expt-digest` | Summarize recent progress on the time axis: resume from the previous digest, or cover an explicit window or a whole plan family. Tabulate each run's verdict and headline metrics from its analysis report, derive what moved since last time, and list the gaps | `wkdrs/digests/EXPT_DIGEST_<date>.md` (`EXPT_DIGEST_<slug>_<date>.md` in plan mode) |

### Model selection

The fifteen skills map to the three `.env` model tiers in [conventions §10](docs/mds/star-workflow/research-workflow-conventions.md#10-the-skill-roster) (with mode and phase overrides in §10.8). Leave a tier key empty to stay on your harness default; when configured, pair stronger reasoning models with `PLAN`, strong coding models with `EXEC`, and fast low-cost models with `READ`.

| Tier (`.env` key) | Work profile | Skills (and overrides) | Suggested strength |
| --- | --- | --- | --- |
| **PLAN** (`STAR_PLAN_MODEL`) | Research judgment, planning, analysis, blind reads, and method write-ups | `star-idea-storm`, `star-plan-coach`, `star-code-architect` *(migration execution on EXEC)*, `star-plan-decomposer`, `star-plan-executor` *(execute-and-verify on EXEC)*, `star-expt-analyst` *(`aggregate`/`watch` on READ)*, `star-plan-reviser`, `star-metd-summarize`; plus `star-refs-reviewer synthesize` and `star-proj-adopt backfill` | Strongest reasoning model and higher thinking depth (e.g., Opus / Fable, GPT-5/6 high/xhigh, Gemini Pro, Kimi) |
| **EXEC** (`STAR_EXEC_MODEL`) | Implementation, environment setup, code review, literature collection, and release prep | `star-proj-adopt`, `star-refs-reviewer`, `star-env-builder`, `star-code-reviewer`, `star-code-release` *(`check` on READ)*; plus implementing delegates and `star-plan-executor` / `star-code-architect` execution phases | Fast, accurate coding model at medium/high depth |
| **READ** (`STAR_READ_MODEL`) | Read-only status scans, progress digests, and bounded read-only collectors | `star-flow-status`, `star-expt-digest`; plus `star-expt-analyst aggregate`/`watch`, `star-code-release check`, and read-only collectors | Fast, economical model |

When resources permit, using your strongest available model on `PLAN` and `EXEC` gives the most consistent results; see [`.env.example`](.env.example) for per-harness syntax and `@<depth>` examples.

The [Research Workflow Skills Guide](docs/mds/star-workflow/research-workflow-skills.md) gives a concise pipeline overview and one-paragraph reference per skill; the rules every skill shares — git, the STOP line, the `.env` runtime, dates, delegation, and dialogue discipline — are in the [Research Workflow Skill Conventions](docs/mds/star-workflow/research-workflow-conventions.md).

## Agent harnesses

STAR ships native integrations for nine harnesses, all backed by the shared eight-script Bash/awk core in `.agents/scripts/` and the shared `/star` router in `.agents/commands/`. Neither optional step below is needed to get started; run them only when the harness you use requires one.

| Harness (`STAR_HARNESSES`) | Skill root | Hook registration | Edit / bash gate (`INVOLVE=low`) | Extra setup |
| --- | --- | --- | --- | --- |
| Antigravity (`agy`) | `.agents/skills/` | `.agents/hooks.json` | `star_involve_gate.sh` | none (bundled) |
| Claude Code (`claude`) | `.claude/skills/` | `.claude/settings.json` | `star_involve_gate.sh`, `star_bash_gate.sh` | none (bundled; `scan.sh` pre-approved) |
| Codex (`codex`) | `.agents/skills/` + `.codex/skills/` | `.codex/hooks.json` | `star_involve_gate.sh` | approve `/hooks`; optional `$star` plugin |
| Cursor (`cursor`) | `.cursor/skills/` | `.cursor/hooks.json` | — | none (bundled) |
| Devin (`devin`) | `.agents/skills/` + `.devin/skills/` | `.devin/hooks.v1.json` | `star_involve_gate.sh`, `star_bash_gate.sh` | none (bundled; cross-tool imports off) |
| DSH (`dsh`) | `.dsh/skills/` | `.dsh/hooks.json` (via bridge) | — (workspace-write sandbox) | `bash .dsh/hooks/install.sh` + optional `dsh plugin` |
| Kimi Code (`kimi`) | `.kimi-code/skills/` | `~/.kimi-code/config.toml` | — | `bash .kimi-code/hooks/install.sh` + optional `/plugins install` |
| Pi (`pi`) | `.pi/skills/` | `.pi/extensions/star-hooks/index.ts` | — (no permission prompts) | trust project (`/trust`) |
| Qwen Code (`qwen`) | `.qwen/skills/` | `.qwen/settings.json` | `star_involve_gate.sh` | none (bundled; `scan.sh` pre-approved) |

### Multi-agent sessions

STAR pairs with native collaborative multi-agent modes without adding a third slash command or prescribing fixed roles. `AGENTS.md` §5 and [conventions §6](docs/mds/star-workflow/research-workflow-conventions.md#6-delegation) leave topology, role division, ad-hoc helpers, and peer messaging free while holding five boundaries: skills act as outcome contracts with propagated `involve=` / language / provenance; durable experiment leaves stay on §11 sibling worktrees while ephemeral isolated workspaces for pure-code exploration land and verify before cleanup; shared truth (`metds/plans/*`, base-branch merges, summary tables, `reference.bib`, `.star/memory/`) keeps a single coordinator writer (workers emit `<run>:PF<n>` for plan issues); blind reviews run in fresh context outside shared discussion chatter; and multi-agent mode never expands `†` or STOP-line authority (with a 2–3 round stall fuse).

[Conventions §13](docs/mds/star-workflow/research-workflow-conventions.md#13-harness-adapters) maps those guardrails by capability tier across all nine harnesses: **Antigravity** (`/swarm`, `/teamwork`, on-demand inline `run_workflow` for schema-enforced collection or physically isolated blind reviews without static `.agy/workflows/*.py` files, concrete Gemini `invoke_subagent` selection on `agy 1.6.2+`, and concrete worker model pinning via `swarm` models), **Claude Code** (Agent Teams and concurrent `Agent` dispatches), **Codex** (multi-agent `spawn_agent` with per-dispatch `reasoning_effort` and `fork_turns: "none"`), **Kimi Code** (`AgentSwarm` with pool aliases), **Pi** (`star_subagent` `tasks[]` / `chain[]`), and single-layer subagent compatibility on **Cursor**, **Devin**, **DSH**, and **Qwen Code**.

### Session hooks

Two hooks run at the start of a session: one records the model id skills write into every artifact, the other puts the [project memory](#project-memory) index in front of the agent. In Claude Code both also run when a sub-agent starts, since a session hook does not fire for one: the provenance hook hands the delegate the command that resolves the delegate's own transcript, so an artifact a delegate writes records the model that wrote it rather than the session's, and the memory hook repeats the index for it. Antigravity fires `SessionStart` again for each `invoke_subagent` child conversation, so its delegates receive both lines too. Devin's event table has no sub-agent event at all, so a Devin delegate receives neither line — the dispatch brief carries what it needs instead. Antigravity, Claude, Codex, Qwen Code and Devin carry a third that is not a session hook: when the effective involvement resolves to `low` — from `.env` `INVOLVE=low` or the session's most recent `/star*`, `$star*` (Codex), `/swarm`, `/teamwork`, or single-wrapper prompt `involve=` token (resetting to `.env` when a newer matching command omits `involve=`, while keeping protected paths outside auto-approval) — it answers the permission prompt before a file edit, and does nothing at every other level. On Antigravity it covers both the CLI (`write_file`, `edit_file`) and IDE (`write_to_file`, `replace_file_content`, `multi_replace_file_content`) file tools; on Devin it covers `edit`, `write` and `notebook_edit` (edits through `apply_patch` keep their prompt). It ships registered in `.agents/hooks.json`, `.claude/settings.json`, `.codex/hooks.json`, `.qwen/settings.json` and `.devin/hooks.v1.json` like the other two. Claude and Devin additionally register `star_bash_gate.sh`: at `low` it allows ordinary local shell commands — including the guarded worktree and commit flow above — while deletion, `sudo`, system changes, process control, `git push`, and forced copy/move keep the host's normal prompt. Cursor, DSH, Kimi Code and Pi do not carry the edit gate: Cursor has no hook that fires before a file edit, Kimi's `PermissionRequest` only observes the prompt it fires beside, and Pi ships no permission prompts at all. DSH has none to answer for a reason of its own: its default `workspace-write` sandbox lets an edit inside the project run without asking, and the only approval a file operation raises there is a one-shot escalation for a write *outside* the workspace — which this gate answers only inside a run's worktree (`../<root-dirname>--wt/<run>/`, conventions §11.8), passing on every other path outside the project root. Its bridge would not honor an `allow` in any case. Every harness tree carries a further hook, also not a session hook, running at every level: `star_commit_guard.sh` declines the git commands the [conventions](docs/mds/star-workflow/research-workflow-conventions.md) §1 forbids — blanket or forced staging, the history rewrites, and a commit whose staged files exceed 10 MB — and the launch of a run's prepared command (`execs/scpts/<run>.sh`) unless that run's code review has a passing gate and a content-bound `REVIEW_STATE.md` matching its current source, configuration, and plan inputs (checked via `review_state.sh check`). Antigravity, Claude, Codex, Devin, DSH, Kimi Code and Qwen Code run it on `PreToolUse`, Cursor on `beforeShellExecution`, Pi on its `tool_call` event — where a shell command is decided in each. The matcher is the harness's own tool name: `run_command` for Antigravity, `Bash` for Claude, Codex and Kimi Code, `^exec$` for Devin (anchored, since Devin matches a pattern anywhere in the tool name), `run_shell_command` for Qwen Code, whose matcher reads the tool identifier rather than the display label, and lowercase `bash` for DSH and Pi. It is the floor under `INVOLVE=low` answering the commit offer itself: what it declines is yours to run.

With **Kimi Code** or **DSH**, run the matching installer once per machine so the hooks are registered and skills record the real `model_id` instead of `unrecorded`:

```bash
bash .kimi-code/hooks/install.sh   # Kimi Code
bash .dsh/hooks/install.sh         # DSH
```

Each backs up and then writes the machine's own global config — `~/.kimi-code/config.toml` for Kimi, `$DSH_HOME/cordis.patch.yml` for DSH; running either twice changes nothing, and one run covers every STAR project on the machine. Antigravity, Codex, Claude, Cursor, Devin, Pi and Qwen Code ship the hooks already registered, so skip this step there. **Antigravity** runs `.agents/hooks.json` commands with `.agents/` as their working directory, so its entries point at `../.agy/hooks/`; when a session provides `transcriptPath`, its provenance hook hands skills a `--resolve` command that reads the latest `PLANNER_RESPONSE` model directly from the transcript. On Codex, though, registered is not yet running: a project hook fires only once the project is trusted and the hook approved. Run `/hooks` in the Codex CLI to approve them, and again whenever a hook changes. Until then, `model_id` reads `unrecorded` in every report and no memory reaches the session, with nothing pointing out the gap. On Qwen Code the same caveat applies only with folder trust on (`security.folderTrust.enabled`, off by default): an untrusted project runs no project-level hook, again with nothing pointing out the gap. Qwen Code also prefers `QWEN.md` to `AGENTS.md`, so if your project has one, STAR's instructions in `AGENTS.md` are not loaded — import them from `QWEN.md` with `@AGENTS.md`, or delete the file. **Devin** needs no install step: `.devin/hooks.v1.json` ships registered, though its `SessionStart` payload carries no model field, so `model_id` reads `unrecorded` until Devin reports one. `.devin/config.json` turns off its Claude Code, Codex and Cursor imports, so each skill, hook and rule it loads exists once; the same switches stop it reading those tools' MCP servers and tool-specific instruction files (STAR's own rules live in `AGENTS.md`, which Devin reads directly), so give Devin its own servers in `.devin/mcp_config.json`. **Pi** needs no install step and no registration file: it discovers `.pi/extensions/star-hooks/index.ts` by itself, and that extension wires all three hooks — but only once the project is trusted, so answer Pi's trust prompt, run `/trust`, or set `defaultProjectTrust`. Until then no project extension loads, no `.pi/skills/` are found, `model_id` reads `unrecorded`, and the sub-agents, plan mode and structured questions `.pi/extensions/` vendors are all absent — with nothing pointing out the gap. Pi is also the one runtime whose model id cannot go stale: the extension reads the live model before each prompt and injects a fresh line whenever `/model` changes it. **DSH** needs its installer plus one more step: the row it writes loads DSH's Claude Code hook bridge, not a dsh dependency, so add it to each profile you use with `dsh plugin --profile <name> add @deepseek-ai/dsh-hooks-claude-code` — the installer names the profiles that still need it. The bridge resolves its config path against the directory dsh was launched in, so that one row serves every STAR project; launch `dsh` from the project root, and check with `dsh --profile <name> --dump-config`. Recovering the model id there needs `zstd` on PATH, since DSH stores its session log as Zstandard frames; without it `model_id` falls back to `unrecorded`. A project adopted before one of these hooks existed keeps its own registration file — `execs/update.sh` never overwrites it, and names the hook missing from it instead. Pi is exempt, its registration being code the updater always replaces. See [`.kimi-code/hooks.example.toml`](.kimi-code/hooks.example.toml) for the manual route and details. What each runtime reports for `model_id`, and what it falls back to, is [Model id provenance](docs/mds/star-workflow/research-workflow-conventions.md#hooks-and-model-provenance).

### Pre-approve the status collector

Six skills open the same plans, run logs, and reports before doing anything else: `star-flow-status`, `star-expt-digest`, `star-plan-decomposer`, `star-plan-executor`, `star-plan-reviser` and `star-metd-summarize`. Rather than one file at a time, each gathers them with a single read-only script — `scripts/scan.sh`, in that skill's own directory inside your harness's directory. That is a shell call, so your agent asks to approve it the first time it runs.

Claude Code needs nothing on a fresh install: `.claude/settings.json` ships allow rules for those six scripts plus the read-only model-id resolver the provenance hook hands a delegate, and nothing else. A project adopted earlier keeps its own `settings.json` — `execs/update.sh` installs that file only when missing and never overwrites it — so add the rules there yourself:

```json
"permissions": {
  "allow": [
    "Bash(bash .claude/hooks/star_model_id.sh --resolve:*)",
    "Bash(bash .claude/skills/star-flow-status/scripts/scan.sh)",
    "Bash(bash .claude/skills/star-flow-status/scripts/scan.sh:*)",
    "Bash(bash .claude/skills/star-expt-digest/scripts/scan.sh)",
    "Bash(bash .claude/skills/star-expt-digest/scripts/scan.sh:*)",
    "Bash(bash .claude/skills/star-plan-decomposer/scripts/scan.sh)",
    "Bash(bash .claude/skills/star-plan-decomposer/scripts/scan.sh:*)",
    "Bash(bash .claude/skills/star-plan-executor/scripts/scan.sh)",
    "Bash(bash .claude/skills/star-plan-executor/scripts/scan.sh:*)",
    "Bash(bash .claude/skills/star-plan-reviser/scripts/scan.sh)",
    "Bash(bash .claude/skills/star-plan-reviser/scripts/scan.sh:*)",
    "Bash(bash .claude/skills/star-metd-summarize/scripts/scan.sh)",
    "Bash(bash .claude/skills/star-metd-summarize/scripts/scan.sh:*)"
  ]
}
```

Elsewhere, approve it once when asked, or pre-approve it in the harness:

| Tool | Where to pre-approve |
|---|---|
| Antigravity | sandboxed workspace commands run without prompting; outside the sandbox, add `command(...)` rules under `permissions.allow` in `~/.gemini/antigravity-cli/settings.json` |
| Codex | its approval-policy / sandbox setting (global config, not per project) |
| Cursor | its command allowlist, in the app's settings |
| Devin | `permissions.allow` in `.devin/config.json` — one prefix rule per scan script, e.g. `Exec(bash .agents/skills/star-flow-status/scripts/scan.sh)` |
| DSH | your global `$DSH_HOME/cordis.patch.yml` — DSH reads no plugin configuration out of a project |
| Kimi Code | your global `~/.kimi-code/config.toml` — Kimi Code does not read project-level config |
| Pi | nothing to pre-approve — Pi has no permission system. `.pi/extensions/star-permission-gate.ts` confirms `rm -rf`, `sudo` and `chmod 777`, and refuses them outright in a headless run |
| Qwen Code | `permissions.allow` in `.qwen/settings.json`, which ships with the scan commands already listed |

The script only globs `metds/` and `wkdrs/`, prints frontmatter and file listings, and writes nothing anywhere.

## Project memory

What a session learns that no plan, log, or report owns — a build that only works after a module load, a standing preference of yours, an experiment not worth repeating — is recorded in the project at `.star/memory/`, not in whichever harness you happened to be driving. One file per fact; a session hook builds a one-line-per-fact index from those files and puts it in front of the agent at every session start, in every harness.

Two rules keep it from becoming a second, competing source of truth:

- **A fact is recorded there only when no file in the project already owns it.** Results belong to their run's `EXEC_LOG.md`, decisions about the research to their plan, papers to `metds/refs/`. Memory holds the residue.
- **Where a memory disagrees with a file in the repository, the file wins**, and the memory is corrected or dropped.

One subdirectory stays on the machine, git-ignored the way `.env` is: `.star/memory/local/` holds what is true only of this machine, and anything you would rather keep off the repository; every other memory is versioned and travels with a clone. Nothing is recorded without your say-so — the agent offers, you decide — and `INVOLVE=low` in `.env` turns that into record-and-tell. The four kinds of memory, the file format, and how one is retired are in [Project Memory](docs/mds/star-workflow/research-workflow-conventions.md#12-project-memory).

## Updating STAR skills and workflow guides

After creating a project from STAR, later skill and research workflow guide releases sync without changing project code, experiment configuration, or Git remotes:

```bash
bash execs/update.sh
```

By default, the command updates these paths from STAR's `main` branch — every harness tree among them, unless `STAR_HARNESSES` or `--harnesses` narrows the set. The shared `.agents/skills/`, `.agents/scripts/` and `.agents/commands/` roots are outside that narrowing, so every run updates them whichever trees were named.

- `AGENTS.md` and `.cursor/rules/agent-instructions.mdc` — shared agent instructions (kept during `--adopt`, overwritten on ordinary updates; `--skill` leaves them untouched)
- `.cursor/rules/skill-roots.mdc`, `.devin/rules/` and `.pi/APPEND_SYSTEM.md` — which skill root each harness owns, and which copy Cursor, Devin and Pi must follow
- `.agents/skills/` — the shared root — then `.claude/skills/`, `.cursor/skills/`, `.dsh/skills/`, `.kimi-code/skills/`, `.pi/skills/`, `.qwen/skills/`
- `.agents/scripts/` — shared Bash/awk JSON, workflow, and launch helpers used by hooks and skill scripts
- `.codex/skills/` — the per-skill manifests Codex reads, installed with the rest of its tree; upstream `.agents/skills/` links to them, and a project receives both as real files
- `.codex/plugins/` — the Codex-only `$star` router plugin and canonical marketplace; `.agents/plugins/marketplace.json` is only a file link to that marketplace, never a link over the directory
- `.dsh/commands/` and `.kimi-code/plugins/` — the DSH and Kimi `/star` and `/star-auto` command packages, updated only when their respective harness is selected
- `.agents/commands/` — the single shared `/star` routing roster and the `/star-auto` procedure — then the thin harness wrappers in `.claude/commands/`, `.cursor/commands/`, `.qwen/commands/`, and `.pi/prompts/`, plus Pi's one prompt per skill, `/star-<name>`, Antigravity's two wrapper skills in `.agy/skills/` (registered by `.agents/skills.json`), and Devin's wrapper skills in `.devin/skills/`
- `.claude/agents/`, `.cursor/agents/`, `.devin/agents/` and `.qwen/agents/` — the named `star-plan`, `star-exec` and `star-read` agents those four harnesses dispatch a tier's run to, stamped from `.env` by `bash execs/configure.sh`: Cursor, Devin and Qwen take the tier's `model`, Claude Code its `effort`
- `.pi/agents/`, `.pi/extensions/star-subagent/`, `.pi/extensions/star-permission-gate.ts`, and `.pi/extensions/star-questionnaire.ts` — the sub-agents, dangerous-command confirmation, and structured questions Pi's core does not ship; your project's own extensions sit beside them and are kept. Pi's core has no plan mode either, and STAR does not add one: install Pi's own `examples/extensions/plan-mode` or a similar extension if you want it
- `.agy/hooks/`, `.claude/hooks/`, `.codex/hooks/`, `.cursor/hooks/`, `.devin/hooks/`, `.dsh/hooks/`, `.kimi-code/hooks/`, `.pi/extensions/star-hooks/`, `.qwen/hooks/`, and companion hook templates (`.dsh/cordis.patch.yml`, `.kimi-code/hooks.example.toml`, and `.pi/extensions/star-hooks/index.ts`) — the model-id provenance, project memory, commit-guard, and involve-gate hooks
- `docs/mds/star-workflow/research-workflow-conventions.md` — the shared workflow conventions skills read at runtime (the human-facing `research-workflow-skills*.md` guides and STAR's own images under `docs/srcs/` stay in the upstream repository and are not synced downstream)
- `execs/run.sh` — the stock experiment launcher; your own edits to it are replaced, while the experiment scripts it launches, under `execs/scpts/`, are yours and are never touched
- `execs/update.sh` — the updater itself, so that a path added upstream after your project was created still reaches it
- `execs/configure.sh` — the model configuration and Kimi pool registration command

`AGENTS.md` and `.cursor/rules/agent-instructions.mdc` are preserved during `--adopt` and overwritten on ordinary updates (use `--diff` to preview changes first).

The repository it pulls from is `STAR_REPOSITORY`, resolved in that order: the environment, then `.env`, then the default `https://github.com/wanghao9610/STAR.git`. Set it in `.env` to track a fork permanently, or prefix a single command — `STAR_REPOSITORY=… bash execs/update.sh` — to override it once.

Which of the nine harness trees it touches is `STAR_HARNESSES`, resolved the same way: the environment, then `.env`, then every one of them. Write `STAR_HARNESSES=claude,pi` into `.env` to keep only those two current; the other two values are `all` and `none`, and `none` leaves the shared skeleton — `.agents/skills/`, `.agents/scripts/`, `.agents/commands/`, the workflow conventions, `execs/run.sh`, `execs/configure.sh`, the updater itself, `AGENTS.md` — as the whole update. A tree left out is not touched at all: not installed, not updated, never deleted — so a project that removed the trees it does not use does not get them back on the next update, and one that keeps them all changes nothing by leaving the key unset. A narrowed run fetches only the trees it will write, and its refusal over uncommitted changes covers only those.

Hook registration configs (`HOOK_CONFIGS`: `.agents/hooks.json`, `.claude/settings.json`, `.codex/hooks.json`, `.cursor/hooks.json`, `.devin/hooks.v1.json`, `.dsh/hooks.json`, `.qwen/settings.json`) and project configs (`PROJECT_CONFIGS`: `.agents/skills.json`, `.devin/config.json`, `.pi/settings.json`, `.cursorignore`) are installed only when missing, and never overwritten unless you pass `--force`. When a kept config drifts from upstream STAR hook registrations or omits required settings (such as `.agy/skills` in `.agents/skills.json`, disabled cross-tool imports in `.devin/config.json`, or `.agents/skills` exclusion in `.pi/settings.json`), the updater prints a structural JSON AST drift note while keeping your file and custom hooks intact. `.env` and `.env.example` are never overwritten by updates; compare your `.env` against upstream [`.env.example`](.env.example) when adopting newly added keys.

The updater is in its own update set, so what it syncs grows with upstream instead of staying frozen at your project's creation — that is how the slash commands and the Pi extensions reach a project that predates them. When a non-diff update replaces `execs/update.sh`, it swaps it atomically and automatically re-execs itself once (`STAR_UPDATE_REEXEC=1`) so newly added upstream paths arrive in the same run. A project whose updater predates this — its `Updated:` line does not name `execs/update.sh` — needs one manual refresh before that can start:

```bash
curl -fsSL https://raw.githubusercontent.com/wanghao9610/STAR/main/execs/update.sh -o execs/update.sh
```

The general forms are `bash execs/update.sh [--diff|--dry-run] [ref | --ref REF] [--harnesses LIST] [--skill NAME] [--force] [--prune-retired]`, `bash execs/update.sh [ref | --ref REF] [--harnesses LIST] --adopt`, and the offline `bash execs/configure.sh`:

```bash
bash execs/update.sh --diff
bash execs/update.sh TAG_OR_BRANCH
bash execs/update.sh --harnesses claude
bash execs/update.sh --skill star-flow-status
bash execs/configure.sh
```

- `--diff` (alias `--dry-run`) previews an update without changing a file, and exits `2` when one is available, `0` when everything already matches, `1` on error — so a script can tell an available update from a failed check.
- A `ref` (positional or `--ref REF`) pins the update to a tag, branch, or 7–40 hex commit SHA.
- When a pinned ref predates `.dsh/commands/` or `.kimi-code/plugins/`, both a normal update and `--adopt` report the absent optional package and continue; a missing required path still stops the run.
- `--harnesses LIST` limits one run to the trees named — `claude,pi`, or `all`, or `none` — overriding `STAR_HARNESSES` for that run alone. Deleting `.agents/skills/`, `.agents/scripts/` or `.agents/commands/` is undone by the next run, unlike a harness tree. An unknown name stops the command and lists the nine valid ones.
- `--skill NAME` updates that one skill across the shared root and all six harness skill directories, or across the ones a selection leaves — plus Codex's per-skill manifest and, for a † skill, Devin's wrapper in `.devin/skills/` when those harnesses are selected — and leaves `AGENTS.md`, the workflow conventions, and the hooks alone. An invalid name, or one missing from any of the upstream skill directories in scope, stops the command without overwriting anything.
- `bash execs/configure.sh` synchronizes model settings offline; ordinary updates also call it after syncing files. Use `bash execs/configure.sh --kimi-pool` for pool registration; see [harness adapters](docs/mds/star-workflow/research-workflow-conventions.md#13-harness-adapters) for host-specific behavior.
- `--force` updates the same paths with both refusals lifted: uncommitted changes under them are overwritten instead of stopping the command, and kept hook registration configs (`HOOK_CONFIGS`) and project configs (`PROJECT_CONFIGS`) are overwritten instead of kept. It widens nothing — a file upstream does not have is still left alone, so your own skills and documents under those directories stay.
- `--prune-retired` removes known retired STAR artifacts absent from the target upstream ref (without it, retired paths are reported without deleting them).

`bash execs/update.sh --help` carries the full usage summary, so it stays correct when the flags change.

`STAR_PLAN_MODEL`, `STAR_EXEC_MODEL` and `STAR_READ_MODEL` select research judgment, implementation and production, and read-only collection respectively. Set them in `.env` using the [examples](.env.example); a tagged value such as `claude:fable,codex:gpt-6-astra` keeps one host's aliases out of another host. The three keys do not change which work is authorized. A skill you type runs in your session on the session's model, so typing it does not switch models: when its tier names another model, or a depth the host applies only per dispatch, the run says so in one line, naming the tier's model and the two ways to get it — switch the session's model, or start the run through `star-auto` — and then runs where it is. Where the host can name a delegate's model, `star-auto` starts each run on its tier's model, and `star-plan-executor` and `star-code-architect` hand their execution phase to a delegate on EXEC.

| Harness | How STAR selects a delegate's model |
| --- | --- |
| Antigravity | On `agy 1.6.2+`, maps unified `.env` slugs/`@<depth>` (or quoted display names) to the active session's `invoke_subagent` `Model` enum (4 built-in tiers + enabled Gemini display names on personal Google Account Gemini sessions, strict `inherit` fallback if unlisted; no file stamp). `run_workflow` stays on the four built-in tiers (`inherit`, `flash_lite`, `flash`, `pro`). Inside `/swarm`, coordinators may pin any concrete model listed by `swarm` models and switch waiting workers via `swarm` `model`. |
| Claude Code | Passes the model per dispatch; `configure.sh` synchronizes model and depth fields in named agents and skill manifests. |
| [Codex](https://learn.chatgpt.com/docs/agent-configuration/subagents#choosing-models-and-reasoning) | Passes `model` and a supported `reasoning_effort` per dispatch; an explicit depth triggers a fresh-context delegate even when the model is unchanged. |
| [Kimi Code](https://moonshotai.github.io/kimi-code/en/configuration/config-files.html#subagent-model-pool) | Passes an alias when the current tool exposes `model` through a selectable secondary-model pool. The user's Kimi configuration owns that pool. |
| Pi | Passes `model` on single tasks or individual parallel/chain items through STAR's extension. |
| [Cursor](https://cursor.com/docs/subagents) | Uses named agents; model selection and fallback rules live in [harness adapters](docs/mds/star-workflow/research-workflow-conventions.md#cursor). |
| Devin | Selects the named agents `star-plan`, `star-exec` and `star-read`, plus the read-only `star-read-local` and `star-plan-blind` for bounded local reads, whose `model:` `configure.sh` stamps (the field stays unset until a tier is configured); a depth rides the stamped id as `-<depth>`. There is no per-dispatch model, and a stamp alone does not prove the runtime routing; see [harness adapters](docs/mds/star-workflow/research-workflow-conventions.md#devin). |
| [Qwen Code](https://github.com/QwenLM/qwen-code/blob/main/docs/users/features/sub-agents.md#model-selection) | Selects the same named agents with actual model ids in their frontmatter; the tool's per-call `model` field is a different mechanism for configured grades. |
| DSH | Keeps the existing route because the current tool exposes no per-dispatch model selector; a set key gets an explanation. |

A missing interface, unavailable model, or stale named-agent configuration is reported without pretending the requested model ran. Reports record the delegate's actual model. Claude Code forks status and digest runs on the READ model through their own manifests; on other hosts those two run in the session like any skill you type.

Files at matching paths are overwritten, new upstream files added, and any file that exists only locally in the updated directories, your own included, is kept. Retired STAR artifacts — including the superseded `*_core.sh` hook libraries, removed `references/*_zh.md` files, renamed underscore `references/*.md` files, and earlier dropped specs (`memory_spec.md`, `model_id_spec.md`, `harness-adapters.md`, `human-writing-guide.md`, `research-workflow-conventions.zh-CN.md`, `AGENTS.zh-CN.md`) — are reported without deleting them; re-run with `bash execs/update.sh --prune-retired` to remove them cleanly. Likewise, `docs/mds/star-workflow/research-workflow-skills.md`, `research-workflow-skills.zh-CN.md`, and STAR's own images under `docs/srcs/` (`star-project-icon.png`, `star-research-workflow.png`, `star-research-workflow.svg`) are no longer synced downstream; existing copies in older projects are left untouched and can be deleted by hand. The update does not modify other directories, the current branch, Git remotes, or the staging area. Commit current work before updating, then review and commit the result with `git status` and `git diff`.

## Project conventions

1. Keep reusable implementation in `${CODE_NAME}/`.
2. Keep data in `datas/`, weights in `inits/`, plan-execution intermediates in a plan-named subdirectory under `tasks/`, and generated artifacts in `wkdrs/`.
3. Keep research plans and methodology notes in `metds/`; plan files belong in `metds/plans/`.
4. Use `execs/run.sh` as the main entrypoint and place experiment scripts in `execs/scpts/`.
5. Read runtime paths from `.env`; do not hardcode machine-specific paths.
6. Give each run a distinct output directory and record the command, configuration, and verification evidence needed to reproduce it.
7. Make small, goal-driven changes and verify them with the narrowest relevant check before broadening validation.

The full collaboration and implementation guidelines are defined in [`AGENTS.md`](AGENTS.md).

## Adapting STAR to a new project

When starting a new research repository from STAR:

- Replace the title and description with the new research project identity.
- Set `CODE_NAME` in `.env` and create the source package directory under that name; STAR ships no source directory of its own.
- Add the project's dependency specification and lock file.
- Add the first actual experiment script under `execs/scpts/`.
- Document how datasets and pretrained weights are obtained; do not commit large artifacts directly.
- Define the expected outputs, metrics, and reproduction commands for the project.
- Update the copyright holder and year in `LICENSE`.
- Replace `docs/htmls/star.html`, `docs/htmls/star_zh.html` and `docs/srcs/` — they are STAR's own landing pages and images, not your project's. `docs/index.html` and `docs/index_zh.html` are symlinks that serve those pages at the site root, and the two pages link to each other by relative path (`./index_zh.html` / `./index.html`) so language switching works on GitHub Pages, template forks, and local previews without rewriting a repository prefix. Leave `docs/mds/star-workflow/research-workflow-conventions.md` alone; `execs/update.sh` keeps it current (the `research-workflow-skills*.md` guides beside it are upstream documentation and may be removed).
- Delete only the unused optional harness directories listed in `STAR_HARNESSES` (`.agy/`, `.claude/`, `.codex/`, `.cursor/`, `.devin/`, `.dsh/`, `.kimi-code/`, `.pi/`, `.qwen/`). **Do not delete `.agents/`**: it is required shared infrastructure across all nine harnesses, holding `.agents/scripts/` (the Bash/awk JSON, workflow, launch, and hook runtime), `.agents/commands/` (the shared `/star` and `/star-auto` router and procedure), and `.agents/skills/` (the neutral skill source, symlink target in template clones, and native skill root for Antigravity, Codex, and Devin). Deleting `.agents/` breaks hooks and slash commands in every harness, and `execs/update.sh` always restores it. Instead, keep `.agents/` plus the directory for each harness you use, and set `STAR_HARNESSES` in `.env` (or pass `--harnesses` with `--adopt`) so future `bash execs/update.sh` runs leave removed trees uninstalled. No harness needs `.agents/` deleted to avoid skill-name collisions: `.pi/settings.json` already excludes `.agents/skills/**` from Pi's discovery (alongside `.pi/APPEND_SYSTEM.md`), `.cursor/rules/skill-roots.mdc` pins Cursor to `.cursor/skills/`, `.devin/config.json` disables cross-tool imports, and DSH prefers `.dsh/skills/` over `.agents/skills/`.

Keep only the structure that remains useful—STAR should support the research, not constrain it. The skeleton stands alone, so if you use STAR strictly without AI skills or hooks, removing `.agents/` together with all harness directories is supported.

## Change log

See [CHANGELOG.md](CHANGELOG.md) for full release history, newest first (`bash execs/update.sh` follows `main`).

## Citation

If you find STAR useful in your research, please cite:

```bibtex
@misc{star2026,
  title = {{STAR}: Systematic Toolchain for AI Research},
  author = {Hao Wang},
  howpublished = {\url{https://github.com/wanghao9610/STAR}},
  year = {2026}
}
```

## License

STAR is released under the [MIT License](LICENSE).
