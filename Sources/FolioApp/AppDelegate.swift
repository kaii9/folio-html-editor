import AppKit
import SwiftUI
import FolioCore

public final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation, NSMenuDelegate {

    private var settingsWindow: NSWindow?
    private var templatePickerWindow: NSWindow?
    private var openRecentMenu: NSMenu?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleLanguageDidChange(_:)),
            name: .folioLanguageDidChange,
            object: nil
        )

        // If launched with no documents, create a default blank document
        if NSDocumentController.shared.documents.isEmpty {
            NSDocumentController.shared.newDocument(nil)
        }
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func handleLanguageDidChange(_ notification: Notification) {
        if !Thread.isMainThread {
            DispatchQueue.main.async { [weak self] in
                self?.handleLanguageDidChange(notification)
            }
            return
        }
        setupMainMenu()
        if settingsWindow != nil {
            settingsWindow?.title = FolioL10n.text("Folio 偏好设置", "Folio Settings")
        }
        if templatePickerWindow != nil {
            templatePickerWindow?.title = FolioL10n.text("新建总结文档", "New Summary Document")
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
        appMenu.addItem(withTitle: FolioL10n.text("关于 Folio", "About Folio"), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: FolioL10n.text("偏好设置...", "Settings..."), action: #selector(showSettingsWindow(_:)), keyEquivalent: ",")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: FolioL10n.text("隐藏 Folio", "Hide Folio"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthersItem = appMenu.addItem(withTitle: FolioL10n.text("隐藏其他", "Hide Others"), action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthersItem.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: FolioL10n.text("显示全部", "Show All"), action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: FolioL10n.text("退出 Folio", "Quit Folio"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // 2. File Menu (文件)
        let fileMenuItem = NSMenuItem()
        let fileMenu = NSMenu(title: FolioL10n.text("文件", "File"))
        fileMenu.addItem(withTitle: FolioL10n.text("新建空白文档", "New Blank Document"), action: #selector(NSDocumentController.newDocument(_:)), keyEquivalent: "n")
        fileMenu.addItem(withTitle: FolioL10n.text("从模板新建...", "New from Template..."), action: #selector(newDocumentFromTemplate(_:)), keyEquivalent: "N")
        fileMenu.addItem(withTitle: FolioL10n.text("打开...", "Open..."), action: #selector(NSDocumentController.openDocument(_:)), keyEquivalent: "o")

        let openFolderItem = fileMenu.addItem(withTitle: FolioL10n.text("打开文件夹...", "Open Folder..."), action: #selector(openFolderAction(_:)), keyEquivalent: "O")
        openFolderItem.keyEquivalentModifierMask = [.command, .shift]

        // Open Recent Submenu
        let openRecentItem = NSMenuItem(title: FolioL10n.text("打开最近", "Open Recent"), action: nil, keyEquivalent: "")
        let openRecentMenu = NSMenu(title: FolioL10n.text("打开最近", "Open Recent"))
        openRecentMenu.delegate = self
        self.openRecentMenu = openRecentMenu
        openRecentItem.submenu = openRecentMenu
        fileMenu.addItem(openRecentItem)

        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: FolioL10n.text("关闭", "Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileMenu.addItem(withTitle: FolioL10n.text("保存", "Save"), action: #selector(NSDocument.save(_:)), keyEquivalent: "s")
        let saveAsItem = fileMenu.addItem(withTitle: FolioL10n.text("另存为...", "Save As..."), action: #selector(NSDocument.saveAs(_:)), keyEquivalent: "S")
        saveAsItem.keyEquivalentModifierMask = [.command, .shift]

        fileMenu.addItem(.separator())
        let createSnapshotItem = fileMenu.addItem(withTitle: FolioL10n.text("创建版本快照", "Create Version Snapshot"), action: #selector(createVersionSnapshotAction(_:)), keyEquivalent: "s")
        createSnapshotItem.keyEquivalentModifierMask = [.control, .command]
        let showHistoryItem = fileMenu.addItem(withTitle: FolioL10n.text("历史版本与对比...", "Version History & Diff..."), action: #selector(showVersionHistoryAction(_:)), keyEquivalent: "h")
        showHistoryItem.keyEquivalentModifierMask = [.control, .command]

        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: FolioL10n.text("导出为 PDF...", "Export as PDF..."), action: #selector(exportPDFAction(_:)), keyEquivalent: "")
        fileMenu.addItem(withTitle: FolioL10n.text("导出为高清长图 PNG...", "Export as Full-Page PNG..."), action: #selector(exportFullPagePNGAction(_:)), keyEquivalent: "")
        fileMenu.addItem(withTitle: FolioL10n.text("打包为单文件 HTML...", "Bundle as Single-File HTML..."), action: #selector(bundleSingleFileAction(_:)), keyEquivalent: "")
        fileMenu.addItem(withTitle: FolioL10n.text("打印...", "Print..."), action: #selector(printDocumentAction(_:)), keyEquivalent: "p")

        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        // 3. Edit Menu (编辑)
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: FolioL10n.text("编辑", "Edit"))
        editMenu.addItem(withTitle: FolioL10n.text("撤销", "Undo"), action: #selector(undoAction(_:)), keyEquivalent: "z")
        let redoItem = editMenu.addItem(withTitle: FolioL10n.text("重做", "Redo"), action: #selector(redoAction(_:)), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: FolioL10n.text("剪切", "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: FolioL10n.text("复制", "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: FolioL10n.text("粘贴", "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        let pastePlainTextItem = editMenu.addItem(withTitle: FolioL10n.text("粘贴并匹配样式", "Paste and Match Style"), action: #selector(pastePlainTextAction(_:)), keyEquivalent: "v")
        pastePlainTextItem.keyEquivalentModifierMask = [.command, .option, .shift]
        editMenu.addItem(withTitle: FolioL10n.text("全选", "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: FolioL10n.text("查找...", "Find..."), action: #selector(findAction(_:)), keyEquivalent: "f")
        let findAndReplaceItem = editMenu.addItem(withTitle: FolioL10n.text("查找和替换...", "Find and Replace..."), action: #selector(findAndReplaceAction(_:)), keyEquivalent: "f")
        findAndReplaceItem.keyEquivalentModifierMask = [.command, .option]
        let findNextItem = editMenu.addItem(withTitle: FolioL10n.text("查找下一个", "Find Next"), action: #selector(findNextAction(_:)), keyEquivalent: "g")
        _ = findNextItem
        let findPrevItem = editMenu.addItem(withTitle: FolioL10n.text("查找上一个", "Find Previous"), action: #selector(findPreviousAction(_:)), keyEquivalent: "G")
        findPrevItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: FolioL10n.text("切换注释", "Toggle Comment"), action: #selector(toggleCommentAction(_:)), keyEquivalent: "/")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // 4. Format Menu (格式)
        let formatMenuItem = NSMenuItem()
        let formatMenu = NSMenu(title: FolioL10n.text("格式", "Format"))
        formatMenu.addItem(withTitle: FolioL10n.text("粗体", "Bold"), action: #selector(formatBoldAction(_:)), keyEquivalent: "b")
        formatMenu.addItem(withTitle: FolioL10n.text("斜体", "Italic"), action: #selector(formatItalicAction(_:)), keyEquivalent: "i")
        formatMenu.addItem(withTitle: FolioL10n.text("下划线", "Underline"), action: #selector(formatUnderlineAction(_:)), keyEquivalent: "u")
        let strikeItem = formatMenu.addItem(withTitle: FolioL10n.text("删除线", "Strikethrough"), action: #selector(formatStrikethroughAction(_:)), keyEquivalent: "X")
        strikeItem.keyEquivalentModifierMask = [.command, .shift]
        let codeItem = formatMenu.addItem(withTitle: FolioL10n.text("行内代码", "Inline Code"), action: #selector(formatCodeAction(_:)), keyEquivalent: "`")
        codeItem.keyEquivalentModifierMask = [.control]
        let highlightItem = formatMenu.addItem(withTitle: FolioL10n.text("高亮标记", "Highlight"), action: #selector(formatHighlightAction(_:)), keyEquivalent: "H")
        highlightItem.keyEquivalentModifierMask = [.command, .shift]
        formatMenu.addItem(withTitle: FolioL10n.text("插入链接...", "Insert Link..."), action: #selector(formatLinkAction(_:)), keyEquivalent: "k")
        formatMenu.addItem(.separator())
        formatMenu.addItem(withTitle: FolioL10n.text("清除格式", "Clear Formatting"), action: #selector(formatClearAction(_:)), keyEquivalent: "\\")
        formatMenuItem.submenu = formatMenu
        mainMenu.addItem(formatMenuItem)

        // 5. Insert Menu (插入)
        let insertMenuItem = NSMenuItem()
        let insertMenu = NSMenu(title: FolioL10n.text("插入", "Insert"))
        insertMenu.addItem(withTitle: FolioL10n.text("一级标题 (H1)", "Heading 1 (H1)"), action: #selector(insertH1Action(_:)), keyEquivalent: "")
        insertMenu.addItem(withTitle: FolioL10n.text("二级标题 (H2)", "Heading 2 (H2)"), action: #selector(insertH2Action(_:)), keyEquivalent: "")
        insertMenu.addItem(withTitle: FolioL10n.text("三级标题 (H3)", "Heading 3 (H3)"), action: #selector(insertH3Action(_:)), keyEquivalent: "")
        insertMenu.addItem(withTitle: FolioL10n.text("段落", "Paragraph"), action: #selector(insertParagraphAction(_:)), keyEquivalent: "")
        insertMenu.addItem(.separator())
        insertMenu.addItem(withTitle: FolioL10n.text("无序列表", "Bulleted List"), action: #selector(insertBulletListAction(_:)), keyEquivalent: "")
        insertMenu.addItem(withTitle: FolioL10n.text("有序列表", "Numbered List"), action: #selector(insertNumberedListAction(_:)), keyEquivalent: "")
        insertMenu.addItem(withTitle: FolioL10n.text("待办清单", "To-Do List"), action: #selector(insertTodoListAction(_:)), keyEquivalent: "")
        insertMenu.addItem(.separator())
        insertMenu.addItem(withTitle: FolioL10n.text("提示框 Callout", "Callout Box"), action: #selector(insertCalloutAction(_:)), keyEquivalent: "")
        insertMenu.addItem(withTitle: FolioL10n.text("代码块", "Code Block"), action: #selector(insertCodeBlockAction(_:)), keyEquivalent: "")
        insertMenu.addItem(withTitle: FolioL10n.text("表格 (3×3)", "Table (3×3)"), action: #selector(insertTableAction(_:)), keyEquivalent: "")
        insertMenu.addItem(withTitle: FolioL10n.text("折叠块 Details", "Details Block"), action: #selector(insertDetailsAction(_:)), keyEquivalent: "")
        insertMenu.addItem(withTitle: FolioL10n.text("分割线 HR", "Horizontal Rule"), action: #selector(insertHorizontalRuleAction(_:)), keyEquivalent: "")
        insertMenu.addItem(withTitle: FolioL10n.text("图片...", "Image..."), action: #selector(insertImageAction(_:)), keyEquivalent: "")
        insertMenuItem.submenu = insertMenu
        mainMenu.addItem(insertMenuItem)

        // 6. View Menu (视图)
        let viewMenuItem = NSMenuItem()
        let viewMenu = NSMenu(title: FolioL10n.text("视图", "View"))
        viewMenu.addItem(withTitle: FolioL10n.text("源码模式", "Source Mode"), action: #selector(switchToSourceModeAction(_:)), keyEquivalent: "1")
        viewMenu.addItem(withTitle: FolioL10n.text("分屏模式", "Split Mode"), action: #selector(switchToSplitModeAction(_:)), keyEquivalent: "2")
        viewMenu.addItem(withTitle: FolioL10n.text("阅读模式", "Read Mode"), action: #selector(switchToReadModeAction(_:)), keyEquivalent: "3")
        viewMenu.addItem(withTitle: FolioL10n.text("切换可视化编辑", "Toggle Visual Editing"), action: #selector(toggleVisualEditingAction(_:)), keyEquivalent: "e")
        let previewItem = viewMenu.addItem(withTitle: FolioL10n.text("切换阅读 / 编辑 (兼容)", "Toggle Read / Edit (Legacy)"), action: #selector(togglePreviewModeAction(_:)), keyEquivalent: "P")
        previewItem.keyEquivalentModifierMask = [.command, .shift]
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: FolioL10n.text("返回上一位置", "Navigate Back"), action: #selector(navigateBackAction(_:)), keyEquivalent: "[")
        viewMenu.addItem(withTitle: FolioL10n.text("前进下一位置", "Navigate Forward"), action: #selector(navigateForwardAction(_:)), keyEquivalent: "]")
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: FolioL10n.text("切换侧边栏", "Toggle Sidebar"), action: #selector(toggleSidebarAction(_:)), keyEquivalent: "0")
        let inspectorItem = viewMenu.addItem(withTitle: FolioL10n.text("切换检查器", "Toggle Inspector"), action: #selector(toggleInspectorAction(_:)), keyEquivalent: "i")
        inspectorItem.keyEquivalentModifierMask = [.command, .option]
        let designOverlayItem = viewMenu.addItem(
            withTitle: FolioL10n.text("显示元素线框与盒模型", "Show Element Wireframe & Box Model"),
            action: #selector(toggleDesignOverlayAction(_:)),
            keyEquivalent: "b"
        )
        designOverlayItem.keyEquivalentModifierMask = [.command, .option]
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: FolioL10n.text("放大", "Zoom In"), action: #selector(zoomInAction(_:)), keyEquivalent: "=")
        viewMenu.addItem(withTitle: FolioL10n.text("缩小", "Zoom Out"), action: #selector(zoomOutAction(_:)), keyEquivalent: "-")
        let resetZoomItem = viewMenu.addItem(withTitle: FolioL10n.text("实际大小", "Actual Size"), action: #selector(zoomResetAction(_:)), keyEquivalent: "0")
        resetZoomItem.keyEquivalentModifierMask = [.command, .option]
        viewMenuItem.submenu = viewMenu
        mainMenu.addItem(viewMenuItem)

        // 7. Window Menu (窗口)
        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: FolioL10n.text("窗口", "Window"))
        windowMenu.addItem(withTitle: FolioL10n.text("最小化", "Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: FolioL10n.text("缩放", "Zoom"), action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: FolioL10n.text("切换下一个窗口/标签页", "Cycle to Next Window / Tab"), action: #selector(cycleNextDocumentWindowAction(_:)), keyEquivalent: "`")
        let prevCycleItem = windowMenu.addItem(withTitle: FolioL10n.text("切换上一个窗口/标签页", "Cycle to Previous Window / Tab"), action: #selector(cyclePreviousDocumentWindowAction(_:)), keyEquivalent: "`")
        prevCycleItem.keyEquivalentModifierMask = [.command, .shift]
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: FolioL10n.text("显示/隐藏标签页栏", "Show/Hide Tab Bar"), action: #selector(NSWindow.toggleTabBar(_:)), keyEquivalent: "")
        let prevTabItem = windowMenu.addItem(withTitle: FolioL10n.text("显示上一个标签页", "Select Previous Tab"), action: #selector(NSWindow.selectPreviousTab(_:)), keyEquivalent: "[")
        prevTabItem.keyEquivalentModifierMask = [.command, .shift]
        let nextTabItem = windowMenu.addItem(withTitle: FolioL10n.text("显示下一个标签页", "Select Next Tab"), action: #selector(NSWindow.selectNextTab(_:)), keyEquivalent: "]")
        nextTabItem.keyEquivalentModifierMask = [.command, .shift]
        windowMenu.addItem(withTitle: FolioL10n.text("将标签页移到新窗口", "Move Tab to New Window"), action: #selector(NSWindow.moveTabToNewWindow(_:)), keyEquivalent: "")
        windowMenu.addItem(withTitle: FolioL10n.text("合并所有窗口", "Merge All Windows"), action: #selector(NSWindow.mergeAllWindows(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: FolioL10n.text("前置全部窗口", "Bring All to Front"), action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        // 8. Help Menu (帮助)
        let helpMenuItem = NSMenuItem()
        let helpMenu = NSMenu(title: FolioL10n.text("帮助", "Help"))
        helpMenu.addItem(withTitle: FolioL10n.text("Folio 快速指南", "Folio Quick Guide"), action: #selector(showHelpAction(_:)), keyEquivalent: "?")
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
        win.title = FolioL10n.text("Folio 偏好设置", "Folio Settings")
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
        win.title = FolioL10n.text("新建总结文档", "New Summary Document")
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
        panel.prompt = FolioL10n.text("选择总结目录", "Select Summary Folder")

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
        if menuItem.action == #selector(toggleDesignOverlayAction(_:)) {
            menuItem.state = (activeMainWindowController?.workspaceState.isDesignOverlayEnabled ?? AppPreferences.shared.showDesignOverlay) ? .on : .off
            return true
        }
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
            let emptyItem = NSMenuItem(title: FolioL10n.text("无最近打开的文档", "No Recent Documents"), action: nil, keyEquivalent: "")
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
            title: FolioL10n.text("清除菜单", "Clear Menu"),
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
        panel.prompt = FolioL10n.text("插入图片", "Insert Image")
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

    @objc public func toggleDesignOverlayAction(_ sender: Any?) {
        activeMainWindowController?.toggleDesignOverlayAction(sender)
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
        alert.messageText = FolioL10n.text("Folio 原生 HTML 总结编辑器", "Folio Native HTML Summary Editor")
        alert.informativeText = FolioL10n.text("""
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
        • ⌥⌘B：显示/隐藏画布元素线框与盒模型
        • ⌘= / ⌘- / ⌥⌘0：放大 / 缩小 / 实际大小
        • 文件菜单支持「打包为单文件 HTML」与「导出为高清长图 PNG」
        """, """
        Shortcuts & Interactions Quick Reference:
        • ⌘1 / ⌘2 / ⌘3: Source Mode / Split Mode / Read Mode
        • ⌘E: Toggle Visual Editing Mode
        • ⌃⌘H / ⌃⌘S: Version History & Diff / Create Version Snapshot
        • Double-click body (Read Mode): Enter editing and position cursor
        • Click image (Edit Mode): Show image toolbar and transparent PNG export
        • ⌘ + Click: Bidirectional preview ↔ source navigation (and right-click "Locate in Preview")
        • ⌘F / ⌥⌘F: Find / Find and Replace
        • ⌘G / ⇧⌘G: Find Next / Find Previous
        • ⌘/: Toggle comment in source
        • ⌘B / ⌘I / ⌘U / ⇧⌘X / ⇧⌘H / ⌘K: Bold / Italic / Underline / Strikethrough / Highlight / Link
        • ⌃`: Inline Code
        • ⌘` / ⇧⌘`: Cycle Next / Previous document window and tab
        • Drag window title bar to another window to merge into tabs
        • ⇧⌥⌘V: Paste and Match Style (plain text)
        • ⌘[ / ⌘]: Navigate Back / Forward
        • ⌘0 / ⌥⌘I: Toggle Sidebar / Toggle Inspector
        • ⌥⌘B: Show / Hide Canvas Element Wireframe & Box Model
        • ⌘= / ⌘- / ⌥⌘0: Zoom In / Zoom Out / Actual Size
        • File menu supports "Bundle as Single-File HTML" and "Export as Full-Page PNG"
        """)
        alert.runModal()
    }
}
