---
name: git-workflow-standard
version: 1.2.0
description: "生产级 Git 协作 SOP：受保护分支按仓库 tier 门禁、从 feature 分支起步、rebase 条件动作、集成默认 squash、提交不加 AI 签名。任何 git commit / push / 开 PR / 建分支 / rebase / 合并场景加载；不用于仓库初始化治理骨架（用 repo-governance-bootstrap）或纯代码质量评审。"
---

# Git Workflow（协作 SOP）

agent 与人共用的 Git 协作判据。**完整规范、rationale、合后清理细则与 Local-first Docker E2E / Release Evidence 唯一正源在 `references/git-workflow-standard.md`（按需阅读，不再双写）。**

> 双层落地：本 skill 是**软层**（write-time 预防）；不可逆动作的最终防线是**硬层**（服务端 Ruleset，归你的 IaC 仓）。

## 仓库三档硬门禁（enrollment 以 IaC 为准）

- **Tier 1 baseline（默认地板）**：禁 force-push + 禁删分支；不要求 PR/线性历史 → 只需守下方「你 MUST 做的」第 5 条（提交信息）与第 6 条（受保护分支不 force-push），细则见 `references/git-workflow-standard.md` §6–§7。
- **Tier 2 PR gate（白名单）**：在 Tier 1 上叠加 require PR（默认 `required_approvals=0`，允许 self-merge；跨人评审/CODEOWNERS/linear 仅当 repo-local 显式升格才阻断）。
- **Tier 3 required CI（显式接入）**：在 Tier 2 上叠加 required status checks；aggregate check **MUST always-report**（防永久 pending）。

仓归属档位在各仓 `AGENTS.md` 声明，进仓先读。

## 你 MUST 做的（Tier 2 / Tier 3 全守；Tier 1 守第 5、6 条）

1. **从最新 base 起 feature 分支**：`git switch -c <type>/<slug>`（`feat/` `fix/` `chore/` …），不在受保护分支直接改。
2. **受保护分支禁直推**：`main`/`master`/`develop`/`dev`/`release/**`/`project/*` 一律走 PR，MUST NOT 直推或 `push -f`。
3. **rebase 是条件动作，不是仪式**：push/PR 前 `git fetch` 查 `git log <branchpoint>..origin/<base>`——**没动什么都不做**；**动了且碰了你改的文件才 rebase 或 merge base 解冲突**；**动了但不重叠可不动**。评审/阅读差分用 three-dot（`origin/<base>...HEAD`），rebase 只服务 push/merge。
4. **走 PR，只把已配硬门当硬门**：PR 描述讲清 what/why；Tier 3 等 required checks 绿再合；合并方式按本仓声明的集成策略。
5. **提交信息**：讲清意图，**MUST NOT 加任何 AI / Claude 签名行或 co-author**。
6. **force push 边界**：仅限自己的 feature 分支且优先 `--force-with-lease`；受保护分支永不 force。

## 集成策略与交付契约（速查）

- **默认线性**：feature PR 默认 **squash**（可选 **rebase-merge**）；**merge-commit 仅限长驻集成分支（`dev`/`develop`/`release/**`/`project/*`）批式 PR 进 base**（防重写 SHA 分叉，详理见 `references/git-workflow-standard.md` §4）。对抗评审的约束/被否方案落 ADR、PR 记录与 commit trailer。
- **合后判定**：squash / rebase-merge 后原 head 不必是 base 的 ancestor，**MUST NOT** 用 `is-ancestor` 单独断言未合入或授权清理；历史合入查 forge 精确 PR，当前内容查 tree/test，部署查不可变 release provenance（详则见 `references/git-workflow-standard.md` §5.1）。
- **发布证据与镜像 E2E**：本地 `pre-push` 关键路径触发 final-image Docker E2E，远端 release CI single-build 并对 exact pushed digest 做轻量 runtime smoke 后、GitOps write-back 前产出 immutable `release-evidence/v1`（只用 `service.version` 贯穿，含完整 `git_sha` 与 `image_digest`，不另造 `release_id`；完整契约见 `references/git-workflow-standard.md` §10 与 `references/release-evidence-v1.schema.json`）。

## MUST NOT

- 任何 tier 不得 force-push 受保护分支；Tier 2 / Tier 3 不得直推（Tier 1 按 repo-local 规则）。
- 不得用与本仓声明不符的方式合并，或绕过已配置的 required CI / review 硬门。
- 提交里不得出现 secret / 凭证（见 `observability-standard` 边界纪律）。

## 关联

- 完整细则与 rationale：`references/git-workflow-standard.md` · 发布证据 schema：`references/release-evidence-v1.schema.json`
- 硬层 Ruleset / CODEOWNERS / required checks：你的 IaC 仓。
