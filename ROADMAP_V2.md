# Folio V2 — 演进蓝图与分阶段路线（ROADMAP V2）

> **产品定义**：一款既能像**浏览器**一样阅读 HTML，又能像 **Word** 一样编辑内容、像**设计软件**一样调整样式、像**代码编辑器**一样修改源码，还能通过 **AI** 完成复杂修改的 macOS 原生 HTML 阅读与编辑工具。

---

## 1. 五大能力定位与模式体系

### 1.1 顶层工作模式（Unified Workspace Modes）
将 V1 的 `Visual / Split / Source + Preview 开关` 演进为更直观的四态主工作流（工具栏分段控件 + 快捷键）：

| 模式 | 快捷键 | 定位 | 行为特征 |
| :--- | :---: | :--- | :--- |
| **Read（阅读，默认可选）** | `⌘1` | 像浏览器一样读 | 释放原始 `<script>`、交互组件与超链接跳转；支持页内 `⌘F` 查找、大纲联动、锚点后退/前进，以及阅读态划词快速 `<mark>` 高亮并无损保存 |
| **Edit（编辑）** | `⌘2` | 像 Word 一样写 | 冻结原 `<script>`；常驻顶部轻量格式条 + 划词工具栏 + 块手柄 + `/` 斜杠菜单 + 表格/图片编辑 + 查找替换 |
| **Design（设计）** | `⌘3` | 像设计软件一样调样式 | 画布元素悬停轮廓与选中蓝框 + 盒模型（Padding/Margin）可视化 + 尺寸徽章；自动展开右侧设计检查器（支持“仅当前元素”与“同步 `.class` 规则”双作用域 + CSS 变量换肤） |
| **Split（分屏）** | `⌘4` | 视图与源码联动 | 左源码 + 右交互视图，支持画布点选元素定位源码行、双向防抖同步 |
| **Code（源码）** | `⌘5` | 像代码编辑器一样改代码 | 原生 `NSTextView` 增量/可视区高亮、行号、查找替换、缩进/注释、一键格式化与未保存 Diff 预览 |

> 兼容保留：`⇧⌘P` 作为「在 Read 与 Edit 之间快速切换」的便捷开关。

---

## 2. 分阶段里程碑与任务拆解（适配双 Agent 小步闭环）

### Milestone M1：浏览器级阅读底座
- **TASK-02（模式体系升级 + 全模式 `⌘F` 页内查找条）**
  - `AppPreferences.ViewMode` 升级为 `read / edit / design / split / source`（默认 `read`，偏好设置可选）。
  - `MainWindowController` 工具栏、`AppDelegate` 菜单快捷键（`⌘1`–`⌘5`、`⇧⌘P`）与 `FolioURLSchemeHandler` 渲染模式全量适配。
  - 新增原生 `FindBarView`（浮动/吸顶查找栏：`⌘F` 唤起、`Enter`/`⌘G` 下一处、`⇧⌘G` 上一处、`Esc` 关闭、实时 `3/18` 计数），Source 模式自动转交 `NSTextView` 原生查找栏。
- **TASK-03（阅读联动：大纲滚动追踪 + 锚点历史 + 阅读态划词高亮）**
  - 前端 `IntersectionObserver` 实时追踪当前阅读章节，高亮左侧大纲对应行。
  - 页内锚点跳转与章节跳转记录位置栈，支持 `⌘[` 返回上一阅读位置、`⌘]` 前进。
  - Read 模式下划词弹出微型「荧光高亮 / 清除高亮 / 复制」胶囊，直接写入 `<mark>` 并经由无损引擎同步至 `HTMLDocument`（保留脚本冻结安全边界）。

### Milestone M2：Word 级内容编辑增强
- **TASK-04（编辑态顶部常驻格式栏 + 智能粘贴）**
  - Edit 模式顶部常驻轻量格式化 Ribbon（段落样式下拉、B/I/U/S/行内代码、字色/高亮、对齐、列表/待办、插入块快捷入口）。
  - 支持「纯文本无格式粘贴（`⇧⌥⌘V`）」与「粘贴 Markdown 自动转为语义 HTML」（纯 Swift `FolioCore` 轻量转换器 + 单测）。
- **TASK-05（图片可视化缩放/图注 + 查找替换）**
  - 点击图片显示 Shadow DOM 缩放手柄与对齐/图注悬浮条（支持拖拽宽度与 `<figure><figcaption>`）。
  - `FindBarView` 扩展「替换 / 全部替换」（`⌥⌘F`），支持 Edit 模式安全替换并纳入 `NSUndoManager`。

### Milestone M3：Figma 级样式设计与高效源码编辑器
- **TASK-06（Design 模式画布选框、盒模型可视化与面包屑选父级）**
  - Shadow DOM 渲染悬停轮廓、1px 选中蓝框、类名与宽高徽章、Padding/Margin 盒模型色带。
  - 底部 `StatusBarView` 面包屑改为可点击片段，一键向上选中父容器卡片/区块。
- **TASK-07（Inspector 升级：双作用域样式编辑 + `:root` 主题 Token 换肤）**
  - `StyleBlockManager` 升级：解析 `:root` CSS 变量与精准写入/更新 `.class` 规则。
  - 右侧 Inspector 升级为「元素样式（排版/盒模型/外观/布局 + 作用域切换）」「主题 Token（变量色板 + 预设皮肤）」「CSS 源码」3 Tab。
- **TASK-08（源码编辑器增量高亮 + 画布↔源码行定位 + 编码手感）**
  - `HTMLSyntaxHighlighter` 改为可视区/编辑段增量高亮，消除大 HTML 卡顿。
  - Visual/Design 选中元素时，Split 源码自动滚动定位并高亮对应行；补充 `Tab`/`⇧Tab` 块缩进与 `⌘/` 注释切换。

### Milestone M4：AI 外科手术式改写（Surgical AI Editing）
- **TASK-09（`FolioCore` 补丁协议与 AI 上下文构造器）**
  - 设计三层上下文提取（选中块 HTML+关联 CSS / 仅 `<style>`+DOM 骨架 / 全文 Search-Replace 补丁引擎），确保 0 破坏原脚本与未改动正文。
- **TASK-10（AI 面板、双引擎接入与 Diff 确认闭环）**
  - 新增 `⌘J`（选中块快速指令）与右侧 AI 面板（`⌘L`），内置高频预设指令。
  - 接入 **本机 Kilo CLI（支持跨本地 `.md`/源码链接同步更新 HTML）** + **轻量直连 API** 双模式。
  - 所有 AI 变更均写入 `NSUndoManager` 并在顶部弹出 `[保留修改] [查看 Diff] [一键撤销]` 确认横幅。

---

## 3. 工程质量红线（沿用并强化）
1. **严格小步闭环**：每个 TASK 单独写入 `.local/TASK.md`，由 Kilo CLI（`google-vertex/gemini-3.8-flash`）执行后必须通过主 Agent 验收（`swift test` + `node --check` + `build_app.sh` + `codesign`）。
2. **绝不污染 `<body>`**：所有阅读高亮浮层、设计选框、盒模型色带、图片缩放手柄一律挂载在 Shadow DOM（`#__folio_ui_root__`）内。
3. **无损优先**：任何模式切换、阅读态批注或 AI 修改后保存，原文档 `<head>`、`<style>`、`<script>` 与未编辑正文必须保持无损。
