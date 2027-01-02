import AppKit
import Combine
import SwiftUI
import WebKit
import UniformTypeIdentifiers
import FolioCore

public final class MainWindowController: NSWindowController, NSWindowDelegate {

    public weak var htmlDocument: HTMLDocument?

    public let workspaceState = WorkspaceState()
    public let sidebarViewModel = SidebarViewModel()
    public let inspectorViewModel = InspectorViewModel()

    public var webEditorVC: WebEditorViewController?
    public var sourceEditorVC: SourceEditorViewController?

    public var isCurrentlyPreviewMode: Bool {
        return !workspaceState.isVisualEditing
    }

    public var currentViewMode: AppPreferences.ViewMode {
        get {
            switch workspaceState.layoutMode {
            case .source:
                return .source
            case .split:
                return .split
            case .read:
                return workspaceState.isVisualEditing ? .edit : .read
            }
        }
        set {
            switch newValue {
            case .source:
                switchToLayoutMode(.source)
            case .split:
                switchToLayoutMode(.split)
            case .edit, .design:
                switchToLayoutMode(.read)
                if !workspaceState.isVisualEditing {
                    toggleVisualEditing()
                }
            case .read:
                switchToLayoutMode(.read)
                if workspaceState.isVisualEditing {
                    toggleVisualEditing()
                }
            }
        }
    }

    private var isSyncingSourceToVisual: Bool = false
    private var isSyncingVisualToSource: Bool = false
    private var lastSyncedSourceVersion: UInt64 = .max
    private var pendingSourceRefreshWorkItem: DispatchWorkItem?
    private var versionHistorySheetWindow: NSWindow?
    private var versionHistoryCloseObserver: NSObjectProtocol?
    private var securityReviewSheetWindow: NSWindow?
    private var hasPresentedInitialSecurityPrompt: Bool = false
    private var lastObservedDesignOverlayEnabled: Bool? = nil
    private var cancellables = Set<AnyCancellable>()
    private var tabBarObserver: NSKeyValueObservation?
    private weak var observedTabGroup: NSWindowTabGroup?
    private var chromeProbeView: TitlebarGeometryProbeView?

