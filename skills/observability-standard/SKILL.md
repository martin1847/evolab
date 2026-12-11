---
name: observability-standard
version: 1.3.3
description: "适用于编写或评审任何后端服务（含普通服务与 agent/RAG 系统）的日志、tracing、OpenTelemetry、上下文传播、日志级别、trace/log/DB 关联、边界类型及 LLM/工具/检索调用观测。用户说“加点日志”“接一下 trace / instrument this”“set up observability”“这个错误怎么查不到”“这个请求怎么追踪”时触发；不用于前端页面埋点或通用后端架构设计（用 agent-backend-standard）。"
---

# 可观测性与工程规范

> **单源契约**：本主干只留决策判据与路由；完整字段表、各语言附录（Python / Go / Java / Rust）与落地清单唯一正源在 `references/standard.md`（按需阅读，不再双写）。

## 何时应用与总纲

- **适用**：编写或评审任何后端服务（普通微服务、agent/多 agent、RAG）的日志、OTel 埋点、上下文传播、排障关联与边界类型；Python / Go / Java / Rust 通用。
- **关联主线**：`trace_id` 串起 trace + log；业务库靠**业务 id 挂成 span 属性**（`order.id` / `run.id`）双向反查，**不在业务热表加 `trace_id` 列**（trace 受采样且短保留，详情见 `references/standard.md` §2.1）。定位固定走三查：`trace/业务 id → 查 trace 看哪步 → 查 log 看为什么 → 按业务 id 查 db 核数据`，绝不靠时间戳猜。

## 五条铁律（所有服务，全部遵守）

1. **一次对外请求 = 一棵 trace**：入站 handler 为 root span，所有下游（DB / 缓存 / 跨进程调用 / 子 agent / LLM / 工具 / 检索）为子 span。
2. **宽事件优先**：每步一条富字段结构化事件（稳定事件名 + 变量进字段），不写散文拼接；宽事件不强制 JSON，按需在导出层升级。
3. **三信号可关联**：log 自动注入活跃 span 的 `trace_id` + `span_id`（**无 `trace_id` 的 ERROR 视为 bug**）；业务 id 挂 span 属性供反查；高后果持久溯源（AI 决策 / 金额 / 对客输出 / 合规）落自有 `correlation_id` 进专用审计/outbox 表（`references/standard.md` §2.1）。
4. **跨进程必传播 W3C `traceparent`**（HTTP / gRPC / MQ / agent 协议均先开 client span 再注入），优先级高于功能；持久化执行恢复时须持久化并重建 `traceparent`。
5. **标准在边界 + 后端无关**：只依赖 OTel API/SDK + OTLP，**应用代码禁止 import 厂商 SDK**；标准组件优先用官方 auto-instrumentation，手写 span 只补领域环节；厂商差异归 Collector/exporter 配置层（`references/standard.md` §1 / §5.0 / 附录 C）。

## 日志与级别判据

- 统一用语言原生 named logger 树 + ambient context 绑定一次贯穿全程（不手传、不靠环境变量门控单条日志）；禁止 log-and-throw；密钥/PII 边界脱敏。
- **INFO vs DEBUG**：正常生产读它有意义 → `INFO`（重建 run 骨架：决策点+依据、状态转移、跨进程/LLM/工具/检索边界与结果、重试/降级/补偿、每步 token 与成本；不刷高频内循环）；深挖才看 → `DEBUG`（完整报文/chunk，生产默认关、可按 trace 动态开）。光看 INFO 看不出走到哪步 → **补 INFO，不常开 DEBUG**。
- **环境三档与配置分工**：代码只管语义级别且默认安静侧；部署层按环境控阈值（dev/staging=DEBUG、prod=INFO；console/logging span exporter 仅 dev 验证，prod 静音前须确认已有真 OTLP sink，详见 `references/standard.md` §4）。
- **明文 model I/O = 数据披露闸，非日志级别**：默认 fail-closed（`references/conformance-profile-v2.json` 拒任何 content key），放开只走显式 profile 版本 `references/conformance-profile-v3.json`（显式开关 + 环境白名单 + redaction probe 自证 + audit 仅存哈希）；oracle 只证 snapshot 自洽，产品仓须自证 redactor 真接线（契约见 `references/standard.md` §3 铁律 7）。

## Span 拓扑与边界类型

- **核心基线**：入站 server span + 出站 client span + DB/缓存/外部 API 子 span 优先 auto-instrumentation；Resource 必带 `service.name` + `service.version`（后者非空且匹配部署 tag），严格区分逻辑分组（`service.namespace`）、部署环境与运行时位置，`tenant.id` 仅在已验证真实业务租户时写且不进 metric label（完整 ownership 与字段见 `references/standard.md` §5.0）。
- **Agent / RAG 增量**：workflow/agent/tool/LLM inference（用真实 API operation 而非 `inference`）按 OTel GenAI 约定（含 `gen_ai.prompt.name` 等）以 pinned oracle 校验，不把 custom 字段冒充 OTel 标准；**工具调用 envelope** 用显式稳定 `tool_call_id`（`gen_ai.tool.call.id`，不复用框架 run_id）并成对落 start + finalize；代理/回调/streaming 单路径产 span、异步脱离点捕获并重 attach context；RAG 额外开 embedding + retrieval span 且答案可溯源到 chunk id（完整属性与 LiteLLM V2 细则见 `references/standard.md` §5.1–§5.2）。
- **类型纪律**：边界锁结构运行期校验、专名 ID、状态枚举、跨进程失败建模为结果类型、边界模型尽量不可变（各语言写法见 `references/standard.md` §2 附录 A）。

## 强制生效与当天接入

**没有 gate 的规范必然漂移；强制手段是采纳当天的一等交付物**（完整机制与起手式见 `references/standard.md` §9–§10）：
- **可执行 conformance 统一接口**：仓内声明 `observability_conformance_command` + `observability_conformance_paths`，复用 `references/conformance-profile-v2.json` + `scripts/observability_conformance.py` 覆盖 resource/tenant、GenAI 字段、parent + 异步脱离点重 attach、streaming 终态、默认无内容、静态单 producer 与高基数 metric label 禁令；IaC 只执行命令与消费 exit code，不复制字段 oracle（`references/standard.md` §9.5）。
- **真 CI + 负例探针**：每条可机检铁律绑 build-failing CI gate（无 soft-fail、在真 PR 上实证触发）：进程内 span 捕获 conformance + 删 span/断 parent 必红负例 + 禁厂商 SDK 静态 import 守卫 + 跨边界 `traceparent` 集成断言 + 类型检查。
- **当天接入六步**（自包含，不依赖编排工具）：① `AGENTS.md`/`CONTRIBUTING` 写宪法条款指本 skill → ② 立最小 conformance gate → ③ 贴负例变红双跑证据 → ④ 真 PR 验 CI 触发 → ⑤ 配环境三档矩阵 → ⑥ 装静态 import 守卫。

## 按需阅读 `references/standard.md`

需要以下内容时直接读 `references/standard.md`（唯一完整正源）：具体语言的类型/日志/门禁工具链（§2 附录 A、§6 附录 B、附录 C）、完整 Agent/RAG span 属性表与 LiteLLM/streaming 细则（§5）、v3 明文披露闸 snapshot 契约（`references/conformance-profile-v3.json`，§3 铁律 7）、落地检查清单与当天接入起手式（§8、§10）。
