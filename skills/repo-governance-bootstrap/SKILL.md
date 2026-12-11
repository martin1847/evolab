---
name: repo-governance-bootstrap
version: 1.5.5
description: "一次性初始化 AI 协作项目的轻量工程治理骨架（docs/INDEX、ADR、模块文档、roadmap、ACTIVE_CONTEXT、AGENTS.md）。新仓库或重构混乱 docs/ 时调用（也是 cto-orchestration 接入新项目的第一步）；不用于已有治理骨架的日常迭代或多 agent 派工编排（用 cto-orchestration）。"
---

# Repo Governance Bootstrap

## 何时调用与边界

- **FOR**：新仓库初始化、引入 AI coding workflow、重构混乱 `docs/`、建立长期演化治理。
- **NOT FOR**：重型流程/审批体系、外部 wiki 替代 Git、创建 `future_plan.md` / `ideas.md` / generic TODO dump。
- **跳过条件**：仓库已有 `docs/INDEX.md` 与 `docs/ACTIVE_CONTEXT.md` → 提演化方案、不重新初始化；绝不覆盖既有治理文件。

## 目标结构（最小）

```text
docs/
├── INDEX.md
├── ACTIVE_CONTEXT.md                 # 当前焦点 / hot context（快照非日志）
├── NORTH_STAR.md                     # 可选：长期架构方向（伞仓或明确长期方向仓）
├── decisions/ADR-0001-<slug>.md      # 仓库边界（ADR 编号固定 4 位）
├── modules/<module>.md               # 每个核心模块一个 flat 文件
└── roadmap/
    ├── README.md                     # status-bucket 索引（Active / Deferred / Obsolete）
    ├── active-roadmap.md             # 单文件，inline Status
    ├── deferred/README.md            # deferred 索引（Items + Entry Criteria + Promotion Rule）
    └── obsolete/README.md            # obsolete 索引（仅索引，少用）
AGENTS.md                             # repo 治理宪法（Claude Code / Codex / omp 原生读）
scripts/engineering-gate.sh           # 后端 repo-owned fix/check/test 接口（有代码 marker 时）
scripts/engineering-gate.conf         # 初始化时固化 profile + module root
.githooks/pre-commit                  # docs-check → engineering check → local test
ACCESS.local.md / ACCESS.local.env    # gitignored — 元数据+名字+gotcha / 值(KEY=VALUE, 600)
```

## 治理系统观（结构层与写入纪律）

- **分工**：本 skill 管**结构层**（一次性建骨架、写入纪律与机检门）；**循环层**防腐（收口三同步、复盘、教训沉淀）归编排 skill（`cto-orchestration` §5 + `orchestrator-core`），项目宪法拷贝落于 `AGENTS.md` §6。
- **三种写入纪律不互串**：快照类（`ACTIVE_CONTEXT.md`）收口**整篇重写**（~60 行）；知识/边界类（`modules/`、`AGENTS.md`）逐条增改；决策类（ADR）只增不删，翻案标 `superseded by`。
- **关键边界与演化判据**（模板全文与细则见 `references/templates.md`、`references/PROJECT_AGENT.md`）：
  - `AGENTS.md` 守尺寸门（`docs-check.sh` 实判：单文件 >200 行 WARN、AGENTS/CLAUDE 两文件合计 >32 KiB FAIL）；代码能推出的不写。
  - **Roadmap 三桶初始化即建**（不建 generic backlog）；只映射外部任务 SoT、不复制高频任务状态；deferred 一项一文件 `<PREFIX>-DEFER-NNN-<slug>.md`。
  - **Module 默认单文件**，复杂到三份独立维护再拆目录；**引入重依赖/重组件的 ADR 用 lifecycle 变体**（增 `Owner` / `Sunset Criteria` / `Review-by`，细则归 `agent-backend-standard` 附录 A）。
  - **`ACCESS.local.md` 与 `ACCESS.local.env` 物理分离**（两文件均 gitignored）：`.md` 只存元数据/秘密名字/gotcha，值一律进纯 `KEY=VALUE` 的 `.env` 孪生并 `chmod 600`（分离与注入判据归 `agent-backend-standard` 附录 E），stub 永不写真实 secret。
  - **GOV 正典不入最小骨架**：首条会原地演进的现行规则出现时再建 `docs/governance/INDEX.md` + `GOV-001-<slug>.md`；按更新契约路由（活规则 → GOV / 定格裁决 → ADR / 冻结证据 → audit / 在飞协调 → orchestration）。
  - **伞仓三件套**：`NORTH_STAR.md` 放伞仓并带稳定 `NS-ID`；每个含自有 `.git` 的一级子仓必有根 `AGENTS.md`（活跃仓用 `PROJECT_AGENT.md`，维护仓用 `templates.md` minimal 变体 <60 行）；nearest-wins 不复读。多子仓治理目录建议 local-only git 化，加 remote 前做 secrets sweep。

## 执行步骤