    public init(document: HTMLDocument) {
        self.htmlDocument = document

        let window = NSWindow(
            contentRect: NSRect(x: 120, y: 120, width: FolioMetrics.defaultWindowWidth, height: FolioMetrics.defaultWindowHeight),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.minSize = NSSize(width: 780, height: 520)
        window.title = document.displayName
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.tabbingIdentifier = "FolioDocumentWindow"
        window.tab.title = document.displayName

        super.init(window: window)

        window.delegate = self
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handlePreferencesDidChange),
            name: .folioPreferencesDidChange,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleLanguageDidChange(_:)),
            name: .folioLanguageDidChange,
            object: nil
        )
        applyWindowOpenModePreference()

        setupEditor()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        invalidateTimers()
    }

    private func invalidateTimers() {
        pendingSourceRefreshWorkItem?.cancel()
        pendingSourceRefreshWorkItem = nil
        cssDebounceTimer?.invalidate()
        cssDebounceTimer = nil
        rootVarDebounceTimer?.invalidate()
        rootVarDebounceTimer = nil
        classRuleDebounceTimer?.invalidate()
        classRuleDebounceTimer = nil
        lastObservedDesignOverlayEnabled = nil
        cancellables.removeAll()
        tabBarObserver?.invalidate()
        tabBarObserver = nil
        observedTabGroup = nil
        chromeProbeView?.onGeometryUpdate = nil
        chromeProbeView = nil
    }

    public func windowWillClose(_ notification: Notification) {
        invalidateTimers()
        if let win = window {
            WindowMergeCoordinator.shared.cancelDragIfNeeded(for: win)
        }
        if let observer = versionHistoryCloseObserver {
            NotificationCenter.default.removeObserver(observer)
            versionHistoryCloseObserver = nil
        }
        if let historyWin = versionHistorySheetWindow {
            historyWin.close()
            historyWin.contentViewController = nil
            versionHistorySheetWindow = nil
        }
        if let sheetWin = securityReviewSheetWindow {
            if let parent = window, parent.sheets.contains(sheetWin) {
                parent.endSheet(sheetWin)
            }
            sheetWin.orderOut(nil)
            sheetWin.contentViewController = nil
            securityReviewSheetWindow = nil
        }
        webEditorVC?.cleanup()
    }

    @objc private func handlePreferencesDidChange() {
        DispatchQueue.main.async { [weak self] in
            self?.applyWindowOpenModePreference()
            let showDesignOverlay = AppPreferences.shared.showDesignOverlay
            if self?.workspaceState.isDesignOverlayEnabled != showDesignOverlay {
                self?.workspaceState.isDesignOverlayEnabled = showDesignOverlay
            }
        }
    }

    @objc private func handleLanguageDidChange(_ notification: Notification) {
        if !Thread.isMainThread {
            DispatchQueue.main.async { [weak self] in
                self?.handleLanguageDidChange(notification)
            }
            return
        }
        workspaceState.languageRevision &+= 1
        syncDocumentStatus()
        let documentTitle = htmlDocument?.displayName ?? FolioL10n.text("未命名", "Untitled")
        if versionHistorySheetWindow != nil {
            versionHistorySheetWindow?.title = FolioL10n.text("历史版本与对比 · \(documentTitle)", "Version History & Diff · \(documentTitle)")
        }
        if securityReviewSheetWindow != nil {
            securityReviewSheetWindow?.title = FolioL10n.text("安全检查 · \(documentTitle)", "Security Check · \(documentTitle)")
        }
        webEditorVC?.setLanguage(FolioL10n.languageCode)
    }

    public func applyWindowOpenModePreference() {
        switch AppPreferences.shared.windowOpenMode {
        case .tabbedSingleWindow:
            window?.tabbingMode = .preferred
        case .separateWindows:
            window?.tabbingMode = .disallowed
        case .hybrid:
            window?.tabbingMode = .automatic
        }
    }

    @objc private func handleWindowChromeNotification(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            self?.syncWindowChromeState()
        }
    }

    @MainActor
    private func syncWindowChromeState(reportedSafeAreaTop: Double? = nil) {
        if window?.tabGroup !== observedTabGroup {
            tabBarObserver?.invalidate()
            tabBarObserver = nil
            observedTabGroup = window?.tabGroup
            if let tabGroup = observedTabGroup {
                tabBarObserver = tabGroup.observe(\.isTabBarVisible, options: [.new]) { [weak self] _, _ in
                    DispatchQueue.main.async {
                        self?.syncWindowChromeState()
                    }
                }
            }
        }

        let isTabBar = window?.tabGroup?.isTabBarVisible ?? false
        let isFull = window?.styleMask.contains(.fullScreen) ?? false
        let safeTop = reportedSafeAreaTop ?? Double(chromeProbeView?.safeAreaInsets.top ?? window?.contentView?.safeAreaInsets.top ?? 0)

        if workspaceState.isTabBarVisible != isTabBar {
            workspaceState.isTabBarVisible = isTabBar
        }
        if workspaceState.isFullScreen != isFull {
            workspaceState.isFullScreen = isFull
        }
        if workspaceState.titlebarSafeAreaTop != safeTop {
            workspaceState.titlebarSafeAreaTop = safeTop
        }

        let chromeLayout = WindowChromeMetrics.layout(
            isTabBarVisible: isTabBar,
            isFullScreen: isFull,
            reportedSafeAreaTop: safeTop
        )
        let targetVisibility: NSWindow.TitleVisibility = chromeLayout.showsNativeWindowTitle ? .visible : .hidden
        if let win = window, win.titleVisibility != targetVisibility {
            win.titleVisibility = targetVisibility
        }
    }

    public func windowDidMove(_ notification: Notification) {
        guard let win = window, (NSEvent.pressedMouseButtons & 1) != 0 else { return }
        WindowMergeCoordinator.shared.updateDragHover(for: win)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupEditor() {
        guard let htmlDocument else { return }
        let web = WebEditorViewController(document: htmlDocument)
        self.webEditorVC = web

        let src = SourceEditorViewController()
        self.sourceEditorVC = src

        // Host root view
        let workspaceView = FolioWorkspaceView(
            state: workspaceState,
            sidebarViewModel: sidebarViewModel,
            inspectorViewModel: inspectorViewModel,
            sourceVC: src,
            webVC: web
        )
        let hostingController = NSHostingController(rootView: workspaceView)
        hostingController.sizingOptions = []
        window?.contentViewController = hostingController
        window?.setContentSize(NSSize(width: FolioMetrics.defaultWindowWidth, height: FolioMetrics.defaultWindowHeight))
        window?.center()

        let probeView = TitlebarGeometryProbeView()
        probeView.translatesAutoresizingMaskIntoConstraints = false
        probeView.onGeometryUpdate = { [weak self] topInset in
            self?.syncWindowChromeState(reportedSafeAreaTop: topInset)
        }
        hostingController.view.addSubview(probeView)
        NSLayoutConstraint.activate([
            probeView.topAnchor.constraint(equalTo: hostingController.view.topAnchor),
            probeView.leadingAnchor.constraint(equalTo: hostingController.view.leadingAnchor),
            probeView.widthAnchor.constraint(equalToConstant: 1),
            probeView.heightAnchor.constraint(equalToConstant: 1)
        ])
        self.chromeProbeView = probeView

        if let win = window {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleWindowChromeNotification(_:)),
                name: NSWindow.didEnterFullScreenNotification,
                object: win
            )
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleWindowChromeNotification(_:)),
                name: NSWindow.didExitFullScreenNotification,
                object: win
            )
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleWindowChromeNotification(_:)),
                name: NSWindow.didBecomeKeyNotification,
                object: win
            )
        }
        syncWindowChromeState()

        // Read default view mode preference
        workspaceState.isDesignOverlayEnabled = AppPreferences.shared.showDesignOverlay
        let defaultMode = AppPreferences.shared.defaultViewMode
        switch defaultMode {
        case .read:
            workspaceState.layoutMode = .read
            workspaceState.isVisualEditing = false
        case .split:
            workspaceState.layoutMode = .split
            workspaceState.isVisualEditing = false
        case .edit, .design:
            workspaceState.layoutMode = .read
            workspaceState.isVisualEditing = true
        case .source:
            workspaceState.layoutMode = .source
            workspaceState.isVisualEditing = false
        }

        // WorkspaceState Callbacks
        workspaceState.onSelectLayoutMode = { [weak self] mode in
            self?.switchToLayoutMode(mode)
        }
        workspaceState.onToggleVisualEditing = { [weak self] in
            self?.toggleVisualEditing()
        }
        workspaceState.onToggleDesignOverlay = { [weak self] in
            self?.toggleDesignOverlayAction(nil)
        }
        workspaceState.onSetDesignOverlay = { [weak self] enabled in
            self?.setDesignOverlayEnabled(enabled)
        }
        workspaceState.onSelectReadingAppearance = { [weak self] appearance in
            self?.webEditorVC?.setReadingAppearance(appearance)
        }
        workspaceState.onCopySource = { [weak self] in
            self?.copySourceToPasteboard()
        }
        workspaceState.onFormatSource = { [weak self] in
            self?.sourceEditorVC?.formatHTML()
        }
        workspaceState.onZoomIn = { [weak self] in
            self?.webEditorVC?.zoomIn()
        }
        workspaceState.onZoomOut = { [weak self] in
            self?.webEditorVC?.zoomOut()
        }
        workspaceState.onZoomReset = { [weak self] in
            self?.webEditorVC?.zoomReset()
        }
        workspaceState.onFindQueryChanged = { [weak self] query in
            guard let self = self else { return }
            self.webEditorVC?.findInPage(query) { [weak self] current, total in
                self?.workspaceState.findCurrentMatch = current
                self?.workspaceState.findTotalMatches = total
            }
        }
        workspaceState.onFindNext = { [weak self] in
            guard let self = self else { return }
            self.webEditorVC?.findNext { [weak self] current, total in
                self?.workspaceState.findCurrentMatch = current
                self?.workspaceState.findTotalMatches = total
            }
        }
        workspaceState.onFindPrevious = { [weak self] in
            guard let self = self else { return }
            self.webEditorVC?.findPrevious { [weak self] current, total in
                self?.workspaceState.findCurrentMatch = current
                self?.workspaceState.findTotalMatches = total
            }
        }
        workspaceState.onReplaceCurrent = { [weak self] in
            guard let self = self else { return }
            let replacement = self.workspaceState.replaceQuery
            self.webEditorVC?.replaceCurrent(replacement) { [weak self] current, total in
                self?.workspaceState.findCurrentMatch = current
                self?.workspaceState.findTotalMatches = total
            }
        }
        workspaceState.onReplaceAll = { [weak self] in
            guard let self = self else { return }
            let replacement = self.workspaceState.replaceQuery
            self.webEditorVC?.replaceAll(replacement) { [weak self] _ in
                self?.workspaceState.findCurrentMatch = 0
                self?.workspaceState.findTotalMatches = 0
            }
        }
        workspaceState.onCloseFind = { [weak self] in
            self?.webEditorVC?.clearFind()
            self?.workspaceState.findQuery = ""
            self?.workspaceState.replaceQuery = ""
            self?.workspaceState.isReplaceVisible = false
            self?.workspaceState.findCurrentMatch = 0
            self?.workspaceState.findTotalMatches = 0
        }
        workspaceState.onReloadExternal = { [weak self] in
            self?.htmlDocument?.reloadFromDisk()
        }
        workspaceState.onIgnoreExternal = {
            // Ignore external change
        }
        workspaceState.onOpenVersionHistory = { [weak self] in
            self?.showVersionHistorySheet()
        }
        workspaceState.onSelectBreadcrumbIndex = { [weak self] index in
            self?.webEditorVC?.selectBreadcrumbElement(at: index)
        }
        Publishers.CombineLatest(
            workspaceState.$isDesignOverlayEnabled.removeDuplicates(),
            workspaceState.$layoutMode.removeDuplicates()
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] isDesignOverlayEnabled, layoutMode in
            guard let self = self else { return }
            let activeDesign = isDesignOverlayEnabled && layoutMode != .source
            let shouldAnnounce: Bool
            if let previous = self.lastObservedDesignOverlayEnabled {
                shouldAnnounce = (previous != isDesignOverlayEnabled) && (layoutMode != .source)
            } else {
                shouldAnnounce = false
            }
            self.lastObservedDesignOverlayEnabled = isDesignOverlayEnabled
            self.webEditorVC?.setDesignOverlayEnabled(activeDesign, announce: shouldAnnounce)
        }
        .store(in: &cancellables)
        workspaceState.onSelectSecurityPolicy = { [weak self] policy, remember in
            self?.htmlDocument?.applySecurityPolicy(policy, rememberForFile: remember)
        }
        workspaceState.onShowSecurityReport = { [weak self] in
            self?.presentSecurityReviewSheet(isInitialPrompt: false)
        }
        workspaceState.onRenameDocument = { [weak self] newName in
            guard let self = self, let doc = self.htmlDocument else { return nil }
            if doc.fileURL != nil {
                do {
                    _ = try doc.renameFile(to: newName)
                    if let folderURL = self.sidebarViewModel.folderURL {
                        self.loadFolder(folderURL)
                    }
                    self.syncDocumentStatus()
                    return nil
                } catch {
                    return error.localizedDescription
                }
            } else {
                let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    return FileRenameError.emptyName.localizedDescription
                }
                if trimmed.contains(where: { $0 == "/" || $0 == "\\" || $0 == ":" || $0 == "\0" || $0.isNewline }) || trimmed == "." || trimmed == ".." {
                    return FileRenameError.invalidCharacters.localizedDescription
                }
                let stem = FileRenameHelper.stem(for: trimmed)
                let defaultFilename = "\(stem).html"

                let savePanel = NSSavePanel()
                savePanel.nameFieldStringValue = defaultFilename
                savePanel.allowedContentTypes = [.html]
                savePanel.prompt = FolioL10n.text("存储", "Save")

                let handleResponse: (NSApplication.ModalResponse) -> Void = { [weak self] response in
                    guard response == .OK, let targetURL = savePanel.url else { return }
                    self?.htmlDocument?.save(to: targetURL, ofType: "public.html", for: .saveAsOperation) { [weak self] error in
                        if error == nil {
                            DispatchQueue.main.async {
                                if let folderURL = self?.sidebarViewModel.folderURL {
                                    self?.loadFolder(folderURL)
                                }
                                self?.syncDocumentStatus()
                            }
                        }
                    }
                }

                if let window = self.window {
                    savePanel.beginSheetModal(for: window, completionHandler: handleResponse)
                } else {
                    savePanel.begin(completionHandler: handleResponse)
                }
                return nil
            }
        }

        // Source change handler
        src.onTextDidChange = { [weak self] newSource in
            guard let self = self, let doc = self.htmlDocument else { return }
            guard !self.isSyncingVisualToSource else { return }
            self.isSyncingSourceToVisual = true
            doc.updateFullSource(newSource, origin: .source, registerUndo: true)
            self.lastSyncedSourceVersion = doc.contentVersion
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                self.isSyncingSourceToVisual = false
            }
        }

        src.onStatsChanged = { [weak self] _, chars in
            guard let self = self else { return }
            self.workspaceState.charCount = chars
        }

        // Sidebar ViewModel callbacks
        sidebarViewModel.onSelectHeading = { [weak self] id in
            self?.webEditorVC?.scrollToHeading(id: id)
        }
        sidebarViewModel.onSelectAnnotation = { [weak self] index in
            self?.webEditorVC?.scrollToAnnotation(index: index)
        }
        sidebarViewModel.onDeleteAnnotation = { [weak self] index in
            self?.deleteAnnotation(at: index)
        }
        sidebarViewModel.onOpenFile = { url in
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, _ in }
        }
        sidebarViewModel.onOpenFolderPrompt = {
            NSApp.sendAction(#selector(AppDelegate.openFolderAction(_:)), to: nil, from: nil)
        }

        // Source Editor locate in preview callback
        src.onLocateInPreview = { [weak self] hint in
            self?.locateSourceHintInPreview(hint)
        }

        // Inspector ViewModel callbacks
        inspectorViewModel.onUpdateElement = { [weak self] newID, newClasses, newStyles in
            self?.handleInspectorElementUpdate(newID: newID, newClasses: newClasses, newStyles: newStyles)
        }
        inspectorViewModel.onUpdateCSS = { [weak self] blockIdx, newCSS in
            self?.handleInspectorCSSUpdate(blockIndex: blockIdx, newCSS: newCSS)
        }
        inspectorViewModel.onAppendCSSBlock = { [weak self] in
            self?.handleAppendCSSBlock()
        }
        inspectorViewModel.onUpdateRootVariable = { [weak self] name, newValue in
            self?.handleInspectorRootVariableUpdate(name: name, newValue: newValue)
        }
        inspectorViewModel.onUpdateClassRule = { [weak self] className, declarations in
            self?.handleInspectorClassRuleUpdate(className: className, declarations: declarations)
        }
        inspectorViewModel.onInsertBaseTheme = { [weak self] in
            self?.handleInsertBaseTheme()
        }

        // Initial parse of style blocks & root variables for Inspector
        let initialBlocks = StyleBlockManager.extractStyleBlocks(from: htmlDocument.model.headSection)
        inspectorViewModel.updateStyles(blocks: initialBlocks)
        let initialVars = StyleBlockManager.extractRootVariables(from: htmlDocument.model.headSection)
        inspectorViewModel.updateRootVariables(initialVars)

        // Initial sync
        let initialFullHTML = HTMLRoundTripper.recompose(model: htmlDocument.model, newBodyInnerHTML: htmlDocument.currentBodyHTML)
        src.setText(initialFullHTML)
        lastSyncedSourceVersion = htmlDocument.contentVersion
        syncDocumentStatus()
        refreshAnnotations()
        syncSecurityState(promptIfNeeded: false)
    }

    public func syncDocumentStatus() {
        guard let htmlDocument else { return }
        workspaceState.documentTitle = htmlDocument.displayName
        window?.tab.title = htmlDocument.displayName
        workspaceState.isDocumentEdited = htmlDocument.isDocumentEdited
        switch workspaceState.layoutMode {
        case .source:
            workspaceState.statusText = FolioL10n.text("源码模式", "Source Mode")
        case .split:
            workspaceState.statusText = workspaceState.isVisualEditing ? FolioL10n.text("分屏 (可视化编辑)", "Split (Visual Edit)") : FolioL10n.text("分屏 (实时预览)", "Split (Live Preview)")
        case .read:
            workspaceState.statusText = workspaceState.isVisualEditing ? FolioL10n.text("可视化编辑", "Visual Edit") : FolioL10n.text("阅读模式", "Read Mode")
        }
        if let count = sourceEditorVC?.cachedCharCount {
            workspaceState.charCount = count
        }
    }

    public func switchToLayoutMode(_ mode: WorkspaceLayoutMode) {
        guard let htmlDocument else { return }
        let previousMode = workspaceState.layoutMode
        guard previousMode != mode else { return }

        // Data synchronization before switching
        if previousMode == .source {
            if sourceEditorVC?.hasUserEditedSinceLastSync == true {
                let srcText = sourceEditorVC?.textView.string ?? ""
                let decomposed = HTMLRoundTripper.decompose(srcText)
                htmlDocument.model = decomposed
                htmlDocument.currentBodyHTML = decomposed.bodyInnerHTML
                htmlDocument.markContentModified()
                lastSyncedSourceVersion = htmlDocument.contentVersion
                sourceEditorVC?.markSynced()
                webEditorVC?.loadDocument()
            }
        }

        if mode == .source || mode == .split {
            if lastSyncedSourceVersion != htmlDocument.contentVersion {
                let fullHTML = HTMLRoundTripper.recompose(model: htmlDocument.model, newBodyInnerHTML: htmlDocument.currentBodyHTML)
                sourceEditorVC?.setText(fullHTML)
                lastSyncedSourceVersion = htmlDocument.contentVersion
            }
        }

        workspaceState.layoutMode = mode
        syncDocumentStatus()
        webEditorVC?.setSplitMode(mode == .split)

        pendingSourceRefreshWorkItem?.cancel()
        pendingSourceRefreshWorkItem = nil

        if mode == .source || mode == .split {
            // Defer lightweight highlight refresh until after the 260ms layout transition settles
            // so frame 0 does not trigger synchronous AppKit layoutSubtreeIfNeeded.
            let item = DispatchWorkItem { [weak self] in
                self?.sourceEditorVC?.rehighlightVisible()
            }
            pendingSourceRefreshWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.30, execute: item)
        }
    }

    public func toggleVisualEditing() {
        if workspaceState.isVisualEditing {
            // Exiting visual editing: first capture scroll, then request clean body, and reload with scroll restored
            webEditorVC?.captureScrollY { [weak self] savedY in
                guard let self = self else { return }
                self.webEditorVC?.requestCleanBody { [weak self] cleanBody in
                    guard let self = self, let doc = self.htmlDocument else { return }
                    doc.currentBodyHTML = cleanBody
                    doc.markContentModified()
                    let fullHTML = HTMLRoundTripper.recompose(model: doc.model, newBodyInnerHTML: cleanBody)
                    self.sourceEditorVC?.setText(fullHTML)
                    self.lastSyncedSourceVersion = doc.contentVersion
                    self.workspaceState.isVisualEditing = false
                    self.syncDocumentStatus()
                    self.webEditorVC?.loadDocument(restoreScrollY: savedY)
                }
            }
        } else {
            // Entering visual editing
            if workspaceState.layoutMode == .source {
                switchToLayoutMode(.read)
                workspaceState.isVisualEditing = true
                syncDocumentStatus()
                webEditorVC?.loadDocument()
            } else {
                webEditorVC?.captureScrollY { [weak self] savedY in
                    guard let self = self else { return }
                    self.workspaceState.isVisualEditing = true
                    self.syncDocumentStatus()
                    self.webEditorVC?.loadDocument(restoreScrollY: savedY)
                }
            }
        }
    }

    public func enterVisualEditingAtPoint(scrollY: Double, clientX: Double, clientY: Double) {
        guard !workspaceState.isVisualEditing else { return }
        if workspaceState.layoutMode == .source {
            switchToLayoutMode(.read)
        }
        workspaceState.isVisualEditing = true
        syncDocumentStatus()
        webEditorVC?.loadDocument(restoreScrollY: scrollY, caretPoint: (clientX, clientY))
    }

    public func copySourceToPasteboard() {
        guard let htmlDocument else { return }
        let cleanBody = requestCleanBodySynchronously()
        let fullHTML = HTMLRoundTripper.recompose(model: htmlDocument.model, newBodyInnerHTML: cleanBody)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(fullHTML, forType: .string)
    }

    public func switchToViewMode(_ mode: AppPreferences.ViewMode) {
        self.currentViewMode = mode
    }

    // MARK: - Undo / Redo Routing

    private func activeNativeTextViewUndoManager() -> UndoManager? {
        guard let firstResp = window?.firstResponder as? NSTextView else { return nil }
        return firstResp.undoManager
    }

    public func canPerformUndo() -> Bool {
        if let textUndo = activeNativeTextViewUndoManager() {
            return textUndo.canUndo
        }
        return htmlDocument?.undoManager?.canUndo ?? false
    }

    public func canPerformRedo() -> Bool {
        if let textUndo = activeNativeTextViewUndoManager() {
            return textUndo.canRedo
        }
        return htmlDocument?.undoManager?.canRedo ?? false
    }

    public func performUndo() {
        if let textUndo = activeNativeTextViewUndoManager() {
            if textUndo.canUndo { textUndo.undo() }
            return
        }
        if htmlDocument?.undoManager?.canUndo == true {
            htmlDocument?.undoManager?.undo()
        }
    }

    public func performRedo() {
        if let textUndo = activeNativeTextViewUndoManager() {
            if textUndo.canRedo { textUndo.redo() }
            return
        }
        if htmlDocument?.undoManager?.canRedo == true {
            htmlDocument?.undoManager?.redo()
        }
    }

    public func requestCleanBodySynchronously() -> String {
        if workspaceState.layoutMode == .source {
            let srcText = sourceEditorVC?.textView.string ?? ""
            let decomposed = HTMLRoundTripper.decompose(srcText)
            return decomposed.bodyInnerHTML
        }
        if !workspaceState.isVisualEditing {
            return htmlDocument?.currentBodyHTML ?? ""
        }
        return webEditorVC?.requestCleanBodySynchronously() ?? htmlDocument?.currentBodyHTML ?? ""
    }

    public func notifyBodyUpdatedFromUndoOrSource(_ newBody: String) {
        guard let htmlDocument, !isSyncingSourceToVisual else { return }
        isSyncingVisualToSource = true
        webEditorVC?.applyBodySnapshot(newBody)
        let fullHTML = HTMLRoundTripper.recompose(model: htmlDocument.model, newBodyInnerHTML: newBody)
        sourceEditorVC?.setText(fullHTML)
        lastSyncedSourceVersion = htmlDocument.contentVersion
        syncDocumentStatus()
        refreshAnnotations()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            self.isSyncingVisualToSource = false
        }
    }

    public func updateOutline(_ items: [OutlineItem]) {
        sidebarViewModel.outlineItems = items
    }

    public func updateActiveHeading(_ id: String) {
        sidebarViewModel.activeHeadingID = id
    }

    public func refreshInspectorStyles() {
        guard let htmlDocument else { return }
        let blocks = StyleBlockManager.extractStyleBlocks(from: htmlDocument.model.headSection)
        let rootVars = StyleBlockManager.extractRootVariables(from: htmlDocument.model.headSection)
        inspectorViewModel.updateStyles(blocks: blocks)
        inspectorViewModel.updateRootVariables(rootVars)
    }

    public func syncStyleBlocksAndInspector() {
        guard let htmlDocument else { return }
        refreshInspectorStyles()
        let blocks = StyleBlockManager.extractStyleBlocks(from: htmlDocument.model.headSection)
        webEditorVC?.updateStyleBlocks(blocks.map { $0.css })
    }

    public func reloadAfterDiskRefresh() {
        guard let htmlDocument else { return }
        let fullHTML = HTMLRoundTripper.recompose(model: htmlDocument.model, newBodyInnerHTML: htmlDocument.currentBodyHTML)
        sourceEditorVC?.setText(fullHTML)
        lastSyncedSourceVersion = htmlDocument.contentVersion
        refreshInspectorStyles()
        webEditorVC?.loadDocument()
        syncDocumentStatus()
        refreshAnnotations()
    }

    public func updateInspectorElement(tag: String, id: String, classes: [String], styles: [String: String], textSnippet: String? = nil) {
        guard let htmlDocument else { return }
        let blocks = StyleBlockManager.extractStyleBlocks(from: htmlDocument.model.headSection)
        inspectorViewModel.updateElement(tag: tag, id: id, classes: classes, styles: styles)
        inspectorViewModel.updateStyles(blocks: blocks)
        let rootVars = StyleBlockManager.extractRootVariables(from: htmlDocument.model.headSection)
        inspectorViewModel.updateRootVariables(rootVars)

        if workspaceState.layoutMode == .split && !isSyncingSourceToVisual {
            sourceEditorVC?.scrollToElement(tag: tag, elementID: id.isEmpty ? nil : id, textSnippet: textSnippet)
        }
    }

    public func inspectElementInSource(
        tag: String,
        id: String,
        classes: [String],
        href: String?,
        styles: [String: String],
        textSnippet: String?,
        outerHTMLSnippet: String?
    ) {
        guard let htmlDocument else { return }
        let blocks = StyleBlockManager.extractStyleBlocks(from: htmlDocument.model.headSection)
        inspectorViewModel.updateElement(tag: tag, id: id, classes: classes, styles: styles)
        inspectorViewModel.updateStyles(blocks: blocks)
        let rootVars = StyleBlockManager.extractRootVariables(from: htmlDocument.model.headSection)
        inspectorViewModel.updateRootVariables(rootVars)

        if workspaceState.layoutMode == .split {
            sourceEditorVC?.scrollToElement(
                tag: tag,
                elementID: id.isEmpty ? nil : id,
                classes: classes,
                href: href,
                textSnippet: textSnippet,
                outerHTMLSnippet: outerHTMLSnippet,
                selectRange: true
            )
        }
    }

    private func handleInspectorElementUpdate(newID: String, newClasses: [String], newStyles: [String: String]) {
        guard let data = try? JSONSerialization.data(withJSONObject: [
            "elementId": newID,
            "classes": newClasses,
            "inlineStyle": newStyles
        ]),
        let jsonStr = String(data: data, encoding: .utf8) else { return }

        webEditorVC?.updateSelectedElement(jsonString: jsonStr)
    }

    private var cssDebounceTimer: Timer?
    private func handleInspectorCSSUpdate(blockIndex: Int, newCSS: String) {
        guard let htmlDocument else { return }
        htmlDocument.model.headSection = StyleBlockManager.replaceStyleBlock(
            in: htmlDocument.model.headSection,
            at: blockIndex,
            with: newCSS
        )
        htmlDocument.markContentModified()

        cssDebounceTimer?.invalidate()
        cssDebounceTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: false) { [weak self] _ in
            guard let self = self, let doc = self.htmlDocument else { return }
            let blocks = StyleBlockManager.extractStyleBlocks(from: doc.model.headSection)
            self.webEditorVC?.updateStyleBlocks(blocks.map { $0.css })
            doc.updateChangeCount(.changeDone)
        }
    }

    private func handleAppendCSSBlock() {
        guard let htmlDocument else { return }
        htmlDocument.model.headSection = StyleBlockManager.appendStyleBlock(
            to: htmlDocument.model.headSection,
            css: "/* \(FolioL10n.text("自定义新样式块", "Custom style block")) */\nbody {\n}\n",
            id: "custom-style-\(Int.random(in: 100...999))"
        )
        htmlDocument.markContentModified()
        updateInspectorElement(tag: "p", id: "", classes: [], styles: [:])
        let blocks = StyleBlockManager.extractStyleBlocks(from: htmlDocument.model.headSection)
        webEditorVC?.updateStyleBlocks(blocks.map { $0.css })
        htmlDocument.updateChangeCount(.changeDone)
    }

    private var rootVarDebounceTimer: Timer?
    private func handleInspectorRootVariableUpdate(name: String, newValue: String) {
        guard let htmlDocument else { return }
        htmlDocument.model.headSection = StyleBlockManager.updateRootVariable(
            in: htmlDocument.model.headSection,
            name: name,
            newValue: newValue
        )
        htmlDocument.markContentModified()

        rootVarDebounceTimer?.invalidate()
        rootVarDebounceTimer = Timer.scheduledTimer(withTimeInterval: 0.18, repeats: false) { [weak self] _ in
            guard let self = self, let doc = self.htmlDocument else { return }
            let blocks = StyleBlockManager.extractStyleBlocks(from: doc.model.headSection)
            self.webEditorVC?.updateStyleBlocks(blocks.map { $0.css })
            self.syncSourceEditorIfActive()
            doc.updateChangeCount(.changeDone)
            let rootVars = StyleBlockManager.extractRootVariables(from: doc.model.headSection)
            self.inspectorViewModel.updateStyles(blocks: blocks)
            self.inspectorViewModel.updateRootVariables(rootVars)
        }
    }

    private var classRuleDebounceTimer: Timer?
    private func handleInspectorClassRuleUpdate(className: String, declarations: [String: String]) {
        guard let htmlDocument else { return }
        let oldBlocksCount = StyleBlockManager.extractStyleBlocks(from: htmlDocument.model.headSection).count
        htmlDocument.model.headSection = StyleBlockManager.upsertClassRule(
            in: htmlDocument.model.headSection,
            className: className,
            declarations: declarations
        )
        htmlDocument.markContentModified()

        classRuleDebounceTimer?.invalidate()
        classRuleDebounceTimer = Timer.scheduledTimer(withTimeInterval: 0.18, repeats: false) { [weak self] _ in
            guard let self = self, let doc = self.htmlDocument else { return }
            let blocks = StyleBlockManager.extractStyleBlocks(from: doc.model.headSection)
            if blocks.count > oldBlocksCount {
                self.webEditorVC?.loadDocument()
            } else {
                self.webEditorVC?.updateStyleBlocks(blocks.map { $0.css })
            }
            self.syncSourceEditorIfActive()
            doc.updateChangeCount(.changeDone)
            let rootVars = StyleBlockManager.extractRootVariables(from: doc.model.headSection)
            self.inspectorViewModel.updateStyles(blocks: blocks)
            self.inspectorViewModel.updateRootVariables(rootVars)
        }
    }

    private func handleInsertBaseTheme() {
        guard let htmlDocument else { return }
        let baseCSS = ":root {\n  --bg: #ffffff;\n  --text: #1d1d1f;\n  --accent: #0071e3;\n}\n"
        htmlDocument.model.headSection = StyleBlockManager.appendStyleBlock(
            to: htmlDocument.model.headSection,
            css: baseCSS,
            id: "theme-vars"
        )
        htmlDocument.markContentModified()
        let blocks = StyleBlockManager.extractStyleBlocks(from: htmlDocument.model.headSection)
        webEditorVC?.loadDocument()
        syncSourceEditorIfActive()
        htmlDocument.updateChangeCount(.changeDone)
        let rootVars = StyleBlockManager.extractRootVariables(from: htmlDocument.model.headSection)
        inspectorViewModel.updateStyles(blocks: blocks)
        inspectorViewModel.updateRootVariables(rootVars)
    }

    private func syncSourceEditorIfActive() {
        guard let htmlDocument else { return }
        if workspaceState.layoutMode == .split || workspaceState.layoutMode == .source {
            let fullHTML = HTMLRoundTripper.recompose(model: htmlDocument.model, newBodyInnerHTML: htmlDocument.currentBodyHTML)
            sourceEditorVC?.setText(fullHTML)
            lastSyncedSourceVersion = htmlDocument.contentVersion
            syncDocumentStatus()
        }
    }

    @objc public func toggleSidebarAction(_ sender: Any?) {
        workspaceState.isSidebarOpen.toggle()
    }

    @objc public func toggleInspectorAction(_ sender: Any?) {
        workspaceState.isInspectorOpen.toggle()
    }

    @objc public func setDesignOverlayEnabled(_ enabled: Bool) {
        workspaceState.isDesignOverlayEnabled = enabled
        if AppPreferences.shared.showDesignOverlay != enabled {
            AppPreferences.shared.showDesignOverlay = enabled
            NotificationCenter.default.post(name: .folioPreferencesDidChange, object: nil)
        }
    }

    @objc public func toggleDesignOverlayAction(_ sender: Any?) {
        setDesignOverlayEnabled(!workspaceState.isDesignOverlayEnabled)
    }

    @objc public func togglePreviewAction(_ sender: Any?) {
        toggleVisualEditing()
    }

    public func showFindInterface() {
        if workspaceState.layoutMode == .source {
            let item = NSMenuItem()
            item.tag = NSTextFinder.Action.showFindInterface.rawValue
            sourceEditorVC?.textView.performFindPanelAction(item)
        } else {
            workspaceState.isFindBarVisible = true
            let currentQuery = workspaceState.findQuery
            if !currentQuery.isEmpty {
                webEditorVC?.findInPage(currentQuery) { [weak self] current, total in
                    self?.workspaceState.findCurrentMatch = current
                    self?.workspaceState.findTotalMatches = total
                }
            }
        }
    }

    public func findNextAction() {
        if workspaceState.layoutMode == .source {
            let item = NSMenuItem()
            item.tag = NSTextFinder.Action.nextMatch.rawValue
            sourceEditorVC?.textView.performFindPanelAction(item)
        } else {
            if !workspaceState.isFindBarVisible {
                showFindInterface()
            } else {
                webEditorVC?.findNext { [weak self] current, total in
                    self?.workspaceState.findCurrentMatch = current
                    self?.workspaceState.findTotalMatches = total
                }
            }
        }
    }

    public func findPreviousAction() {
        if workspaceState.layoutMode == .source {
            let item = NSMenuItem()
            item.tag = NSTextFinder.Action.previousMatch.rawValue
            sourceEditorVC?.textView.performFindPanelAction(item)
        } else {
            if !workspaceState.isFindBarVisible {
                showFindInterface()
            } else {
                webEditorVC?.findPrevious { [weak self] current, total in
                    self?.workspaceState.findCurrentMatch = current
                    self?.workspaceState.findTotalMatches = total
                }
            }
        }
    }

    public func showFindAndReplaceInterface() {
        if workspaceState.layoutMode == .source {
            let item = NSMenuItem()
            item.tag = NSTextFinder.Action.showReplaceInterface.rawValue
            sourceEditorVC?.textView.performFindPanelAction(item)
        } else {
            workspaceState.isFindBarVisible = true
            if workspaceState.isVisualEditing {
                workspaceState.isReplaceVisible = true
            }
            let currentQuery = workspaceState.findQuery
            if !currentQuery.isEmpty {
                webEditorVC?.findInPage(currentQuery) { [weak self] current, total in
                    self?.workspaceState.findCurrentMatch = current
                    self?.workspaceState.findTotalMatches = total
                }
            }
        }
    }

    public func pastePlainText() {
        if workspaceState.layoutMode == .source {
            sourceEditorVC?.textView.pasteAsPlainText(nil)
        } else if workspaceState.isVisualEditing {
            if let str = NSPasteboard.general.string(forType: .string) {
                webEditorVC?.insertPlainText(str)
            }
        }
    }

    public func hideFindBar() {
        workspaceState.isFindBarVisible = false
        workspaceState.isReplaceVisible = false
        webEditorVC?.clearFind()
        workspaceState.findCurrentMatch = 0
        workspaceState.findTotalMatches = 0
    }

    public func showExternalChangeBanner() {
        workspaceState.showExternalChangeBanner = true
    }

    public func loadFolder(_ folderURL: URL) {
        let fileManager = FileManager.default
        var htmlFiles: [URL] = []

        let resourceKeys: [URLResourceKey] = [.isDirectoryKey, .nameKey]
        if let enumerator = fileManager.enumerator(at: folderURL, includingPropertiesForKeys: resourceKeys, options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
            for case let fileURL as URL in enumerator {
                let path = fileURL.path
                if path.contains("/.git/") || path.contains("/.build/") || path.contains("/node_modules/") {
                    continue
                }
                let ext = fileURL.pathExtension.lowercased()
                if ext == "html" || ext == "htm" {
                    htmlFiles.append(fileURL)
                }
            }
        }

        htmlFiles.sort { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }

        sidebarViewModel.folderURL = folderURL
        sidebarViewModel.folderFiles = htmlFiles
        sidebarViewModel.selectedTab = 1
        workspaceState.isSidebarOpen = true
    }

    public func exportPDF() {
        guard let window = self.window, let webView = webEditorVC?.webView else { return }
        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = [.pdf]
        let baseName = htmlDocument?.fileURL?.deletingPathExtension().lastPathComponent ?? FolioL10n.text("未命名总结", "Untitled")
        savePanel.nameFieldStringValue = "\(baseName).pdf"
        savePanel.prompt = FolioL10n.text("导出为 PDF", "Export as PDF")

        savePanel.beginSheetModal(for: window) { response in
            guard response == .OK, let destinationURL = savePanel.url else { return }
            let pdfConfig = WKPDFConfiguration()
            webView.createPDF(configuration: pdfConfig) { result in
                DispatchQueue.main.async {
                    switch result {
                    case .success(let pdfData):
                        do {
                            try pdfData.write(to: destinationURL)
                        } catch {
                            let alert = NSAlert(error: error)
                            alert.beginSheetModal(for: window, completionHandler: nil)
                        }
                    case .failure(let error):
                        let alert = NSAlert(error: error)
                        alert.beginSheetModal(for: window, completionHandler: nil)
                    }
                }
            }
        }
    }

    public func printDocument() {
        guard let webView = webEditorVC?.webView else { return }
        let printInfo = NSPrintInfo.shared
        printInfo.horizontalPagination = .fit
        printInfo.isVerticallyCentered = false
        printInfo.topMargin = 36
        printInfo.bottomMargin = 36
        printInfo.leftMargin = 36
        printInfo.rightMargin = 36

        let printOp = webView.printOperation(with: printInfo)
        if let window = self.window {
            printOp.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
        } else {
            printOp.run()
        }
    }

    @objc public func navigateBackAction(_ sender: Any? = nil) {
        webEditorVC?.navigateBack()
    }

    @objc public func navigateForwardAction(_ sender: Any? = nil) {
        webEditorVC?.navigateForward()
    }

    // MARK: - Annotations & Reverse Locate

    public func refreshAnnotations() {
        guard let htmlDocument else { return }
        sidebarViewModel.annotations = HTMLHighlightPatcher.extractAnnotations(from: htmlDocument.currentBodyHTML)
    }

    public func deleteAnnotation(at index: Int) {
        guard let htmlDocument else { return }
        if let updated = HTMLHighlightPatcher.removeHighlight(in: htmlDocument.currentBodyHTML, at: index) {
            htmlDocument.updateBodyContent(updated, origin: .external, registerUndo: true)
            refreshAnnotations()
        }
    }

    public func locateSourceHintInPreview(_ hint: SourceElementHint) {
        if workspaceState.layoutMode == .source {
            switchToLayoutMode(.split)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) { [weak self] in
                self?.webEditorVC?.locateElementInPreview(hint: hint)
            }
        } else {
            webEditorVC?.locateElementInPreview(hint: hint)
        }
    }

    // MARK: - Export Single File HTML & Full Page PNG

    public func bundleSingleFileHTML() {
        guard let window = self.window, let htmlDocument else { return }
        let cleanBody = requestCleanBodySynchronously()
        let fullHTML = HTMLRoundTripper.recompose(model: htmlDocument.model, newBodyInnerHTML: cleanBody)
        let report = SingleFileBundler.bundle(html: fullHTML, baseDirectoryURL: htmlDocument.fileURL?.deletingLastPathComponent())

        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = [.html]
        let baseName = htmlDocument.fileURL?.deletingPathExtension().lastPathComponent ?? FolioL10n.text("未命名总结", "Untitled")
        savePanel.nameFieldStringValue = "\(baseName)-standalone.html"
        savePanel.prompt = FolioL10n.text("导出单文件 HTML", "Export Single-File HTML")

        savePanel.beginSheetModal(for: window) { response in
            guard response == .OK, let destinationURL = savePanel.url else { return }
            do {
                try report.bundledHTML.write(to: destinationURL, atomically: true, encoding: .utf8)
                var info = FolioL10n.text(
                    "已内联图片: \(report.inlinedImageCount) 处，CSS: \(report.inlinedCSSCount) 处，JS: \(report.inlinedJSCount) 处；跳过远程资源: \(report.skippedRemoteCount) 处。",
                    "Inlined images: \(report.inlinedImageCount), CSS: \(report.inlinedCSSCount), JS: \(report.inlinedJSCount); skipped remote resources: \(report.skippedRemoteCount)."
                )
                if !report.missingResources.isEmpty {
                    let missingPreview = report.missingResources.prefix(5).joined(separator: "\n")
                    info += FolioL10n.text(
                        "\n\n未找到以下本地资源：\n\(missingPreview)",
                        "\n\nThe following local resources were not found:\n\(missingPreview)"
                    )
                }
                let alert = NSAlert()
                alert.messageText = FolioL10n.text("单文件 HTML 打包完成", "Single-File HTML Bundle Completed")
                alert.informativeText = info
                alert.addButton(withTitle: FolioL10n.text("在访达中显示", "Show in Finder"))
                alert.addButton(withTitle: FolioL10n.text("好", "OK"))
                DispatchQueue.main.async {
                    alert.beginSheetModal(for: window) { modalResponse in
                        if modalResponse == .alertFirstButtonReturn {
                            NSWorkspace.shared.activateFileViewerSelecting([destinationURL])
                        }
                    }
                }
            } catch {
                let alert = NSAlert(error: error)
                alert.beginSheetModal(for: window, completionHandler: nil)
            }
        }
    }

    public func exportFullPagePNG() {
        guard let window = self.window else { return }
        if workspaceState.layoutMode == .source {
            let alert = NSAlert()
            alert.alertStyle = .informational
            alert.messageText = FolioL10n.text("请先切换到「阅读」或「分屏」模式后再导出高清长图。", "Please switch to Read or Split mode before exporting full-page PNG.")
            alert.addButton(withTitle: FolioL10n.text("好", "OK"))
            alert.beginSheetModal(for: window, completionHandler: nil)
            return
        }
        guard let webView = webEditorVC?.webView else { return }

        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = [.png]
        let baseName = htmlDocument?.fileURL?.deletingPathExtension().lastPathComponent ?? FolioL10n.text("未命名总结", "Untitled")
        savePanel.nameFieldStringValue = "\(baseName).png"
        savePanel.prompt = FolioL10n.text("导出高清长图 PNG", "Export Full-Page PNG")

        savePanel.beginSheetModal(for: window) { response in
            guard response == .OK, let destinationURL = savePanel.url else { return }
            WebSnapshotExporter.exportFullPagePNG(webView: webView, to: destinationURL, scale: 2.0) { result in
                DispatchQueue.main.async {
                    switch result {
                    case .success:
                        let alert = NSAlert()
                        alert.messageText = FolioL10n.text("高清长图已导出", "Full-Page PNG Exported")
                        alert.informativeText = destinationURL.lastPathComponent
                        alert.addButton(withTitle: FolioL10n.text("在访达中显示", "Show in Finder"))
                        alert.addButton(withTitle: FolioL10n.text("好", "OK"))
                        alert.beginSheetModal(for: window) { modalResponse in
                            if modalResponse == .alertFirstButtonReturn {
                                NSWorkspace.shared.activateFileViewerSelecting([destinationURL])
                            }
                        }
                    case .failure(let error):
                        let alert = NSAlert(error: error)
                        alert.beginSheetModal(for: window, completionHandler: nil)
                    }
                }
            }
        }
    }

    // MARK: - Version Snapshot & History Actions

    public func createQuickVersionSnapshot() {
        guard let window = self.window else { return }
        if htmlDocument?.fileURL == nil {
            let alert = NSAlert()
            alert.alertStyle = .informational
            alert.messageText = FolioL10n.text("请先保存文档，再创建版本快照。", "Please save the document first before creating a version snapshot.")
            alert.addButton(withTitle: FolioL10n.text("好", "OK"))
            alert.beginSheetModal(for: window, completionHandler: nil)
            return
        }

        htmlDocument?.createManualVersionSnapshot(label: nil) { [weak self] outcome in
            DispatchQueue.main.async {
                guard let self = self, let outcome = outcome else { return }
                switch outcome {
                case .created:
                    self.workspaceState.statusText = FolioL10n.text("已保存版本快照", "Version snapshot saved")
                case .deduplicated:
                    self.workspaceState.statusText = FolioL10n.text("内容未变化，已是最新快照", "No changes, already the latest snapshot")
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
                    self?.syncDocumentStatus()
                }
            }
        }
    }

    public func showVersionHistorySheet() {
        if let existing = versionHistorySheetWindow {
            existing.makeKeyAndOrderFront(nil)
            return
        }
        guard self.window != nil, let doc = self.htmlDocument else { return }

        doc.captureLatestFullHTML { [weak self] latestHTML in
            DispatchQueue.main.async {
                guard let self = self,
                      let doc = self.htmlDocument else { return }

                if let existing = self.versionHistorySheetWindow {
                    existing.makeKeyAndOrderFront(nil)
                    return
                }

                let documentTitle = doc.displayName ?? FolioL10n.text("未命名", "Untitled")
                let vm = VersionHistoryViewModel(
                    documentURL: doc.fileURL,
                    documentTitle: documentTitle,
                    currentHTML: latestHTML,
                    initialSessionHTML: doc.initialSessionHTML,
                    onRefreshSnapshots: { [weak doc] in
                        doc?.listVersionSnapshots() ?? []
                    },
                    onLoadSnapshotHTML: { [weak doc] id in
                        doc?.loadVersionSnapshotHTML(id: id)
                    },
                    onCreateManualSnapshot: { [weak doc] label, completion in
                        doc?.createManualVersionSnapshot(label: label, completion: completion)
                    },
                    onDeleteSnapshot: { [weak doc] id in
                        doc?.deleteVersionSnapshot(id: id)
                    },
                    onRestoreSnapshot: { [weak self] id, completion in
                        guard let self = self, let doc = self.htmlDocument else {
                            completion(false)
                            return
                        }
                        doc.restoreVersionSnapshot(id: id) { [weak self] success in
                            DispatchQueue.main.async {
                                guard let self = self else {
                                    completion(false)
                                    return
                                }
                                if success {
                                    self.workspaceState.statusText = FolioL10n.text("已恢复到历史版本（已自动保存回滚前备份）", "Restored to historical version (pre-restore backup auto-saved)")
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
                                        self?.syncDocumentStatus()
                                    }
                                    completion(true)
                                } else {
                                    completion(false)
                                }
                            }
                        }
                    },
                    onCaptureCurrentHTML: { [weak doc] completion in
                        doc?.captureLatestFullHTML(completion: completion)
                    },
                    onClose: { [weak self] in
                        DispatchQueue.main.async {
                            self?.versionHistorySheetWindow?.close()
                        }
                    }
                )

                let targetWidth: CGFloat = 1080
                let targetHeight: CGFloat = 680
                let contentRect: NSRect
                if let parentFrame = self.window?.frame {
                    let originX = parentFrame.midX - targetWidth / 2
                    let originY = parentFrame.midY - targetHeight / 2
                    contentRect = NSRect(x: originX, y: originY, width: targetWidth, height: targetHeight)
                } else {
                    contentRect = NSRect(x: 0, y: 0, width: targetWidth, height: targetHeight)
                }

                let historyWindow = NSWindow(
                    contentRect: contentRect,
                    styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                    backing: .buffered,
                    defer: false
                )
                historyWindow.title = FolioL10n.text("历史版本与对比 · \(documentTitle)", "Version History & Diff · \(documentTitle)")
                historyWindow.titlebarAppearsTransparent = true
                historyWindow.titleVisibility = .hidden
                historyWindow.isMovableByWindowBackground = false
                historyWindow.minSize = NSSize(width: 880, height: 560)
                historyWindow.isReleasedWhenClosed = false
                if self.window?.frame == nil {
                    historyWindow.center()
                }

                historyWindow.contentViewController = NSHostingController(rootView: VersionHistoryView(viewModel: vm))

                if let oldObserver = self.versionHistoryCloseObserver {
                    NotificationCenter.default.removeObserver(oldObserver)
                    self.versionHistoryCloseObserver = nil
                }
                self.versionHistoryCloseObserver = NotificationCenter.default.addObserver(
                    forName: NSWindow.willCloseNotification,
                    object: historyWindow,
                    queue: .main
                ) { [weak self, weak historyWindow] _ in
                    if let self = self, let observer = self.versionHistoryCloseObserver {
                        NotificationCenter.default.removeObserver(observer)
                        self.versionHistoryCloseObserver = nil
                    }
                    historyWindow?.contentViewController = nil
                    if self?.versionHistorySheetWindow === historyWindow {
                        self?.versionHistorySheetWindow = nil
                    }
                }

                self.versionHistorySheetWindow = historyWindow
                historyWindow.makeKeyAndOrderFront(nil)
            }
        }
    }

    // MARK: - Security State & Review Sheet

    public override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        if !hasPresentedInitialSecurityPrompt, htmlDocument?.shouldPromptSecurityReview == true {
            hasPresentedInitialSecurityPrompt = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                self?.presentSecurityReviewSheet(isInitialPrompt: true)
            }
        }
    }

    public func syncSecurityState(promptIfNeeded: Bool) {
        guard let doc = htmlDocument else { return }
        workspaceState.securityPolicy = doc.securityPolicy
        workspaceState.securityReport = doc.securityReport
        if promptIfNeeded && doc.shouldPromptSecurityReview {
            presentSecurityReviewSheet(isInitialPrompt: true)
        }
    }

    public func handleSecurityPolicyApplied(_ policy: DocumentSecurityPolicy, needsReload: Bool = true) {
        workspaceState.securityPolicy = policy
        if let doc = htmlDocument {
            workspaceState.securityReport = doc.securityReport
        }
        if needsReload {
            webEditorVC?.captureScrollY { [weak self] savedY in
                self?.webEditorVC?.loadDocument(restoreScrollY: savedY)
            }
        }
        workspaceState.statusText = FolioL10n.text("安全模式已切换：\(policy.title)", "Security mode switched: \(policy.title)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
            self?.syncDocumentStatus()
        }
    }

    public func presentSecurityReviewSheet(isInitialPrompt: Bool) {
        if securityReviewSheetWindow != nil { return }
        guard let window = self.window, let doc = self.htmlDocument else { return }

        let documentTitle = doc.displayName ?? FolioL10n.text("未命名", "Untitled")
        let hasSavedFileURL = (doc.fileURL != nil)
        let report = doc.securityReport
        let currentPolicy = doc.securityPolicy

        let sheetWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 320),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        sheetWindow.title = FolioL10n.text("安全检查 · \(documentTitle)", "Security Check · \(documentTitle)")
        sheetWindow.isReleasedWhenClosed = false

        let closeSheet: () -> Void = { [weak self, weak sheetWindow] in
            guard let self = self, let sheet = sheetWindow else { return }
            if self.window?.sheets.contains(sheet) == true {
                self.window?.endSheet(sheet)
            }
            sheet.orderOut(nil)
            sheet.contentViewController = nil
            if self.securityReviewSheetWindow === sheet {
                self.securityReviewSheetWindow = nil
            }
        }

        let sheetView = SecurityReviewSheetView(
            documentTitle: documentTitle,
            hasSavedFileURL: hasSavedFileURL,
            report: report,
            currentPolicy: currentPolicy,
            isInitialPrompt: isInitialPrompt,
            onChoosePolicy: { [weak self] chosenPolicy, remember in
                self?.htmlDocument?.applySecurityPolicy(chosenPolicy, rememberForFile: remember)
                closeSheet()
            },
            onDismiss: {
                closeSheet()
            }
        )

        let hostingVC = NSHostingController(rootView: sheetView)
        sheetWindow.contentViewController = hostingVC
        let fittingSize = hostingVC.view.fittingSize
        if fittingSize.width > 0 && fittingSize.height > 0 {
            sheetWindow.setContentSize(NSSize(width: max(520, fittingSize.width), height: fittingSize.height))
        }
        self.securityReviewSheetWindow = sheetWindow

        window.beginSheet(sheetWindow) { [weak self, weak sheetWindow] _ in
            guard let sheet = sheetWindow else { return }
            sheet.orderOut(nil)
            sheet.contentViewController = nil
            if self?.securityReviewSheetWindow === sheet {
                self?.securityReviewSheetWindow = nil
            }
        }
    }
}

