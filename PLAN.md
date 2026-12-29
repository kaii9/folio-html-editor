# Folio — macOS 原生 HTML 总结文档编辑器：设计与开发计划

> **文档定位**：本文件既是架构设计规范，也是交给执行模型（3.8 Flash）逐阶段落地实施的完整工程蓝图。请严格按阶段顺序执行，每个阶段完成后通过验收命令再推进下一阶段。

---

## 1. 背景与产品目标

### 1.1 核心痛点
日常使用 AI 或手工生成的总结类 HTML 文件，通常具备以下特征：
- 单文件自包含（内含丰富的 `<style>`、CSS 变量、卡片/Callout/表格/代码块/`<details>` 布局，甚至含 `<script>` 交互逻辑）。
- 用浏览器打开可读不可改；用 VS Code 修改纯文本要穿越大量标签与样式；用普通富文本编辑器打开并导出又会**破坏原有的 `<head>`、`<style>`、自定义 `class` 和排版结构**。

### 1.2 产品定位
打造一款 **100% 原生 macOS 体验的 HTML 总结编辑器（暂定名：Folio）**：
1. **高保真所见即所得**：基于系统原生 `WKWebView` 渲染，完全保留原文件视觉效果。
2. **无损回写（Lossless Round-Trip）**：所有编辑辅助 UI 与状态完全隔离，保存时绝不向原文件写入编辑器残留标签/属性，原 `<head>`、`<style>`、`<script>` 与未改动区块原样保留。
3. **三模式无缝切换**：Visual（所见即所得，默认）/ Split（源码+视图双向联动）/ Source（纯源码），外加只读 Preview 模式。
4. **地道 macOS 原生外壳**：`AppKit` 文档架构（`NSDocument`）+ `SwiftUI` 现代面板，支持多窗口/标签页、脏状态指示点、标题栏代理图标、统一 `⌘Z` 撤销栈、大纲导航、文件夹浏览、打印/导出 PDF。

### 1.3 已验证的本机开发与运行环境（硬约束）
执行前已实测当前工作机环境，以下约束**必须严格遵守**：
- **系统**：macOS 15.8.3（Apple Silicon `arm64`）
- **工具链**：Apple Swift 6.1.2（Command Line Tools），**本机未安装 Xcode.app（`xcodebuild` 不可用）**
- **可用原生框架**：`AppKit`、`SwiftUI`、`WebKit`、`UniformTypeIdentifiers` 均在 CLT SDK 中可用
- **构建方案**：**必须使用 Swift Package Manager（`Package.swift` + `swift build` + `swift test`）**，通过 `scripts/build_app.sh` 组装为标准 `.app` 应用包，**禁止**创建 `.xcodeproj` 或依赖 `xcodebuild` / Electron / Web 打包器（Vite/Webpack）。

---

## 2. 产品功能与交互设计

### 2.1 窗口布局（macOS 三栏原生结构）

```
+----------------------------------------------------------------------------------+
| [交通灯] [侧边栏]   📄 总结.html (代理图标)    [Visual | Split | Source]  [预览] [检查器] |
+-----------------+------------------------------------------------+---------------+
| 左侧边栏 (240px) |                    主编辑区                      | 右检查器(260px) |
| [大纲] [文件夹]  |                                                | [元素] [CSS]   |
|                 |  • Visual: WKWebView + Shadow DOM 悬浮编辑 UI    |               |
| H1 季度复盘      |  • Split:  左 NSTextView 源码 / 右 WKWebView     | Tag: <p>      |
|  H2 核心成果     |  • Source: NSTextView (行号+语法高亮+查找栏)     | Class: lead   |
|  H2 问题清单     |                                                | 对齐/颜色/间距 |
|  H2 下步计划     |                                                |               |
+-----------------+------------------------------------------------+---------------+
| 底部轻量状态栏：字数统计 · 当前元素面包屑 (body > main > section > p) · 缩放 100%   |
+----------------------------------------------------------------------------------+
```

### 2.2 四种视图模式
| 模式 | 快捷键 | 行为说明 |
| :--- | :--- | :--- |
| **Visual（默认）** | `⌘1` | `WKWebView` 所见即所得编辑，原始 `<script>` 处于安全冻结占位态，防止脚本改写 DOM 污染文档 |
| **Split（分屏）** | `⌘2` | 左侧源码 + 右侧 Visual 视图（`NSSplitView` 可拖拽比例），双向 300ms 防抖同步 |
| **Source（源码）** | `⌘3` | 原生 `NSTextView` 代码编辑器（行号标尺、HTML/CSS/JS 高亮、查找替换、一键格式化） |
| **Preview（预览）** | `⇧⌘P` | 纯净只读模式：隐藏全部编辑手柄/悬浮栏，恢复页面原始 `<script>` 运行（如 Mermaid/交互切换） |

