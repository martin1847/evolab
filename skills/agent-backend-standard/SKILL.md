---
name: agent-backend-standard
version: 1.4.3
description: "后端架构与工程规范（hub）。适用于构建或评审 agent/LLM 后端、涉及数据库或缓存的后端服务，以及建立后端仓库工程门禁。不用于纯日志/OTel 埋点（用 observability-standard）、Git 协作流程（用 git-workflow-standard）或前端 UI 开发（用 agent-frontend-standard）。"
---

# Agent Backend — 后端工程手册（hub）

agent 时代后端工程规范的集中入口。**本文件是目录（ToC）：每章一句话 + reference 指针，深度全在 `references/`，按需读单章。**

> 双层落地：软层 = 本手册（write-time 预防）；硬层（CI 门禁 / ruleset / 清扫 bot）归你的 IaC 仓。
> 粒度：同属「写·评审后端代码」触发的 concern 在本 hub 作章；独立 skill 仅限触发动词不同者（埋点 → `observability-standard`，Git → `git-workflow-standard`，A2A 对外契约另行交叉引用）。*TBD* 章 = 已占位、待真实素材写实。

## Book I — Foundations
- **I-1 何时该建 agent** → `references/agent-foundations.md` —— simplicity-first 升级路径（单调用 → augmented → 工作流 → agent 循环，实测不够才升）；已知步骤用真控制流；停止条件不可量化就不建。
- **I-2 架构与控制流** → `references/agent-foundations.md` —— 五工作流基元、循环四分类、单 vs 多 agent（artifact handoff 不靠对话）、上下文工程四处方。

## Book II — Engineering Concerns
- **II-3 上下文与 prompt 工程** → `references/prompt-context.md` —— 上下文构造与 prompt 内容生命周期（写死值绑 eval、模型耦合打 `REVISIT-WHEN`）。
- **II-4 工具 / 函数设计（ACI）** → `references/tool-design.md` §1–4 —— 任务质量定义、描述/示例、命名空间与 token 效率、可自纠错误、有状态 handle 约束与 eval 回归门。
- **II-5 记忆 / 状态 / 持久** → `references/state-durability.md` —— workflow 首次 runnable / 首个副作用前原子固化 immutable effective-config snapshot（`snapshot_id` + digest）；step / resume / recovery 只读该 snapshot，缺失/损坏/不匹配 fail-closed。
- **II-6 检索 / RAG / grounding** —— chunking、faithfulness、向量弱点。*TBD*
- **II-7 韧性 / 错误 / 幂等** → `references/resilience.md` —— 外部/LLM/工具调用配超时、有界重试、幂等、熔断与并发上限；**事件循环不阻塞**（async 运行时承重条，五层门禁从 lint 到部署断言）。
- **II-8 人在环（HITL）+ resume 安全** → `references/hitl-resume-safety.md` —— 可恢复 flow 的 resume 六道闸（持久 checkpoint 校验请求上下文、fail-closed、runtime 层）。
- **II-9 安全 · 护栏 · 生成操作的有界执行** → `references/safety-bounded-execution.md` —— 不可信生成操作（尤 SQL）的硬边界、安全分层与 workflow 迭代上限。

## Book III — Operations & Governance
- **III-10 评估与测试** → `references/evals.md` —— 从真实失败起步、grade outputs not paths；**pass^k 非 pass@k**；judge 校准 + 一致门 + Unknown 逃生口；防 reward hacking 与 MCP eval 形态。
- **III-11 可观测与成本 / 时延** → `references/observability-cost.md` —— 成本/token/时延预算；埋点本体交叉引 `observability-standard`。
- **III-12 规范治理** → `references/governance.md` —— 例外/偏离、owner 与手册演化。

## 附（非 agent 专属但同触发）
- **A 代码 / 依赖生命周期 + 反死代码** → `references/code-dependency-lifecycle.md` —— 重组件引入即定退役（ADR-with-sunset）、`EXPIRES`/`REVISIT-WHEN`、功能旗标生命周期、死代码检测盲区、反 bloat 与定期清扫。
- **B 数据访问纪律（连接·读·写·并发）** → `references/data-write-discipline.md` —— **读也占连接**（框架托管连接时每条读路径须显式事务边界或 autocommit 释放）；记账写移出主链路 / 服务端增量；**关键写短事务提交后再执行 LLM/外部工作**；PG 共享状态并发优先 DB 原语，按不变量验收。
- **C Agent-friendly engineering interface** → `references/engineering-interface.md` §1–§6 —— 四语言统一 repo-owned `fix/check/test` 接口、legacy ratchet 收口契约、初始化 forcing function 与失败自解释契约（边界类型规则交叉引 `observability-standard`）。
- **D 缓存纪律（准入·永不缓存·失效治理）** → `references/caching-discipline.md` —— 四轴准入（读写比 / 陈旧红线 / 所有权 / DB 实测瓶颈，任一不过即不缓存）、金钱/占位/鉴权永不缓存、按用户命名空间隔离、失效治理三件套与 TTL 兜底、由外向内引入。
- **E 秘密接触面纪律（分离·注入）** → `references/secrets-discipline.md` —— 值与元数据物理分离（说明文档只留名字与 gotcha，值进 gitignored 私有 env 文件）、子进程环境变量唯一注入（值不落 stdout/argv/transcript）、不用 permissions deny 拦值文件、遮蔽/扫描仅用假数据验真。
- **F 自检清单与评审蒸馏门禁（电在回路）** → `references/selfcheck-gates.md` —— 真实评审 findings → PR 自检清单 → diff-scoped pre-push 机检与负探针台账；每关必须指到真 finding，hook 仅是提醒、CI 复跑同脚本才是门。

## 关联（独立 skill，不在本 hub 重复）
- 埋点 / telemetry → `observability-standard`；Git SOP → `git-workflow-standard`；硬层 CI 门禁 / ruleset / 清扫 bot → 你的 IaC 仓。