// MARK: - Window Merge Coordinator

@MainActor
public final class WindowMergeCoordinator {
    public static let shared = WindowMergeCoordinator()

    private weak var hoveredTargetWindow: NSWindow?
    private weak var activeDraggedWindow: NSWindow?
    private var mouseUpMonitor: Any?

    public init() {}

    private func removeMouseUpMonitor() {
        if let monitor = mouseUpMonitor {
            NSEvent.removeMonitor(monitor)
            mouseUpMonitor = nil
        }
    }

    private func clearAllMergeDropTargets() {
        for win in NSApp.windows {
            if let controller = win.windowController as? MainWindowController,
               controller.workspaceState.isMergeDropTarget {
                controller.workspaceState.isMergeDropTarget = false
            }
        }
    }

    public func cancelDragIfNeeded(for closingWindow: NSWindow) {
        if activeDraggedWindow === closingWindow || hoveredTargetWindow === closingWindow {
            clearAllMergeDropTargets()
            hoveredTargetWindow = nil
            activeDraggedWindow = nil
            removeMouseUpMonitor()
        }
    }

    public func updateDragHover(for draggedWindow: NSWindow) {
        if AppPreferences.shared.windowOpenMode == .separateWindows {
            clearAllMergeDropTargets()
            hoveredTargetWindow = nil
            activeDraggedWindow = nil
            removeMouseUpMonitor()
            return
        }

        activeDraggedWindow = draggedWindow
        if mouseUpMonitor == nil {
            mouseUpMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in
                if let dragged = self?.activeDraggedWindow {
                    self?.finishDrag(for: dragged)
                } else {
                    self?.clearAllMergeDropTargets()
                    self?.removeMouseUpMonitor()
                }
                return event
            }
        }