### 2.3 面向总结文档的可视化编辑能力
1. **划词悬浮工具栏（Selection Floating Bar）**
   - 选中文字后自动在选区上方出现毛玻璃胶囊条（支持浅色/暗黑自适应）。
   - 功能：加粗 `⌘B`、斜体 `⌘I`、下划线 `⌘U`、删除线 `⇧⌘X`、行内代码 `` ⌘` ``、荧光高亮 `<mark>`、文字颜色（精选色板）、链接插入/修改/移除 `⌘K`、清除行内格式。
2. **块级操控与 `/` 斜杠命令（Block Editing）**
   - 悬停于任意内容块（`h1-h6`, `p`, `ul`, `ol`, `blockquote`, `pre`, `table`, `details`, `hr`, 顶级 `section/article/div` 卡片）时，在块左侧边界显示轻量化 `+`（插入）与 `⋮⋮`（块菜单/拖拽）手柄。
   - 在空行或块首输入 `/` 唤起命令菜单（支持键盘上下选择与拼音/英文过滤）：
     - 标题 H1 / H2 / H3、正文段落
     - 无序列表、有序列表、待办清单（带 `<input type="checkbox">` 且可点击切换并写回 `checked` 属性）
     - 提示框 Callout（Info / Warning / Tip，自带轻量内联回退样式）
     - 代码块 `<pre><code>`、分割线 `<hr>`、折叠块 `<details><summary>`、表格（默认 3×3）、图片
   - 块操作：`⌥↑` / `⌥↓` 上下移动块、拖拽排序、`⌘D` 复制块、删除块、一键转换块类型（如 `P` ↔ `H2` ↔ `Quote`）。
3. **表格就地编辑（Table Editing）**
   - 点击单元格直接编辑；`Tab` / `⇧Tab` 跳转到下一/上一单元格（末格按 `Tab` 自动追加新行）。
   - 光标位于表格内时弹出轻量表格条：上方/下方插行、左侧/右侧插列、删除当前行/列、切换表头行。
4. **图片粘贴与拖拽**
   - 拖入本地图片或 `⌘V` 粘贴剪贴板截图。
   - 默认模式（偏好可切换）：
     - **Base64 内嵌（默认）**：生成 `data:image/png;base64,...`，保持单文件 HTML 随处分享不丢图。
     - **相对目录保存**：拷贝图片到文档同级 `assets/<timestamp>.png`，插入 `<img src="assets/...">`。
5. **右侧检查器（Inspector `⌥⌘I`）**
   - **元素 Tab**：展示当前选中元素的 Tag、ID、Class 列表（可增删）、常用内联样式快捷调节（字体大小、文字色、背景色、对齐、上下边距）。
   - **CSS Tab**：直接读取并编辑文档 `<head>` 中所有 `<style>` 标签内容，实时热更新到页面预览且完整回写原文件。
6. **原生 macOS 能力**
   - **文件与文件夹**：支持双击或 `⌘O` 打开单个 `.html`/`.htm`，也支持 `⇧⌘O` 打开整个总结目录在左侧栏浏览与快速切换。
   - **新建总结模板（`⌘N`）**：内置 3 套精致内置模板（空白现代文档 / 读书与技术总结 / 会议纪要），开箱即用。
   - **外部修改监听**：通过 `DispatchSourceFileSystemObject` 监听磁盘变更，文件被外部工具（如 AI 脚本）修改时弹出非阻塞横幅提示「重新加载 / 保留当前编辑」。
   - **打印与导出 PDF**：调用 `WKWebView.createPDF` 与原生打印面板（`⌘P`），保持原样式输出。

---

## 3. 技术架构设计

### 3.1 模块划分与目录结构

```text
html-editor/
├── Package.swift                       # SwiftPM 清单 (FolioCore + FolioApp + FolioCoreTests)
├── PLAN.md                             # 本设计开发计划
├── scripts/
│   └── build_app.sh                    # 编译、组装 dist/Folio.app、生成 Info.plist/图标与 ad-hoc 签名
├── Fixtures/
│   └── sample-summary.html             # 含复杂 CSS、表格、代码块、details、script、相对图的测试文档
├── Sources/
│   ├── FolioCore/                      # 纯 Swift 无 UI 核心库（100% 可单测）
│   │   ├── HTMLDocumentModel.swift     # 文档结构模型（壳 + head + body + 脚本表 + 片段标记）
│   │   ├── HTMLRoundTripper.swift      # 无损拆解、脚本占位替换、净化与无损重组
│   │   ├── OutlineExtractor.swift      # H1-H4 大纲解析与稳定锚点 ID 生成
│   │   ├── StyleBlockManager.swift     # <head> 中 <style> 块的提取与精准回写
│   │   ├── HTMLFormatter.swift         # 轻量 HTML 缩进格式化器（不破坏 <pre>/<code>/<style>/<script>）
│   │   ├── SummaryTemplates.swift      # 新建文档内置精美模板
│   │   └── AppPreferences.swift        # UserDefaults 偏好封装（图片策略、默认模式、字号等）
│   └── FolioApp/                       # macOS 原生应用层 (AppKit + SwiftUI + WebKit)
│       ├── main.swift                  # 显式入口（注册自定义 FolioDocumentController 再启动 NSApp）
│       ├── AppDelegate.swift           # 菜单栏构建、模板新建、打开文件夹、设置窗口
│       ├── Document/
│       │   ├── FolioDocumentController.swift  # 覆写 NSDocumentController，兼容 swift run 与 .app
│       │   ├── HTMLDocument.swift             # NSDocument 子类：读写、UndoManager、外部变更监听、PDF 导出
│       │   └── FileWatcher.swift              # DispatchSource 磁盘文件变更监听
│       ├── Window/
│       │   ├── MainWindowController.swift     # NSWindow + NSToolbar + 状态管理 + 快捷键分发
│       │   ├── WorkspaceSplitViewController.swift  # 三栏 NSSplitViewController
│       │   └── StatusBarView.swift            # 底部状态栏（字数、面包屑、缩放）
│       ├── WebEditor/
│       │   ├── FolioURLSchemeHandler.swift    # 自定义 folio-doc:// 协议映射主文档与本地相对资源
│       │   ├── WebEditorViewController.swift  # WKWebView 容器、消息桥接、查找、缩放、截图/PDF
│       │   └── BridgeMessages.swift           # Swift <-> JS 强类型 Codable 消息定义
│       ├── SourceEditor/
│       │   ├── SourceEditorViewController.swift # NSTextView + 查找栏 + 格式化按钮
│       │   ├── LineNumberRulerView.swift        # 原生行号 NSRulerView
│       │   └── HTMLSyntaxHighlighter.swift      # 高性能增量正则高亮（HTML/CSS/JS）
│       ├── Panels/
│       │   ├── SidebarView.swift              # SwiftUI：大纲 Tab + 文件夹树 Tab
│       │   ├── InspectorView.swift            # SwiftUI：元素属性 Tab + CSS 实时编辑 Tab
│       │   ├── TemplatePickerSheet.swift      # SwiftUI：新建模板选择弹窗
│       │   └── SettingsView.swift             # SwiftUI：偏好设置窗口
│       └── Resources/
│           ├── editor-overlay.css             # 挂载于 Shadow DOM 内的独立样式（Token + macOS 浮层风格）
│           ├── folio-icons.js                 # 统一 16×16 线性 SVG 图标常量表
│           ├── folio-dom-utils.js             # 块识别、选区路径恢复、IME 锁、DOM 净化序列化
│           ├── folio-selection-bar.js         # 划词悬浮工具栏、色板、链接编辑 Popover
│           ├── folio-block-handles.js         # 块级 +/⋮⋮ 悬浮手柄、块菜单、拖拽排序与蓝线指示器
│           ├── folio-slash-menu.js            # / 斜杠命令面板、中英/拼音过滤与块模板插入
│           ├── folio-table-editor.js          # 表格悬浮工具条与 Tab/行列操作
│           ├── folio-keyboard-ime.js          # 回车/换行边界规则、撤销拦截、图片粘贴/拖拽
│           └── editor-runtime.js              # 入口组装器：初始化 Shadow DOM、绑定模块与 folioBridge
└── Tests/
    └── FolioCoreTests/
        ├── HTMLRoundTripperTests.swift
        ├── OutlineExtractorTests.swift
        ├── StyleBlockManagerTests.swift
        └── HTMLFormatterTests.swift
```

### 3.2 关键技术难点与工程红线

#### 难点 1：无损 HTML 往返（`HTMLRoundTripper`）
**严禁**直接取 `document.documentElement.outerHTML` 覆盖原文件。必须采用**壳体保留 + 净体回写**机制：
1. **解析拆解**：将输入 HTML 拆分为结构化分段：
   - `isFragment: Bool`（若文件不含 `<html` 或 `<body`，标记为片段，编辑时自动包裹基础壳渲染，保存时只回写 `bodyInnerHTML`）
   - `preamble`（UTF-8 BOM、`<!DOCTYPE ...>`、前置注释）
   - `htmlOpenTag`（完整保留 `<html lang="zh-CN" class="dark">` 等属性）
   - `headSection`（完整保留 `<head>...</head>` 源码，仅当用户在 CSS Inspector 修改 `<style>` 时精准替换对应区间）
   - `bodyOpenTag`（完整保留 `<body class="..." data-theme="...">`）
   - `bodyInnerHTML`（实际可编辑内容）
   - `trailing`（`</body>` 后的尾部文本与 `</html>`）
2. **脚本安全冻结与还原**：
   - 进入 Visual 编辑态前，在 Swift 端用精确扫描器提取 `bodyInnerHTML` 中的所有 `<script ...>...</script>` 块，存入 `[String: String]` 字典，在渲染副本中替换为不可执行占位节点 `<template data-folio-script-id="s0"></template>`。
   - 同理，渲染视图中 `<head>` 内的 `<script>` 在 Visual 模式默认不执行（仅在 Preview 模式原样输出运行），防止页面初始化脚本（如 Mermaid/Highlight.js/Tabs）改写 DOM 后被误存回源文件。
   - 保存或切回 Source 时，把 `<template data-folio-script-id="s0"></template>` 无损还原为原始 `<script>` 字符串。
3. **DOM 零污染原则（Shadow DOM 隔离）**：
   - 前端脚本创建 `<div id="__folio_ui_root__"></div>` 并挂载在 **`document.documentElement` 之下（与 `<body>` 同级，绝不放进 `<body>`）**，所有悬浮工具栏、块手柄、斜杠菜单、表格条均渲染在其 Shadow DOM 内。
   - 导出 `body` 时：深拷贝 `document.body`，移除所有 `contenteditable`（仅移除编辑器添加的，保留用户原有属性可借助 `data-folio-had-ce` 标记）、`data-folio-*` 属性、选框 class；将 `<input type="checkbox">` 的 `.checked` 运行态同步回 HTML `checked` attribute；最后返回干净的 `clone.innerHTML`。

#### 难点 2：本地资源加载（`FolioURLSchemeHandler`）
不要依赖 `loadHTMLString(_:baseURL:)` 加载本地相对图片（WebKit 沙箱经常拦截 `file://` 子资源），也不要在用户目录创建临时 `.html` 文件：
- 在 `WKWebViewConfiguration` 注册自定义 scheme：`folio-doc`。
- 主文档固定加载 `folio-doc://document/index.html?rev=<递增版本号>`：
  - Visual 模式返回经 `HTMLRoundTripper.buildEditableHTML()` 构造的 HTML（`<head>` 注入 `<meta name="folio-mode" content="edit">` 且安全占位脚本）。
  - Preview 模式返回原始完整 HTML。
