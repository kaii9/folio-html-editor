[English](README.md) | [简体中文](README.zh-CN.md)

# Folio

**Native macOS HTML Reader & Lossless Visual/Source Editor**

> Read HTML like a browser, edit content like Word, inspect/style like a design tool, and edit code like a native IDE — without corrupting your original HTML.

`macOS 14+ (Apple Silicon & Intel)` · `Swift 6` · `AppKit + SwiftUI + WebKit` · `Zero Third-Party Dependencies` · `128 Unit Tests`

---

## Overview

HTML is the most universal and durable document format on the web. However, traditional editors either treat it as raw source code (losing interactive typography) or run it through heavy WYSIWYG sanitizers that strip custom styles, alter script tags, and discard document structures.

**Folio** is built from the ground up for macOS to bridge this gap:
- **Instant Browser-Grade Reading**: Browse articles, research summaries, and interactive technical reports with zero layout distortion, responsive layouts, and native scrolling performance.
- **In-Place Visual Editing**: Double-click any element to edit text and headings, adjust tables, rearrange blocks, and format images—while keeping all underlying scripts and styles intact.
- **Native High-Performance Code Editor**: Seamlessly switch or split-screen to inspect clean source code with syntax highlighting, an $O(\log N)$ line ruler, and instant bidirectional element locator.
- **Strict DOM Isolation & Sandbox Security**: Overlays run in an independent Shadow DOM; bridge communications are isolated in a private `WKContentWorld`; untrusted scripts and outbound tracking are quarantined by default.

---

## Core Features

### 1. Lossless Round-Trip Editing
- **Full Shell Preservation**: Preserves original `<!DOCTYPE>`, `<head>`, `<meta>`, `<style>`, `<script>`, comments, and formatting. The original DOM skeleton is never destructively rewritten.
- **Zero DOM Pollution**: All editing helpers—hover formatting bars, slash command palettes, block drag handles, and table insertion controls—are isolated inside a dedicated Shadow DOM (`#__folio_ui_root__`). Saving produces zero dirty attributes, temporary IDs, or wrapper tags.
- **Interactive Script Retention**: Interactive features in the original document (menus, table filters, search bars, collapsible accordions) stay fully operational during editing. Folio snapshots navigation chrome and structural containers so editing the body never breaks page behavior.

### 2. Click-to-Edit Visual Workspace
- **Seamless Click-to-Edit**: In Read mode, double-click any paragraph or element to enter visual editing mode immediately, placing the caret exactly where you clicked while maintaining your current scroll offset.
- **Floating Formatting Bar & Slash Commands**: Select text to reveal the inline typography toolbar (bold, italic, underline, strikethrough, inline code, highlight markers, links). Type `/` at the beginning of a line to trigger the block insertion menu (H1–H3, paragraphs, callout boxes, code blocks, bullet/numbered lists, task lists, tables, dividers).
- **Inline Table Editor**: Navigate cells with `Tab` and `Shift-Tab`. Pressing `Enter` or `Tab` in the last cell automatically appends a new row. Hover over table edges to insert or remove rows and columns.
- **Highlights & Marginalia**: Highlight text in multiple shades, attach notes, and navigate or search annotations directly from the left sidebar.
- **Rich Image Workspace**:
  - In both Read and Edit modes, click any image or GIF to open the native **Liquid Glass Lightbox** with smooth zoom, pan, image download, and external preview.
  - In Edit mode, clicking an image opens an action toolbar: zoom preview, file replacement, preset width buttons (50%, 75%, 100%), Alt text editor, transparent PNG extraction, and deletion.

### 3. Native Code Editor & Bidirectional Locator
- **Three Fluid Workspace Layouts**:
  - **Source Mode (`⌘1`)**: Full-width native code editing.
  - **Split Mode (`⌘2`)**: Synchronized side-by-side source and rendered view. The split divider can be dragged freely; double-clicking restores the optimal 46% / 54% ratio.
  - **Read Mode (`⌘3`)**: Distraction-free, pure rendering environment.
- **Engineered for Large Documents**: Built on TextKit 1 non-contiguous layout with cached syntax tokens and an $O(\log N)$ binary-search line number ruler. Smoothly navigates documents with tens of thousands of lines.
- **Bidirectional Element Locator**:
  - **Preview to Source**: In Split mode, `⌘ + Click` any rendered element to highlight and scroll directly to its corresponding HTML source range without triggering hyperlink navigation.
  - **Source to Preview**: `⌘ + Click` inside the code editor or right-click **Locate in Preview** to instantly highlight and scroll to the element in the rendered preview.

