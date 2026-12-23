<div align="center">
  <img src="docs/srcs/star-project-icon.png" alt="STAR 项目图标" width="128">
  <h1>STAR</h1>
  <p><strong>Systematic Toolchain for AI Research</strong></p>
  <p><em>STAR takes the STAGE to tell a STORY.</em></p>
  <p><a href="https://wanghao9610.github.io/STAR/index_zh.html"><strong>文档站点</strong></a></p>
</div>

**语言：** [English](README.md) | 简体中文

STAR 是一个人工智能研究项目的工作底座，管从选题到成文这一整条链路：定下选题、读清相关工作、把想法写成计划、搭起代码与环境、把计划拆成可以各自单独验证的子问题、跑实验、判读结果、拿这份判读回头改计划，随时能看到整条流程走到哪一步，最后把定稿计划编译成可直接写进论文的方法文档。它留下一份可追溯的实验记录——每次运行为回答哪个问题而跑、依赖哪些别的子问题、由哪条命令和哪份配置产生了这些数字、这些数字对照的是什么判据，以及据此做了什么决定。研究者和 AI 编程助手读同一份项目规范。这份记录写在项目文件里而不是聊天窗口里，工作因此能跨会话接着做，隔很久也查得清楚。

STAR 不绑定具体框架：研究工作流只约定过程、文件位置和验证记录，你仍可自行选择模型技术栈、依赖管理工具和实验跟踪平台。