- 页面内所有相对路径请求（如 `<img src="./assets/a.png">`、`<link href="style.css">`）浏览器会自动请求 `folio-doc://document/assets/a.png`，由 `FolioURLSchemeHandler` 映射到当前文档所在目录（防路径穿越校验），根据扩展名返回正确 MIME Type 与文件二进制数据。
- 外部 `https://` 资源（CDN 字体/图标/样式）不受拦截，正常走网络加载。

#### 难点 3：Swift ↔ JS 通信协议（强类型 JSON）
所有通信统一走一个 messageHandler：`folioBridge`。

**JS → Swift（`window.webkit.messageHandlers.folioBridge.postMessage(payload)`）**：
```json
{ "type": "ready" }
{ "type": "contentChanged", "bodyHTML": "...", "wordCount": 1240, "isCheckpoint": false }
{ "type": "selectionChanged", "formats": ["bold", "code"], "inTable": true, "breadcrumb": ["body", "main", "p"], "linkHref": "https://..." }
{ "type": "outlineChanged", "items": [{ "id": "folio-h-1", "level": 2, "text": "核心结论" }] }
{ "type": "elementSelected", "tag": "p", "elementId": "", "classes": ["lead"], "inlineStyle": { "color": "#333", "textAlign": "left", "fontSize": "16px", "marginTop": "8px", "marginBottom": "8px" } }
{ "type": "requestImagePaste", "mimeType": "image/png", "base64Data": "...", "suggestedName": "paste.png" }
{ "type": "linkClicked", "href": "https://example.com", "isExternal": true }
```

**Swift → JS（`evaluateJavaScript("window.__folioAPI.<fn>(...)")`）**：
- `applyFormat(command, value)` — 粗体/斜体/代码/高亮/颜色/链接/清除格式
- `insertBlock(kind, payload)` — 插入标题/段落/列表/待办/Callout/代码块/表格/折叠块/分割线/图片
- `moveSelectedBlock(direction)` — `"up"` / `"down"`
- `duplicateSelectedBlock()` / `deleteSelectedBlock()` / `convertSelectedBlock(tag)`
- `tableAction(action)` — `"addRowAbove"` | `"addRowBelow"` | `"deleteRow"` | `"addColLeft"` | `"addColRight"` | `"deleteCol"` | `"toggleHeader"`
- `scrollToHeading(id)` — 平滑滚动并短暂高亮目标标题
- `updateSelectedElement(patch)` — 修改选中元素的 `id` / `classes` / `inlineStyle`
- `updateStyleBlocks(cssList)` — 热更新页面 `<style>` 标签内容
- `applyBodySnapshot(bodyHTML)` — 用于 Undo/Redo 或 Split 源码同步时整体替换 `body`（同时尝试恢复光标/滚动位置）
- `requestCleanBody()` -> 返回净化后的 `bodyHTML` 字符串（保存前强制同步调用一次，避免防抖丢失最后一次按键！）

#### 难点 4：统一 Undo / Redo 架构
- `contenteditable` 原生撤销栈在 JS 操作表格/斜杠命令/块重排时会彻底失效。
- **统一方案**：
  - 在 `HTMLDocument` 中维护当前 `currentBodyHTML` 与 `NSDocument.undoManager`。
  - 前端键盘拦截 `⌘Z` / `⇧⌘Z`（`e.preventDefault()`），交由 macOS 原生菜单 `Edit > Undo / Redo` 驱动。
  - JS 端打字输入采用 **350ms 防抖**发送 `contentChanged(isCheckpoint: false)`；块操作、表格操作、格式操作、失焦前立即发送 `contentChanged(isCheckpoint: true)`。
  - Swift 收到变更后，将 `(oldBody, newBody)` 注册到 `undoManager.registerUndo`，触发 Undo/Redo 时调用 `applyBodySnapshot` 同步刷新 Visual 与 Source 视图，并自动联动窗口脏状态小红点。

#### 难点 5：无 Xcode 环境下的 SwiftPM + `NSDocument` 避坑指南
1. **`Package.swift` 语言模式**：使用 `swift-tools-version: 6.0`，但在 target 的 `swiftSettings` 中显式设置 `.swiftLanguageMode(.v5)`，避免 Swift 6 严格并发检查在 `AppKit`/`WKNavigationDelegate` 回调上引发大量无意义的 `Sendable` 编译报错。
2. **自定义 `FolioDocumentController`**：
   - 在 `main.swift` 中**先**实例化 `let _ = FolioDocumentController()`（成为 `NSDocumentController.shared`），再设置 `NSApp.delegate` 并调用 `NSApp.run()`。
   - 覆写 `documentClass(forType:)`, `typeForContents(of:)`, `defaultType`（返回 `"public.html"`），使应用无论是直接 `swift run FolioApp` 还是打包为 `Folio.app` 都能正常新建、打开、保存 HTML 文档。
3. **资源加载**：
   - `FolioApp` target 中声明 `resources: [.process("Resources")]`，代码通过 `Bundle.module.url(forResource: "editor-runtime", withExtension: "js")` 读取。
   - **关键细节**：`scripts/build_app.sh` 打包 `.app` 时，必须把 `.build/release/Folio_FolioApp.bundle` 复制到 `Folio.app/Contents/Resources/`（同时在 `Bundle` 查找辅助函数里优先查 `Bundle.main.resourceURL?.appendingPathComponent("Folio_FolioApp.bundle")`，找不到再退回 `Bundle.module`，确保打包后和开发态都 100% 读得到 JS/CSS！）。

---

## 4. 视觉规范与前端交互细节

> **设计原则**：Chrome 退居幕后，让用户的 HTML 总结文档成为绝对视觉主角；所有原生面板与 Web 浮层保持统一的 **macOS Sequoia 质感**（克制的毛玻璃、清晰的 1px 细描边、浅色/暗黑双主题自适应），且任何交互增强都不得破坏原文档布局或污染 `<body>` DOM。

### 4.1 视觉 Design Tokens（浅色 / 暗黑双主题）

#### A. AppKit / SwiftUI 原生壳层规范
| 区域 | 材质与背景 | 尺寸与边线 | 字体与色彩 |
| :--- | :--- | :--- | :--- |
| **左侧边栏（大纲 / 文件）** | `NSVisualEffectView`（`.sidebar`，`.behindWindow`） | 宽 `180–320px`（默认 `220px`），右侧 `1px` `separatorColor` | 标题 `12pt Regular`，级别徽章 `10pt SF Mono Bold` `secondaryLabel`，当前章节行底色 `controlAccentColor.opacity(0.14)` + 圆角 `6px` |
| **右侧检查器（元素 / CSS）** | `NSVisualEffectView`（`.windowBackground` / `.underWindowBackground`） | 宽 `200–380px`（默认 `260px`），左侧 `1px` `separatorColor` | 分组标题 `11pt Semibold secondaryLabel`，属性标签 `11pt`，代码/类名 `11pt SF Mono` |
| **底部状态栏** | `windowBackgroundColor` | 固定高 `24px`，顶部 `1px` `separatorColor` | 面包屑与缩放 `11pt SF Mono`，字数统计 `11pt System`，统一 `secondaryLabelColor` |
| **外部文件变更横幅** | Light `rgba(255,159,10,0.14)` / Dark `rgba(255,159,10,0.20)` | 固定高 `36px`，底部 `1px` 半透明琥珀边线 | 左侧 `exclamationmark.triangle.fill`（琥珀色）+ `12pt Medium` 文案，右侧小号按钮 `[重新加载]`（主按钮）+ `[忽略]` |