### 4. Smart Reading Experience
- **Outline Navigation & Reading Memory**: Automatically parses heading hierarchies (`H1`–`H6`) into a navigable sidebar outline with real-time scroll tracking. Remembers and restores the exact scroll position upon reopening.
- **Eye-Care Reading Themes**: Switch between **Default**, **Warm Paper (Sepia)**, and **Night (Dark)** palettes. Theme adjustments are applied as view-layer styles and never alter the underlying document source code.
- **Zero-Latency Search (`⌘F` / `⌥⌘F`)**: Integrated search powered by the WebKit CSS Custom Highlight API highlights occurrences instantly without mutating the DOM or breaking element boundaries.
- **Optimized for Media-Heavy Documents**: Leverages `content-visibility: auto` to prevent frame drops in long documents containing dozens of animated GIFs. Embedded video `<iframe>`s render in-place without triggering unwanted external browser launches.

### 5. Version History, Diff & One-Click Rollback
- **Automatic Snapshots & Manual Baselines**: Automatically records an initial snapshot upon opening and on every save. Supports manual named snapshots (`⌃⌘S`) and migrates version histories automatically when files are renamed within the app.
- **Dedicated Diff Window (`⌃⌘H`)**:
  - **Source Diff**: High-performance, millisecond-level line diff highlighting additions, deletions, and modifications with hunk jump controls and a "Show Changes Only" filter.
  - **Visual Diff**: Side-by-side dual-pane rendered comparison with optional synchronized proportional scrolling.
- **Safe Rollback**: Revert to any historical version with a single click. A safety snapshot is captured prior to rollback, and changes remain fully undoable via `⌘Z`.

### 6. Untrusted HTML Security Sandbox
- **Isolated Execution Runtime**: Folio's bridge (`folioBridge`) and helper scripts execute within an isolated private `WKContentWorld` (`FolioEditorWorld`), completely inaccessible to untrusted document scripts.
- **Static Security Inspection**: Clean static documents open instantly without friction. Documents containing external scripts, outbound network calls (`fetch`, `XMLHttpRequest`, WebSocket), automated redirects, external iframes, or form actions trigger a non-blocking quarantined load and present a risk analysis sheet.
- **Three-Tier Policy**:
  - *Keep Quarantined*: Disables all page scripts and blocks all outbound network requests.
  - *Allow Local Scripts Only*: Permits local inline/relative scripts while keeping external network requests disabled.
  - *Trust File*: Restores full web capabilities for trusted documents (native bridge remains isolated in `WKContentWorld`).
  - Decisions are memorized by `(Path, SHA-256)` and automatically re-evaluated if content changes.
- **Enforced via Native HTTP CSP**: Security policies are enforced at the transport layer via native `Content-Security-Policy` headers and asset whitelists. The policy can be audited or changed at any time via the toolbar shield icon.

### 7. macOS Native Multi-Window & Export
- **Flexible Window Management**: Supports hybrid multi-window, tabbed windows, and standalone document windows. Seamlessly cycle across documents with `⌘\`` and `⇧⌘\``. Drag a window's title bar onto another window to combine them into native macOS tabs.
- **Convenient File Operations**: Drag `.html` files directly into the app to open them, rename files in-place with automatic history migration, and access persistent recent documents.
- **Professional Export Capabilities**:
  - **Single-File HTML Bundle**: Automatically inlines local images, referenced stylesheets, and scripts into a standalone, portable HTML file.
  - **PDF Export**: Clean vector document generation via macOS print pipeline.
  - **High-Resolution PNG**: Exports full-page 2x Retina screenshots or individual element snapshots with transparent backgrounds.

---

## Keyboard Shortcuts

