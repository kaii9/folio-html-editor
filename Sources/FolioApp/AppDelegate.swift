import AppKit
import SwiftUI
import FolioCore

public final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation, NSMenuDelegate {

    private var settingsWindow: NSWindow?
    private var templatePickerWindow: NSWindow?
    private var openRecentMenu: NSMenu?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()

        // If launched with no documents, create a default blank document
        if NSDocumentController.shared.documents.isEmpty {
            NSDocumentController.shared.newDocument(nil)
        }
    }

    public func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        return true
    }

    // MARK: - Main Menu

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // 1. App Menu (Folio)
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "Folio")
        appMenu.addItem(withTitle: "关于 Folio", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "偏好设置...", action: #selector(showSettingsWindow(_:)), keyEquivalent: ",")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "隐藏 Folio", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthersItem = appMenu.addItem(withTitle: "隐藏其他", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthersItem.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "显示全部", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 Folio", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // 2. File Menu (文件)
        let fileMenuItem = NSMenuItem()
        let fileMenu = NSMenu(title: "文件")
        fileMenu.addItem(withTitle: "新建空白文档", action: #selector(NSDocumentController.newDocument(_:)), keyEquivalent: "n")
        fileMenu.addItem(withTitle: "从模板新建...", action: #selector(newDocumentFromTemplate(_:)), keyEquivalent: "N")
        fileMenu.addItem(withTitle: "打开...", action: #selector(NSDocumentController.openDocument(_:)), keyEquivalent: "o")

        let openFolderItem = fileMenu.addItem(withTitle: "打开文件夹...", action: #selector(openFolderAction(_:)), keyEquivalent: "O")
        openFolderItem.keyEquivalentModifierMask = [.command, .shift]

        // Open Recent Submenu
        let openRecentItem = NSMenuItem(title: "打开最近", action: nil, keyEquivalent: "")
        let openRecentMenu = NSMenu(title: "打开最近")
        openRecentMenu.delegate = self
        self.openRecentMenu = openRecentMenu
        openRecentItem.submenu = openRecentMenu
        fileMenu.addItem(openRecentItem)

        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "关闭", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileMenu.addItem(withTitle: "保存", action: #selector(NSDocument.save(_:)), keyEquivalent: "s")
        let saveAsItem = fileMenu.addItem(withTitle: "另存为...", action: #selector(NSDocument.saveAs(_:)), keyEquivalent: "S")
        saveAsItem.keyEquivalentModifierMask = [.command, .shift]

        fileMenu.addItem(.separator())
        let createSnapshotItem = fileMenu.addItem(withTitle: "创建版本快照", action: #selector(createVersionSnapshotAction(_:)), keyEquivalent: "s")
        createSnapshotItem.keyEquivalentModifierMask = [.control, .command]
        let showHistoryItem = fileMenu.addItem(withTitle: "历史版本与对比...", action: #selector(showVersionHistoryAction(_:)), keyEquivalent: "h")
        showHistoryItem.keyEquivalentModifierMask = [.control, .command]

        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "导出为 PDF...", action: #selector(exportPDFAction(_:)), keyEquivalent: "")
        fileMenu.addItem(withTitle: "导出为高清长图 PNG...", action: #selector(exportFullPagePNGAction(_:)), keyEquivalent: "")
        fileMenu.addItem(withTitle: "打包为单文件 HTML...", action: #selector(bundleSingleFileAction(_:)), keyEquivalent: "")
        fileMenu.addItem(withTitle: "打印...", action: #selector(printDocumentAction(_:)), keyEquivalent: "p")

        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        // 3. Edit Menu (编辑)
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: #selector(undoAction(_:)), keyEquivalent: "z")
        let redoItem = editMenu.addItem(withTitle: "重做", action: #selector(redoAction(_:)), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        let pastePlainTextItem = editMenu.addItem(withTitle: "粘贴并匹配样式", action: #selector(pastePlainTextAction(_:)), keyEquivalent: "v")
        pastePlainTextItem.keyEquivalentModifierMask = [.command, .option, .shift]
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "查找...", action: #selector(findAction(_:)), keyEquivalent: "f")
        let findAndReplaceItem = editMenu.addItem(withTitle: "查找和替换...", action: #selector(findAndReplaceAction(_:)), keyEquivalent: "f")
        findAndReplaceItem.keyEquivalentModifierMask = [.command, .option]
        let findNextItem = editMenu.addItem(withTitle: "查找下一个", action: #selector(findNextAction(_:)), keyEquivalent: "g")
        _ = findNextItem
        let findPrevItem = editMenu.addItem(withTitle: "查找上一个", action: #selector(findPreviousAction(_:)), keyEquivalent: "G")
        findPrevItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "切换注释", action: #selector(toggleCommentAction(_:)), keyEquivalent: "/")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // 4. Format Menu (格式)
        let formatMenuItem = NSMenuItem()
        let formatMenu = NSMenu(title: "格式")
        formatMenu.addItem(withTitle: "粗体", action: #selector(formatBoldAction(_:)), keyEquivalent: "b")
        formatMenu.addItem(withTitle: "斜体", action: #selector(formatItalicAction(_:)), keyEquivalent: "i")
        formatMenu.addItem(withTitle: "下划线", action: #selector(formatUnderlineAction(_:)), keyEquivalent: "u")
        let strikeItem = formatMenu.addItem(withTitle: "删除线", action: #selector(formatStrikethroughAction(_:)), keyEquivalent: "X")
        strikeItem.keyEquivalentModifierMask = [.command, .shift]
        let codeItem = formatMenu.addItem(withTitle: "行内代码", action: #selector(formatCodeAction(_:)), keyEquivalent: "`")
        codeItem.keyEquivalentModifierMask = [.control]
        let highlightItem = formatMenu.addItem(withTitle: "高亮标记", action: #selector(formatHighlightAction(_:)), keyEquivalent: "H")
        highlightItem.keyEquivalentModifierMask = [.command, .shift]
        formatMenu.addItem(withTitle: "插入链接...", action: #selector(formatLinkAction(_:)), keyEquivalent: "k")
        formatMenu.addItem(.separator())
        formatMenu.addItem(withTitle: "清除格式", action: #selector(formatClearAction(_:)), keyEquivalent: "\\")
        formatMenuItem.submenu = formatMenu
        mainMenu.addItem(formatMenuItem)

        // 5. Insert Menu (插入)
        let insertMenuItem = NSMenuItem()
        let insertMenu = NSMenu(title: "插入")
        insertMenu.addItem(withTitle: "一级标题 (H1)", action: #selector(insertH1Action(_:)), keyEquivalent: "")
        insertMenu.addItem(withTitle: "二级标题 (H2)", action: #selector(insertH2Action(_:)), keyEquivalent: "")
        insertMenu.addItem(withTitle: "三级标题 (H3)", action: #selector(insertH3Action(_:)), keyEquivalent: "")
        insertMenu.addItem(withTitle: "段落", action: #selector(insertParagraphAction(_:)), keyEquivalent: "")
        insertMenu.addItem(.separator())
        insertMenu.addItem(withTitle: "无序列表", action: #selector(insertBulletListAction(_:)), keyEquivalent: "")
        insertMenu.addItem(withTitle: "有序列表", action: #selector(insertNumberedListAction(_:)), keyEquivalent: "")
        insertMenu.addItem(withTitle: "待办清单", action: #selector(insertTodoListAction(_:)), keyEquivalent: "")
        insertMenu.addItem(.separator())
        insertMenu.addItem(withTitle: "提示框 Callout", action: #selector(insertCalloutAction(_:)), keyEquivalent: "")
        insertMenu.addItem(withTitle: "代码块", action: #selector(insertCodeBlockAction(_:)), keyEquivalent: "")
        insertMenu.addItem(withTitle: "表格 (3×3)", action: #selector(insertTableAction(_:)), keyEquivalent: "")
        insertMenu.addItem(withTitle: "折叠块 Details", action: #selector(insertDetailsAction(_:)), keyEquivalent: "")
        insertMenu.addItem(withTitle: "分割线 HR", action: #selector(insertHorizontalRuleAction(_:)), keyEquivalent: "")
        insertMenu.addItem(withTitle: "图片...", action: #selector(insertImageAction(_:)), keyEquivalent: "")
        insertMenuItem.submenu = insertMenu
        mainMenu.addItem(insertMenuItem)

        // 6. View Menu (视图)
        let viewMenuItem = NSMenuItem()
        let viewMenu = NSMenu(title: "视图")
        viewMenu.addItem(withTitle: "源码模式", action: #selector(switchToSourceModeAction(_:)), keyEquivalent: "1")
        viewMenu.addItem(withTitle: "分屏模式", action: #selector(switchToSplitModeAction(_:)), keyEquivalent: "2")
        viewMenu.addItem(withTitle: "阅读模式", action: #selector(switchToReadModeAction(_:)), keyEquivalent: "3")
        viewMenu.addItem(withTitle: "切换可视化编辑", action: #selector(toggleVisualEditingAction(_:)), keyEquivalent: "e")
        let previewItem = viewMenu.addItem(withTitle: "切换阅读 / 编辑 (兼容)", action: #selector(togglePreviewModeAction(_:)), keyEquivalent: "P")
        previewItem.keyEquivalentModifierMask = [.command, .shift]
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: "返回上一位置", action: #selector(navigateBackAction(_:)), keyEquivalent: "[")
        viewMenu.addItem(withTitle: "前进下一位置", action: #selector(navigateForwardAction(_:)), keyEquivalent: "]")
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: "切换侧边栏", action: #selector(toggleSidebarAction(_:)), keyEquivalent: "0")
        let inspectorItem = viewMenu.addItem(withTitle: "切换检查器", action: #selector(toggleInspectorAction(_:)), keyEquivalent: "i")
        inspectorItem.keyEquivalentModifierMask = [.command, .option]
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: "放大", action: #selector(zoomInAction(_:)), keyEquivalent: "=")
        viewMenu.addItem(withTitle: "缩小", action: #selector(zoomOutAction(_:)), keyEquivalent: "-")
        let resetZoomItem = viewMenu.addItem(withTitle: "实际大小", action: #selector(zoomResetAction(_:)), keyEquivalent: "0")
        resetZoomItem.keyEquivalentModifierMask = [.command, .option]
        viewMenuItem.submenu = viewMenu
        mainMenu.addItem(viewMenuItem)

        // 7. Window Menu (窗口)
        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "缩放", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "切换下一个窗口/标签页", action: #selector(cycleNextDocumentWindowAction(_:)), keyEquivalent: "`")
        let prevCycleItem = windowMenu.addItem(withTitle: "切换上一个窗口/标签页", action: #selector(cyclePreviousDocumentWindowAction(_:)), keyEquivalent: "`")
        prevCycleItem.keyEquivalentModifierMask = [.command, .shift]
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "显示/隐藏标签页栏", action: #selector(NSWindow.toggleTabBar(_:)), keyEquivalent: "")
        let prevTabItem = windowMenu.addItem(withTitle: "显示上一个标签页", action: #selector(NSWindow.selectPreviousTab(_:)), keyEquivalent: "[")
        prevTabItem.keyEquivalentModifierMask = [.command, .shift]
        let nextTabItem = windowMenu.addItem(withTitle: "显示下一个标签页", action: #selector(NSWindow.selectNextTab(_:)), keyEquivalent: "]")
        nextTabItem.keyEquivalentModifierMask = [.command, .shift]
        windowMenu.addItem(withTitle: "将标签页移到新窗口", action: #selector(NSWindow.moveTabToNewWindow(_:)), keyEquivalent: "")
        windowMenu.addItem(withTitle: "合并所有窗口", action: #selector(NSWindow.mergeAllWindows(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "前置全部窗口", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        // 8. Help Menu (帮助)
        let helpMenuItem = NSMenuItem()
        let helpMenu = NSMenu(title: "帮助")
        helpMenu.addItem(withTitle: "Folio 快速指南", action: #selector(showHelpAction(_:)), keyEquivalent: "?")
        helpMenuItem.submenu = helpMenu
        mainMenu.addItem(helpMenuItem)

        NSApplication.shared.mainMenu = mainMenu
        NSApplication.shared.windowsMenu = windowMenu
    }

    // MARK: - Actions

    @objc public func showSettingsWindow(_ sender: Any?) {
        if let win = settingsWindow {
            win.makeKeyAndOrderFront(nil)
            return
        }

        let win = NSWindow(
            contentRect: NSRect(x: 200, y: 200, width: 480, height: 520),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.title = "Folio 偏好设置"
        win.center()
        win.isReleasedWhenClosed = false
        win.contentView = NSHostingView(rootView: SettingsView())
        win.makeKeyAndOrderFront(nil)
        self.settingsWindow = win
    }

    @objc public func newDocumentFromTemplate(_ sender: Any?) {
        if let win = templatePickerWindow, win.isVisible {
            win.makeKeyAndOrderFront(nil)
            return
        }

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 380),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.title = "新建总结文档"
        win.center()
        win.isReleasedWhenClosed = false
        self.templatePickerWindow = win

        let sheet = TemplatePickerSheet(
            onSelectTemplate: { template in
                if let controller = NSDocumentController.shared as? FolioDocumentController {
                    controller.openNewDocument(with: template)
                }
            },
            onClose: { [weak win] in
                win?.close()
            }
        )
        win.contentView = NSHostingView(rootView: sheet)
        win.makeKeyAndOrderFront(nil)
    }

    @objc public func openFolderAction(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "选择总结目录"

        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.activeMainWindowController?.loadFolder(url)
        }
    }

    private var activeMainWindowController: MainWindowController? {
        return (NSApp.keyWindow?.windowController as? MainWindowController)
            ?? (NSDocumentController.shared.currentDocument?.windowControllers.first as? MainWindowController)
    }

    // MARK: - Undo / Redo Actions & Validation

    @objc public func undoAction(_ sender: Any?) {
        if let controller = activeMainWindowController {
            controller.performUndo()
        } else {
            NSApp.sendAction(Selector(("undo:")), to: nil, from: sender)
        }
    }

    @objc public func redoAction(_ sender: Any?) {
        if let controller = activeMainWindowController {
            controller.performRedo()
        } else {
            NSApp.sendAction(Selector(("redo:")), to: nil, from: sender)
        }
    }

    public func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(cycleNextDocumentWindowAction(_:)) || menuItem.action == #selector(cyclePreviousDocumentWindowAction(_:)) {
            return collectOrderedDocumentWindows().count > 1
        }
        if menuItem.action == #selector(undoAction(_:)) {
            return activeMainWindowController?.canPerformUndo() ?? false
        }
        if menuItem.action == #selector(redoAction(_:)) {
            return activeMainWindowController?.canPerformRedo() ?? false
        }
        if menuItem.action == #selector(clearRecentDocumentsAction(_:)) {
            return !RecentDocumentsStore.shared.recentURLs(existingOnly: true).isEmpty
        }
        return true
    }

    // MARK: - Open Recent Menu & Actions

    public func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === openRecentMenu else { return }
        menu.removeAllItems()

        let urls = RecentDocumentsStore.shared.recentURLs(existingOnly: true)
        if urls.isEmpty {
            let emptyItem = NSMenuItem(title: "无最近打开的文档", action: nil, keyEquivalent: "")
            emptyItem.isEnabled = false
            menu.addItem(emptyItem)
        } else {
            var nameCounts: [String: Int] = [:]
            for url in urls {
                nameCounts[url.lastPathComponent, default: 0] += 1
            }

            for url in urls {
                let fileName = url.lastPathComponent
                let title: String
                if (nameCounts[fileName] ?? 0) > 1 {
                    let parentDir = url.deletingLastPathComponent().lastPathComponent
                    title = "\(fileName) — \(parentDir)"
                } else {
                    title = fileName
                }

                let item = NSMenuItem(
                    title: title,
                    action: #selector(openRecentDocumentAction(_:)),
                    keyEquivalent: ""
                )
                item.representedObject = url
                item.target = self
                item.toolTip = url.path
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())
        let clearItem = NSMenuItem(
            title: "清除菜单",
            action: #selector(clearRecentDocumentsAction(_:)),
            keyEquivalent: ""
        )
        clearItem.target = self
        clearItem.isEnabled = !urls.isEmpty
        menu.addItem(clearItem)
    }

    @objc public func openRecentDocumentAction(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { document, documentWasAlreadyOpen, error in
            if let error = error {
                let alert = NSAlert(error: error)
                alert.runModal()
            }
        }
    }

    @objc public func clearRecentDocumentsAction(_ sender: Any?) {
        RecentDocumentsStore.shared.clear()
        NSDocumentController.shared.clearRecentDocuments(sender)
    }

    @objc public func createVersionSnapshotAction(_ sender: Any?) {
        activeMainWindowController?.createQuickVersionSnapshot()
    }

    @objc public func showVersionHistoryAction(_ sender: Any?) {
        activeMainWindowController?.showVersionHistorySheet()
    }

    @objc public func exportPDFAction(_ sender: Any?) {
        activeMainWindowController?.exportPDF()
    }

    @objc public func exportFullPagePNGAction(_ sender: Any?) {
        activeMainWindowController?.exportFullPagePNG()
    }

    @objc public func bundleSingleFileAction(_ sender: Any?) {
        activeMainWindowController?.bundleSingleFileHTML()
    }

    @objc public func printDocumentAction(_ sender: Any?) {
        activeMainWindowController?.printDocument()
    }

    @objc public func findAction(_ sender: Any?) {
        activeMainWindowController?.showFindInterface()
    }

    @objc public func findAndReplaceAction(_ sender: Any?) {
        activeMainWindowController?.showFindAndReplaceInterface()
    }

    @objc public func pastePlainTextAction(_ sender: Any?) {
        activeMainWindowController?.pastePlainText()
    }

    @objc public func findNextAction(_ sender: Any?) {
        activeMainWindowController?.findNextAction()
    }

    @objc public func findPreviousAction(_ sender: Any?) {
        activeMainWindowController?.findPreviousAction()
    }

    @objc public func toggleCommentAction(_ sender: Any?) {
        activeMainWindowController?.sourceEditorVC?.toggleComment()
    }

    @objc public func formatBoldAction(_ sender: Any?) {
        activeMainWindowController?.webEditorVC?.applyFormat("bold")
    }

    @objc public func formatItalicAction(_ sender: Any?) {
        activeMainWindowController?.webEditorVC?.applyFormat("italic")
    }

    @objc public func formatUnderlineAction(_ sender: Any?) {
        activeMainWindowController?.webEditorVC?.applyFormat("underline")
    }

    @objc public func formatStrikethroughAction(_ sender: Any?) {
        activeMainWindowController?.webEditorVC?.applyFormat("strikeThrough")
    }

    @objc public func formatCodeAction(_ sender: Any?) {
        activeMainWindowController?.webEditorVC?.applyFormat("code")
    }

    @objc public func formatHighlightAction(_ sender: Any?) {
        activeMainWindowController?.webEditorVC?.applyFormat("hiliteColor", value: "rgba(250, 204, 21, 0.35)")
    }

    @objc public func formatLinkAction(_ sender: Any?) {
        guard activeMainWindowController?.workspaceState.isVisualEditing == true else { return }
        activeMainWindowController?.webEditorVC?.openLinkPopover()
    }

    @objc public func formatClearAction(_ sender: Any?) {
        activeMainWindowController?.webEditorVC?.applyFormat("removeFormat")
    }

    @objc public func insertH1Action(_ sender: Any?) {
        activeMainWindowController?.webEditorVC?.insertBlock("h1")
    }

    @objc public func insertH2Action(_ sender: Any?) {
        activeMainWindowController?.webEditorVC?.insertBlock("h2")
    }

    @objc public func insertH3Action(_ sender: Any?) {
        activeMainWindowController?.webEditorVC?.insertBlock("h3")
    }

    @objc public func insertParagraphAction(_ sender: Any?) {
        activeMainWindowController?.webEditorVC?.insertBlock("p")
    }

    @objc public func insertBulletListAction(_ sender: Any?) {
        activeMainWindowController?.webEditorVC?.insertBlock("ul")
    }

    @objc public func insertNumberedListAction(_ sender: Any?) {
        activeMainWindowController?.webEditorVC?.insertBlock("ol")
    }

    @objc public func insertTodoListAction(_ sender: Any?) {
        activeMainWindowController?.webEditorVC?.insertBlock("todo")
    }

    @objc public func insertCalloutAction(_ sender: Any?) {
        activeMainWindowController?.webEditorVC?.insertBlock("callout")
    }

    @objc public func insertCodeBlockAction(_ sender: Any?) {
        activeMainWindowController?.webEditorVC?.insertBlock("code")
    }

    @objc public func insertTableAction(_ sender: Any?) {
        activeMainWindowController?.webEditorVC?.insertBlock("table")
    }

    @objc public func insertDetailsAction(_ sender: Any?) {
        activeMainWindowController?.webEditorVC?.insertBlock("details")
    }

    @objc public func insertHorizontalRuleAction(_ sender: Any?) {
        activeMainWindowController?.webEditorVC?.insertBlock("hr")
    }

    @objc public func insertImageAction(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.png, .jpeg, .gif, .svg, .webP]
        panel.prompt = "插入图片"
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url,
                  let data = try? Data(contentsOf: url) else { return }
            let ext = url.pathExtension.lowercased()
            let mime = ext == "png" ? "image/png" : (ext == "svg" ? "image/svg+xml" : "image/jpeg")
            let base64 = data.base64EncodedString()
            let dataURI = "data:\(mime);base64,\(base64)"
            self?.activeMainWindowController?.webEditorVC?.insertBlock("image", payload: dataURI)
        }
    }

    @objc public func switchToSourceModeAction(_ sender: Any?) {
        activeMainWindowController?.switchToLayoutMode(.source)
    }

    @objc public func switchToSplitModeAction(_ sender: Any?) {
        activeMainWindowController?.switchToLayoutMode(.split)
    }

    @objc public func switchToReadModeAction(_ sender: Any?) {
        activeMainWindowController?.switchToLayoutMode(.read)
    }

    @objc public func switchToEditModeAction(_ sender: Any?) {
        activeMainWindowController?.switchToViewMode(.edit)
    }

    @objc public func switchToDesignModeAction(_ sender: Any?) {
        activeMainWindowController?.switchToViewMode(.design)
    }

    @objc public func toggleVisualEditingAction(_ sender: Any?) {
        activeMainWindowController?.toggleVisualEditing()
    }

    @objc public func togglePreviewModeAction(_ sender: Any?) {
        activeMainWindowController?.toggleVisualEditing()
    }

    @objc public func navigateBackAction(_ sender: Any?) {
        activeMainWindowController?.navigateBackAction()
    }

    @objc public func navigateForwardAction(_ sender: Any?) {
        activeMainWindowController?.navigateForwardAction()
    }

    @objc public func toggleSidebarAction(_ sender: Any?) {
        activeMainWindowController?.toggleSidebarAction(sender)
    }

    @objc public func toggleInspectorAction(_ sender: Any?) {
        activeMainWindowController?.toggleInspectorAction(sender)
    }

    @objc public func zoomInAction(_ sender: Any?) {
        activeMainWindowController?.webEditorVC?.zoomIn()
    }

    @objc public func zoomOutAction(_ sender: Any?) {
        activeMainWindowController?.webEditorVC?.zoomOut()
    }

    @objc public func zoomResetAction(_ sender: Any?) {
        activeMainWindowController?.webEditorVC?.zoomReset()
    }

    // MARK: - Window & Tab Cycle Navigation

    private func collectOrderedDocumentWindows() -> [NSWindow] {
        var result: [NSWindow] = []
        var seen = Set<ObjectIdentifier>()

        for doc in NSDocumentController.shared.documents {
            guard let window = (doc.windowControllers.first as? MainWindowController)?.window else {
                continue
            }
            if let tabGroup = window.tabGroup {
                for tabWin in tabGroup.windows {
                    let id = ObjectIdentifier(tabWin)
                    if !seen.contains(id) {
                        seen.insert(id)
                        result.append(tabWin)
                    }
                }
            } else {
                let id = ObjectIdentifier(window)
                if !seen.contains(id) {
                    seen.insert(id)
                    result.append(window)
                }
            }
        }
        return result
    }

    @objc public func cycleNextDocumentWindowAction(_ sender: Any?) {
        cycleDocumentWindow(backward: false)
    }

    @objc public func cyclePreviousDocumentWindowAction(_ sender: Any?) {
        cycleDocumentWindow(backward: true)
    }

    private func cycleDocumentWindow(backward: Bool) {
        let windows = collectOrderedDocumentWindows()
        guard windows.count > 1 else { return }

        let ids = windows.map { ObjectIdentifier($0) }
        let currentID = NSApp.keyWindow.map { ObjectIdentifier($0) }

        guard let targetID = WindowTabCycleMath.nextTargetID(
            orderedIDs: ids,
            currentID: currentID,
            backward: backward
        ),
        let target = windows.first(where: { ObjectIdentifier($0) == targetID }) else {
            return
        }

        if target.isMiniaturized {
            target.deminiaturize(nil)
        }
        if let group = target.tabGroup {
            group.selectedWindow = target
        }
        target.makeKeyAndOrderFront(nil)
    }

    @objc public func showHelpAction(_ sender: Any?) {
        let alert = NSAlert()
        alert.messageText = "Folio 原生 HTML 总结编辑器"
        alert.informativeText = """
        快捷键与交互速查：
        • ⌘1 / ⌘2 / ⌘3：源码模式 / 分屏模式 / 阅读模式
        • ⌘E：切换可视化编辑模式
        • ⌃⌘H / ⌃⌘S：历史版本与 Diff 对比 / 创建版本快照
        • 双击正文（阅读模式）：直接进入编辑并定位光标
        • 点击图片（编辑模式）：弹出图片编辑工具栏与透明 PNG 导出
        • ⌘ + 点击：支持预览 ↔ 源码双向定位（且源码区右键支持「在预览中定位」）
        • ⌘F / ⌥⌘F：查找 / 查找和替换
        • ⌘G / ⇧⌘G：查找下一处 / 查找上一处
        • ⌘/：源码切换注释
        • ⌘B / ⌘I / ⌘U / ⇧⌘X / ⇧⌘H / ⌘K：粗体 / 斜体 / 下划线 / 删除线 / 高亮标记 / 插入链接
        • ⌃`：行内代码
        • ⌘` / ⇧⌘`：循环切换下一个 / 上一个文档窗口与标签页
        • 拖动窗口顶部横幅到另一窗口顶部区域可自动合并为标签页
        • ⇧⌥⌘V：粘贴并匹配样式（纯文本粘贴）
        • ⌘[ / ⌘]：阅读后退 / 前进
        • ⌘0 / ⌥⌘I：切换左侧栏 / 切换右侧检查器
        • ⌘= / ⌘- / ⌥⌘0：放大 / 缩小 / 实际大小
        • 文件菜单支持「打包为单文件 HTML」与「导出为高清长图 PNG」
        """
        alert.runModal()
    }
}