#### B. 源码编辑器（`NSTextView`）语法高亮 Token
| Token 类型 | 浅色模式 (Light) | 暗黑模式 (Dark) | 样式 |
| :--- | :--- | :--- | :--- |
| 编辑区背景 / 行号栏背景 | `#FFFFFF` / `#F7F7F9` | `#1C1C1E` / `#242426` | 行号 `11pt SF Mono` `#8E8E93` |
| 当前行高亮 | `rgba(0, 122, 255, 0.06)` | `rgba(10, 132, 255, 0.12)` | 全宽背景 |
| HTML 标签名（`<div>`） | `#0550AE` | `#79C0FF` | `Medium` |
| HTML 属性名（`class`） | `#953800` | `#FFA657` | `Regular` |
| 属性值 / 字符串（`"card"`） | `#0A7A3E` | `#7EE787` | `Regular` |
| HTML / CSS / JS 注释 | `#6E7781` | `#8B949E` | `Italic` |
| CSS 属性名 / JS 关键字 | `#8250DF` | `#D2A8FF` | `Medium` |
| 数值 / 颜色值（`16px`, `#fff`） | `#0550AE` | `#79C0FF` | `Regular` |

#### C. Shadow DOM 悬浮 UI CSS Variables（`editor-overlay.css`）
在 `:host` 中定义以下变量，同时响应 `@media (prefers-color-scheme: dark)` 与宿主属性 `:host([data-folio-theme="dark"])` / `:host([data-folio-theme="light"])`（由 Swift 随系统外观同步写入，确保浮层始终与系统外观一致，不受原 HTML 背景干扰）：

| CSS 变量 | 浅色模式 (Light) | 暗黑模式 (Dark) | 用途 |
| :--- | :--- | :--- | :--- |
| `--folio-surface` | `rgba(252, 252, 253, 0.86)` | `rgba(36, 36, 39, 0.86)` | 划词条、斜杠菜单、表格条、链接浮层底色 |
| `--folio-blur` | `blur(20px) saturate(180%)` | `blur(20px) saturate(180%)` | `backdrop-filter` 毛玻璃参数 |
| `--folio-border` | `rgba(0, 0, 0, 0.10)` | `rgba(255, 255, 255, 0.14)` | 浮层 1px 外描边 |
| `--folio-highlight-edge` | `rgba(255, 255, 255, 0.70)` | `rgba(255, 255, 255, 0.08)` | `inset 0 0.5px 0` 顶部高光 |
| `--folio-shadow-bar` | `0 6px 20px rgba(0,0,0,0.12), 0 1px 3px rgba(0,0,0,0.08)` | `0 8px 24px rgba(0,0,0,0.42), 0 1px 3px rgba(0,0,0,0.28)` | 划词条 / 表格条阴影 |
| `--folio-shadow-menu` | `0 12px 32px rgba(0,0,0,0.16), 0 2px 6px rgba(0,0,0,0.08)` | `0 14px 36px rgba(0,0,0,0.52), 0 2px 8px rgba(0,0,0,0.32)` | 斜杠菜单 / 块菜单 / 链接弹层 |
| `--folio-fg` | `#1D1D1F` | `#F5F5F7` | 主文字与图标色 |
| `--folio-fg-secondary` | `#6E6E73` | `#A1A1A6` | 次级文案、分组标题 |
| `--folio-fg-muted` | `#AEAEB2` | `#636366` | 快捷键提示、空态提示 |
| `--folio-hover` | `rgba(0, 0, 0, 0.06)` | `rgba(255, 255, 255, 0.10)` | 按钮 / 菜单项悬停态 |
| `--folio-active-bg` | `rgba(0, 122, 255, 0.14)` | `rgba(10, 132, 255, 0.22)` | 选中态 / 格式激活态 |
| `--folio-accent` | `#007AFF` | `#0A84FF` | 强调色、激活图标、拖拽指示线 |
| `--folio-danger` | `#FF3B30` | `#FF453A` | 删除块、移除链接、危险操作 |
| `--folio-heading-flash` | `rgba(0, 122, 255, 0.16)` | `rgba(10, 132, 255, 0.24)` | 大纲跳转高亮脉冲层 |
| `--folio-radius-sm / md / lg` | `6px` / `9px` / `11px` | 同左 | 按钮 / 胶囊条 / 菜单圆角 |
| `--folio-font-ui` | `-apple-system, BlinkMacSystemFont, "SF Pro Text", "PingFang SC", sans-serif` | 同左 | 浮层 UI 字体 |
| `--folio-font-mono` | `"SF Mono", ui-monospace, Menlo, monospace` | 同左 | 快捷键与代码标识 |

- **字号阶梯**：`11px`（快捷键/分组标签/徽章）、`12px`（工具栏/表格条/状态提示）、`13px`（斜杠菜单与块菜单主文案）。

#### D. 精选文本色板与 `<mark>` 高亮色板
- **文字颜色（8 项，每项为 `20×20px` 圆形色点 + `1px` 细边）**：
  - 默认（移除 `color`）｜石墨 `#52525B`｜绯红 `#DC2626`｜暖橙 `#EA580C`｜琥珀 `#CA8A04`｜翠绿 `#16A34A`｜蔚蓝 `#2563EB`｜靛紫 `#9333EA`
- **荧光高亮 `<mark>`（7 项，采用半透明 RGBA 以同时兼容浅色/深色总结 HTML）**：
  - 清除高亮｜暖黄 `rgba(250, 204, 21, 0.35)`｜青绿 `rgba(74, 222, 128, 0.28)`｜晴蓝 `rgba(96, 165, 250, 0.28)`｜粉红 `rgba(244, 114, 182, 0.28)`｜浅紫 `rgba(192, 132, 252, 0.28)`｜浅灰 `rgba(148, 163, 184, 0.28)`

---

### 4.2 图标体系、组件交互态与空态设计

#### A. 图标体系统一约定
- **原生壳层（Toolbar / Sidebar / Inspector / Settings）**：100% 使用系统 **SF Symbols**（`.regular` 线宽）。
- **Shadow DOM 浮层内**：统一使用封装在 `folio-icons.js` 中的 **内联 16×16 线性 SVG**（`viewBox="0 0 16 16"`, `stroke="currentColor"`, `stroke-width="1.5"`, `stroke-linecap="round"`, `stroke-linejoin="round"`, `fill="none"`），零外部图标字体或 CDN 依赖。

#### B. 核心浮层组件规格与四态（default / hover / active / disabled）
1. **划词悬浮工具栏（Selection Toolbar）**
   - 尺寸：高 `34px`，内边距 `3px 4px`，圆角 `9px`，`backdrop-filter: var(--folio-blur)`。
   - 按钮：`26×26px`（圆角 `6px`），组间 `1px × 16px` 分隔线（`var(--folio-border)`）。
   - 布局顺序：`[B] [I] [U] [S] [</>] | [高亮▾] [字色▾] | [链接] | [清除格式]`。
   - 四态规范：
     - `default`：透明底 + `--folio-fg`
     - `hover`：`--folio-hover` 底色；悬停 `450ms` 弹出微型 Tooltip（如 `加粗 ⌘B`，`11px`）
     - `active`（当前选区已应用该格式）：`--folio-active-bg` 底色 + `--folio-accent` 图标色
     - `disabled`：`opacity: 0.38; pointer-events: none`
   - 鼠标按下按钮时必须调用 `e.preventDefault()`，防止 `WKWebView` 丢失正文文字选区。
