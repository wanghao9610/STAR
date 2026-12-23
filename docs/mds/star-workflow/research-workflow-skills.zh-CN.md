# 研究工作流 Skill 指南

**语言：** [English](research-workflow-skills.md) | 简体中文

STAR 提供十五个彼此衔接的研究工作流 skill（本文件为 `research-workflow-skills.md` 的中文对照版，冲突时以英文版为准），把一个研究兴趣或既有项目变成可追溯的实验记录与可直接写入论文的方法文档：接好 `.env` 的仓库、打过分的选题、顶层研究计划、可审计的参考文献库、结构化代码库、通过验证的运行环境、可执行的叶子子计划、带确定性启动回执的隔离分支/worktree 执行、内容绑定的代码审查、逐数核源的实验分析与结果汇总表、基于证据的计划修订、编译而成的方法文档、整理就绪的发布仓库，以及全局状态与时间轴进展摘要。

本指南每个 skill 一段紧凑的话。所有 skill 共用的规则——git、STOP 红线、`.env` 与项目运行时、真实日期、计划解析、委派、对话、产物登记表、目录布局、skill 名册与模型档位、执行分支与 worktree、项目记忆、宿主适配——住在 [research-workflow-conventions.md](research-workflow-conventions.md)；各 skill 引用它的 § 编号。重散文 skill 共用其[自然写作契约](research-workflow-conventions.md#human-writing-contract)。`execs/update.sh` 仅向下游同步 `research-workflow-conventions.md`；本指南留在 STAR 模板仓库供人查阅。

## 流水线

```text
一个既有项目，或全新的仓库
  → star-proj-adopt: 接入 STAR —— .env、软链接数据/权重/输出、
    包装已有启动命令，并按需回填已完成的叶子

定题与计划
  → star-idea-storm: 收敛研究兴趣 → 候选方向打分 → metds/ideas/<slug>_idea.md
  → star-plan-coach: 分阶段访谈 + 盲审 rubric → metds/plans/<digit>_<topic>_plan.md
  → star-refs-reviewer: 论文笔记 + 抓取的 reference.bib + refs_index.md（含 survey/synthesize）

搭代码与环境
  → star-code-architect: 打分选参考实现或重构既有代码 → ${CODE_NAME}/ + metds/codearc.md
  → star-env-builder: 按 .env 建 venv/conda + 三层跑通性检查 → ENV_REPORT.md

  ┌─ 按叶子推进的执行与修订循环 ─────────────────────────────────────────────────┐
  │  → star-plan-decomposer: 将定稿计划按需懒拆分为叶子子计划                    │
  │  → star-plan-executor: EXEC_PLAN/EXEC_LOG、分支/worktree、轻量验证           │
  │  → star-code-reviewer: 内容绑定的 CODE_REVIEW + REVIEW_STATE.md 门禁         │
  │  → star-expt-analyst: 审计产物与指标 → EXPT_ANALYSIS + results 汇总表        │
  │  → star-plan-reviser: 按执行证据审计 → REVIEW + 计划修订历史                 │
  └──────────────────────────────────────────────────────────────────────────────┘

成文与发布
  → star-metd-summarize: 编译定稿计划树 → metds/{overview,framework,dataset,training,evaluation}.md
  → star-code-release: 代码归位、打磨、编译 README、密钥扫描 → RELEASE_<date>.md

  ⌾ star-flow-status: 只读全局进度图 + 唯一的下一步命令
  ⌾ star-expt-digest: 按时间轴或计划家族汇总进展 + MODEL_LEDGER.md
```

这套流程是迭代而非死板的直线。`star-proj-adopt` 在接入既有代码库时运行一次。`star-refs-reviewer` 可随时重入以追加论文、核验记录、刷新影响力分、做领域综述或综合相关工作。`star-plan-decomposer` 默认懒展开，每次只把下一个可执行单元写成文件；执行、审查、分析与修订循环按叶子反复推进，直到每片活跃叶子都到达终态（`done` 或 `abandoned`）或被明确放弃。离开一段时间后，`star-flow-status` 是回到项目的入口。

![STAR 研究工作流：十三个 skill 的调用顺序与两个横向通读的 skill、各自的主要产物，以及每个叶子计划上的循环](../../srcs/star-research-workflow.png)

## 怎么调用

| 工具 | skill 目录 | 调用方式 | 示例 |
| --- | --- | --- | --- |
| Antigravity | `.agents/skills/` | `/star-<name>` | `/star-plan-coach 开放词汇检测` |
| Claude Code | `.claude/skills/` | `/star-<name>` | `/star-plan-coach 开放词汇检测` |
| Codex | `.agents/skills/` | `$star-<name>` | `$star-plan-coach 开放词汇检测` |
| Cursor | `.cursor/skills/` | `/star-<name>` | `/star-plan-coach 开放词汇检测` |
| Devin | `.agents/skills/` | `/star-<name>` | `/star-plan-coach 开放词汇检测` |
| DSH | `.dsh/skills/` | `/skill:star-<name>` | `/skill:star-plan-coach 开放词汇检测` |
| Kimi Code | `.kimi-code/skills/` | `/skill:star-<name>` | `/skill:star-plan-coach 开放词汇检测` |
| Pi | `.pi/skills/` | `/star-<name>` | `/star-plan-coach 开放词汇检测` |
| Qwen Code | `.qwen/skills/` | `/star-<name>` | `/star-plan-coach 开放词汇检测` |

九种宿主携带同样的十五个 skill；Antigravity、Codex 与 Devin 直接读取 `.agents/skills/`。工具中立的作者源只在 `.agents/skills/` 存一份；六套具名宿主树在字节一致时以相对软链接指向它，仅在原生工具或调用措辞不同时保留实文件。所有 skill 的 `references/` 统一为英文 kebab-case，而 `assets/` 下的产物模板成对提供英文与中文（`*_zh.md`）版本。`/star` 命令遵循同样归属规则：完整名册与路由策略放在 `.agents/commands/star.md`，Claude、Cursor、Pi 与 Qwen 保留原生包装，Codex、DSH 与 Kimi 保留仓库内插件或命令包，Antigravity 与 Devin 保留包装 skill。

七个 skill——`star-proj-adopt`、`star-idea-storm`、`star-plan-coach`、`star-code-architect`、`star-plan-decomposer`、`star-plan-reviser`、`star-code-release`——是 slash-only（规约 §10 标 `†`）：只有被显式点名（或在用户键入的 `star-auto` 下）才运行，agent 绝不主动发起，因为每一个都对应研究者的关键决策。具名宿主清单带有 `disable-model-invocation: true`；Codex 在 `.codex/skills/` 中设置 `allow_implicit_invocation: false` 并软链进 `.agents/skills/`；Devin 在 `.devin/skills/` 用 `triggers: [user]` 包装覆盖每个 `†` skill；Antigravity 在 `.agy/skills/` 守住 `/star` 与 `/star-auto`，七个 `†` skill 按规约 §10.1 约束。每次运行以简洁结果和单行 `Next action:` 给出下一步准确命令；只读或纯报告请求不启动写入后继（规约 §10.6）。

名册之外，`star-auto <目标> [stop=<停止线>] [involve=<level>]` 跨十五个 skill 自主推进写明的目标（规约 §10.7）。它先跑 `star-flow-status`，在宿主支持按次选模时按各步档位模型派发（规约 §10.8），在协同多 Agent 会话或具备并行派发能力的宿主上按规约 §6 与 §11 并行推进多个已就绪且文件不重叠的叶子，借助确定性 `wkdrs/<run>/.await` 回执以宿主原生非阻塞方式启动和监控在途重任务（仅允许在宿主权限内对客观致命异常或显式 kill-criteria 做有界提前终止，绝不因主观指标走势擅自中止），并在 `stop=` 边界、缺失授权、强制研究者决策或未解决失败处停下。在 `involve=low`（`.env` 未设置时 `star-auto` 的默认档）下，其授权覆盖执行链路的例行提交、不删代码的机械审查修复、干净的已审 squash 合并与受守卫空 worktree 清理，绝不隐含 `git push`、历史改写或任意删除。

每个 skill 共用参数形状 `<skill> [TARGET] [DESCRIPTION] [involve=<level>]`（规约 §7.12）。控制 token（`involve=`、`tier=`）最先剥离；`TARGET` 按前缀、slug 或文件名对照 `metds/plans/*_plan.md` 解析（规约 §5）；其余自由文本承载意图、约束与明确操作授权，绝不绕过强制确认点或 STOP 红线授权。`.env` 中的 `STAR_PLAN_MODEL`、`STAR_EXEC_MODEL`、`STAR_READ_MODEL` 把各 skill 的 `**Tier:**` 行映射到 PLAN、EXEC 或 READ 模型及可选 `@<depth>`（规约 §10.8、§13）；直接调用的 skill 留在当前会话模型上，对应档位已配置时在回复首行说明该档位模型。

原生协同多 Agent 会话无需新增斜杠命令：`AGENTS.md` §5 与规约 §6 保持团队拓扑、角色分工、临时 helper、成员协商与在途作业等待/监控策略完全自由，同时守住单写者共享状态（`metds/plans/*`、基分支合并、汇总表、`reference.bib`、`.star/memory/`）、双轨工作区（持久实验叶子用 §11 同级 worktree；纯代码试错可用临时隔离工作区并在清理前合回验证）、独立上下文盲审、不扩大 `†` 与 STOP 红线权限以及 2–3 轮无收敛熔断。规约 §13 按宿主能力分级适配 Antigravity（`/swarm`、`/teamwork`、按需内联 `run_workflow`、`agy 1.6.2+` 的 `invoke_subagent` 具体 Gemini 选模、`/swarm` 具体模型绑定）、Claude Code（Agent Teams）、Codex（多 Agent `spawn_agent`）、Kimi Code（`AgentSwarm`）、Pi（`star_subagent` `tasks[]`/`chain[]`）及单层子 Agent 宿主（Cursor、Devin、DSH、Qwen Code），`involve=` 钩子解析同步覆盖 `/swarm`、`/teamwork` 与单前置斜杠包装。

## 各个 skill

### star-proj-adopt

Slash-only。在不改动原有内容的前提下勘察已开工的研究仓库，配好 `.env`，用软链接接入已有的数据集、权重与输出目录而不搬动它们，在 `execs/scpts/` 下包装已有启动命令，并写出 `metds/adopt.md`。计划树建成后，`backfill` 将经确认的已完成叶子写入 `exec_status:` / `exec_runs:` 并补建 `EXEC_LOG.md`。

### star-idea-storm

Slash-only。通过逐题分阶段提问把模糊研究兴趣收敛成站得住的选题：厘清动机与约束、发散候选方向、摘要级扫描领域（点到的每篇论文都转录自抓取记录）、六维打分，并写出 `metds/ideas/<slug>_idea.md`，保留搁置方向并框定首个验证实验。

### star-plan-coach

Slash-only。通过六个阶段访谈把选题或定稿想法写成顶层研究计划（`metds/plans/<digit>_<topic>_plan.md`），覆盖问题定义、相关工作定位、方法、实验设计与算力预算、成功/终止判据与里程碑。写入 `finalized:`（下游 skill 等待的信号）之前执行独立盲审 rubric。

### star-refs-reviewer

在 `metds/refs/` 下建设并维护可审计的文献库：单篇精读笔记（`<ABBREV>.md`，最多携带三张带溯源的 arXiv HTML 图）、每条字段均来自 DBLP/Crossref/Semantic Scholar/arXiv 机器抓取记录并带 `% src:` 的分类 `reference.bib`，以及带 YAML `model_trail` frontmatter、100% 溯源覆盖与确定性 0–10 影响力分的 `refs_index.md`。独立模式支持 `add`、`verify`、`organize`、`score`、`synthesize`（`related_work.md`）与分层领域 `survey`（`<slug>_survey.md`）。Git 只读。

### star-code-architect

Slash-only。从打分选出的参考实现搭建 `${CODE_NAME}/`（在 `UPSTREAM.md` 记录来源），或通过文件不重叠、逐组复验的迁移组整理既有代码库。写出唯一的架构规范 `metds/codearc.md`，并在 `AGENTS.md`（以及存在时的 `.cursor/rules/code-codearc.mdc`）中同步简短的 `## Code Architecture` 摘要。

### star-env-builder

依据 `.env` 创建或修复项目的 Python venv 或 Conda 环境，按 `uv > pip > conda` 优先级解析并安装依赖，并通过三层跑通性检查（导入、框架与 GPU 可见性、项目入口）验证就绪状态。写出带内容绑定 `star-source-state` 标记的 `wkdrs/env_<name>_<YYYYMMDD>/ENV_REPORT.md` 与 `freeze.txt`；`add` 模式向已验证环境增量装包。

### star-plan-decomposer

Slash-only。按选定的拆分轴把定稿计划拆成可独立验证的子计划（`metds/plans/<prefix>_<task>_plan.md`），默认懒展开——只把下一个可执行单元落成文件，后续单元以 `- (outline)` 留在父计划 `## Sub-plans` 索引中。检查子计划 rubric 之前先用 `validate.sh` 校验 `depends_on` DAG 与索引一致性。

### star-plan-executor

实现并轻量验证单个可执行叶子子计划：先核查就绪度与粒度，写出 `wkdrs/<run>/EXEC_PLAN.md` 与 `EXEC_LOG.md`，必要时在执行分支或同级 worktree（`../<root>--wt/<run>`）中隔离改动（规约 §11），按显式路径提交经验证的工作单元，把确认偏差写回子计划，经 `launch_state.sh` 记录确定性启动回执，将 STOP 红线重实验交回用户（或在审查与授权齐备后启动），在适用时记录经核验的纯工程免分析豁免，并在启动或合并前触发 `star-code-reviewer`。

### star-code-reviewer

对照 `AGENTS.md` 规范与计划承诺审查叶子运行、git 范围、路径或整个代码库，在可用时派出独立只读采集器，重开每条 blocker/major 引用的源码后再写出 `wkdrs/<run>/CODE_REVIEW_<date>.md`（或 `wkdrs/reviews/code_<scope>_<date>.md`）并经 `review_state.sh` 写入内容绑定的 `REVIEW_STATE.md`。修复模式只落实获授权且保行为的修复，绝不静默删代码。

### star-expt-analyst

对照叶子计划 §5 完成判据审计已完成实验的产物、日志健康与核心指标，每个数字入表前均回源复核，写出带 `star-source-state` 绑定的 `wkdrs/<run>/EXPT_ANALYSIS_<date>.md` 及 `analysis/` 图表。独立 `aggregate` 模式跨运行汇总 `wkdrs/results/results.md`（或 `results_<slug>.md`），将有效工程豁免与指标分列；`watch` 模式仅在对话中检查运行中作业状态。Git 只读。

### star-plan-reviser

Slash-only。对照执行日志、产物与分析证据审计计划，写出 `wkdrs/<run>/REVIEW_<date>.md`（带结构化 `finding_id` 处置行以关闭 `<run>:PF<n>` 计划级发现），并带 `## Revision History` 就地修订目标计划。同时负责放弃走不通的子树（写入 `dropped:` 并将文件移入 `dropped/` 目录）以及恢复被放弃的子树。

### star-metd-summarize

当范围内每片活跃叶子都到达终态且顶层计划已定稿时，将计划树编译成五份可直接用于论文的方法文档（`metds/overview.md`、`dataset.md`、`framework.md`、`training.md`、`evaluation.md`）并写入 `star-source-state` 绑定；无计划覆盖的小节保留为显式 TODO，绝不臆造细节。Git 只读。

### star-code-release

Slash-only。分三阶段准备公开代码仓库：按 `metds/codearc.md` 将散落代码归位至 `${CODE_NAME}/`、打磨面向读者的文件、从方法文档与已核验结果表编译项目 `README.md`（按需生成 `README.zh-CN.md`），并排查密钥、本机路径与失效命令写入 `wkdrs/release/RELEASE_<date>.md`，绝不自动 push 或发布。

### star-flow-status

严格只读的全局进度图（在 Claude Code 上以 `context: fork` 运行）：经 `scan.sh` 扫描 `metds/` 与 `wkdrs/`，调用 `validate.sh`、`findings.sh`、`review_state.sh` 与 `source_state.sh` 核验计划 DAG、未闭环发现、审查回执与内容绑定，汇总执行分支/worktree 与缺失或过期的跟进项，并给出唯一的下一步准确命令。

### star-expt-digest

只读进展摘要器（在 Claude Code 上以 `context: fork` 运行）：按时间轴（`incremental`、`<N>d`、`<YYYY-MM-DD>`、`all`）或单个计划家族汇总近期实验判定与关键指标，写出 `wkdrs/digests/EXPT_DIGEST_<date>.md`（或 `EXPT_DIGEST_<slug>_<date>.md`）。`ledger` 模式把各产物的 `model_trail` 归并为 `wkdrs/digests/MODEL_LEDGER.md`。Git 只读。

## 各处定义在哪

- 共享规则与 § 编号：[research-workflow-conventions.md](research-workflow-conventions.md) —— 产物登记表在 §8，布局在 §9，skill 名册与模型档位在 §10，宿主适配在 §13。
- skill 本身：只在 [.agents/skills/](../../../.agents/skills/) 下以工具中立形式编写（Antigravity、Codex 与 Devin 直接加载），再由 `.github/scripts/port.sh` 机械移植到六套具名宿主树；仅属于某个宿主的行为放在 `.github/scripts/port/*.rules` 与 `.overrides`。
- 面向用户的总览与快速上手：仓库 [README.zh-CN](../../../README.zh-CN.md)。