1. **询问并探测**：缺项时问清项目名/一句话定位、核心 capability（≤3）、核心 module（≤3）、是否建 `AGENTS.md`（推荐是）。同时只读识别代码 marker（`pyproject.toml` / `go.mod` / `mvnw`+`pom.xml` / `gradlew`+`build.gradle[.kts]` / `Cargo.toml`）；单根或明确多根直接固化 profile，仅并存或根不明时再问。
2. **建目录骨架**：一次建 `docs/decisions/`、`docs/modules/`、`docs/roadmap/deferred/`、`docs/roadmap/obsolete/`。
3. **生成 `docs/INDEX.md`**：链接 + 一行说明（含 Traceability 表，见 `references/templates.md`）。
4. **生成 `docs/decisions/ADR-0001-<slug>.md`**：记录仓库 FOR/NOT FOR，`Status: proposed` 起步（模板见 `references/templates.md`）。
5. **生成 `docs/modules/<m>.md`**：每核心模块一份，含 FOR / NOT FOR / Components / Evolution。
6. **生成 roadmap 三桶**：`roadmap/README.md` + `active-roadmap.md`（≥1 条）+ `deferred/README.md` + `obsolete/README.md`。
7. **生成 `docs/ACTIVE_CONTEXT.md`**：按快照契约生成当前焦点、Workstreams、Standing Constraints 与 Recent Decisions。
8. **生成 `AGENTS.md`**：以 `references/PROJECT_AGENT.md` 为准落地；Engineering Gate 填实启用的 profile、module root、repo-owned 三命令与规范指针，不复制各语言条文。Redaction 边界与步骤 9 一致：**secret/凭证值只进外部 vault 与 gitignored `ACCESS.local.env`（`chmod 600`），`ACCESS.local.md` 仅存元数据/名字/gotcha，永不进 committed tree / traces / 日志 / 对外消息**。
9. **生成 `ACCESS.local.md` + `ACCESS.local.env` 并更新 `.gitignore`**：按 `references/templates.md` 建三段式空骨架，`.gitignore` 加 `ACCESS.local.*` 与 `.env*`；**不写 `permissions.deny` 通配规则**，查看变量只打印 KEY 与长度/哈希；绝不把真实 secret 写进 stub。
10. **接 `memory-discipline` hook（默认项目级直接建）**：将 `references/memory-discipline-hook.py` 接成 PostToolUse hook（写非 `MEMORY.md` 的 memory 文件时提醒事实下沉 `ACCESS.local.md`/docs、只留指针）；默认写项目 `.claude/settings.json`，全局配置须先问用户；三引擎接线实测见 `references/hook-wiring.md`。
11. **建组合 project gate**：
    - 复制 `references/docs-check.sh` → `scripts/docs-check.sh`（支持 `--heal` 自愈唯一同名死指针）。
    - 有后端代码 marker 时，复制 `references/engineering-gate.sh` → `scripts/engineering-gate.sh`，按 `references/engineering-gate.conf.example` 生成 `scripts/engineering-gate.conf`，并将对应语言工具链与包管理器 pin 进 repo-owned 锁文件/配置（不赌机器 PATH，各语言契约 canonical = `agent-backend-standard` 附录 C）。
    - 复制 `references/pre-commit.sh` → `.githooks/pre-commit` 并赋可执行权限（顺序固定 `docs-check → engineering check → engineering test`；**hook 不跑 fix**，防 staged index 滞后）。
    - 复制 `references/pre-push.template` → `.githooks/pre-push` 并赋可执行权限、复制 `references/PR_SELF_CHECK.skeleton.md` → `docs/PR_SELF_CHECK.md`（**清单与关卡从空开始**，条目只来自真实评审 finding/事故，方法论 canonical = `agent-backend-standard` 附录 F；CI 用 `--range` 复跑，非 main 基线设 `git config hooks.baseline origin/<trunk>`）。
    - `core.hooksPath` 为空时设 `.githooks`；已有 hook 配置则**合并调用、绝不覆盖**；CI 同步调用同一 wrapper（本地 hook 可被 `--no-verify` 绕过，不冒充 required CI）。
    - **当场验真**：实跑 docs-check 与 engineering `fix/check/test`，并用 hermetic 失败探针证实工具非零或半安装都会阻断并输出 actionable 指针；docs-only 仓只启 docs-check。
12. **完成汇报**：列已建文件 + 下一步（填实 ADR-0001 / 模块边界 / 首个 active item / `ACCESS.local.*` / 验 memory hook 与 `docs-check.sh`）。

## 状态词汇与模板指针

- **两套词汇独立不可互换**：ADR 4 态（Nygard）vs Roadmap 6 态，完整定义单源在 `references/PROJECT_AGENT.md §5`。**绝不把 ADR 的 `accepted` 安到 roadmap，也不把 roadmap 的 `active/completed` 安到 ADR。**
- 全部生成物模板归 `references/templates.md`（顶部有目录）；评审蒸馏骨架归 `references/pre-push.template` 与 `references/PR_SELF_CHECK.skeleton.md`。

## Success criteria 与交付后指引

- 完成后：`docs/INDEX.md` 可定位全部 SoT；至少 1 份 ADR、1 份模块 FOR/NOT FOR、1 条 active roadmap、`AGENTS.md` 生效；有后端代码 marker 时 `fix/check/test`、组合 pre-commit 与失败探针均已实跑。
- 交付时告知用户：日常开发遵循 `AGENTS.md`；新决策走 ADR、过时计划标 `obsolete`/`rejected` 不删；后端改动先跑 `engineering-gate.sh fix`，提交门跑 non-mutating check + local test，CI 跑全量收口。