2. **链接编辑浮层（Link Popover）**
   - 点击 `[链接]` 或按 `⌘K` 时，在原选区位置切换为紧凑单行弹层（宽 `304px`，高 `38px`，圆角 `9px`）：
     - 输入框（`flex: 1`，自动聚焦并全选原链接，placeholder：`粘贴或输入链接，回车确认`）
     - `[✓]` 确认按钮、`[↗]` 新窗口预览按钮（已有链接时显示）、`[✕]` 移除链接按钮（`--folio-danger`，已有链接时显示）
   - 协议补全规则：输入 `example.com` 且不以 `http://`、`https://`、`mailto:`、`#`、`/`、`./`、`../` 开头时自动补全 `https://`。
3. **块级悬停手柄（Block Handles）与块菜单**
   - 双按钮组合：`+`（`20×22px`，点击打开 `/` 命令菜单并在当前块下方插入）+ `⋮⋮`（`18×22px`，点击弹出块菜单，按住拖动重排块），间距 `2px`，默认透明度 `0.55`，悬停时升至 `1.0` 并显示 `--folio-hover`。
   - 块操作菜单（宽 `196px`，圆角 `11px`）：顶部横向快转行（`H1` `H2` `H3` `P` `❝` 五个小按钮），下方纵向列表：`上移块 ⌥↑`、`下移块 ⌥↓`、`复制块 ⌘D`、分隔线、`删除块 ⌘⌫`（`--folio-danger`）。
4. **`/` 斜杠命令菜单（Slash Menu）**
   - 宽 `248px`，最大高 `300px`（`overflow-y: auto`），圆角 `11px`，内边距 `4px`。
   - 分为 3 组（分组头 `11px --folio-fg-secondary`）：
     - **基础块**：标题 1 (`h1`)、标题 2 (`h2`)、标题 3 (`h3`)、正文段落 (`p`)、引用 (`quote`)、分割线 (`hr`)
     - **列表**：无序列表 (`ul`)、有序列表 (`ol`)、待办清单 (`todo`)
     - **总结组件**：提示框 Info (`callout`)、警示框 Warning (`warn`)、代码块 (`code`)、表格 3×3 (`table`)、折叠块 (`details`)、插入图片 (`image`)
   - 每项高 `34px`，左侧 `24×24px` 淡底圆角图标框 + 主标题 `13px` + 右侧英文关键字 `11px --folio-fg-muted`；键盘 `↑`/`↓` 切换高亮项（`--folio-active-bg`）并 `scrollIntoView({ block: 'nearest' })`，`Enter` 执行，`Esc` 或删除 `/` 关闭。
5. **表格悬浮工具条（Table Bar）**
   - 锚定在当前激活 `<table>` 左上方 `6px` 处，高 `30px`，圆角 `8px`。
   - 按钮组：`[+上行] [+下行] [删行] | [+左列] [+右列] [删列] | [切换表头]`；当表格仅剩 1 行或 1 列时对应删除按钮进入 `disabled` 态。

#### C. 全场景空态与边界态规范
| 场景 | 界面表现规范 |
| :--- | :--- |
| **空文档（正文无内容）** | 在 Shadow DOM 中渲染一层 `pointer-events: none` 的占位文案（**严禁写入 `<body>`**）：`输入正文，或键入 / 插入标题、表格与提示框…`（`--folio-fg-muted`） |
| **左侧大纲为空** | 居中显示 SF Symbol `list.bullet.indent`（24pt，`tertiaryLabel`）+「暂无标题」+ 副文案「添加 H1–H4 标题后自动生成目录」 |
| **左侧未打开文件夹** | 居中显示 `folder` 图标 +「未打开文件夹」+ 小号按钮「打开文件夹…」（`⇧⌘O`） |
| **文件夹搜索无结果** | 居中显示「未找到匹配的 HTML 文件」+「清除搜索」链接按钮 |
| **右侧检查器未选中元素** | 显示居中占位引导「点击编辑区任意元素以查看或修改属性」 |
| **右侧 CSS Tab 无 `<style>`** | 显示「当前文档没有 `<style>` 样式块」+「+ 新建 `<style>`」按钮（点击后自动在 `<head>` 末尾插入空 `<style>` 块进入编辑） |
| **`/` 斜杠搜索无匹配** | 菜单内单行居中显示「无匹配命令」（高 `44px`，`--folio-fg-muted`），按 `Esc` 关闭并保留原文 |
| **图片粘贴/保存失败** | 编辑区顶部居中弹出毛玻璃 Toast（红点图标 + 简短错误文案），`2.5s` 自动淡出 |

---

### 4.3 复杂 HTML 的编辑边界规则

为保证在任意 AI 生成或手写的复杂总结 HTML（含 Flex/Grid 卡片、嵌套 `<section>`、自定义容器）中都能稳定编辑，严格遵循以下边界约定：

1. **可操作块（Editable Block）识别算法**
   - 语义块集合：`H1`–`H6`, `P`, `UL`, `OL`, `BLOCKQUOTE`, `PRE`, `TABLE`, `DETAILS`, `HR`, `FIGURE`。
   - 遇到布局容器（`MAIN`, `ARTICLE`, `SECTION`, `DIV`）时：
     - 若其子元素包含多个语义块或嵌套布局容器，继续向下命中鼠标所在的最小语义块；
     - 仅当某容器为“叶子卡片”（不含上述语义块，或匹配卡片类如 `callout` / `card` / `alert` / `note` 且直接子块 ≤ 3 个）时，允许将其作为整体块选中与拖拽。
   - **硬保护**：绝对禁止将 `BODY` 或 `document.body` 唯一的顶级包装容器（如 `<div class="container">` / `<main>`）识别为可删除/可拖拽块。
2. **块手柄防遮挡与贴边翻转（适配全宽 / Flex / Grid）**
   - 所有手柄使用 `position: fixed` 在 Shadow DOM 中依据 `block.getBoundingClientRect()` 实时定位（随 `scroll` 与 `ResizeObserver` 更新）。
   - **默认外置**：`left = rect.left - 44px`，`top = rect.top + min(4px, (rect.height - 22) / 2)`。
   - **贴边自动内移**：当 `rect.left < 48px`（如窄窗口、全宽容器或 Grid 最左列卡片）时，切换为**块左上角上方胶囊模式**：`left = max(6px, rect.left + 4px)`，`top = max(6px, rect.top - 26px)`，保证手柄永远可见且绝不遮挡正文首字。
   - **悬停桥接防闪烁**：鼠标离开块移向左侧手柄时，维持 **`180ms`** 隐藏延迟；进入手柄本身时取消隐藏计时器。
3. **回车（`Enter`）与换行（`Shift+Enter`）统一规则**
   | 当前光标所在元素 | `Enter` 行为 | `Shift+Enter` / 特殊快捷键 |
   | :--- | :--- | :--- |
   | 普通段落 `<p>` | 拆分为新 `<p>`（不继承临时高亮类） | `Shift+Enter` 插入 `<br>` |
   | 标题 `<h1>`–`<h6>` | 光标在行尾：下方新建 `<p>`；在行中：拆分为同级标题 | `Shift+Enter` 标题内换行 `<br>` |
   | 列表项 `<li>` | 非空项：新建同级 `<li>`（待办列表自动带未勾选 checkbox）；**空项**：退出列表转为下方 `<p>` | `Tab` / `⇧Tab` 缩进/反缩进子列表（可选增强） |
   | 代码块 `<pre><code>` | 仅插入纯文本 `\n`（禁止生成 `<div>`/`<p>`） | `Tab` 插入 2 空格；`⌘+Enter` 跳出并在下方新建 `<p>` |
   | 表格 `<td>` / `<th>` | 单元格内插入 `<br>` 换行 | `Tab` / `⇧Tab` 切格，尾行末格按 `Tab` 自动追加新 `<tr>` |
   | 折叠块 `<summary>` | 展开 `<details>` 并将光标移入首个正文子段落（不拆分 `<summary>`） | — |
   | `<blockquote>` / Callout | 末尾连续两次空行 `Enter` 自动跳出容器，在下方新建 `<p>` | — |