研究做到可以动笔时，[STAGE](https://github.com/wanghao9610/STAGE)（*Systematic Toolchain for Authoring, Guiding, and Editing*，面向学术写作的系统化工具链，[文档站点](https://wanghao9610.github.io/STAGE/index_zh.html)）是写作侧的伴侣仓库：STAR 产出方法文档、实验结果和阶段小结；STAGE 把它们导入为只读的带指纹证据，在其上写出论文，因此稿件中每个数字都能追回到产生它的那次实验。配对是可选的——STAR 并不依赖它。

## 目录

- [目录](#目录)
- [STAR · STAGE · STORY](#star-·-stage-·-story)
- [主要特性](#主要特性)
- [环境依赖](#环境依赖)
- [项目结构](#项目结构)
- [快速开始](#快速开始)
  - [1. 使用 STAR 创建项目](#1-使用-star-创建项目)
  - [1b. 或者：接入一个已经存在的项目](#1b-或者接入一个已经存在的项目)
  - [2. 配置本地运行环境](#2-配置本地运行环境)
  - [3. 添加实验](#3-添加实验)
  - [4. 运行实验](#4-运行实验)
  - [5. 启动研究工作流](#5-启动研究工作流)
- [研究工作流](#研究工作流)
  - [模型选择建议](#模型选择建议)
- [支持的 Agent 宿主](#支持的-agent-宿主)
  - [多 Agent 协同](#多-agent-协同)
  - [会话钩子](#会话钩子)
  - [为状态收集脚本预先授权](#为状态收集脚本预先授权)
- [项目记忆](#项目记忆)
- [更新 STAR 的 skill 与工作流指南](#更新-star-的-skill-与工作流指南)
- [项目约定](#项目约定)
- [将 STAR 用于新项目](#将-star-用于新项目)
- [更新日志](#更新日志)
- [引用](#引用)
- [许可证](#许可证)

## STAR · STAGE · STORY

三个项目覆盖研究者工作的不同尺度。它们可以各自独立使用，也可以通过带指纹的证据彼此衔接。

| 项目 | 范围 | 链接 |
| --- | --- | --- |
| **STAR** — Systematic Toolchain for AI Research | 推进一个研究项目：从想法出发，经可复现实验，产出可直接用于论文的证据。 | **当前项目** · [官网](https://wanghao9610.github.io/STAR/index_zh.html) · [GitHub](https://github.com/wanghao9610/STAR) |
| **STAGE** — Systematic Toolchain for Authoring, Guiding, and Editing | 把一项研究贡献写成可追溯的论文，贯穿评审、回复与投稿打包。 | [官网](https://wanghao9610.github.io/STAGE/index_zh.html) · [GitHub](https://github.com/wanghao9610/STAGE) |
| **STORY** — Systematic Toolchain for Organizing Research over Years | 把研究生阶段的研究组织成可答辩、可归档的硕士或博士学位论文。 | [官网](https://wanghao9610.github.io/STORY/index_zh.html) · [GitHub](https://github.com/wanghao9610/STORY) |

## 主要特性

- **统一的项目结构**：清晰组织代码、数据、权重、输出和研究记录。
- **跟着项目走的运行环境**：本机路径仅保存在本地 `.env` 文件中，不写入脚本。
- **统一的实验入口**：通过 `execs/run.sh` 查找并启动实验。
- **研究的每一步各有一个 skill**：一共十五个，十三个按研究推进的顺序排列，另外两个任何时候都能调。
- **可回溯、也能接着做的研究过程**：计划放在 `metds/plans/`，每个计划执行过程的中间文件放在 `tasks/`，一次 run 产生的东西放在 `wkdrs/`——重新上手时读的是文件，不是聊天记录。
- **归项目所有的记忆**：一次会话学到、又没有任何计划或报告认领的事实——环境怪癖、长期偏好、走不通的路——记在 `.star/memory/` 里，并由钩子送到下一次会话面前，无论你用哪个宿主驱动 STAR。
- **面向 AI 协作的规范**：为 Antigravity、Codex、Claude、Devin、DSH、Kimi Code、Cursor、Pi 和 Qwen Code 提供一致的项目约束和研究工作流，并支持中文与英文。
- **硬边界下的原生多 Agent 协同**：无需新增斜杠命令即可在宿主多 Agent 会话与并行 `star-auto` 中自动生效——团队拓扑与内部协作完全自由，同时守住单写者共享记录、双轨 worktree/隔离工作区、独立上下文盲审以及不扩权的 `†` / STOP 红线门禁。
- **受证据约束的自然行文**：覆盖回复、计划、文献笔记、进展 digest、方法文档和发布 README；改掉程式化表达，但不改事实、引用、数字、未确定性和负面结果。
- **太大或只属于本机的东西不进版本库**：本地数据、模型权重、实验输出和环境配置默认不纳入版本控制。

十五个 skill 按研究阶段分组列在[研究工作流](#研究工作流)一节：各自负责什么、产出什么，以及在你所用宿主里怎么调用；每个 skill 的精炼速查、流水线总览与调用表见[研究工作流 Skills 使用指南](docs/mds/star-workflow/research-workflow-skills.zh-CN.md)。共享的行文标准及其证据保真边界见[自然写作约定](docs/mds/star-workflow/research-workflow-conventions.md#human-writing-contract)。

## 环境依赖

- **基础工具：** `git`（2.25+ 以支持稀疏更新）、Bash 3.2+，以及包含 `awk`、`tar` 和 `curl`（用于下载更新脚本）的标准 POSIX Unix 工具。
- **零 `jq` / Python 运行时依赖：** 会话钩子、工作流辅助脚本与 `execs/update.sh` 全部基于 `.agents/scripts/` 内置的八核 Bash/awk 引擎（`json.awk`、`json.sh`、`shell_heredoc.sh`、`commit_guard.sh`、`bash_gate.sh`、`involve.sh`、`memory.sh`、`model_id.sh`），无需安装 `jq` 或 Python。实验代码本身仍使用 `.env` 中配置的 Python venv 或 Conda 环境。
- **按需工具：** 可恢复后台启动需 `flock`（Linux）或 `shlock`（macOS）；DSH 恢复模型 id 需 `zstd`；通过 `dsh plugin` 安装 DSH 仓库内 `/star` 命令包需 `PATH` 上有 `pnpm`。详见[支持的 Agent 宿主](#支持的-agent-宿主)。

## 项目结构

```text
STAR/
├── ${CODE_NAME}/           # 项目核心代码（目录名由 .env 的 CODE_NAME 指定）
├── docs/                   # 项目文档站点
│   ├── index.html          # GitHub Pages 文档入口
│   ├── htmls/              # HTML 文档页面
│   ├── mds/                # 按主题组织的 Markdown 文档
│   └── srcs/               # 文档图片及其他静态资源
├── datas/                  # 数据集及相关文件
├── inits/                  # 模型权重、检查点和初始化文件
├── tasks/                  # 按计划名称归档的执行过程中间文件
├── wkdrs/                  # 实验输出及每次运行产生的文件
├── metds/
│   ├── ideas/              # Idea storm 的选题探索与定稿的选题陈述
│   ├── plans/              # 研究计划及可执行子计划
│   ├── refs/               # 相关工作分析与可核验的 reference.bib
│   └── overview.md …       # 由计划编译而成的方法文档
├── execs/
│   ├── run.sh              # 实验统一入口
│   ├── configure.sh        # 依据 .env 同步模型与深度配置
│   ├── update.sh           # 同步上游 STAR skill 与工作流规约
│   └── scpts/              # 各实验对应的 Shell 脚本
├── .agents/skills/         # 凡遵循 AGENTS.md 约定的 agent 都会读的研究工作流技能
├── .agents/scripts/        # 共享的 Bash/awk JSON、工作流与启动辅助脚本
├── .agents/hooks.json      # Antigravity 的生命周期钩子注册表
├── .agents/skills.json     # 为 Antigravity 注册 /star 与 /star-auto 包装 skill
├── .claude/skills/         # Claude 使用的研究工作流技能
├── .cursor/skills/         # Cursor 使用的研究工作流技能
├── .devin/skills/          # Devin 的 /star 与 /star-auto 包装 skill，以及七个 † skill 的仅限用户触发包装；Devin 原生读取共享技能
├── .dsh/skills/            # DeepSeek Harness 使用的研究工作流技能
├── .dsh/commands/star/     # DSH 仓库内的 /star 与 /star-auto 命令包
├── .agy/                   # Antigravity 的 /star 与 /star-auto 包装 skill 及生命周期钩子
├── .kimi-code/skills/      # Kimi Code 使用的研究工作流技能
├── .kimi-code/plugins/     # Kimi Code 仓库内的 /star 与 /star-auto 插件与 marketplace
├── .pi/skills/             # Pi 使用的研究工作流技能
├── .qwen/skills/           # Qwen Code 使用的研究工作流技能
├── .codex/skills/          # Codex 每个技能一份的清单，由 .agents/skills/ 用软链接指过来
├── .codex/plugins/         # Codex 的 $star / $star-auto 插件与 marketplace 实体
├── .claude/hooks/          # Claude 的钩子：model-id 溯源、项目记忆、提交守卫、INVOLVE=low 编辑与命令放行
├── .codex/hooks/           # Codex 的钩子：model-id 溯源、项目记忆、提交守卫、INVOLVE=low 编辑放行
├── .cursor/hooks/          # Cursor 的钩子：model-id 溯源、项目记忆、提交守卫
├── .devin/hooks/           # Devin 的钩子（溯源、记忆、提交守卫、编辑与命令放行），登记在 .devin/hooks.v1.json
├── .devin/config.json      # 关闭 Devin 对 Claude、Codex 与 Cursor 的兼容导入
├── .dsh/hooks/             # DSH 的会话钩子，登记在 .dsh/hooks.json（见支持的 Agent 宿主）
├── .kimi-code/hooks/       # Kimi Code 的会话钩子（见支持的 Agent 宿主）
├── .pi/extensions/         # Pi 的扩展：STAR 的会话钩子，外加子代理、结构化提问
├── .qwen/hooks/            # Qwen Code 的钩子：model-id 溯源、项目记忆、提交守卫、INVOLVE=low 编辑放行
├── .star/memory/           # 项目记忆：先前会话学到的事实（local/ 不入库）
├── .agents/commands/       # 各宿主命令共同读取的 /star 分流规则与 /star-auto 流程
├── .agents/plugins/        # Codex marketplace 发现入口：仅一个指向 .codex/plugins/ 的文件链接
├── .claude/commands/       # Claude Code 的斜杠命令：/star 分流需求，/star-auto 朝目标推进
├── .cursor/commands/       # 同一对 /star、/star-auto 命令，Cursor 版
├── .qwen/commands/         # 同一对 /star、/star-auto 命令，Qwen Code 版
├── .cursor/rules/          # Cursor 自动加载的项目规则
├── .devin/rules/           # Devin 自动加载的项目规则
├── .claude/agents/         # Claude Code 的具名档位受托者：star-plan、star-exec、star-read
├── .cursor/agents/         # Cursor 的具名档位代理：star-plan、star-exec、star-read
├── .devin/agents/          # Devin 的具名档位代理：star-plan、star-exec、star-read（另有只读的 star-read-local、star-plan-blind）
├── .qwen/agents/           # Qwen Code 的具名档位代理：star-plan、star-exec、star-read
├── .pi/agents/             # star_subagent 的派发花名册：收集者、执行者、复核者、运行者
├── .pi/prompts/            # Pi 的斜杠命令：每个技能一个 /star-<名>，外加分流用的 /star 与朝目标推进的 /star-auto
├── .pi/settings.json       # Pi 的项目设置：让技能发现不扫 .agents/skills
├── .pi/APPEND_SYSTEM.md    # Pi 常驻的项目规则：该按哪个技能根目录执行
├── .vscode/                # 编辑器与调试配置
├── .github/                # STAR 自身的维护 CI；用于你的项目时请删除
├── .env.example            # 本地运行环境配置示例
├── AGENTS.md               # 所有 AI 编程助手（含 Claude Code）共享的项目规范
└── README.md
```

目录名中的缩写是有意为之：

| 目录 | 英文含义 | 存放内容 |
| --- | --- | --- |
| `datas/` | Data | 原始数据、处理后的数据或生成的数据集 |
| `inits/` | Initializations | 预训练权重、检查点和初始化文件 |
| `metds/` | Methodologies | 研究计划、设计说明和方法记录 |
| `execs/` | Executions | 启动器和实验脚本 |
| `scpts/` | Scripts | 可独立运行的实验定义 |
| `tasks/` | Tasks | 每个计划自有的工具脚本，以及执行该计划时产生的中间文件，按计划名称分目录保存 |
| `wkdrs/` | Work directories | run 日志、指标、预测结果及其他实验输出 |
| `mds/` | Markdowns | 按主题分组的 Markdown 文档 |
| `htmls/` | HTMLs | 渲染后的 HTML 文档页面 |
| `srcs/` | Static sources | 文档引用的图片及其他静态资源 |

例如，执行 `metds/plans/00_demo_plan.md` 时会新建 `tasks/00_demo/`，存放该计划自有的工具脚本——完成判据要跑的校验或索引脚本——以及执行过程的中间文件。生成的实验产物仍放在相应的 `wkdrs/<运行名称>/` 目录中。

## 快速开始

### 1. 使用 STAR 创建项目

可以将本仓库用作 GitHub 模板，也可以直接克隆或复制到新项目：

```bash
git clone https://github.com/wanghao9610/STAR
cd STAR
rm -rf .git
rm -rf .github        # STAR 上游维护用的 CI，只用于校验 STAR 自身的 skill 镜像。
cd ..
mv STAR YOUR_PROJ_NAME
cd YOUR_PROJ_NAME
mkdir YOUR_CODE_NAME  # 创建你的源码目录，或将现有代码库复制/克隆到 YOUR_CODE_NAME。
git init
git add .
git commit -m "First commit."
```

`.github/` 里是 STAR 用来从 `.agents/skills/` 下工具中立作者源生成六套 harness skill 树的生成器，以及保持七个根目录同步的一致性检查——服务于 STAR 自身的维护，而非你的项目。仅属于某个 harness 的行为记录在该树的适配 rules 或带锚点的 overrides 中。保留下来，这些检查会在每次推送到 `main` 时运行，并在你直接编辑生成树、修改 `AGENTS.md` 却未同步镜像，或删掉用不到的某套宿主目录时失败。步骤 1b 的接入方式不会安装 `.github/`。

如果 `YOUR_CODE_NAME/` 是从另一个 Git 仓库克隆而来，其文件又要直接纳入当前项目，请在 `git add .` 前先运行 `rm -rf YOUR_CODE_NAME/.git` 删除内层 Git 元数据。

### 1b. 或者：接入一个已经存在的项目

如果项目已经开工——有真实代码、能跑的环境、几个月的提交、也已经拿到实验结果——那就把骨架装进它，而不是把它搬进 STAR。在那个仓库的根目录下执行：

```bash
curl -fsSL https://raw.githubusercontent.com/wanghao9610/STAR/main/execs/update.sh -o /tmp/star-update.sh
bash /tmp/star-update.sh --adopt
```

已有的东西一律不覆盖：每个已有文件都原样保留并列出。加上 `--harnesses claude`——或 `agy`、`claude`、`codex`、`cursor`、`devin`、`dsh`、`kimi`、`pi`、`qwen` 中任意几个，用逗号分隔——就只装你在用的那几棵宿主树；不加则九棵全装。随后在该仓库里运行 `/star-proj-adopt`。它会勘察布局、写好 `.env`，用软链接连接你已有的数据 / 权重 / 输出目录而不搬动它们，包装已有的启动命令，并记录已经建成和已经跑过的东西。之后下面的第 2–4 步原样适用。

### 2. 配置本地运行环境

宿主工具依赖见[环境依赖](#环境依赖)（`git`、Bash 3.2+ 与 POSIX `awk`——STAR 自身的钩子与工具不依赖 `jq` 或 Python）。

复制环境配置示例文件：

```bash
cp .env.example .env
```

然后编辑 `.env`——填好 `CODE_NAME`，再**二选一**设置 `PYTHON_HOME` 或 `CONDA_HOME` + `ENV_NAME`，把不用的那一路留空：

```dotenv
CODE_NAME=YOUR_CODE_NAME

# 方式 A：直接指定 venv 或 Conda 环境（CONDA_HOME 与 ENV_NAME 留空）
PYTHON_HOME=/path/to/your-venv-or-env
CONDA_HOME=
ENV_NAME=

# 方式 B：由 Conda 推导 PYTHON_HOME（PYTHON_HOME 留空）
# CONDA_HOME=/path/to/conda
# ENV_NAME=your-env
# PYTHON_HOME=
```

- `CODE_NAME`：项目根目录下存放核心代码的目录名。
- `PYTHON_HOME`：决定运行环境，可以是环境目录，也可以是其中 Python 可执行文件的路径。
- `CONDA_HOME`：本机 Conda 的安装根目录；`ENV_NAME`：其中的环境名。

以 `PYTHON_HOME` 为准，请把不用的那一路留空（残留占位符会被当作真实路径并报错）：

- **单独设置 `PYTHON_HOME`。** 直接按其取值使用，`CONDA_HOME` 与 `ENV_NAME` 留空。未设 `CONDA_HOME` 时不走 `conda activate`，直接调用该解释器——使用普通 `.venv` 时也是这种方式。
- **留空 `PYTHON_HOME`，同时设置 `CONDA_HOME` 与 `ENV_NAME`。** 此时 `PYTHON_HOME` 由 `$CONDA_HOME/envs/$ENV_NAME` 推导得出（`base` 环境推导为 `$CONDA_HOME`）。

两者都不设置则报错。

还可以加上 `INVOLVE=low|medium|high`，控制尚未解决的判断题：`low` 采用安全的推荐项并记录，包括范围内的提交；`medium`（默认）按文档提问；`high` 对未定选择逐项询问。已有授权在所有档位继续有效。研究目标、完成判据、输入或成本的实质变化，目标歧义，以及未经具体授权的删除或覆盖，仍需决策。宿主审批要求独立适用，支持的钩子行为见[会话钩子](#会话钩子)。只对单次运行生效时，在调用中附带 token，例如 `star-plan-executor 00 involve=low`，并加上所用宿主的前缀。完整规则见[研究工作流规约](docs/mds/star-workflow/research-workflow-conventions.md#7-dialogue) §7.7（参与度与已有授权）。

`star-auto <目标> involve=low` 携带只在本次调用及目标范围内有效的实现授权：采用推荐的执行计划与分支或 worktree，每组相关动作完成验证后按明确路径提交，落实不删除内容的机械审查修复，并在审查干净后 squash 合并。完成所需代码审查后，可启动目标及停止边界内已准备好的重实验命令。只有持久产物已迁出、porcelain 状态为空时才移除 worktree；squash 合并后的分支保留。缺少授权、实质研究决策、未解决的工作冲突和合并冲突会停止相关操作；更大范围的删除、覆盖、强制 Git、历史改写、`push` 与丢弃未合并工作不在隐含授权内。直接调用 `star-plan-executor … involve=low` 不获得这份扩展授权。

另一个可选键 `STAR_LANG=en|zh` 给两件事固定同一种语言：agents 的对话回复，以及新生成的工作流文档（计划、报告）。未设时二者都跟随对话语言。无论设与未设，对话中明确提出时都以对话要求为准；已有文档则保持其 frontmatter 声明的语言不变。完整规则见[研究工作流规约](docs/mds/star-workflow/research-workflow-conventions.md#7-dialogue) §7.6（回复与文档语言）。

还有一个键 `STAR_REPOSITORY`，指定 `execs/update.sh` 从哪个仓库拉取后续的 skill 与工作流文档版本；只有改从 fork 更新时才需要改动。详见[更新 STAR 的 skill 与工作流指南](#更新-star-的-skill-与工作流指南)。

再有一个键 `STAR_HARNESSES`，指定同一个更新脚本安装并维护哪几棵 agent 宿主树。同见 `STAR_REPOSITORY` 指向的那一节。

`STAR_PLAN_MODEL`、`STAR_EXEC_MODEL`、`STAR_READ_MODEL` 分别选择研究判断、实现与产出、只读工作的模型。每个键接受一个模型名，或逗号分隔的 `<宿主>:<模型>` 条目，标签沿用 `STAR_HARNESSES`。运行优先取本宿主条目，再取无标签的回退值；两者都没有则沿用宿主默认。可选后缀 `@<深度>`（`low`、`medium`、`high`、`xhigh`、`max` 或正整数）在宿主支持时设置思考深度。你敲下的技能留在会话的模型上，本档指定了别的模型时用一行说明；`star-auto` 以各自档位的模型启动每次运行。

修改后运行 `bash execs/configure.sh`，并重新加载静态定义已变化的会话。Kimi 模型池注册使用 `bash execs/configure.sh --kimi-pool`。派发机制见[宿主适配说明](docs/mds/star-workflow/research-workflow-conventions.md#13-harness-adapters)，档位选择与运行在哪里执行见[工作流规约 §10.8](docs/mds/star-workflow/research-workflow-conventions.md#10-the-skill-roster)。

本地 `.env` 已被 Git 忽略，因此其中的机器相关路径不会被提交。

### 3. 添加实验

将可复用的项目代码放在 `CODE_NAME` 指定的目录中，再在 `execs/scpts/` 下添加实验脚本。例如，将以下内容保存为 `execs/scpts/baseline.sh`：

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

启动器会依据 `.env` 解析解释器——设置了 `CONDA_HOME` 时激活 Conda，否则直接使用 `PYTHON_HOME`——并向实验脚本导出以下路径变量（及解释器 `PYTHON_BIN`）：

```text
ROOT_DIR  CODE_DIR  DATA_DIR  INIT_DIR  WORK_DIR  SCPT_DIR  PYTHON_BIN
```

### 4. 运行实验

```bash
# 查看可用的实验脚本
bash execs/run.sh --list

# 查看用法和可用的实验脚本
bash execs/run.sh

# 运行指定实验，并将其余参数传递给实验脚本
bash execs/run.sh baseline --config config.yaml
```

`execs/scpts/` 初始为空，请在其中添加自己的实验脚本。查看用法或列出脚本无需配置运行环境；启动指定实验时才会使用 `.env` 中配置的运行环境。实验名称和输出目录应能区分不同任务、实验或重复运行，生成的文件放在 `wkdrs/<运行名称>/` 下。

### 5. 启动研究工作流

上面的骨架本身就能独立使用——目录布局、`.env` 和 `execs/run.sh` 不依赖任何 skill。若要接上研究工作流，请对照下表选择起点，并使用[研究工作流](#研究工作流)一节中你所用宿主的前缀：

| 你的状态 | 起点 |
| --- | --- |
| 只有兴趣方向，尚未定题 | `star-idea-storm <你的兴趣方向>` |
| 已有选题，准备写计划 | `star-plan-coach <你的选题>` |
| 刚用步骤 1b 接入的既有项目 | `star-proj-adopt` |
| 回到一个已经在推进的项目 | `star-flow-status` |

最值得记住的是 `star-flow-status`：它会读取计划树和磁盘上的报告，直接给出下一步该做什么。

## 研究工作流

STAR 带十五个技能，覆盖从一个还说不清的兴趣到写得出的方法这一整条路线：十三个落在这条路线的某个确定位置上，另外两个任何时候都能调。下面按阶段列出：每段先说这一阶段在研究里对应什么，再列出它的技能和各自写下的东西。

**调用方式。** 下面各张技能表只写技能名、不带前缀；前缀取自你所用的宿主，各家写法不同：

| 宿主 | 调用写法 | 示例 |
| --- | --- | --- |
| Antigravity | `/star-<name>` | `/star-plan-coach 开放词汇检测` |
| Codex | `$star-<name>` | `$star-plan-coach 开放词汇检测` |
| Claude Code | `/star-<name>` | `/star-plan-coach 开放词汇检测` |
| Cursor | `/star-<name>` | `/star-plan-coach 开放词汇检测` |
| Devin | `/star-<name>` | `/star-plan-coach 开放词汇检测` |
| DSH | `/skill:star-<name>` | `/skill:star-plan-coach 开放词汇检测` |
| Kimi Code | `/skill:star-<name>` | `/skill:star-plan-coach 开放词汇检测` |
| Pi | `/star-<name>` | `/star-plan-coach 开放词汇检测` |
| Qwen Code | `/star-<name>` | `/star-plan-coach 开放词汇检测` |

Antigravity、Claude Code、Cursor、Devin、Pi 与 Qwen Code 直接从项目文件提供 `/star [你想做什么]`——Antigravity 走的是由 `.agents/skills.json` 注册的 `.agy/skills/` 下两个包装 skill，Devin 走 `.devin/skills/`，其余各家走命令文件。命令把请求交给 `.agents/commands/star.md`；空请求选择 `star-flow-status`，匹配到七个只能显式调用的 skill 之一时，则返回准确的 `/star-<name> <argument>` 命令并等待。同一批目录树还提供 `/star-auto <目标> [stop=<停止线>]`，在[规约 §10.7](docs/mds/star-workflow/research-workflow-conventions.md)（自主推进工作流）定义的授权下朝敲下的目标自主推进，并在协同多 Agent 会话或具备并行派发能力的宿主上按[规约 §6](docs/mds/star-workflow/research-workflow-conventions.md#6-delegation) 与 [§11](docs/mds/star-workflow/research-workflow-conventions.md#11-execution-branches-and-worktrees) 并行推进多个已就绪且文件不重叠的叶子。原生多 Agent 会话直接从 `AGENTS.md` 与规约自动继承护栏，无需新增命令。

Codex 把共享分流器打包成仓库内的 `star` 插件。在仓库根目录注册并安装一次，然后新开会话：

```bash
codex plugin marketplace add .
codex plugin add star@star
```

不带参数的 `$star` 显示当前研究状态，也可以传入描述，例如 `$star 审查 030 计划的实现`。插件读取的仍是其他宿主 `/star` 薄包装共用的 `.agents/commands/star.md` 名册，不会再维护第二份分流表。同一插件的 `$star-auto <目标>` 朝敲下的目标自主推进。

Kimi Code 把同一个分流器作为用户级插件打包在 `.kimi-code/plugins/star/`。请从仓库根目录启动 Kimi Code，在输入框依次运行下面两条命令；也可以用 `/new` 代替 `/reload`：

```text
/plugins install ./.kimi-code/plugins/star
/reload
```

不带参数的 `/star` 显示当前研究状态，也可以传入描述；`/skill:star` 是同一个外部 skill 的完整写法，`/star-auto <目标>`（`/skill:star-auto`）朝敲下的目标自主推进。Kimi 会把本地插件复制进用户级托管目录，所以 STAR 更新了该插件后，需要重新执行安装命令——要用上 `/star-auto` 也得先重装一次。

DSH 把同一个分流器放在 `.dsh/commands/star/`；安装时要求 `PATH` 上有 `pnpm`。在仓库根目录为每个将运行 STAR 的 profile 安装一次，检查组合后的配置，再重启该 profile：

```bash
dsh plugin --profile YOUR_PROFILE add ./.dsh/commands/star
dsh --profile YOUR_PROFILE --dump-config
```

不带参数的 `/star` 显示当前研究状态，也可以传入描述，例如 `/star 审查 030 计划的实现`。命令会从共享的 `.agents/commands/star.md` 名册发起一个后续轮次，因此 DSH 与其他宿主始终从同一来源分流；同一命令包的 `/star-auto <目标>` 朝敲下的目标自主推进。

七个 skill 是 slash-only——`star-proj-adopt`、`star-idea-storm`、`star-plan-coach`、`star-code-architect`、`star-plan-decomposer`、`star-plan-reviser`、`star-code-release`：只有被点名时才跑，因为每一个都涉及一个应由你做的决定。除 Antigravity 外各宿主都强制这一点；Antigravity 的 `/star` 与 `/star-auto` 包装带有 `disable-model-invocation: true`，而直接从共享 `.agents/skills/` 加载的这七个 skill 仍靠约定约束。另外八个，任务明显匹配、目标又没有歧义时 agent 也可以自行启动；任何 skill 显式点名都始终有效。哪七个、为什么，以[规约 §10](docs/mds/star-workflow/research-workflow-conventions.md)（skill 名册）那张表为准，本节只是跟随它。

<div align="center">
  <img src="docs/srcs/star-research-workflow.png" alt="STAR 研究工作流：十三个 skill 的调用顺序与两个横向通读的 skill、各自的主要产物，以及每个叶子计划上的循环" width="100%">
</div>

**定下选题，并把它写成一份计划。** 研究从一个还说不清、也没法验证的兴趣开始。这一阶段把它收窄成一个可能被证伪的问题，写进一份说清楚“什么结果算支持它、什么结果算不支持”的计划，并把最贴近的工作读到能说出自己的方法和它们差在哪里。项目已经开工的，从下表第一行起步：先把已有的代码、数据、权重和跑过的实验接进同一套记录。

| 技能 | 用途 | 主要输出 |
| --- | --- | --- |
| `star-proj-adopt` | 把已经开工的项目不改动原有内容地接入：勘察仓库，配好 `.env`，用软链接连接已有的数据 / 权重 / 输出目录，包装已有启动命令，记录已经建成和已经跑过的东西。待计划树建好后，再回填已完成的叶子 | `metds/adopt.md`，以及获确认叶子上的 `exec_status:` / `exec_runs:` |
| `star-idea-storm` | 把模糊兴趣收敛成站得住的研究选题：发散候选方向、摘要级扫描领域、六维打分，最后连同首个验证实验定稿选题。点到的每篇论文都转录自抓取的记录 | `metds/ideas/<slug>_idea.md` |
| `star-plan-coach` | 通过分阶段提问，把研究想法写成一份计划 | `metds/plans/<数字>_<主题>_plan.md` |
| `star-refs-reviewer` | 调研与方法相关的工作：精读最贴近的论文写成分析笔记，并建立分好类的文献库，其中每一条都转录自抓取的记录。`survey` 把一整个领域分层读完，写成一份独立综述 | `metds/refs/<缩写>.md`、`metds/refs/reference.bib`、`metds/refs/refs_index.md`、`metds/refs/<slug>_survey.md` |

**把代码和环境准备到实验真能跑起来。** 这一阶段从一份打过分、而不是随手挑的参考实现搭起代码库，装上它需要的依赖；环境要到 import 过得去、框架看得见显卡、项目自己的入口跑得动，才算准备好。

通过验证的环境报告绑定受检解释器与依赖状态。运行环境或已安装包变化后，须核验或修复现有环境；旧报告不能证明当前就绪，指纹一致也不能替代执行任务所需的导入或入口检查。

| 技能 | 用途 | 主要输出 |
| --- | --- | --- |
| `star-code-architect` | 从打分选出的参考实现搭建 `${CODE_NAME}/` 或整理已有代码，并写下架构规范 | `${CODE_NAME}/` 及 `UPSTREAM.md`，外加 `metds/codearc.md` |
| `star-env-builder` | 依据 `.env` 构建 conda 环境或 venv，按 uv > pip > conda 的优先顺序解析并安装依赖，并跑一遍三层的跑通性检查——先 import，再框架与显卡，最后项目入口。`add` 把新包安装进已有环境并记录 | 运行环境，以及 `wkdrs/env_<名称>_<日期>/ENV_REPORT.md` 和 `freeze.txt` |

**把计划拆成可以各自单独验证的子问题，一块一块做出来。** 整份计划是跑不动的，能跑的是带着自己那条完成判据的一小块。这一阶段实现并检查一块，再对照项目规范和子计划承诺审查代码。重实验——长时间或多卡训练、花钱的接口调用——只有完成所需审查且授权适用时才启动，否则执行器交回确切命令。相关动作可以组成一次经过验证的提交，但每个动作仍保留独立检查与执行记录；已有的逐动作提交选择继续有效。

纯工程工作可以跳过实验设计审查。检查通过后，执行器还可记录为什么不适用实验分析，并将该决定绑定到计划、改动文件及验证证据。涉及实验、研究结论、数据划分或评测变化时，仍须完成相应审查与分析；相关输入变化后，工程豁免失效。

| 技能 | 用途 | 主要输出 |
| --- | --- | --- |
| `star-plan-decomposer` | 把总体计划拆成可以各自单独验证的子计划 | `metds/plans/<前缀>_<任务>_plan.md` |
| `star-plan-executor` | 实现并初步验证一个可执行的叶子计划 | `tasks/<计划名称>/` 下该计划自有的工具脚本与中间工作文件、代码，以及 `wkdrs/<运行名称>/EXEC_PLAN.md`、`EXEC_LOG.md` 和生成产物；经确认的偏差同步写回计划并带 Revision History 记录 |
| `star-code-reviewer` | 对照项目规范与计划承诺审查代码，并在被要求修复时落实不改变行为的例行性修复 | `wkdrs/<运行名称>/CODE_REVIEW_<日期>.md` 或 `wkdrs/reviews/code_<范围>_<日期>.md` |

**读实验结果，再把它带回计划。** 一次跑完的实验是证据，不是结论。这一阶段把产物和日志对照计划的预期核一遍，把指标对照完成判据和 baseline 打分——每个数字进报告前都按引用重新打开原文核实，站不住的降一档或丢弃——随后据此修订计划：哪条假设没站住、哪条判据定错了、下一步该做什么。

| 技能 | 用途 | 主要输出 |
| --- | --- | --- |
| `star-expt-analyst` | 对照计划的预期审计一个 run 的产出：产物清点、日志健康、指标对照完成判据打分，以及结果对该主张意味着什么 | `wkdrs/<运行名称>/EXPT_ANALYSIS_<日期>.md`，以及 `wkdrs/<运行名称>/analysis/` 下的图；`aggregate` 模式下的 `wkdrs/results/results.md`（限定范围时为 `wkdrs/results/results_<slug>.md`） |
| `star-plan-reviser` | 以执行证据审查一个计划并就地修订 | `wkdrs/<运行名称>/REVIEW_<日期>.md`，以及带 Revision History 的修订后计划 |

分析报告、结果表和方法文档通过已核验来源的内容指纹判断是否仍然有效，同日修改也能识别。缺少这类元数据的旧记录保持未知，直到其生产者完成核验。结果表和 digest 将当前有效的工程豁免单列，不计入实验指标或缺分析项；过期分析须先刷新，才能再次引用其中的数字。

**把研究写成文字，并把仓库留成别人能照着跑起来的样子。** 走到这里，计划就是方法的定本，而仓库是读者真会去跑的那份东西。这一阶段把前者编译成能直接写进论文的文字，把后者收拾干净。

| 技能 | 用途 | 主要输出 |
| --- | --- | --- |
| `star-metd-summarize` | 在所有实验完成、计划定稿后，把计划树编译成可直接用于论文的方法文档，并把无计划覆盖之处转成 TODO | `metds/overview.md`、`dataset.md`、`framework.md`、`training.md`、`evaluation.md` |
| `star-code-release` | 把仓库整理到可发布状态：按已记录的放置规则把散落代码移入 `${CODE_NAME}/`，打磨对外发布的部分，从方法文档与结果汇总表编译出 README，并排查密钥凭据、机器本地路径和解析不了的命令 | `README.md` 与 `wkdrs/release/RELEASE_<日期>.md` |

**两个不属于任何一个阶段的技能。** 它们横向通读上面所有阶段，回答任何时刻都会冒出来的两个问题：现在走到哪一步、下一步该做什么；以及最近这一段实验到底做出了什么。两者都不写进计划，也不写进某次运行的目录。

| 技能 | 用途 | 主要输出 |
| --- | --- | --- |
| `star-flow-status` | 汇总整条流程的进度——计划树，以及已完成工作里缺失或过期的审查、分析、方法文档——并指出唯一的下一步 | 只读状态摘要 |
| `star-expt-digest` | 按时间轴汇总最近的实验进展：从上一份 digest 续接，或覆盖一个显式时间窗、一整个计划家族。把每个 run 的判定与关键指标从其分析报告中取出成表，推导相对上次的变化，并列出缺口 | `wkdrs/digests/EXPT_DIGEST_<日期>.md`（plan 模式为 `EXPT_DIGEST_<slug>_<日期>.md`） |

### 模型选择建议

十五个技能对应[规约 §10](docs/mds/star-workflow/research-workflow-conventions.md#10-the-skill-roster) 中的三档 `.env` 模型键（模式与阶段覆盖见 §10.8）。键留空时沿用宿主默认；配置时建议将更强的推理模型配给 `PLAN`、主力编码模型配给 `EXEC`、轻量快速模型配给 `READ`。

| 档位（`.env` 键） | 工作性质 | 对应技能（含模式/阶段覆盖） | 建议档次 |
| --- | --- | --- | --- |
| **PLAN**（`STAR_PLAN_MODEL`） | 研究判断、计划、实验分析、盲审与方法写作 | `star-idea-storm`、`star-plan-coach`、`star-code-architect`（迁移实现阶段走 EXEC）、`star-plan-decomposer`、`star-plan-executor`（执行与验证阶段走 EXEC）、`star-expt-analyst`（`aggregate`/`watch` 走 READ）、`star-plan-reviser`、`star-metd-summarize`；另含 `star-refs-reviewer synthesize` 与 `star-proj-adopt backfill` | 最强推理模型与较高思考深度（如 Opus / Fable、GPT-5/6 high/xhigh、Gemini Pro、Kimi） |
| **EXEC**（`STAR_EXEC_MODEL`） | 代码实现、环境搭建、代码审查、文献收集与发布准备 | `star-proj-adopt`、`star-refs-reviewer`、`star-env-builder`、`star-code-reviewer`、`star-code-release`（`check` 走 READ）；另含实现类受托者与 `star-plan-executor` / `star-code-architect` 执行阶段 | 快速、准确的主力编码模型（中/高深度） |
| **READ**（`STAR_READ_MODEL`） | 只读状态扫描、进展摘要与有界只读采集 | `star-flow-status`、`star-expt-digest`；另含 `star-expt-analyst aggregate`/`watch`、`star-code-release check` 及只读采集器 | 快速、经济型模型 |

条件允许时，`PLAN` 与 `EXEC` 使用当前最强的可用模型通常整体效果最佳；分宿主写法与 `@<深度>` 示例见 [`.env.example`](.env.example)。

精炼的流水线总览与逐 skill 速查见[研究工作流 Skills 使用指南](docs/mds/star-workflow/research-workflow-skills.zh-CN.md)；所有 skill 共享的规则——git、红线、`.env` 运行时、日期、委派与对话纪律——见[研究工作流 Skill 通用规约](docs/mds/star-workflow/research-workflow-conventions.md)。

## 支持的 Agent 宿主

STAR 原生支持九个宿主，全部共用 `.agents/scripts/` 下的八核 Bash/awk 引擎与 `.agents/commands/` 下的 `/star` 分流规则。以下可选步骤都不影响开始使用，仅在所用宿主需要时执行。

| 宿主（`STAR_HARNESSES`） | Skill 根目录 | 钩子注册位置 | 编辑/命令闸门（`INVOLVE=low`） | 额外配置 |
| --- | --- | --- | --- | --- |
| Antigravity（`agy`） | `.agents/skills/` | `.agents/hooks.json` | `star_involve_gate.sh` | 无（随仓库带好） |
| Claude Code（`claude`） | `.claude/skills/` | `.claude/settings.json` | `star_involve_gate.sh`、`star_bash_gate.sh` | 无（随仓库带好；`scan.sh` 已预批） |
| Codex（`codex`） | `.agents/skills/` + `.codex/skills/` | `.codex/hooks.json` | `star_involve_gate.sh` | 跑 `/hooks` 批准；可选 `$star` 插件 |
| Cursor（`cursor`） | `.cursor/skills/` | `.cursor/hooks.json` | — | 无（随仓库带好） |
| Devin（`devin`） | `.agents/skills/` + `.devin/skills/` | `.devin/hooks.v1.json` | `star_involve_gate.sh`、`star_bash_gate.sh` | 无（随仓库带好；已关闭跨工具导入） |
| DSH（`dsh`） | `.dsh/skills/` | `.dsh/hooks.json`（经 bridge） | —（workspace-write 沙箱） | `bash .dsh/hooks/install.sh` + 可选 `dsh plugin` |
| Kimi Code（`kimi`） | `.kimi-code/skills/` | `~/.kimi-code/config.toml` | — | `bash .kimi-code/hooks/install.sh` + 可选 `/plugins install` |
| Pi（`pi`） | `.pi/skills/` | `.pi/extensions/star-hooks/index.ts` | —（无权限弹窗） | 信任项目（`/trust`） |
| Qwen Code（`qwen`） | `.qwen/skills/` | `.qwen/settings.json` | `star_involve_gate.sh` | 无（随仓库带好；`scan.sh` 已预批） |

### 多 Agent 协同

STAR 与宿主原生多 Agent 模式直接衔接，不新增第三个斜杠命令，也不规定固定角色名册。`AGENTS.md` §5 与[规约 §6](docs/mds/star-workflow/research-workflow-conventions.md#6-delegation) 将团队拓扑、角色分工、临时 helper 与成员讨论交给 Agent 自主决定，同时守住五条硬边界：skill 作为结果契约并透传 `involve=` / 语言 / 溯源；持久实验叶子沿用 §11 同级 worktree，纯代码试错可用临时隔离工作区并在清理前合回验证；共享真相（`metds/plans/*`、基分支合并、汇总表、`reference.bib`、`.star/memory/`）归协调者单写（成员通过 `<run>:PF<n>` 上报计划问题）；独立盲审在全新上下文中运行、不复用实现讨论记录；多 Agent 模式不扩大 `†` 或 STOP 红线权限，并设 2–3 轮无收敛熔断。

[规约 §13](docs/mds/star-workflow/research-workflow-conventions.md#13-harness-adapters) 按能力分级覆盖全部九个宿主：**Antigravity**（`/swarm`、`/teamwork`、按需内联 `run_workflow` 用于强 Schema 采集或物理隔离盲审而不新增 `.agy/workflows/*.py` 静态文件、`agy 1.6.2+` 上 `invoke_subagent` 的具体 Gemini 模型选择，以及经 `swarm` 模型列表按具体模型绑定 Worker）、**Claude Code**（Agent Teams 与并行 `Agent` 派发）、**Codex**（多 Agent `spawn_agent` 配合按次 `reasoning_effort` 与 `fork_turns: "none"`）、**Kimi Code**（`AgentSwarm` 与模型池别名）、**Pi**（`star_subagent` 的 `tasks[]` / `chain[]`），以及 **Cursor**、**Devin**、**DSH**、**Qwen Code** 的单层子 Agent 兼容。

### 会话钩子

会话开始时有两个钩子：一个记录各 skill 写进每份产物的模型 id，另一个把[项目记忆](#项目记忆)的索引送到 agent 面前。在 Claude Code 里，子代理启动时这两个钩子会再跑一次——会话钩子在子代理里根本不触发：溯源钩子把解析该 delegate 自己转录的命令交给它，于是 delegate 写出的产物记录的是真正写下它的那个模型，而不是会话的模型；记忆钩子则为它重放一遍索引。Antigravity 会为每个 `invoke_subagent` 子对话再触发一次 `SessionStart`，所以它的受托者两行都能收到。Devin 的事件表里根本没有子代理事件，所以 Devin 派出的受托者两行都收不到——它要的东西由派发简报自己带去。Antigravity、Claude、Codex、Qwen Code 和 Devin 还各带第三个钩子，不是会话钩子：当有效参与度解析为 `low` 时——来自 `.env` 的 `INVOLVE=low`，或本次会话最近一条 `/star*`、`$star*`（Codex）、`/swarm`、`/teamwork` 或单前置包装命令中的 `involve=` token（后续匹配命令未带 `involve=` 时重置回 `.env`，受保护路径始终不自动放行）——它替你回答文件编辑前的权限弹窗，其他档位什么都不做。在 Antigravity 上它同时覆盖 CLI（`write_file`、`edit_file`）与 IDE（`write_to_file`、`replace_file_content`、`multi_replace_file_content`）文件工具；在 Devin 上它只覆盖 `edit`、`write` 与 `notebook_edit` 三个工具（经 `apply_patch` 做的编辑仍会弹窗）。它和前两个一样随仓库注册好，分别在 `.agents/hooks.json`、`.claude/settings.json`、`.codex/hooks.json`、`.qwen/settings.json` 和 `.devin/hooks.v1.json` 里。Claude 与 Devin 还注册了 `star_bash_gate.sh`：`low` 档会放行普通本地 shell 命令，包括上面受守卫的 worktree 与提交流程；删除、`sudo`、系统改动、进程控制、`git push` 和强制复制/移动仍走宿主原有提示。Cursor、DSH、Kimi Code 和 Pi 没有文件编辑闸门：Cursor 没有在文件编辑前触发的钩子，Kimi 的 `PermissionRequest` 只能旁观它旁边那个弹窗，Pi 根本不提供权限弹窗。DSH 也没有可回答的弹窗，原因在它自己身上：默认的 `workspace-write` 沙箱让项目内的编辑直接执行、不问；文件操作在那里唯一会发起的审批，是为写到工作区**之外**而一次性申请更宽的沙箱——而这个闸门在任何宿主上都只在运行的 worktree（`../<根目录名>--wt/<run>/`，规约 §11.8）里回答这种情况，项目根目录之外的其他路径它一概不管。何况那座桥也不会认 `allow`。每棵宿主树还各带一个钩子，同样不是会话钩子，且任何档位都在跑：`star_commit_guard.sh` 会拒掉[工作流规约](docs/mds/star-workflow/research-workflow-conventions.md) §1 明令禁止的 git 命令——整批或强制 stage、历史改写、以及暂存文件超过 10 MB 的提交——也会拒掉某个 run 备好命令（`execs/scpts/<run>.sh`）的启动，除非该 run 的代码审查通过了门禁且内容绑定的 `REVIEW_STATE.md` 与当前源码、配置和计划输入一致（由 `review_state.sh check` 核验）。Antigravity、Claude、Codex、Devin、DSH、Kimi Code 与 Qwen Code 把它挂在 `PreToolUse` 上，Cursor 挂在 `beforeShellExecution`，Pi 挂在它的 `tool_call` 事件——那都是各家裁决一条 shell 命令的地方。matcher 用的是各家自己的工具名：Antigravity 是 `run_command`，Claude、Codex 与 Kimi Code 是 `Bash`，Devin 是 `^exec$`（加了锚点，因为 Devin 会在工具名的任意位置匹配），Qwen Code 是 `run_shell_command`（它的 matcher 读的是工具标识符，不是界面上显示的名字），DSH 与 Pi 是小写的 `bash`。它是 `INVOLVE=low` 自行回答提交提议之后垫在底下的那层地板：被它拒掉的命令，归你自己运行。

用 **Kimi Code** 或 **DSH** 驱动 STAR 时，每台机器运行一次对应的安装脚本，把钩子注册上，各 skill 也才能记录真实的 `model_id` 而不是 `unrecorded`：

```bash
bash .kimi-code/hooks/install.sh   # Kimi Code
bash .dsh/hooks/install.sh         # DSH
```

两者各自先备份、再写进本机的全局配置——Kimi 是 `~/.kimi-code/config.toml`，DSH 是 `$DSH_HOME/cordis.patch.yml`；重复运行不会有额外影响，运行一次即覆盖这台机器上的所有 STAR 项目。Antigravity、Codex、Claude、Cursor、Devin、Pi 和 Qwen Code 的钩子都随仓库一起注册好，用这几个 agent 可跳过本步。**Antigravity** 以 `.agents/` 为工作目录执行 `.agents/hooks.json` 中的命令，因此路径写成 `../.agy/hooks/`；当会话提供 `transcriptPath` 时，其溯源钩子会向 skill 注入 `--resolve` 命令，直接从转录中读取最近一次 `PLANNER_RESPONSE` 的模型 id。但在 Codex 上，注册好不等于会跑：项目级钩子要等项目被信任、钩子被批准之后才触发。请在 Codex CLI 里跑一次 `/hooks` 批准它们，之后每次钩子有改动都要重新批准。在那之前，每份报告里的 `model_id` 都是 `unrecorded`，记忆也一条都到不了会话，而且没有任何地方会提示你。在 Qwen Code 上，同样的坑只在打开目录信任（`security.folderTrust.enabled`，默认关闭）时才成立：未被信任的项目不会跑任何项目级钩子，同样没有任何地方提示你。另外 Qwen Code 优先读 `QWEN.md` 而不是 `AGENTS.md`，所以你的项目里若已有 `QWEN.md`，STAR 写在 `AGENTS.md` 里的规范就不会被装载——在 `QWEN.md` 里用 `@AGENTS.md` 引入，或把那个文件删掉。**Devin** 不需要任何安装步骤：`.devin/hooks.v1.json` 随仓库注册好，只是它的 `SessionStart` 载荷不带模型字段，所以在 Devin 上报之前 `model_id` 一律是 `unrecorded`。`.devin/config.json` 会关掉它对 Claude Code、Codex 与 Cursor 配置的兼容导入，于是它加载的每个 skill、钩子和规则都只有一份；同样这几个开关也让它不再读取这些工具配置的 MCP 服务器及其专用说明文件（STAR 自身的规则在 `AGENTS.md` 中，Devin 会直接读取），所以请把 Devin 要用的服务器写进 `.devin/mcp_config.json`。**Pi** 既不需要安装步骤，也没有注册文件：它自己就会发现 `.pi/extensions/star-hooks/index.ts`，由那个扩展把三个钩子全部接好——但要等项目获得信任之后，所以请回答 Pi 的信任提问、运行 `/trust` 或设置 `defaultProjectTrust`。在那之前，任何项目级扩展都不加载，`.pi/skills/` 也找不到，`model_id` 一律是 `unrecorded`，`.pi/extensions/` 带来的子代理、计划模式和结构化提问也统统不存在——而且没有任何地方提示你。Pi 也是唯一一个模型 id 不会过期的运行时：扩展在每次提问前读当前模型，`/model` 一换就再注入一行新的。**DSH** 在安装脚本之外还多一步：脚本写下的那一行要加载 DSH 的 Claude Code 钩子桥，它不是 dsh 的依赖，所以每个你会用到的 profile 都要执行一次 `dsh plugin --profile <名字> add @deepseek-ai/dsh-hooks-claude-code`——脚本会点名还缺它的 profile。那座桥解析配置路径时对齐的是启动 dsh 的目录，所以那一行能服务所有 STAR 项目；请在项目根目录启动 `dsh`，并用 `dsh --profile <名字> --dump-config` 核对。在那里恢复模型 id 需要 PATH 上有 `zstd`，因为 DSH 的会话日志按 Zstandard 分帧存放；没有它 `model_id` 就退回 `unrecorded`。在某个钩子出现之前就接入的项目，保留的是它自己的注册文件——`execs/update.sh` 从不覆盖它，只会把缺的那个钩子点名报出来；Pi 不受这一条影响，因为它的注册是代码，更新器每次都会替换。手动方式与细节见 [`.kimi-code/hooks.example.toml`](.kimi-code/hooks.example.toml)。各运行时上报什么、取不到时退回什么，见[模型 id 溯源](docs/mds/star-workflow/research-workflow-conventions.md#hooks-and-model-provenance)。

### 为状态收集脚本预先授权

有六个 skill 在动手之前都要打开同一批计划、run 日志与报告：`star-flow-status`、`star-expt-digest`、`star-plan-decomposer`、`star-plan-executor`、`star-plan-reviser` 与 `star-metd-summarize`。它们不逐个打开文件，而是各自用一个只读脚本一次收齐——所用宿主目录下、各 skill 自己目录里的 `scripts/scan.sh`。这是一次 shell 调用，所以 agent 第一次运行它时会请求授权。

全新安装的 Claude Code 无需任何设置：`.claude/settings.json` 已附带只针对这六个脚本、外加溯源钩子交给 delegate 的只读模型 id 解析命令的放行规则，不涉及其他任何命令。更早接入的项目会保留它自己的 `settings.json`——`execs/update.sh` 只在该文件缺失时安装它，绝不覆盖——因此需要自己补上这些规则：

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

其他宿主可在被询问时授权一次，或预先加入白名单：

| 宿主 | 在哪里预先授权 |
|---|---|
| Antigravity | 沙箱内的工作区命令免弹窗直接运行；沙箱外可在 `~/.gemini/antigravity-cli/settings.json` 的 `permissions.allow` 中加入 `command(...)` 规则 |
| Codex | 其审批策略 / 沙箱设置（全局配置，非按项目） |
| Cursor | 应用设置里的命令白名单 |
| Devin | `.devin/config.json` 里的 `permissions.allow`——每个扫描脚本一条前缀规则，如 `Exec(bash .agents/skills/star-flow-status/scripts/scan.sh)` |
| DSH | 全局 `$DSH_HOME/cordis.patch.yml`——DSH 不从项目里读取任何插件配置 |
| Kimi Code | 全局 `~/.kimi-code/config.toml`——Kimi Code 不读取项目级配置 |
| Pi | 无需预批：Pi 没有权限体系。`.pi/extensions/star-permission-gate.ts` 会在 `rm -rf`、`sudo`、`chmod 777` 前弹确认；无界面运行时直接拒绝 |
| Qwen Code | `.qwen/settings.json` 里的 `permissions.allow`，随仓库带好了扫描命令 |

该脚本只遍历 `metds/` 与 `wkdrs/`，打印 frontmatter 与文件清单，不向任何地方写入。

## 项目记忆

一次会话学到、又没有任何计划、日志或报告认领的事实——某个 build 必须先 load 一个 module 才过、你的某项长期偏好、一个不值得再跑的实验——记在项目里的 `.star/memory/`，而不是你当时在用的那个宿主里。一事一文件；会话钩子从这些文件生成每条一行的索引，在每次会话开始时送到 agent 面前，每个宿主都是如此。

两条规则让它不会变成与仓库文件竞争的第二个"事实来源"：

- **只有当项目里没有任何文件已经认领这条事实时，它才被记进去。** 结果属于那次运行的 `EXEC_LOG.md`，关于研究的决定属于它的计划，论文属于 `metds/refs/`。记忆装的是残余。
- **记忆与仓库里的文件冲突时，以文件为准**，随后把这条记忆改正或删掉。

有一个子目录留在本机，git 像忽略 `.env` 一样忽略它：`.star/memory/local/` 放只对这台机器成立的事实，以及你不想入库的记忆；其余记忆都受版本管理，随克隆一起走。任何东西都不会不打招呼就记下来——agent 提议，你来定——`.env` 里设 `INVOLVE=low` 则改为先记下再告诉你。四类记忆、文件格式，以及一条记忆怎么退场，见[项目记忆](docs/mds/star-workflow/research-workflow-conventions.md#12-project-memory)。

## 更新 STAR 的 skill 与工作流指南

基于 STAR 创建项目后，可以只同步后续发布的 skill 与研究工作流指南，不改动项目代码、实验配置或 Git remote：

```bash
bash execs/update.sh
```

该命令默认从 STAR 的 `main` 分支更新以下路径——九棵宿主树全在其中，除非 `STAR_HARNESSES` 或 `--harnesses` 收窄范围。共享的 `.agents/skills/`、`.agents/scripts/` 与 `.agents/commands/` 不受收窄影响，所以无论点名哪几棵树，每次运行都会更新它们。

- `AGENTS.md` 与 `.cursor/rules/agent-instructions.mdc`——共享的 agent 协作规范（`--adopt` 原样保留，普通更新随上游覆盖；`--skill` 不触碰它们）
- `.cursor/rules/skill-roots.mdc`、`.devin/rules/` 与 `.pi/APPEND_SYSTEM.md`——各个 skill 根目录归哪个宿主所有，以及 Cursor、Devin 和 Pi 该跟随哪一份副本
- `.agents/skills/`——共享根目录——然后是 `.claude/skills/`、`.cursor/skills/`、`.dsh/skills/`、`.kimi-code/skills/`、`.pi/skills/`、`.qwen/skills/`
- `.agents/scripts/`——钩子与 skill 脚本共用的 Bash/awk JSON、工作流与启动辅助脚本
- `.codex/skills/`——Codex 读的那份每技能一份的清单，随它那棵树一起安装；上游 `.agents/skills/` 用软链接指过去，项目拿到的两边都是实文件
- `.codex/plugins/`——Codex 专属的 `$star` 分流插件与 marketplace 实体；`.agents/plugins/marketplace.json` 只是一条指向该 marketplace 的文件链接，绝不链接整个目录
- `.dsh/commands/` 与 `.kimi-code/plugins/`——DSH 和 Kimi 的 `/star` 与 `/star-auto` 命令包，各自只在选中对应宿主时更新
- `.agents/commands/`——唯一共享的 `/star` 分流名册与 `/star-auto` 流程——然后是 `.claude/commands/`、`.cursor/commands/`、`.qwen/commands/` 与 `.pi/prompts/` 中的宿主薄包装，外加 Pi 那份每个 skill 一条的 `/star-<名>`、Antigravity 在 `.agy/skills/` 下的两个包装 skill（由 `.agents/skills.json` 注册），以及 Devin 在 `.devin/skills/` 下的包装 skill
- `.claude/agents/`、`.cursor/agents/`、`.devin/agents/` 与 `.qwen/agents/`——这四个宿主派发一次档位运行所用的具名代理 `star-plan`、`star-exec`、`star-read`，由 `bash execs/configure.sh` 从 `.env` 盖章：Cursor、Devin 与 Qwen 盖该档的 `model`，Claude Code 盖它的 `effort`
- `.pi/agents/`、`.pi/extensions/star-subagent/`、`.pi/extensions/star-permission-gate.ts` 与 `.pi/extensions/star-questionnaire.ts`——Pi 内核不自带的子代理、危险命令确认与结构化提问；你项目自己的扩展就放在它们旁边，不会被动到。Pi 内核同样没有计划模式，STAR 也不提供：需要时请自行安装 Pi 官方的 `examples/extensions/plan-mode` 或同类扩展
- `.agy/hooks/`、`.claude/hooks/`、`.codex/hooks/`、`.cursor/hooks/`、`.devin/hooks/`、`.dsh/hooks/`、`.kimi-code/hooks/`、`.pi/extensions/star-hooks/`、`.qwen/hooks/`，以及配套模板文件（`.dsh/cordis.patch.yml`、`.kimi-code/hooks.example.toml` 与 `.pi/extensions/star-hooks/index.ts`）——model-id 溯源、项目记忆、提交守卫与 INVOLVE=low 放行编辑钩子
- `docs/mds/star-workflow/research-workflow-conventions.md`——skill 运行时读取的共享工作流规约（面向人类查阅的 `research-workflow-skills*.md` 使用指南以及 `docs/srcs/` 下 STAR 自有的图标和流程图留在上游仓库，不再同步到下游）
- `execs/run.sh`——出厂的实验启动脚本；你对它的改动会被替换，而它所启动的实验脚本（`execs/scpts/` 下）属于项目自己，绝不会被动到
- `execs/update.sh`——更新脚本自己，好让你的项目建好之后上游才新增的路径仍然能到达它
- `execs/configure.sh` — 模型配置同步与 Kimi 模型池注册入口

`AGENTS.md` 与 `.cursor/rules/agent-instructions.mdc` 在 `--adopt` 时原样保留，在普通 `bash execs/update.sh` 更新时随上游覆盖（可先用 `--diff` 预览变更）。

拉取来源由 `STAR_REPOSITORY` 指定，取值顺序为：环境变量、`.env`、内置默认值 `https://github.com/wanghao9610/STAR.git`。想长期跟随某个 fork，就写进 `.env`；只想临时改一次，在命令前加变量即可——`STAR_REPOSITORY=… bash execs/update.sh`。

九棵宿主树里动哪几棵，由 `STAR_HARNESSES` 指定，取值顺序相同：环境变量、`.env`、默认全部。在 `.env` 里写 `STAR_HARNESSES=claude,pi` 就只维护这两棵；另外两个取值是 `all` 和 `none`，`none` 表示这次更新只剩共享骨架——`.agents/skills/`、`.agents/scripts/`、`.agents/commands/`、工作流规约、`execs/run.sh`、`execs/configure.sh`、更新脚本自己、`AGENTS.md`。没被选中的树完全不碰：不安装、不更新、也绝不删除，所以删掉了用不到的那几棵的项目，下次更新不会再被装回来；九棵都留着的项目不设这个键，行为和从前一样。收窄过的运行还只拉取它将要写入的那几棵，未提交改动的拦截也只覆盖这几棵。

钩子注册配置（`HOOK_CONFIGS`：`.agents/hooks.json`、`.claude/settings.json`、`.codex/hooks.json`、`.cursor/hooks.json`、`.devin/hooks.v1.json`、`.dsh/hooks.json`、`.qwen/settings.json`）以及项目配置（`PROJECT_CONFIGS`：`.agents/skills.json`、`.devin/config.json`、`.pi/settings.json`、`.cursorignore`），仅在缺失时安装，除非加 `--force`，否则绝不覆盖。若保留下来的配置与上游 STAR 钩子注册存在漂移，或遗漏了必需项（如 `.agents/skills.json` 缺少 `.agy/skills`、`.devin/config.json` 未关闭跨工具兼容导入、`.pi/settings.json` 未排除 `.agents/skills`），更新器会通过结构化 JSON AST 检查打印提示，同时完整保留你的文件与自定义钩子。更新绝不覆盖 `.env` 与 `.env.example`；需要接入新增配置键时，对照上游 [`.env.example`](.env.example) 手动添加即可。

更新脚本自己也在更新范围内，于是它同步的清单会跟着上游长，而不是停在你项目创建时的那一份——斜杠命令和 Pi 的那几个扩展能到达更早创建的项目，靠的就是这一条。非 `--diff` 更新替换 `execs/update.sh` 时会先原子改名并自动以新版本重入一次（`STAR_UPDATE_REEXEC=1`），让新版更新器新增的路径在同一次运行中到位。若项目的更新脚本比这条改动还早——它的 `Updated:` 那一行里没有 `execs/update.sh`——需要先手动刷新一次，这个循环才转得起来：

```bash
curl -fsSL https://raw.githubusercontent.com/wanghao9610/STAR/main/execs/update.sh -o execs/update.sh
```

命令的通用形式有三种：`bash execs/update.sh [--diff|--dry-run] [ref | --ref REF] [--harnesses LIST] [--skill NAME] [--force] [--prune-retired]`、`bash execs/update.sh [ref | --ref REF] [--harnesses LIST] --adopt`，以及离线运行的 `bash execs/configure.sh`：

```bash
bash execs/update.sh --diff
bash execs/update.sh TAG_OR_BRANCH
bash execs/update.sh --harnesses claude
bash execs/update.sh --skill star-flow-status
bash execs/configure.sh
```

- `--diff`（别名 `--dry-run`）不改动任何文件地预览更新，有可更新内容时以 `2` 退出，完全一致时以 `0` 退出，出错时以 `1` 退出——脚本因此能区分“有更新”与“检查本身失败”。
- `ref`（位置参数或 `--ref REF`）把更新固定到某个 tag、分支或 7–40 位 commit SHA。
- 如果固定的 ref 早于 `.dsh/commands/` 或 `.kimi-code/plugins/`，普通更新与 `--adopt` 都会报告并跳过这个尚不存在的可选包；缺少其他必需路径仍会中止。
- `--harnesses LIST` 把这一次运行限定在点名的那几棵树上——`claude,pi`、`all` 或 `none`——仅对本次覆盖 `STAR_HARNESSES`。删掉 `.agents/skills/`、`.agents/scripts/` 或 `.agents/commands/` 会被下一次运行装回来，宿主树则不会。名称不认识时命令会停止，并列出九个有效名称。
- `--skill NAME` 只更新共享根目录与其余六个宿主 skill 目录中的这一个 skill——收窄过的话就是剩下的那几个目录；选中相应宿主时，还包括 Codex 的单 skill 清单，以及 † skill 在 `.devin/skills/` 下的 Devin 包装——不动 `AGENTS.md`、工作流规约和溯源钩子。名称无效、或本次范围内的上游 skill 目录中有任何一处缺少它，命令会停止且不覆盖任何文件。
- `bash execs/configure.sh` 离线同步模型配置；普通更新也会在同步文件后调用它。模型池注册使用 `bash execs/configure.sh --kimi-pool`，宿主差异见[适配说明](docs/mds/star-workflow/research-workflow-conventions.md#13-harness-adapters)。
- `--force` 更新同样这批路径，但解除两处拦截：这些路径下的未提交改动直接被覆盖而不再中止命令，保留下来的钩子注册配置（`HOOK_CONFIGS`）与项目配置（`PROJECT_CONFIGS`）也改为覆盖而不再保留。它不扩大范围——上游没有的文件依旧原样保留，你自己放在这些目录下的 skill 和文档不会丢。
- `--prune-retired` 删除目标上游 ref 中已不存在的已知退役 STAR 产物（未传入时仅报告而不删除）。

`bash execs/update.sh --help` 里有完整的用法摘要——选项变了它也跟着变，不会过期。

`STAR_PLAN_MODEL`、`STAR_EXEC_MODEL`、`STAR_READ_MODEL` 分别选择研究判断、实现与产出、只读收集所用的模型。按 [配置示例](.env.example) 填入 `.env`；例如 `claude:fable,codex:gpt-6-astra`，可避免把一家宿主的别名传给另一家。这三个键不改变工作授权。你敲下的技能在你的会话里、用会话的模型跑，敲它不会换模型：本档指定了别的模型、或宿主只能逐次派发时应用的深度时，运行用一行说明本档的模型，以及两种得到它的办法——切换会话模型，或经 `star-auto` 启动这次运行——然后照常在原地跑。宿主能指定受托者模型时，`star-auto` 以各自档位的模型启动每次运行，`star-plan-executor` 与 `star-code-architect` 把执行那一段交给 EXEC 档上的受托者。

| 宿主 | STAR 如何选择受托者模型 |
| --- | --- |
| Antigravity | 在 `agy 1.6.2+` 上将统一的 `.env` slug/`@<depth>`（或带引号显示名）映射到当前会话 `invoke_subagent` 的 `Model` 枚举（4 个内置档位 + 个人 Google 账号 Gemini 会话中启用的 Gemini 显示名；未列出时严格回退 `inherit`，无需写入文件）。`run_workflow` 保持 4 个内置档位（`inherit`、`flash_lite`、`flash`、`pro`）。在 `/swarm` 中，协调者还可通过 `swarm` 模型列表为 Worker 绑定任意具体模型，并用 `swarm` `model` 原地切换等待中的 Worker。 |
| Claude Code | 按次传入模型；`configure.sh` 同步具名代理和技能清单中的模型与深度。 |
| [Codex](https://learn.chatgpt.com/docs/agent-configuration/subagents#choosing-models-and-reasoning) | 每次派发传入 `model` 与受支持的 `reasoning_effort`；显式深度即使不换模型，也会触发使用全新上下文的委派。
| [Kimi Code](https://moonshotai.github.io/kimi-code/en/configuration/config-files.html#subagent-model-pool) | 当前工具通过可选择的 secondary-model pool 提供 `model` 时，传入池接受的别名。模型池由用户自己的 Kimi 配置管理。 |
| Pi | 通过 STAR 扩展给单任务、并行任务各项或串行步骤各项传 `model`。 |
| [Cursor](https://cursor.com/docs/subagents) | 使用具名代理；模型选择与回退规则见[适配说明](docs/mds/star-workflow/research-workflow-conventions.md#cursor)。 |
| Devin | 选择具名代理 `star-plan`、`star-exec`、`star-read`，以及只读的 `star-read-local` 与 `star-plan-blind`（用于有界本地只读收集与盲审），其 `model:` 由 `configure.sh` 写入（未配置档位前该字段不盖章）；深度以 `-<depth>` 接在写入的模型 id 后。没有按次选模参数，盖章本身也不证明运行时派发已生效；见[适配说明](docs/mds/star-workflow/research-workflow-conventions.md#devin)。 |
| [Qwen Code](https://github.com/QwenLM/qwen-code/blob/main/docs/users/features/sub-agents.md#model-selection) | 选择同名代理，在 frontmatter 中填写实际模型 id；工具按次调用的 `model` 字段是另一套已配置等级机制。 |
| DSH | 当前工具没有按次选模参数，保持原执行路径；键已设时说明原因。 |

接口缺失、模型不可用或命名代理配置过期时，会说明情况，不把请求模型当成已经运行的模型；报告记录受托者的实际模型。Claude Code 借状态查看与实验摘要自己的清单，以 READ 模型分叉运行它们；在其他宿主上，这两个技能和你敲下的其他技能一样在会话里跑。

上游同路径文件会直接覆盖本地版本，上游新增文件也会被加入；更新范围内，只存在于本地的文件，包括你自己的，都会保留。已退役的 STAR 产物——包括被取代的 `*_core.sh` 钩子核、已删除的 `references/*_zh.md`、已更名的下划线 `references/*.md`，以及更早停止提供的旧规范（`memory_spec.md`、`model_id_spec.md`、`harness-adapters.md`、`human-writing-guide.md`、`research-workflow-conventions.zh-CN.md`、`AGENTS.zh-CN.md`）——会在更新时列出而不自动删除；需要清理时运行 `bash execs/update.sh --prune-retired` 即可。同样地，`docs/mds/star-workflow/research-workflow-skills.md`、`research-workflow-skills.zh-CN.md` 以及 `docs/srcs/` 下 STAR 自有的图片（`star-project-icon.png`、`star-research-workflow.png`、`star-research-workflow.svg`）已不再向下游同步；旧项目里已有的副本会保持原样，可按需手动删除。更新不会修改其他目录、当前分支、Git remote 或暂存区。建议更新前提交当前工作，更新后使用 `git status` 和 `git diff` 检查并提交结果。

## 项目约定

1. 可复用的实现代码放在 `${CODE_NAME}/` 中。
2. 数据放在 `datas/`，模型权重放在 `inits/`，计划执行过程的中间文件放在 `tasks/` 下与计划同名的子目录中，生成的实验文件放在 `wkdrs/`。
3. 研究计划和方法记录放在 `metds/`，其中计划文件统一放在 `metds/plans/`。
4. 使用 `execs/run.sh` 作为统一入口，并将实验脚本放在 `execs/scpts/`。
5. 从 `.env` 读取运行环境路径，不要在代码或脚本中硬编码本机路径。
6. 为每次运行使用独立的输出目录，并记录复现实验所需的命令、配置和验证依据。
7. 保持修改小而明确；先运行最直接相关的检查，再根据影响范围扩大验证。

完整的协作与实现规范见 [`AGENTS.md`](AGENTS.md)。

## 将 STAR 用于新项目

使用 STAR 创建新的研究仓库时，建议完成以下调整：

- 将标题和项目简介替换为新研究项目的实际信息。
- 在 `.env` 中设置 `CODE_NAME`，并按这个名字创建源码目录；STAR 本身不带源码目录。
- 添加项目的依赖声明和锁文件。
- 在 `execs/scpts/` 下添加第一个实际实验脚本。
- 说明数据集和预训练权重的获取方式，不要直接提交大文件。
- 明确预期输出、评估指标和复现命令。
- 更新 `LICENSE` 中的年份和版权所有者。
- 替换 `docs/htmls/star.html`、`docs/htmls/star_zh.html` 与 `docs/srcs/`——它们是 STAR 自己的落地页和图片，不属于你的项目。`docs/index.html` 和 `docs/index_zh.html` 是把这两个页面挂到站点根目录的软链接，两个页面之间使用相对链接（`./index_zh.html` / `./index.html`），在 GitHub Pages、模板 fork 和本地预览中都能直接切换语言，无需改写仓库前缀。`docs/mds/star-workflow/research-workflow-conventions.md` 保持不动，`execs/update.sh` 会负责更新它（同目录下的 `research-workflow-skills*.md` 属于上游使用指南，新项目可按需删除）。
- 只删除用不到的可选宿主目录，即 `STAR_HARNESSES` 列出的 `.agy/`、`.claude/`、`.codex/`、`.cursor/`、`.devin/`、`.dsh/`、`.kimi-code/`、`.pi/`、`.qwen/`。**不要删除 `.agents/`**：它是九个宿主共同依赖的共享基础设施，包含 `.agents/scripts/`（Bash/awk JSON、工作流、启动与钩子运行时）、`.agents/commands/`（共享的 `/star` 与 `/star-auto` 路由和流程）以及 `.agents/skills/`（中立作者源、模板克隆中的软链接目标，也是 Antigravity、Codex 与 Devin 原生读取的技能根目录）。删掉 `.agents/` 会让所有宿主的钩子和斜杠命令失效，且下次 `execs/update.sh` 会重新写回它。正确做法是保留 `.agents/` 及你在用的宿主目录，并在 `.env` 中设置 `STAR_HARNESSES`（或在 `--adopt` 时传 `--harnesses`），后续更新就不会再装回删掉的树。任何宿主都不需要靠删 `.agents/` 来避免重名冲突：`.pi/settings.json` 已将 `.agents/skills/**` 排除在 Pi 技能发现之外（并配有 `.pi/APPEND_SYSTEM.md`），`.cursor/rules/skill-roots.mdc` 固定 Cursor 读取 `.cursor/skills/`，`.devin/config.json` 关闭了跨工具导入，DSH 则优先读取 `.dsh/skills/`。

只保留确实有助于研究的结构——STAR 应当服务于研究，而不是限制研究。骨架本身可独立使用；只有在完全不使用任何 AI skill 或钩子时，才可以将 `.agents/` 连同所有宿主目录一并删掉。

## 更新日志

完整发布历史（按日期最新在前）见 [CHANGELOG.md](CHANGELOG.md)（`bash execs/update.sh` 跟随 `main`）。

## 引用

如果 STAR 对你的研究有帮助，请按如下方式引用：

```bibtex
@misc{star2026,
  title = {{STAR}: Systematic Toolchain for AI Research},
  author = {Hao Wang},
  howpublished = {\url{https://github.com/wanghao9610/STAR}},
  year = {2026}
}
```

## 许可证

STAR 基于 [MIT 许可证](LICENSE) 发布。
