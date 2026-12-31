[English](README.md) | [简体中文](README.zh-CN.md)

<div align="center">

# Folio

**原生 macOS 与轻量级 Windows HTML 阅读与无损编辑工具**
<br />
<sub>Read HTML like a browser, edit content like Word, inspect/style like a design tool, and edit code like a native IDE.</sub>

<br /><br />

[![macOS 14+](https://img.shields.io/badge/macOS-14.0%2B-000000?logo=apple&logoColor=white)](#)
[![Windows 10/11](https://img.shields.io/badge/Windows-10%2F11%20x64-0078D4?logo=windows&logoColor=white)](#)
[![Swift 6](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white)](#)
[![Tauri 2](https://img.shields.io/badge/Tauri-2.0-FFC131?logo=tauri&logoColor=black)](windows)
[![Tests](https://img.shields.io/badge/Tests-134%20macOS%20%7C%20169%20Win-brightgreen)](Tests)
[![MIT License](https://img.shields.io/badge/License-MIT-blue)](LICENSE)

<br />

[**下载 v1.2.0**](https://github.com/kaii9/folio-html-editor/releases/tag/v1.2.0) &nbsp;•&nbsp;
[核心特性](#核心特性) &nbsp;•&nbsp;
[界面预览](#界面预览) &nbsp;•&nbsp;
[快捷键速查](#快捷键速查表) &nbsp;•&nbsp;
[下载与安装](#下载与安装)

<br /><br />

<img src="docs/screenshots/split-mode.png" alt="Folio 分屏模式界面" width="920" />

<br />

*分屏协同模式：左侧大纲与批注笔记、中间语法高亮 HTML 源码、右侧实时排版预览，支持双向毫秒级元素穿透定位。*

</div>

---

## 概述

HTML 是数字世界中最通用、生命力最持久的文档格式。然而，传统工具要么将其当作纯代码（丢失富文本排版与交互），要么使用破坏性的富文本清洗器——在保存时强行格式化、抹去自定义样式、破坏脚本交互并留下大量垃圾标签。

**Folio** 为 **macOS**（Swift 6 + AppKit + SwiftUI + WebKit）与 **Windows**（Tauri v2 + Rust + WebView2 + React + CodeMirror 6）双端原生打造，共享同一套无损核心架构与安全 Shadow DOM 编辑引擎，完美填补了这一空白：
- **浏览器级流畅阅读**：原生支持现代 HTML/CSS 特性，零排版形变、响应式排版自适应、极致平滑的阅读滚动体验。
- **就地可视化无损编辑**：双击正文任意位置即可直接编辑文字、微调标题、修改表格、调整排版与处理图片，同时完整保留原有的 `<head>`、样式表与交互脚本。
- **高性能代码编辑器**：随时一键切换或分屏查看纯净 HTML 源码，具备语法高亮、$O(\log N)$ 行号定位（macOS 采用 TextKit 1，Windows 采用 CodeMirror 6），以及毫秒级预览/源码双向精准定位。
- **严格 DOM 隔离与安全沙箱**：所有编辑浮层挂载于独立 Shadow DOM；macOS 原生通信桥运行在专属私有 `WKContentWorld`，Windows 运行在独立隔离的子 WebView2（`folio-doc://` + CSP）；陌生外链脚本与外发联网追踪默认隔离拦截。
- **跟随系统的中英双语界面**：默认跟随操作系统语言（macOS 读取 `Locale.preferredLanguages`，Windows 读取 `GetUserDefaultUILanguage`），支持在设置中即时切换英文与简体中文全界面。

---

## 界面预览

<table align="center">
  <tr>
    <td width="50%" align="center">
      <a href="docs/screenshots/split-mode.png"><img src="docs/screenshots/split-mode.png" alt="分屏模式" width="100%" /></a>
      <br />
      <b>分屏协同模式 (Split Mode)</b>
      <br />
      <sub>源码与实时渲染双栏联动，配备行号标尺与语法高亮，支持 ⌘+点击 毫秒级双向元素穿透定位。</sub>
    </td>
    <td width="50%" align="center">
      <a href="docs/screenshots/read-mode.png"><img src="docs/screenshots/read-mode.png" alt="阅读模式" width="100%" /></a>
      <br />
      <b>纯净阅读模式 (Read Mode)</b>
      <br />
      <sub>纯净沉浸式阅读排版，实时同步滚动进度的树状层级大纲，支持多色正文高亮与侧边栏批注。</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <a href="docs/screenshots/edit-mode.png"><img src="docs/screenshots/edit-mode.png" alt="可视化编辑模式" width="100%" /></a>
      <br />
      <b>可视化编辑模式 (Visual Edit Mode)</b>
      <br />
      <sub>双击正文就地编辑，划词悬浮排版工具栏与「/」斜杠插入菜单，全隔离 Shadow DOM 零污染画布。</sub>
    </td>
    <td width="50%" align="center">
      <a href="docs/screenshots/security-sandbox.png"><img src="docs/screenshots/security-sandbox.png" alt="安全沙箱隔离" width="100%" /></a>
      <br />
      <b>安全沙箱隔离 (Security Sandbox)</b>
      <br />
      <sub>陌生 HTML 静态风险审查与优先隔离加载，拦截外链脚本与外发联网追踪，提供明细列表与三档可记忆安全策略。</sub>
    </td>
  </tr>
</table>

---

## 核心特性

### 1. Lossless Round-Trip Editing（无损编辑与交互保留）
- **完整保留外壳结构**：完整保留原文档的 `<!DOCTYPE>`、`<head>`、`<meta>`、`<style>`、`<script>`、注释与缩进风格，绝不粗暴覆写或破坏原始 DOM 骨架。
- **零 DOM 污染残留**：划词格式栏、`/` 斜杠命令菜单、块级拖拽手柄、表格浮动控制器等所有编辑辅助 UI，全部隔离在独立的 Shadow DOM（`#__folio_ui_root__`）内部。文档保存时零脏属性、零临时 ID、零残留无用标签。
- **交互逻辑原生保留**：原文档自带的目录跳转、表格排序/筛选、搜索框、折叠块（`<details>`）等前端交互在编辑态下依然可以正常点击使用。系统自动抓取页面非正文导航与顶栏快照，确保保存时交互元素 100% 完整复原。

### 2. Click-to-Edit Visual Workspace（所见即所得排版与图片编辑）
- **双击就地进入编辑**：在阅读模式下，双击任意正文段落或标题，光标立即定位在点击处并直接激活可视化编辑，保持原有滚动视口完全不跳动。
- **划词悬浮格式栏与斜杠命令**：划选文字即弹出悬浮格式栏（粗体、斜体、下划线、删除线、行内代码、多色荧光高亮、插入链接）。行首输入 `/` 快速唤起块级插入菜单（H1–H3、段落、提示框 Callout、代码块、无序/有序列表、待办清单、表格、分割线）。
- **表格就地高效编辑**：使用 `Tab` / `Shift-Tab` 在单元格间顺畅切换，在末格按 `Enter` 或 `Tab` 自动新增一行。鼠标悬浮于表格边缘即可直观增删行列。
- **高亮与批注笔记**：支持对重点文本应用荧光高亮并附加笔记，在左侧栏「批注」面板中集中浏览、快速搜索并一键跳回正文高亮处。
- **画布元素线框与盒模型检查 (`⌥⌘B` / `Ctrl+Alt+B`)**：通过顶部工具栏专属小窗、设置（`⌘,` / `Ctrl+,`）或快捷键随时开关 Shadow DOM 元素悬停/选中线框、Margin（橙）/ Padding（绿）色带与尺寸徽章，并在底部状态栏点击任意祖先面包屑反向选中父容器，切换时自动弹出状态提示。
- **全能图片工作区**：
  - 阅读与编辑模式下均支持点击任意图片或 GIF 打开应用内 **Liquid Glass 灯箱**，支持平滑缩放、拖拽查看、原图下载与外部打开。
  - 编辑模式下点击图片弹出专用工具栏：灯箱放大、本地图片替换、预设宽度切换（50% / 75% / 100%）、Alt 文本编辑、一键导出透明背景 PNG，以及安全删除。

### 3. Code Editor & Bidirectional Locator（高性能源码与双向定位）
- **三种工作区布局平滑切换**：
  - **源码模式 (`⌘1` / `Ctrl+1`)**：纯净全宽等宽代码编辑。
  - **分屏模式 (`⌘2` / `Ctrl+2`)**：源码与渲染视图左右联动，分屏线支持自由拖拽调节，双击分屏线即刻恢复默认 46% / 54% 黄金比例。
  - **阅读模式 (`⌘3` / `Ctrl+3`)**：无干扰纯净渲染视图。
- **大型文档流畅支撑**：macOS 基于 TextKit 1 非连续布局与高亮缓存，Windows 基于 CodeMirror 6，配合 $O(\log N)$ 二分查找行号索引，面对上万行复杂 HTML 依然流畅响应、零卡顿滚动。
- **双向元素精准定位**：
  - **预览 → 源码**：分屏模式下按住 `⌘ + 点击`（macOS）或 `Ctrl + 点击`（Windows）预览区任一元素，源码区即刻高亮并滚动定位到对应的 HTML 代码段（且不会误触发链接跳转）。
  - **源码 → 预览**：在源码区按住 `⌘ + 点击`（macOS）/ `Ctrl + 点击`（Windows）对应标签或右键选择「在预览中定位」，右侧预览视图立即高亮并平滑对齐该元素。

### 4. Smart Reading Experience（沉浸式阅读体验）
- **目录大纲与阅读进度恢复**：自动提取文档 `H1`–`H6` 生成树状目录大纲，随正文滚动实时高亮当前小节。自动记忆每个文档的历史阅读进度并在下次打开时无缝恢复。
- **阅读护眼主题**：通过带交互动画的顶部主题小窗随时切换**原样（Default）**、**暖纸（Sepia）**、**暗夜（Night）** 三套阅读主题，纯视图层无侵入渲染，绝不篡改底层 HTML/CSS 源码。
- **零延迟页内查找与替换 (`⌘F` / `⌥⌘F`)**：基于 WebKit 原生 CSS Custom Highlight API 实现，瞬时渲染所有匹配高亮，不污染 DOM 树结构、不截断文本节点。
- **多图与长文档专项优化**：针对含有海量动图 GIF 的长文档引入 `content-visibility: auto`，大幅降低视口外 GPU 渲染负担。内嵌视频 `<iframe>` 原地播放，不弹外部浏览器干扰阅读。

### 5. Version History, Diff & One-Click Rollback（历史版本快照、对比与一键回滚）
- **自动快照与手动基准**：首次打开自动建立「初始基准」，每次保存自动生成快照；支持手动创建带备注的版本快照（`⌃⌘S`）；在应用内重命名文件时，所有历史版本无缝迁移。
- **独立可拖拽对比窗口 (`⌃⌘H`)**：
  - **源码对比**：毫秒级行级 Myers Diff 算法，精准展示增/删/改行号，支持 Hunk 快速跳转与「仅查看改动行」切换。
  - **效果对比**：左右双栏渲染预览对比，支持按比例双栏同步滚动开关。
- **安全回滚保障**：支持一键将文档恢复至任意历史版本。回滚前系统自动创建「回滚前备份」快照，且支持通过 `⌘Z` 随时撤销回滚。

### 6. Untrusted HTML Security Sandbox（陌生 HTML 安全扫描与沙箱隔离）
- **底层运行时永久隔离**：Folio 原生桥梁（`folioBridge`）与运行脚本严格限定在私有 `WKContentWorld`（`FolioEditorWorld`）中执行，页面脚本绝对无法触碰宿主应用与原生 API。
- **打开前静态安全审查**：纯静态无风险文档零打扰瞬时打开；若检出外部远程脚本、联网请求 API（`fetch` / `XMLHttpRequest` / WebSocket）、自动跳转、外部 iframe 或表单提交，**默认先以安全隔离态加载**并弹出风险详情面板。
- **三档安全策略**：
  - *保持安全隔离*：彻底禁用所有页面脚本执行与外部联网请求。
  - *仅放行本地脚本（禁联网）*：允许本地交互脚本运行，仍严格禁止一切外部网络通信。
  - *信任此文件*：完整放行脚本与外部资源加载（原生桥仍永久受 `WKContentWorld` 隔离保护）。
  - 用户的安全决策按 `(文件路径, SHA-256)` 智能记忆，文件内容发生变动时自动重新扫描审查。
- **原生 HTTP CSP 级防护**：通过原生 `Content-Security-Policy` 响应头与相对路径资源白名单在协议层强制执行隔离，随时可通过顶部工具栏的盾牌图标查看与切换。

### 7. Multi-Window & Export（双端原生多窗口与一键导出）
- **多窗口与标签页自由组合**：
  - **macOS**：支持混合模式、单窗多标签页与独立窗口；通过 `⌘\`` / `⇧⌘\`` 在文档窗口与标签页间循环切换，拖拽窗口顶栏即可合并为原生标签页。
  - **Windows**：支持多文档工作区窗口、原生 Win32 菜单与 `.html`/`.htm` 文件关联，支持通过 `Ctrl+Tab` / `Ctrl+Shift+Tab` 或 `Ctrl+\`` / `Ctrl+Shift+\`` 切换窗口。
- **顺畅的桌面文件体验**：拖入 `.html` 文件即可直开，应用内直接重命名文件并同步历史快照，支持在 Finder / 文件资源管理器中显示，持久化「打开最近」菜单。
- **专业级导出能力**：
  - **单文件 HTML 打包**：自动将文档引用的本地图片、CSS 样式表与 JS 脚本转码内联，生成随时随地可直接分享的单文件 HTML。
  - **PDF 导出**：macOS 基于原生打印通道、Windows 基于 WebView2 `PrintToPdf` 生成矢量级清晰 PDF。
  - **高清长图与元素截图**：一键导出高分全屏长图 PNG，或按元素精准导出透明底 PNG 图片。

### 8. Bilingual UI & System Language Sync（中英双语界面与系统语言跟随）
- **默认跟随系统语言**：自动读取 macOS 系统首选语言 `Locale.preferredLanguages` 与 Windows 界面语言 `GetUserDefaultUILanguage`（`zh*` 解析为简体中文，`en*` 及其他兜底语言解析为英文）。
- **全链路即时切换**：在设置（`⌘,` / `Ctrl+,`）中切换 **跟随系统**、**English** 或 **简体中文**，原生菜单、工具栏与面板、以及隔离 WebView 编辑画布均即时同步刷新。
- **系统菜单语言同步**：macOS 可同步 `AppleLanguages` 并在需要时一键重启；Windows 端切换语言后实时重建 Win32 菜单项。

---

## 快捷键速查表

| 功能说明 | macOS | Windows |
| :--- | :--- | :--- |
| **工作区与视图** | | |
| 切换至源码模式 | `⌘1` | `Ctrl+1` |
| 切换至分屏模式 | `⌘2` | `Ctrl+2` |
| 切换至阅读模式 | `⌘3` | `Ctrl+3` |
| 切换可视化编辑 / 只读阅读 | `⌘E` | `Ctrl+E` |
| 展开 / 折叠左侧栏（大纲 / 文件 / 批注） | `⌘0` | `Ctrl+Shift+B` |
| 展开 / 折叠右侧样式检查器 | `⌥⌘I` | `Ctrl+Shift+I` |
| 显示 / 隐藏画布元素线框与盒模型 | `⌥⌘B` | `Ctrl+Alt+B` |
| 阅读历史记录后退 / 前进 | `⌘[` / `⌘]` | `Alt+[` / `Alt+]` |
| 放大视图 | `⌘+` (`⌘=`) | `Ctrl+=` (`Ctrl++`) |
| 缩小视图 | `⌘-` | `Ctrl+-` |
| 恢复实际大小（重置缩放） | `⌥⌘0` | `Ctrl+0` |
| **文件与快照管理** | | |
| 新建空白文档 | `⌘N` | `Ctrl+N` |
| 从内置模板新建... | `⇧⌘N` | `Ctrl+Shift+N` |
| 打开文件... | `⌘O` | `Ctrl+O` |
| 打开总结目录... | `⇧⌘O` | `Ctrl+Shift+O` |
| 保存文档 | `⌘S` | `Ctrl+S` |
| 另存为... | `⇧⌘S` | `Ctrl+Shift+S` |
| 快速创建版本快照 | `⌃⌘S` | `Ctrl+Alt+S` |
| 打开历史版本与 Diff 对比窗口 | `⌃⌘H` | `Ctrl+Alt+H` |
| **搜索与代码编辑** | | |
| 页内查找 | `⌘F` | `Ctrl+F` |
| 页内查找和替换 | `⌥⌘F` | `Ctrl+H` |
| 查找下一个 | `⌘G` | `Ctrl+G` |
| 查找上一个 | `⇧⌘G` | `Ctrl+Shift+G` |
| 源码切换注释 | `⌘/` | `Ctrl+/` |
| 粘贴并匹配样式（纯文本粘贴） | `⇧⌥⌘V` | `Ctrl+Shift+V` |
| 打开偏好设置 / 快速指南 | `⌘,` / — | `Ctrl+,` / `F1` |
| **排版与文字格式** | | |
| 粗体 / 斜体 / 下划线 | `⌘B` / `⌘I` / `⌘U` | **格式**菜单 / 悬浮工具栏 |
| 删除线 / 行内代码 / 高亮标记 | `⇧⌘X` / `⌃\`` / `⇧⌘H` | **格式**菜单 / 悬浮工具栏 |
| 插入超链接 / 清除行内格式 | `⌘K` / `⌘\` | **格式**菜单 / 悬浮工具栏 |
| **窗口与标签页控制** | | |
| 切换至下一个文档窗口 / 标签页 | `⌘\`` | `Ctrl+Tab` / `Ctrl+\`` |
| 切换至上一个文档窗口 / 标签页 | `⇧⌘\`` | `Ctrl+Shift+Tab` / `Ctrl+Shift+\`` |
| 关闭当前窗口 | `⌘W` | `Ctrl+W` |

---

## 下载与安装

### 方式一：直接下载发布包 (GitHub Release)

前往 [GitHub Releases v1.2.0](https://github.com/kaii9/folio-html-editor/releases/tag/v1.2.0) 获取预编译安装包：

#### macOS (Apple Silicon `arm64`)
- **DMG 安装镜像**：[Folio-v1.2.0-macOS-arm64.dmg](https://github.com/kaii9/folio-html-editor/releases/download/v1.2.0/Folio-v1.2.0-macOS-arm64.dmg) — 双击打开后拖入 `/Applications` 应用程序文件夹。
- **ZIP 压缩包**：[Folio-v1.2.0-macOS-arm64.zip](https://github.com/kaii9/folio-html-editor/releases/download/v1.2.0/Folio-v1.2.0-macOS-arm64.zip) — 解压后将 `Folio.app` 移动至 `/Applications`。

> **macOS 首次启动提示（Ad-hoc 本地签名）**：由于应用采用本地 ad-hoc 签名分发，macOS Gatekeeper 首次启动时可能会提示「无法验证开发者」。若遇此提示，在终端执行一次以下命令即可正常开启：
> ```bash
> xattr -cr /Applications/Folio.app
> ```

#### Windows 10 / 11 (`x64`)
- **NSIS 安装包（`.exe`，推荐）**：[Folio_1.2.0_x64-setup.exe](https://github.com/kaii9/folio-html-editor/releases/download/v1.2.0/Folio_1.2.0_x64-setup.exe)（`3.4 MiB`，当前用户安装并自动注册 `.html`/`.htm` 文件关联）。
- **MSI 安装包（`.msi`）**：[Folio_1.2.0_x64_en-US.msi](https://github.com/kaii9/folio-html-editor/releases/download/v1.2.0/Folio_1.2.0_x64_en-US.msi)（`5.0 MiB`，Windows Installer 安装包）。
- **校验文件**：[Folio-v1.2.0-Windows-x64-SHA256SUMS.txt](https://github.com/kaii9/folio-html-editor/releases/download/v1.2.0/Folio-v1.2.0-Windows-x64-SHA256SUMS.txt)。

> **Windows 首次启动提示（未签名安装包）**：Windows 安装包目前尚未进行商业代码签名，Windows Defender SmartScreen 首次运行可能提示「Windows 已保护你的电脑」，核对 SHA-256 后点击「更多信息 → 仍要运行」即可。

---

<a id="build-from-source"></a>
### 方式二：从源码编译安装

#### macOS 编译
- **系统要求**：macOS 14.0+（`arm64` / `x86_64`）、Swift 6.0+（仅需 Command Line Tools，**无需完整 Xcode.app**）

```bash
# 1. 运行完整单元测试套件（134 个测试）
swift test

# 2. 编译打包 Release 原生应用程序包（产物位于 dist/Folio.app）
./scripts/build_app.sh release

# 3. 一键编译、签名并安装至 /Applications/Folio.app
./scripts/build_app.sh release --install
```

#### Windows 编译
- **系统要求**：Windows 10/11 (x64)（需 Edge WebView2 Runtime）、Rust 工具链（`rustc` + `cargo` + MSVC Build Tools）、Node.js 18+

```powershell
cd windows
npm ci

# 1. 运行前端与 Rust 单元测试（37 个 UI + 132 个 Rust 测试）
npm run test:ui
cargo test --manifest-path src-tauri/Cargo.toml --workspace

# 2. 编译打包 NSIS (.exe) 与 WiX (.msi) 安装包
npx tauri build
```

---

## 项目架构速览

```
Folio/
├── Package.swift               # Swift 6.0 工程清单（零第三方依赖）
├── Sources/
│   ├── FolioCore/             # 纯 Swift 逻辑核心引擎（完全独立，无 UI / WebKit 依赖）
│   │   ├── HTMLRoundTripper.swift       # 外壳分离与无损重组引擎
│   │   ├── HTMLSecurityScanner.swift    # 静态安全检查与风险检测
│   │   ├── HTMLDiffEngine.swift         # Myers Diff 行级对比与 Hunk 计算
│   │   ├── SingleFileBundler.swift      # 本地资源（CSS/JS/图片）单文件打包内联
│   │   ├── SourceLineIndex.swift        # O(log N) 字符行列坐标索引
│   │   ├── SourceLocator.swift          # 预览 ↔ 源码双向坐标映射
│   │   ├── HTMLHighlightPatcher.swift   # 高亮批注与笔记管理
│   │   ├── StyleBlockManager.swift      # <style> 规则与 CSS 变量提取更新
│   │   ├── VersionSnapshotStore.swift   # 版本快照落盘与迁移管理
│   │   ├── DocumentTrustStore.swift     # 基于 (路径, SHA-256) 的安全策略记忆
│   │   ├── ReadingProgressStore.swift   # 阅读进度持久化存储
│   │   └── FolioLocalization.swift      # 系统语言解析与中英双语本地化引擎
│   │
│   └── FolioApp/              # AppKit + SwiftUI + WebKit 宿主与原生界面
│       ├── AppDelegate.swift            # 主菜单栏、系统级动作响应与快捷键绑定
│       ├── Window/                      # 窗口控制器与跨标签页循环切换
│       ├── UI/                          # SwiftUI 顶部工具栏、状态栏与工作区容器
│       ├── SourceEditor/                # TextKit 1 源码编辑器、行号标尺与语法高亮
│       ├── WebEditor/                   # WKWebView 控制器、私有 ContentWorld 桥接与快照导出
│       ├── Panels/                      # 侧边栏、样式检查器、历史对比、安全审查、设置
│       └── Resources/                   # 独立模块化 JavaScript 运行时与编辑样式
│           ├── editor-runtime.js        # 核心编辑引擎与 Shadow DOM 挂载
│           ├── folio-design-overlay.js  # Shadow DOM 元素线框、Margin/Padding 盒模型与尺寸徽章
│           ├── folio-selection-bar.js   # 划词浮动排版格式栏
│           ├── folio-slash-menu.js      # "/" 斜杠块级插入菜单
│           ├── folio-table-editor.js    # 表格就地编辑控制器
│           ├── folio-image-editor.js    # 图片悬浮工具栏与透明 PNG 导出
│           ├── folio-lightbox.js        # Liquid Glass 原生动图/图片缩放灯箱
│           ├── folio-find.js            # 基于 CSS Custom Highlight API 的零延迟搜索
│           └── folio-reader.js          # 阅读护眼主题与目录大纲追踪
│
├── Tests/
│   └── FolioCoreTests/        # 134 个 Swift Testing 现代化单元测试
├── windows/                   # 轻量级 Windows 桌面端（Tauri v2 + Rust + WebView2）
│   ├── src/                   # React/TypeScript 工作区界面与 CodeMirror 6 源码编辑器
│   └── src-tauri/
│       ├── crates/folio-core/ # 与 Swift FolioCore 对等的 Rust 纯逻辑引擎（105 个测试）
│       └── src/               # Tauri 宿主、Win32 菜单、隔离文档 WebView2 与导出（27 个测试）
└── scripts/
    ├── build_app.sh           # 自动化打包与安装脚本
    └── generate_icon.swift    # 纯 Swift 渲染生成 squircle 应用图标
```

---

## 开源协议

本项目基于 MIT 协议开源。详情参见 [LICENSE](LICENSE) 文件。