4. **块级拖拽与指示线规范**
   - 仅从 `⋮⋮` 手柄发起拖拽；拖拽期间原块通过 Shadow DOM 半透明蒙版（`rgba(128,128,128,0.18)` + 虚线框）标示原位，不改写原块 `style`。
   - Shadow DOM 渲染一条随指针吸附到最近合法兄弟块顶部/底部的 **2px `--folio-accent` 横线**（左端带 `6px` 实心圆点）。
   - 严禁将父节点拖入其自身后代；松手后执行 `insertBefore` 并立即发送 `contentChanged(isCheckpoint: true)`。
5. **快照回写的光标与滚动恢复（`applyBodySnapshot`）**
   - 替换 `document.body.innerHTML` 前记录：`(1) window.scrollY`；`(2) 选区起止路径`（从 `document.body` 向下记录 `childNodes` 索引数组 `[i0, i1, ...]` 与文本 `charOffset`）。
   - 替换完成后先执行 `window.scrollTo(0, savedScrollY)`，再沿索引路径尝试恢复 `Selection`；若节点结构已改变则安全回退到最近有效祖先块末尾，绝不抛出未捕获异常。
6. **插入组件的轻量内联样式兜底**
   - 通过 `/` 插入 Callout、待办清单、代码块、表格时，使用标准语义标签并附带**简洁克制、支持明暗兼容的半透明内联兜底样式**（例如 Callout 使用 `border-left: 3px solid #2563eb; background: rgba(37,99,235,0.08); padding: 12px 14px; border-radius: 6px;`），确保在任何第三方总结 HTML 中插入后立即可读美观，且绝不向原 `<head>` 强行写入陌生全局 CSS。

---

### 4.4 前端代码模块化拆分约定（零打包器、兼容 SwiftPM `.process("Resources")`）

为避免单文件膨胀失控，同时严格遵守“零 npm / 零构建工具”的 SwiftPM 约束，将前端脚本按职责拆分为 **8 个平铺在 `Sources/FolioApp/Resources/` 下的独立文件**（平铺命名可直接被当前 `Package.swift` 的 `.process("Resources")` 读取，无子目录扁平化冲突）：

| 加载顺序 | 文件名 | 职责范围（单文件建议 ≤ 250 行） |
| :---: | :--- | :--- |
| 1 | `folio-icons.js` | 定义 `window.__folioInternal.ICONS`（统一 16×16 线性 SVG 常量） |
| 2 | `folio-dom-utils.js` | 可编辑块判定、选区路径序列化/恢复、`isComposing` IME 状态锁、`getCleanBodyHTML()` 净化逻辑、字数与面包屑计算 |
| 3 | `folio-selection-bar.js` | 划词悬浮工具栏渲染、格式激活态同步、文字色/高亮色板、链接编辑 Popover |
| 4 | `folio-block-handles.js` | `+`/`⋮⋮` 手柄定位（含贴边翻转与 180ms 桥接）、块操作菜单、块拖拽与 2px 蓝线指示器 |
| 5 | `folio-slash-menu.js` | `/` 触发与查询解析、中英/拼音关键词过滤、键盘上下导航与各类总结组件模板插入 |
| 6 | `folio-table-editor.js` | 表格悬浮条定位、行列增删、表头切换、`Tab`/`⇧Tab` 单元格导航 |
| 7 | `folio-keyboard-ime.js` | `compositionstart`/`compositionend` 保护、4.3 节回车/换行边界处理、`⌘Z`/`⇧⌘Z` 拦截、图片粘贴/拖拽读取转 Base64 |
| 8 | `editor-runtime.js` | 入口初始化：挂载 `#__folio_ui_root__` Shadow DOM、注入 `editor-overlay.css`、初始化各模块、注册 `window.__folioAPI` 与 `folioBridge` 通信 |

- **Swift 侧注入方式**：`WebEditorViewController` 按上表顺序从资源 Bundle 读取 8 个 JS 文件并拼接为一个 `WKUserScript`（`.atDocumentEnd`），同时将 `editor-overlay.css` 字符串通过安全 JSON 字面量注入为 `window.__FOLIO_OVERLAY_CSS__` 供 `editor-runtime.js` 写入 Shadow DOM `<style>`。
- **全局命名约定**：内部共享状态统一挂载在 `window.__folioInternal`（不可枚举），对外仅暴露 `window.__folioAPI` 给 Swift 调用，避免与原总结 HTML 里的全局变量冲突。

---

### 4.5 动效、定位翻转与防抖时序总表

| 交互行为 | 参数 / 规则 |
| :--- | :--- |
| **浮层出现动画** | `130ms cubic-bezier(0.2, 0.8, 0.2, 1)`，`opacity: 0 → 1`，`translateY(4px) scale(0.98) → none` |
| **浮层消失动画** | `90ms ease-out`，`opacity: 1 → 0` |
| **减弱动态效果** | `@media (prefers-reduced-motion: reduce)` 关闭位移与缩放，仅即时显隐 |
| **划词条边缘翻转** | 默认选区上方 `8px` 居中；若 `rect.top < 52px` 翻转至选区下方 `8px`；水平钳制在 `[8px, vw - w - 8px]` |
| **斜杠菜单边缘翻转** | 默认光标下方 `6px`；若下方可用高度 `< 220px` 且上方空间更大，向上翻转展开 |
| **大纲跳转高亮脉冲** | `scrollIntoView({ behavior: 'smooth', block: 'center' })` + Shadow DOM 叠加 `--folio-heading-flash` 覆盖层（淡入 `150ms` → 停留 `550ms` → 淡出 `400ms` 后移除，零 DOM 污染） |
| **滚动/缩放合帧** | `scroll` / `resize` 使用 `requestAnimationFrame` 合帧刷新手柄与表格条位置；滚动开始时自动收起划词条与块菜单 |
| **防抖 / 延迟常量** | 正文输入上报 `350ms`｜Split 双向同步 `300ms`｜CSS 检查器热更新 `250ms`｜块手柄桥接隐藏 `180ms`｜按钮 Tooltip `450ms` |

---

## 5. 分阶段开发计划（供 3.8 Flash 逐步执行）

> **执行原则**：每完成一个 Phase，必须先运行该阶段的验收命令并确认全部通过，再进入下一个 Phase。禁止跳过测试直接堆砌后续功能。

### Phase 1：工程初始化与无损核心库（`FolioCore`）
**目标**：建立 SwiftPM 项目结构，完成所有不依赖 UI 的 HTML 处理核心逻辑与完备单元测试。

**具体任务**：
1. 创建 `Package.swift`（macOS 14+，`.swiftLanguageMode(.v5)`，定义 `FolioCore` library、`FolioApp` executable、`FolioCoreTests` testTarget）。
2. 实现 `HTMLDocumentModel` 与 `HTMLRoundTripper`：
   - 完整文档拆解与无损重组（保留 `DOCTYPE`、BOM、`<html ...>`、`<head>`、`<body ...>`、注释）。
   - HTML 片段模式支持（无 `<html>`/`<body>` 时自动标记 `isFragment = true`，重组时只输出片段）。
   - `<script>` 占位冻结（`<template data-folio-script-id="...">`）与无损还原。
   - 编辑器属性净化（去除 `data-folio-*`、`contenteditable` 临时标记等）。
