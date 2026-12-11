# React / TypeScript / Tailwind 栈实施附录

<!-- trunk:react-typescript-stack.md -->

> 主干前端工程纪律（栈无关）见 skill 根目录 `SKILL.md`；本文件承载 React / Next.js / React Native / TypeScript / Tailwind 栈的具体工具、lint 规则与典型 gotcha。其他前端栈（Vue / Svelte / Flutter 等）见文末矩阵（*TBD*，待真实素材写实）。

## 1. 设计系统与静态门禁（TS / Tailwind / ESLint）

- **三条 lint 硬门（均设 `error`，`warn` 等于没有）**：
  1. Tailwind `no-arbitrary-value`：agent 不了解项目 token 时默认吐出 hex / px，任意值是样式漂移主通道，且模型训练先验偏向默认调色板（`sky` / `blue`），对自定义 token 反而不稳。
  2. `no-restricted-imports`：禁止直接 import `legacy/` 或底层厂商组件库路径——agent 分不清 `ui/` 与 `legacy/`。
  3. 非法 prop 组合用 TypeScript discriminated union 消灭在编译层，而非运行时校验。
- **薄封装**：wrapper 禁 `{...rest}` 透传，避免把底层厂商组件全部 API 面暴露给 agent 猜。

## 2. 类型反馈环与抑制注释门禁

- **主反馈环**：每轮运行 `tsc --noEmit`（或等价 `tsgo`），其 `file/line/col` 诊断比测试堆栈更适合收敛。
- **封死逃逸口**：拦截 agent 用 `any` / `as` / `@ts-expect-error` 把红变绿——配合 type-coverage 阈值，**类型抑制注释必须由人类 override commit 放行**。
- **投入边界**：类型错误是 agent 最擅长修的一类，typecheck 绿不代表逻辑正确；超过基本严格度后，正确性预算应投给断言强度（mutation / oracle），而不是继续收紧 `tsconfig`。

## 3. React / Next.js / TS 常见 Gotcha（静态门难判，评审专项核）

- **RSC `'use client'` 幻觉**：模型训练先验来自「一切在浏览器运行」的旧 React，习惯性顺手加 `'use client'`——不报错却静默把整棵子树拉过客户端边界、膨胀 bundle 并传染 imported children。评审时专项核查每一个新增的 `'use client'`。
- **Barrel file（`index.ts` 桶文件）**：显著拉慢构建与单测触发范围（Atlassian 公开数据：去桶后 build −75%、触发单测 −88%）；用 `no-barrel` lint 或评审项拦住 agent 顺手建桶。

## 4. 多栈附录矩阵

| 前端栈 | 附录 | 状态 |
|---|---|---|
| React / Next.js / RN + TypeScript + Tailwind | 本文件 | 现行 |
| Vue / Nuxt | *TBD* | 待真实素材 |
| Svelte / SvelteKit | *TBD* | 待真实素材 |
| Flutter / Dart | *TBD* | 待真实素材 |
