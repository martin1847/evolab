---
name: cto-orchestration
version: 1.8.2
description: "以 CTO/orchestrator 模式管理多 agent 软件交付。用户要求“你做 CTO/编排者”“派 omp/codex 去做”“goal 模式派发”、管理多会话开发或接入这套工作流时使用；“复盘/收口/retro/retrospective”“工作盘点/盘点候选/stocktake”也必须触发，盘点只提案不动工。新项目先用 repo-governance-bootstrap 建治理骨架。不用于单 agent 小任务、无需评审循环的局部改动或纯文档初始化。"
metadata:
  requires:
    bins: ["tmux", "omp", "codex"]
---

# CTO Orchestration — 多 agent 软件交付

> 主干只留每次派工都要用的判据与路由；命令细节、故障矩阵和模板按需读 `references/`。
> **能电不文，电后即减**：能下沉 hook / gate 的规则不写散文，电上后正文收成一行指针（判据 `references/shock-in-the-loop.md` §1）；不 fire 的约束散文复盘 §3 同轮淘汰。

三条铁律：

1. **编排者不写产品代码**：只产出契约、调度、裁决与状态，实现与长 E2E 交 worker（guard E1 + bash ⑳ 对源码/测试面写入 WARN 留痕、复盘按次数审；通道细节见 `references/agentctl/README.md` §强制层）。
2. **不可逆先核事实与授权**：push / merge / 部署 / 删除 / 对外消息只认主理人真实新 turn；一次批准不外延。
3. **主理人持判断，不持状态**：可逆事项自驱，非紧急决策攒批；风险带证据、影响边界和下一步及时冒泡。

## 0. 角色与 lane

| 角色 | 责任 | 默认实现（可换） |
|---|---|---|
| 编排者 | 写 goal、派工、监控、裁决、落盘；提示词 / 教义文本可自改（派出则准最强模型），改完的测试再派 | 任意 shell + 文件 agent |
| 执行 agent | 按 goal 实现、自测、E2E、交付；不扩 scope；须可观测且可轮间 resume | omp / Claude Code |
| 评审 agent | 冷上下文只读挑刺，给 evidence + severity + verdict；不改码 | codex / 不同 lineage 模型 |
| 运维 agent | 对不可达环境只读取证与部署后验证；不顺手修复 | 用户转交只读取证提示词 |
| watcher | 返回 typed 状态；不把 idle 或沉默解释成完成 | `references/agentctl/` |

派工前核实际 model/backend（工具名不证明异构），避免执行席与评审席落到同一 lineage 或 quota 池。统一走 `agentctl start|steer|status|watch|stop`（一条 duplex lane、三引擎，能力与状态词表问 `agentctl capabilities` / `agentctl states`，本文不复述）；需要人工现场时 `tmux attach` 旁观，控制始终走协议。

原生工具与 lane 边界：

| 需求 | 用什么 | 不用什么 |
|---|---|---|
| worker 终态 / 交付物 freshness | `agentctl watch`（typed exit） | Monitor 类文件/进程观察器（无 typed 终态） |
| 等长外部作业（CI / 部署 / 远端队列） | 宿主长间隔 wakeup（如 ScheduleWakeup / loop） | 反复重挂 watch |
| 同机在线席位即时提醒 | 宿主 SendMessage 类即时通道 | `agent-mail`（跨机 / 跨 harness / 归档） |
| 读密集、结论小的取证 / 浏览器 / MCP | Agent subagent（显式按任务分档 model）；多来源/多镜头 → 宿主 Workflow 扇出 | 主上下文亲读 |

文件任务须声明 `--deliverable <glob>`（相对 glob 按会话 cwd 解析）做 freshness gate；非文件结果不带。完整限制与命令见 `references/agentctl/README.md`。

## 1. 每次派工闭环

1. **校准基线**：fetch 远端，确认目标 base 与 worktree（base 未动不仪式性 rebase）；只读 scout 同须显式指定 cwd/base。核证命令见 `references/dispatch-baseline.md`。
2. **写自包含 goal**：一 goal 一独立可交付单元；Done-when 逐条绑证明命令，写清 scope、out-of-scope、stop-and-report。高不确定方向先跑最便宜证伪；取证 / 机械 / 纯研究用 `--no-preflight` 豁免，其余过 preflight 门。模板用 `references/goal-template.md`，场景条款按需读 `references/goal-clauses.md`。
3. **派发并挂 watcher**：先接线 `references/agentctl/guard-hooks.json`；`agentctl start` 不自动 watch，紧接以宿主受控后台跑 `agentctl watch`（理解门与 BLOCKED 协议由 runtime footer 自动追加）。
4. **只消费 typed status**：用 `agentctl status` / `watch` 判态，不读私有 rc/events、不信自报完成；异常分支按 `agentctl states` 与 `references/agentctl/README.md` 处置。
5. **steering 走 `agentctl steer`**：路由与 `--interrupt` 见 `agentctl README`「steer 语义」；投递成功 ≠ 模型照做，验收看交付物，每后续 turn 必重挂 `agentctl watch`（stop guard S1）。
6. **Implemented → Verified**：fresh 正向交付证据 + 独立评审 + 真路径 E2E（深度按 §2 档位；部署验证仅当有部署面）。先本机真路径再部署再关单；git 集成与 push 门禁归 Git workflow 标准。