        let mousePoint = NSEvent.mouseLocation
        let candidate = NSApp.orderedWindows.first { win in
            guard win !== draggedWindow,
                  win.isVisible,
                  win.windowController is MainWindowController,
                  (draggedWindow.tabGroup == nil || win.tabGroup !== draggedWindow.tabGroup) else {
                return false
            }
            return WindowTabCycleMath.isPointInMergeDropZone(
                point: mousePoint,
                targetWindowFrame: win.frame,
                topBannerHeight: 68.0
            )
        }

        if let target = candidate, let targetController = target.windowController as? MainWindowController {
            for win in NSApp.windows where win !== target {
                if let controller = win.windowController as? MainWindowController,
                   controller.workspaceState.isMergeDropTarget {
                    controller.workspaceState.isMergeDropTarget = false
                }
            }
            if !targetController.workspaceState.isMergeDropTarget {
                targetController.workspaceState.isMergeDropTarget = true
            }
            hoveredTargetWindow = target
        } else {
            clearAllMergeDropTargets()
            hoveredTargetWindow = nil
        }
    }

    public func finishDrag(for draggedWindow: NSWindow) {
        let targetWindow = hoveredTargetWindow
        clearAllMergeDropTargets()
        hoveredTargetWindow = nil
        activeDraggedWindow = nil
        removeMouseUpMonitor()

        guard let targetWindow,
              AppPreferences.shared.windowOpenMode != .separateWindows,
              targetWindow !== draggedWindow,
              targetWindow.isVisible,
              targetWindow.tabbingMode != .disallowed,
              draggedWindow.tabbingMode != .disallowed else {
            return
        }

        if draggedWindow.tabGroup !== targetWindow.tabGroup {
            let rawTabs = draggedWindow.tabbedWindows
            let windowsToMove = (rawTabs?.isEmpty == false) ? rawTabs! : [draggedWindow]
            for w in windowsToMove where w !== targetWindow && w.tabbingMode != .disallowed {
                targetWindow.addTabbedWindow(w, ordered: .above)
            }
            if targetWindow.tabGroup?.isTabBarVisible == false {
                targetWindow.toggleTabBar(nil)
            }
            draggedWindow.makeKeyAndOrderFront(nil)
        }
    }
}

// MARK: - Titlebar Geometry Probe

private final class TitlebarGeometryProbeView: NSView {
    var onGeometryUpdate: ((Double) -> Void)?

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        scheduleGeometryReport()
    }

    override func layout() {
        super.layout()
        scheduleGeometryReport()
    }

    private func scheduleGeometryReport() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.onGeometryUpdate?(Double(self.safeAreaInsets.top))
        }
    }
}