3. 实现 `OutlineExtractor`（从 HTML 提取 `h1`–`h4` 层级、纯文本标题与索引/ID）。
4. 实现 `StyleBlockManager`（提取 `<head>` 中所有 `<style>` 文本，并支持精准替换回写）。
5. 实现 `HTMLFormatter`（轻量缩进美化，严禁改动 `<pre>`、`<code>`、`<style>`、`<script>`、`<textarea>` 内部空白）。
6. 实现 `SummaryTemplates`（3 套内置高质量中文总结 HTML 模板，支持浅色/暗黑 `prefers-color-scheme`）与 `AppPreferences`。
7. 创建真实复杂测试样例 `Fixtures/sample-summary.html`（含自定义 CSS 变量、卡片、表格、代码块、`<details>`、待办列表、内联 `<script>`）。
8. 在 `Tests/FolioCoreTests/` 编写覆盖上述 4 大核心模块的单元测试（包括“解析→编辑态构建→回写→与原文逐字节对比一致”的回归测试）。

**验收标准**：
```bash
swift test
```
所有测试用例 100% 通过，无警告或错误。

---

### Phase 2：macOS 原生文档壳与三栏窗口架构
**目标**：搭建可运行的原生 macOS App，支持多窗口/标签页、打开/新建/保存 HTML 文件、三栏布局与原生工具栏/菜单栏。

**具体任务**：
1. 编写 `main.swift`、`AppDelegate.swift`、`FolioDocumentController.swift`：
   - 配置完整 macOS 主菜单栏（Folio / 文件 / 编辑 / 格式 / 插入 / 视图 / 窗口 / 帮助）与标准快捷键。
   - 菜单支持新建空白、从模板新建、打开文件（`⌘O`）、打开文件夹（`⇧⌘O`）、最近打开、保存（`⌘S`）、另存为（`⇧⌘S`）、关闭（`⌘W`）。
2. 实现 `HTMLDocument` (`NSDocument`)：
   - 读取 UTF-8（及常见编码回退）HTML 文件到 `HTMLDocumentModel`。
   - 写盘前统一汇合当前编辑区最新内容并经 `HTMLRoundTripper` 组装。
   - 集成原生 `undoManager`，记录脏状态（窗口红点、关闭确认弹窗、标题栏代理图标）。
3. 实现 `MainWindowController` 与 `WorkspaceSplitViewController`：
   - 顶部 `NSToolbar`（全尺寸标题栏风格，SF Symbols 图标）：侧边栏开关、视图模式分段控件（Visual / Split / Source）、Preview 预览开关、格式快捷入口、检查器开关。
   - 左侧栏占位（接入 SwiftUI `SidebarView` 框架）、中间主编辑容器、右侧检查器占位（`InspectorView` 框架）、底部 `StatusBarView`。

**验收标准**：
```bash
swift build && swift test
```
编译通过；运行 `swift run FolioApp` 后可正常弹出原生窗口、新建模板文档、保存至磁盘并重新打开，窗口关闭时未保存变更会触发原生保存提示。

---

### Phase 3：`WKWebView` 编辑引擎、自定义 Scheme 与无损往返闭环
**目标**：打通 Visual 模式所见即所得文字编辑、本地资源加载、统一撤销栈和 Preview 只读模式。

**具体任务**：
1. 实现 `FolioURLSchemeHandler`（处理 `folio-doc://document/...`，主文档返回可编辑 HTML 或预览 HTML，相对路径映射到本地目录文件并设置正确 MIME Type，防止 `..` 路径穿越）。
2. 实现 `BridgeMessages.swift` 与 `WebEditorViewController.swift`：
   - 注册 `folioBridge` 脚本消息处理器与 `WKUserScript`（从 `Bundle` 加载 `editor-runtime.js`）。
   - 实现 `evaluateJavaScript` 封装，保存前强制调用 `requestCleanBody()` 确保零内容丢失。
   - 支持缩放（`⌘+` / `⌘-` / `⌘0`）、页内查找（`⌘F`）及外链点击用系统默认浏览器打开（`NSWorkspace.shared.open`）。
3. 按第 4.4 节模块化约定实现前端基础引擎（`editor-overlay.css`、`folio-dom-utils.js`、`folio-keyboard-ime.js`、`editor-runtime.js`）：
   - 在 `document.documentElement` 下创建 `#__folio_ui_root__` Shadow DOM 容器（绝对不进入 `<body>`）并注入第 4.1 节 Design Tokens。
   - 为 `<body>` 启用流畅的就地文字编辑，按第 4.3 节处理回车/换行边界，监听 `input` / `compositionend`（兼容中文输入法 IME，**严禁在中文拼音组字期间触发内容回写或 DOM 替换！**）。
   - 实现 `getCleanBodyHTML()` 净化序列化（剥离一切编辑器属性、同步 checkbox `checked` 状态）与带光标/滚动恢复的 `applyBodySnapshot()`。
   - 拦截 `⌘Z`/`⇧⌘Z`，转交 Swift 原生 `undoManager` 驱动。
   - 实现空文档占位提示、字数统计与面包屑路径上报，实时更新底部状态栏。
4. 接通 Preview 模式（`⇧⌘P`）：切换为只读并允许页面原始 `<script>` 正常运行。

**验收标准**：
- 打开 `Fixtures/sample-summary.html`，修改一段中文（测试中文输入法不跳光标）与一个标题，按 `⌘S` 保存；
- 用 `diff` 对比修改前后文件：除修改的那两处文本外，`<head>`、`<style>`、`<script>`、自定义 class 全部零变动，且文件中不包含任何 `contenteditable`、`__folio_ui_root__` 或 `data-folio-` 字符串；
- 连续执行 `⌘Z` / `⇧⌘Z` 撤销重做正常。

---

### Phase 4：面向总结文档的富交互编辑能力
**目标**：将编辑器从“能改字”升级为“写/改总结比 Notion/Typora 更顺手”。

**具体任务**（严格按照第 4 节的视觉 Token、SVG 图标规范、交互态、边界规则与模块化文件拆分落地）：
1. **图标表与划词悬浮工具栏（`folio-icons.js` + `folio-selection-bar.js`）**：
   - 监听 `selectionchange` / `mouseup` / `keyup`，选区非空时按第 4.5 节边缘翻转规则定位在选区上方，应用毛玻璃 Token 与四态样式。
   - 支持加粗、斜体、下划线、删除线、行内代码 `<code>`、高亮 `<mark>`（7 项半透明色板）、文字色（8 项色板）、链接编辑 Popover（`⌘K`，含协议补全与移除链接）、清除格式。
   - 与 macOS 菜单栏 `Format` 快捷键（`⌘B`/`⌘I`/`⌘U`/`⌘K` 等）全部联动。
2. **块级手柄与 `/` 斜杠命令菜单（`folio-block-handles.js` + `folio-slash-menu.js`）**：
   - 按第 4.3 节“可操作块识别算法”与“贴边防遮挡策略”，在 Shadow DOM 中渲染 `+` 与 `⋮⋮` 悬浮手柄（含 `180ms` 悬停桥接防闪烁）。
   - 点击 `+` 或输入 `/` 弹出分组斜杠命令浮层（含无结果空态），支持方向键/回车/Esc 与中英/拼音过滤，插入带轻量内联样式兜底的 H1/H2/H3、正文、无序/有序/待办列表、Callout（Info/Warn）、代码块、表格（3×3）、折叠块 `<details>`、分割线、图片。
   - 块级菜单 & 快捷键：上移块（`⌥↑`）、下移块（`⌥↓`）、复制块（`⌘D`）、删除块、快转块类型、手柄拖拽排序（带 2px 蓝色指示线与圆点）。
3. **表格就地编辑（`folio-table-editor.js`）**：
   - 单元格 `Tab` / `⇧Tab` 切换，尾格 `Tab` 自动加行。
   - 光标在表格内时在表格左上方 `6px` 显示 Shadow DOM 表格工具条（增删行列、切表头，末行/末列自动禁用删除）。