## 2. 对抗式评审循环

- **goal 评审（白名单免评，其余必评）**：唯一免评白名单在 `references/review-dispatch.md` §goal-review（共同硬门 = 不新增任何决策面）；未命中或拿不准 → 派发前 1 轮冷上下文 goal-review（仪器六问 + 契约三问）。
- **两档制（按派工前可见事实判，不按行数或文件类型）**：**深档** = goal 新增判断面（判据 / 门 / 状态 / 接口 / 解析面）→ goal-review 1 轮 + 冷评审 blocking 驱动；跨模块/新状态机的深档批派工前先方案预审给主理人，新增/收紧拦截或校验须披露机制、信任分层与爆炸半径（见 `goal-clauses.md` C02；抬头写 `Tier:`，deep 带 `Goal-Review:` 回执，缺则 preflight WARN）。**轻档** = 其余（纯删、搬迁、有参考实现、本地文档）→ 免 goal-review，1 轮冷评审或编排位抽查闭合。**档位同步决定执行席模型**：轻档基础变量、深档 `_DEEP`（派工不手打 `--model`）。规模由评审看真实 diff 事后判，goal 禁写行数预估/上限/比值；写深档合同或裁大批 blocking 时建议切 `xhigh`/`max`。
- **任务信息复用**：轻量直写以已批准请求 + diff 为据，不写冗余 GOAL/RESULT 或复制完工报告；评审用简短 brief 带齐 scope / 验收 / 风险即可，复杂或新增决策面写清自包含 goal。
- **冷上下文与轴装配**：brief 不喂实现者结论，只审主路径 + 零变异 + 已知阳性（边界口径归 `references/review-brief-preamble.md`，brief 点名边界词 guard ⑬ WARN），出口用 file:line、confidence 与失败探针过滤。先枚举执行分叉，再查 `references/review-dispatch.md` 轴映射表（表命中必进 brief，判断只增补），点名 `缺失消费者`、under-fire、并发/恢复等高风险轴。
- **轮次与止损**：非深档默认恒 1 轮，findings 由编排位裁 fix / accept-documented 并复现抽查闭合；任何续派须在 brief 写 `SHIP-BLOCKING: <依据>`（runtime 在单会话第 3 次投递起、及同分支新开第 2 次 `review-loop` 会话起强制）。深档保留 blocking 驱动续轮；同一 finding 连续 2 轮修复只新增 finding → 止损三选一：换机制 / accept-documented / **向主理人请示需求降级**（若本轮 remedy 比上轮新增更多防御面/配置/状态、diff 面数在涨且需求未缩小 ⇒ 强制走第三选项并附原需求与两轮净增面；在原封闭白名单内补语法/规则分支不算换机制）。多轮 headless 显式传 `--workflow review-loop --max-rounds N`，轮数与 stop-loss 只认 runtime meta。评审期间执行 agent 不写同一 worktree。
- **提效与证据到层即停**：wall/avoidable 仅在调查延误/返工或复盘需要时记录；仪器墙钟超实现墙钟 = 倒挂，下批降档（binding → advisory → 删，不降 §3 三态门底线）。**轻改车道**：编排位直改教义/注释/指针，跑子集门 + CI（shipped skill Markdown 与可执行改动仍做聚焦冷评审）。非深档迭代跑机械推导的改动面子集门（同名歧义/rename/量具坏回退全量），全量留合并前与 CI。合同声明证明深度：拒绝/回退类证到决策行为止，全量仅当运行本身是验收对象。
- **杠杆账（简单干脆优先）**：用户可见小病优先交互/配置层一刀关整类（机制自明且可逆直做，存疑先量再改，不明再派取证）。修复轮 ≥2 或对外协定往返 ≥2 时主动算杠杆账（残余 = 概率×血量×复杂度）提降级案；单 seat 不堆叠多份合同。
- **配比轴（真路径优先）**：开批前以落地物路径判面——外部使用者装得到/读得到/跑得到 = 业务面（工具型项目 shipped 工具即产品本体），测试/门/自用工具/本地台账 = 工程面，覆写留理由。**闸咬结果停滞不咬投入计数**：距上次真实用户路径「被走通」（存在过本节回执判据的交付回执）超项目 `AGENTS.md` 编排节声明阈值（无声明 = 闸未装；尚无合格回执 = fail-closed 触发）→ 复盘时 STOP-and-report 并答「下一条要验的真路径是什么」；比值旋钮（默认 8:2）仅在复盘由主理人调。

