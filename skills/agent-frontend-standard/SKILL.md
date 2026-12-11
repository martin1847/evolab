---
name: agent-frontend-standard
version: 1.0.1
description: "前端工程规范。适用于编写或评审前端/UI 代码（React、React Native/RN、Next.js、组件、样式、状态、测试）、建立前端工程门禁或将设计系统对接 AI。不用于仅从新用户视角探索产品卡点；该场景使用 frontend-explorer。"
---

# Agent Frontend — 前端工程手册

> 姊妹篇：后端归 `agent-backend-standard`（hub）；Git 归 `git-workflow-standard`；护栏供给回路归 `cto-orchestration` 的电在回路机制。
> 正文保持**框架/语言无关**；React / TypeScript / Tailwind 具体规则、工具与 gotcha 见 `references/react-typescript-stack.md`。

## 1. 设计系统即 agent 契约

- **受限组件词表**：业务代码只准从少量 vetted 设计系统 primitives 组合，禁自由样式/裸标签拼装（LLM 擅长查找、不擅长一致发明）。
- **薄封装收窄接口面**：禁应用层直接依赖底层厂商组件库，薄封装不得无边界透传厂商全部属性面。
- **token 语义标注**：在 token 定义处写清 role 与**反用法**（如「仅 destructive 操作；禁用于品牌强调」），防止模型滑回默认色板先验。
- **三类静态硬门（均设 `error`，`warn` 等于没有）**：① 禁任意样式字面量（防 token 漂移）；② 禁直连 legacy 或厂商组件路径；③ 非法属性组合在类型系统层编译拦截。具体栈规则见 `references/react-typescript-stack.md`。
- **机器可查询 > 散文描述**：组件 API 提供结构化形态（manifest / story / 类型定义，比散文显著省 token），使用约束才写 Markdown。

## 2. 类型端到端契约

- **契约在 agent 编辑范围之外**：由后端契约生成只读 client，杜绝凭空编造 endpoint；契约改动必须触发再生成（pairing 门），手改生成物必须被拦。
- **静态类型检查是主反馈环**：每轮运行低延迟静态类型检查，利用精确的 `file/line/col` 诊断收敛。
- **封死逃逸口**：设置类型覆盖率下限，禁止通过类型逃逸语法或抑制注释把红变绿——抑制注释必须经人类 override 放行。
- **认知边界**：类型错误最易自修，但 typecheck 绿不等于逻辑正确（逻辑错误多轮修复率约 45% 且两轮后收益枯竭）——正确性预算投给行为断言强度，而非无限收紧编译配置。

## 3. 视觉验证环

- **a11y 树优先、截图兜底（双轨并用）**：结构化无障碍树约 200–400 token、确定性高且 ref 精确；截图约 3000–5000 token 且坐标脆弱，仅用于动画、图表或版式文案。自动化 a11y 检查（如 axe，覆盖约 57%）是客观底线门，不是完整证明。
- **迭代必须设预算上限**：视觉环 **≤5 轮**、a11y **≤3 轮**，超限熔断上报——无退出条件会导致持续烧成本而零改善。
- **视觉环必须配回归重检**：多轮视觉修复易引发早期功能遗忘，每轮全量复跑 VRT 基线 diff 或组件交互测试。
- **可运行停止条件**：给 agent 的 UI 任务必须附带可执行验证（交互测试 / 截图 diff / 类型与 lint 组合），避免把「看起来像完了」当停止条件。

## 4. 测试分时门禁

- **分层时机**：PR 环内跑类型检查 + lint + 组件级测试（秒至分钟级）；全量 E2E 与 VRT 放夜间或 pre-deploy。
- **flaky 零重试**：`fix or quarantine, do not retry`——重试会训练 agent 无视红灯。
- **断言强度门**：组件交互测试必须包含明确行为断言，不接受仅靠快照通过的 change-detector 测试。不采用证据链为空的倒金字塔（E2E 优先）策略。

## 5. 通用评审红旗与建门顺序

- **通用作弊三红旗**：凭空出现的循环、未要求的功能、被禁用或删除的测试（评审 checklist 常备）；栈专属 gotcha（如 RSC 边界与桶文件）见 `references/react-typescript-stack.md`。
- **新前端仓建门顺序**：静态类型检查 → 三类静态硬门 → 契约↔生成物配对门 → 组件行为测试 → VRT。每道门须配负探针（红一次再恢复），登记进项目 `AGENTS.md` 验证配方节。