4. **图片粘贴与拖拽（`folio-keyboard-ime.js` + Swift 桥接）**：
   - 监听 `paste` 与 `drop` 事件，读取图片二进制转 Base64 发往 Swift `requestImagePaste`；失败时弹出顶部 Toast 提示。
   - Swift 根据 `AppPreferences.imageInsertMode` 决定直接内嵌 Base64 或写入同级 `assets/` 目录并返回相对路径，JS 在光标处插入 `<img src="...">`。

**验收标准**：
- 划词加粗/高亮/加链接正常，悬浮条样式不受原 HTML 的全局 CSS（如 `* { margin: 0 }` 或 Tailwind reset）破坏；
- 输入 `/` 可插入 Callout、表格、待办清单、`<details>` 并可交互；
- 粘贴截图成功显示，保存后重新打开图片完整显示。

---

### Phase 5：原生源码编辑器、分屏双向联动与右侧检查器
**目标**：补齐专业 HTML 掌控力——既能点选微调，也能直接精细改源码与 CSS。

**具体任务**：
1. 实现原生 `SourceEditorViewController`：
   - 基于 `NSScrollView` + `NSTextView`（等宽字体 `SF Mono`、禁用智能引号/智能破折号防止破坏 HTML 属性！）。
   - 实现 `LineNumberRulerView` 行号显示。
   - 实现 `HTMLSyntaxHighlighter`（高亮标签名、属性名、属性值、注释、`<style>` CSS 与 `<script>` 基础词法，适配系统浅色/暗黑模式）。
   - 开启原生查找替换栏（`usesFindBar = true`），提供「格式化 HTML」按钮（调用 `FolioCore.HTMLFormatter`）。
2. 实现 **Split 模式双向联动**：
   - 在主区域通过嵌套 `NSSplitView` 并排展示 Source 与 Visual。
   - 用 `syncOrigin` 标志位防止死循环：Visual 修改 300ms 防抖同步源码；源码修改 300ms 防抖刷新 Visual 视图（保留滚动位置）。
3. 实现右侧 **Inspector（`InspectorView.swift`）**：
   - **元素 Tab**：接收 `elementSelected` 消息，可视化展示/编辑选中元素的 Tag、ID、Class 标签芯片（增删）、文字色/背景色/对齐/字号/上下间距，改动实时调用 `updateSelectedElement`。
   - **CSS Tab**：通过 `StyleBlockManager` 列出文档内 `<style>` 区块，使用等宽文本编辑器修改，防抖 250ms 实时热更新 `WKWebView` 样式并写回模型。

**验收标准**：
- Split 模式下在左侧改 CSS 或文本，右侧 0.5 秒内实时刷新；在右侧改文字，左侧源码同步更新且无光标乱跳/死循环；
- 在右侧 CSS 检查器修改主题色，页面立刻变化，保存后 `<head><style>` 已准确更新。

---

### Phase 6：左侧大纲/文件树与原生 macOS 细节打磨
**目标**：完善日常多篇总结文档管理体验与 macOS 原生品质细节。

**具体任务**：
1. **左侧栏大纲（Outline Tab）**：
   - 实时展示当前文档 `H1`–`H4` 缩进树，支持点击平滑滚动到对应章节；滚动文档时高亮当前所在章节。
2. **左侧栏文件夹浏览器（Files Tab）**：
   - 支持「打开文件夹（`⇧⌘O`）」，递归扫描并仅展示包含 `.html`/`.htm` 的目录树，顶部提供文件名即时搜索过滤；点击文件直接切换或在新标签打开。
3. **外部文件变更监听（`FileWatcher`）**：
   - 监听当前打开文件的磁盘修改/原子替换事件（注意过滤自身保存触发的事件）；外部变更时在编辑区顶部弹出原生风格提示条「文件已在外部更改 · [重新加载] [忽略]」。
4. **打印与导出 PDF**：
   - 实现 `⌘P` 打印（`WKWebView.printOperation`）与 `File > 导出为 PDF...`（`WKWebView.createPDF`，自动以 Preview 干净态渲染导出，不含任何编辑 UI）。
5. **设置窗口（`⌘,`）**：
   - 图片插入策略（Base64 内嵌 / 保存到 `assets/`）、源码字号、默认打开模式、编辑区自动换行、保存前是否自动备份 `.bak`（默认关）。

**验收标准**：
- 打开含多个 HTML 的目录，切换流畅；点击大纲准确跳转；
- 在终端用 `echo` 修改已打开的 HTML 文件，应用立即弹出外部变更横幅；
- 导出的 PDF 排版清晰且无编辑手柄残留。

---

### Phase 7：`.app` 打包脚本与全量回归验收
**目标**：生成可双击运行、可拖入 `/Applications`、可设为 `.html`「打开方式」的原生 `Folio.app`。

**具体任务**：
1. 编写 `scripts/build_app.sh`：
   - 支持 `./scripts/build_app.sh [debug|release]`（默认 `release`）。
   - 执行 `swift build -c <config>`。
   - 构建标准结构 `dist/Folio.app/Contents/{MacOS/Folio, Resources/, Info.plist, PkgInfo}`。
   - 拷贝 SwiftPM 资源包（`Folio_FolioApp.bundle`）至 `Contents/Resources/`。
   - 生成规范 `Info.plist`：含 `CFBundleIdentifier` (`com.folio.htmleditor`)、`CFBundleDocumentTypes`（注册 `public.html` 关联 `.html`/`.htm`，`CFBundleTypeRole = Editor`）、`LSMinimumSystemVersion = 14.0`、`NSHighResolutionCapable = true`。
   - 用内置脚本生成简洁现代的 macOS 圆角应用图标 `AppIcon.icns`（通过 Swift CoreGraphics 生成 PNG + 系统 `iconutil` 打包，无需外部素材）。
   - 执行本地 ad-hoc 签名：`codesign --force --deep --sign - dist/Folio.app`。
2. 编写简洁 `README.md`（构建命令、快捷键速查表、功能说明）。
3. 执行全量自动化测试 + 打包验收。

**最终验收清单**：
- [ ] `swift test` 全部通过
- [ ] `./scripts/build_app.sh release` 无报错生成 `dist/Folio.app`
- [ ] `codesign --verify --deep --strict dist/Folio.app` 验证通过
- [ ] 双击或 `open dist/Folio.app --args Fixtures/sample-summary.html` 正常启动并渲染完整样式
- [ ] 编辑文本、插入块、改表格、贴图片、改 CSS、保存、撤销重做、导出 PDF 全流程无崩溃且源码无残留污染

---

## 6. 给执行模型（3.8 Flash）的关键注意事项

1. **绝不使用 Xcode 工具**：不要生成 `.xcodeproj`，不要调用 `xcodebuild` 或 `actool`。
2. **保护中文输入法（IME）**：在 `editor-runtime.js` 中必须维护 `isComposing` 状态（`compositionstart` / `compositionend`），在拼音输入过程中绝不向 Swift 发送 snapshot 或重置 `innerHTML`。
3. **严防 `NSTextView` 智能替换**：源码编辑器必须显式关闭 `isAutomaticQuoteSubstitutionEnabled`、`isAutomaticDashSubstitutionEnabled`、`isAutomaticTextReplacementEnabled`、`isAutomaticSpellingCorrectionEnabled`，否则输入 HTML 引号 `"` 会被自动改成中文弯引号导致标签损坏。
4. **严防 DOM 污染**：编辑器的所有浮层元素全部放进 `document.documentElement` 下的 Shadow DOM，**永远不要向 `<body>` 注入工具栏或手柄节点**。
5. **保持代码模块化与编译干净**：每个 Phase 结束后先跑 `swift test && swift build`，发现任何编译错误立刻修干净再继续下一步。