| Shortcut | Action |
| :--- | :--- |
| **Workspace & Views** | |
| `⌘1` | Switch to Source Mode |
| `⌘2` | Switch to Split Mode |
| `⌘3` | Switch to Read Mode |
| `⌘E` | Toggle Visual Editing / Read-only |
| `⌘0` | Toggle Left Sidebar (Outline / Files / Notes) |
| `⌥⌘I` | Toggle Right Style Inspector |
| `⌘[` / `⌘]` | Navigate Backward / Forward in Reading History |
| `⌘+` (`⌘=`) | Zoom In |
| `⌘-` | Zoom Out |
| `⌥⌘0` | Actual Size (Reset Zoom) |
| **File & Snapshot Operations** | |
| `⌘N` | New Blank Document |
| `⇧⌘N` | New Document from Template |
| `⌘O` | Open File... |
| `⇧⌘O` | Open Folder in Sidebar... |
| `⌘S` | Save Document |
| `⇧⌘S` | Save As... |
| `⌃⌘S` | Create Version Snapshot |
| `⌃⌘H` | Version History & Diff Viewer |
| **Search & Code Editing** | |
| `⌘F` | Find |
| `⌥⌘F` | Find and Replace |
| `⌘G` | Find Next |
| `⇧⌘G` | Find Previous |
| `⌘/` | Toggle Comment (Source Editor) |
| `⇧⌥⌘V` | Paste and Match Style (Plain Text) |
| `⌘,` | Preferences |
| **Typography & Inline Formatting** | |
| `⌘B` | Bold |
| `⌘I` | Italic |
| `⌘U` | Underline |
| `⇧⌘X` | Strikethrough |
| `⌃\`` | Inline Code (`<code>`) |
| `⇧⌘H` | Highlight Mark (`<mark>`) |
| `⌘K` | Insert / Edit Hyperlink |
| `⌘\` | Clear Formatting |
| **Window & Tab Management** | |
| `⌘\`` | Cycle to Next Document Window / Tab |
| `⇧⌘\`` | Cycle to Previous Document Window / Tab |
| `⌘W` | Close Window |

---

## Installation & Build

### Requirements
- **macOS**: 14.0+ (Sonoma or Sequoia)
- **Architecture**: Apple Silicon (arm64) & Intel (x86_64)
- **Toolchain**: Swift 6.0+ (Xcode Command Line Tools installed; **full Xcode.app is not required**)

### Build Commands

```bash
# 1. Run unit test suite (128 tests)
swift test

# 2. Build release bundle (outputs to dist/Folio.app)
./scripts/build_app.sh release

# 3. Build, sign, and install directly to /Applications/Folio.app
./scripts/build_app.sh release --install
```

The build script compiles SPM targets, generates high-resolution squircle application icons, assembles standard macOS bundle structures, applies local ad-hoc code signatures, and registers the app with LaunchServices.

---

## Architecture Overview

```
Folio/
├── Package.swift               # Swift 6.0 manifest (zero third-party dependencies)
├── Sources/
│   ├── FolioCore/             # Pure Swift logic engine (no UI / WebKit dependencies)
│   │   ├── HTMLRoundTripper.swift       # Shell extraction and lossless recomposition
│   │   ├── HTMLSecurityScanner.swift    # Static script and threat detection
│   │   ├── HTMLDiffEngine.swift         # Myers diff and hunk calculation
│   │   ├── SingleFileBundler.swift      # Inlines CSS, JS, and image assets into single HTML
│   │   ├── SourceLineIndex.swift        # O(log N) line and column coordinate index
│   │   ├── SourceLocator.swift          # Preview ↔ Source bidirectional range mapping
│   │   ├── HTMLHighlightPatcher.swift   # Annotation highlights and note management
│   │   ├── StyleBlockManager.swift      # <style> rules and CSS variable manipulation
│   │   ├── VersionSnapshotStore.swift   # Version history and snapshot storage
│   │   ├── DocumentTrustStore.swift     # Security policy memory by (Path, SHA-256)
│   │   └── ReadingProgressStore.swift   # Scroll progress tracking and restoration
│   │
│   └── FolioApp/              # AppKit + SwiftUI + WebKit application host
│       ├── AppDelegate.swift            # Menus, system actions, and keyboard shortcuts
│       ├── Window/                      # Window controllers and tab cycle mechanics
│       ├── UI/                          # SwiftUI toolbars, status bars, and layout views
│       ├── SourceEditor/                # TextKit 1 code editor, line ruler, syntax highlighter
│       ├── WebEditor/                   # WKWebView controller, private WKContentWorld bridge
│       ├── Panels/                      # Sidebar, Inspector, History, Security, Settings
│       └── Resources/                   # Isolated JavaScript runtimes & CSS overlays
│           ├── editor-runtime.js        # Core editing engine and Shadow DOM mounting
│           ├── folio-selection-bar.js   # Floating text formatting toolbar
│           ├── folio-slash-menu.js      # "/" block insertion palette
│           ├── folio-table-editor.js    # Interactive table editor
│           ├── folio-image-editor.js    # Floating image toolbar & transparent PNG export
│           ├── folio-lightbox.js        # Liquid Glass zoom lightbox
│           ├── folio-find.js            # CSS Custom Highlight API search runner
│           └── folio-reader.js          # Reading themes and outline tracker
│
├── Tests/
│   └── FolioCoreTests/        # 128 Swift Testing unit tests
└── scripts/
    ├── build_app.sh           # Automated packaging and installation script
    └── generate_icon.swift    # Procedural squircle icon generator
```

---

## License

This project is licensed under the MIT License. See [LICENSE](LICENSE) for details.