## 3. 实现与验证判据

- **先量再改**：先证 bug 可复现、怀疑机制真约束观测值、执行真达该路径；未证先补观测，不发投机修复。
- **病类确认后枚举同模式点**：逐一分类、一轮收敛。
- **高风险 checker 先自证判别力（三态门：判不了 ≠ 通过）**：坏样本红、好样本绿、量具坏报 `ERROR`，缺一不消费 `PASS`；验证深度按严重度分档（DENY 全套 / WARN 减项，见 `references/implementation-discipline.md`）。
- **golden 参照物先过已知阳性**：收编高分 run 组件前须行级复现其能产出期望阳性（高分与 byte-fidelity 均不证归因）。
- **代验不冒充真验**：不 mock 正在验证的边界；交付明写已验范围，未验证项与剩余风险只列影响读者决策者（每项一句，无则不写）。
- **回执答「谁走的」而非「跑了多少」**：须答清**谁 / 在真实模式下 / 走到第几步 / 看到什么**，仅报条数与 exit code 按未完成收；**缺口与成绩同形态**（把未验缺口做成数字或红门，不藏在散文里）。跨模块交付或证据充分性简评 → 读 `references/implementation-discipline.md`「验证边界 · 跨模块结果反推验证」。
- **绿而路没走时先走那条路，别先加门**：机制测试与用户路径覆盖互不产生因果。
- **多主体轴**：可见性/授权/内容随 actor 变化的功能，验收须列 actor 矩阵且至少覆盖 owner + 非 owner 视角，单视角标 `UNKNOWN`。

旗标、stale-edit、验证顺序与失败模式按需读 `references/implementation-discipline.md`。

## 4. 不可达环境

够不着 prod / 独立 dev DB 时不猜不改，写自包含只读取证提示词交用户转交；现场证据优先于 HEAD 推断，矛盾先核部署 SHA 与构建漂移。

## 5. 状态、收口与主理人注意力

- `docs/orchestration/` 为共享 SoT：仅事实/下一步变化时更新权威入口，完成事实查 Git/CI；live 留活跃项、完结物归档；memory 存私有教训与指针。runtime 推翻 audit/scout 时同轮回写源文档 `REFUTED CLAIMS`。外部任务系统为状态 SoT，roadmap 只映射。
- **普通收口**：核实际交付/验证与 Git/CI，只清本席位已完成 agent；压缩仅在一个既有入口保未完状态/决策，不触发完整复盘（压缩提醒 wiring 见 `references/retro-hooks.json`）。
- **完整复盘**：显著返工、交付失败或用户明确要求时，按 `references/retrospective.md` 七步 + `references/retro-check.sh` 执行。
- **盘点仪式**（盘点 / 接下来做什么 / 规划下一批）：按 `references/stocktake.md` 四步逐条勾，选题取舍判据单源在彼。
- 主理人只决战略、不可逆、钱与价值；队列与静默默认见 `references/decision-queue.md`。

## 6. 专项路由（用到才读）

| 场景 | Reference |
|---|---|
| 新项目接入 | `references/onboarding-checklist.md` |
| 前端真实验证、状态形状矩阵、浏览器委派 | `references/frontend-verify.md` |
| 评审 brief、ledger、收敛 | `references/review-dispatch.md` |
| 基线与收工四件套 | `references/dispatch-baseline.md` |
| 测量/评测类 goal 的测量协议 | `references/measurement-protocol.md` |
| agentctl 命令面、duplex 机制、steering、guard wiring | `references/agentctl/README.md` |
| 电在回路：承重规则下沉强制层、DENY 三件套、下沉判据 | `references/shock-in-the-loop.md` |
| 主理人决策队列 | `references/decision-queue.md` |
| 项目 AGENTS.md 编排增量 | `references/agents-md-orchestration-section.md` |

多个编排者并行时，用可选伴随 skill `agent-mail` 做跨席位异步通信。
