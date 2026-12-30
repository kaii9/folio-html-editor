import AppKit
import WebKit
import UniformTypeIdentifiers
import FolioCore

public final class FolioWebView: WKWebView {
    public var onDropHTMLFiles: (([URL]) -> Void)?
    public var onHTMLDragHoverChanged: ((Bool) -> Void)?

    public override init(frame: CGRect, configuration: WKWebViewConfiguration) {
        super.init(frame: frame, configuration: configuration)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerForDraggedTypes([.fileURL])
    }

    private func htmlFileURLs(from sender: any NSDraggingInfo) -> [URL] {
        let objects = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        let urls: [URL] = (objects as? [URL]) ?? (objects as? [NSURL])?.map { $0 as URL } ?? []
        return DroppedFileFilter.extractHTMLFileURLs(from: urls)
    }

    public override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let htmlURLs = htmlFileURLs(from: sender)
        if !htmlURLs.isEmpty {
            onHTMLDragHoverChanged?(true)
            return .copy
        }
        return super.draggingEntered(sender)
    }

    public override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let htmlURLs = htmlFileURLs(from: sender)
        if !htmlURLs.isEmpty {
            return .copy
        }
        return super.draggingUpdated(sender)
    }

    public override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        onHTMLDragHoverChanged?(false)
        super.draggingExited(sender)
    }

    public override func draggingEnded(_ sender: any NSDraggingInfo) {
        onHTMLDragHoverChanged?(false)
        // NOTE: Neither WKWebView nor NSView implements NSDraggingDestination.draggingEnded(_:).
        // Calling super.draggingEnded(sender) throws NSInvalidArgumentException (unrecognized selector)
        // whenever any text/link/image drag ends inside the WebView.
    }

    public override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        if !htmlFileURLs(from: sender).isEmpty {
            return true
        }
        return super.prepareForDragOperation(sender)
    }

    public override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        onHTMLDragHoverChanged?(false)
        let htmlURLs = htmlFileURLs(from: sender)
        if !htmlURLs.isEmpty {
            if Thread.isMainThread {
                onDropHTMLFiles?(htmlURLs)
            } else {
                DispatchQueue.main.async { [weak self] in
                    self?.onDropHTMLFiles?(htmlURLs)
                }
            }
            return true
        }
        return super.performDragOperation(sender)
    }
}

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?

    init(delegate: WKScriptMessageHandler) {
        self.delegate = delegate
        super.init()
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

public final class WebEditorViewController: NSViewController, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {

    public static let editorContentWorld: WKContentWorld = .world(name: "FolioEditorWorld")

    public weak var document: HTMLDocument?
    public private(set) var webView: WKWebView!
    public private(set) var schemeHandler: FolioURLSchemeHandler!

    private var currentRevision: Int = 1
    public private(set) var zoomLevel: Double = 1.0
    private var pendingRestoreScrollY: Double? = nil
    private var pendingRestoreToastPercent: Int? = nil
    private var pendingCaretPoint: (Double, Double)? = nil
    private var hasLoadedInitialSavedProgress: Bool = false
    private var isCleanedUp: Bool = false

    public init(document: HTMLDocument) {
        self.document = document
        super.init(nibName: nil, bundle: nil)
    }

    deinit {
        cleanup()
    }

    public func cleanup() {
        guard !isCleanedUp else { return }
        isCleanedUp = true
        if let folioWebView = webView as? FolioWebView {
            folioWebView.onHTMLDragHoverChanged = nil
            folioWebView.onDropHTMLFiles = nil
        }
        webView?.stopLoading()
        webView?.navigationDelegate = nil
        webView?.uiDelegate = nil
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "folioBridge", contentWorld: Self.editorContentWorld)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func loadView() {
        let config = WKWebViewConfiguration()

        // 1. Register custom folio-doc scheme handler
        schemeHandler = FolioURLSchemeHandler(document: document)
        config.setURLSchemeHandler(schemeHandler, forURLScheme: "folio-doc")

        // 2. Inject editor runtime script and overlay CSS
        let userContent = WKUserContentController()

        var initialBootstrapJS = ""

        // Inject overlay CSS
        if let overlayCSS = Bundle.loadResourceText(named: "editor-overlay", withExtension: "css"),
           let cssJSONData = try? JSONEncoder().encode(overlayCSS),
           let cssJSONString = String(data: cssJSONData, encoding: .utf8) {
            initialBootstrapJS += "window.__FOLIO_OVERLAY_CSS__ = \(cssJSONString);\n"
        }

        // Inject system theme
        let isDark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        initialBootstrapJS += "window.__FOLIO_THEME__ = \"\(isDark ? "dark" : "light")\";\n"
        initialBootstrapJS += "window.__FOLIO_LANG__ = \"\(escapeForJavaScriptString(FolioL10n.languageCode))\";\n"
        if let appearance = document?.activeMainWindowController?.workspaceState.readingAppearance {
            initialBootstrapJS += "window.__FOLIO_READING_APPEARANCE__ = \"\(appearance.rawValue)\";\n"
        }

        // Concatenate all modular JS files in order per Section 4.4
        let moduleNames = [
            "folio-icons",
            "folio-dom-utils",
            "folio-selection-bar",
            "folio-block-handles",
            "folio-slash-menu",
            "folio-table-editor",
            "folio-image-editor",
            "folio-lightbox",
            "folio-keyboard-ime",
            "folio-find",
            "folio-reader",
            "folio-design-overlay",
            "editor-runtime"
        ]

        var combinedScripts = initialBootstrapJS
        for moduleName in moduleNames {
            if let js = Bundle.loadResourceText(named: moduleName, withExtension: "js") {
                combinedScripts += "\n// --- \(moduleName).js ---\n" + js + "\n"
            }
        }

        if !combinedScripts.isEmpty {
            let script = WKUserScript(source: combinedScripts, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: Self.editorContentWorld)
            userContent.addUserScript(script)
        }

        userContent.add(WeakScriptMessageHandler(delegate: self), contentWorld: Self.editorContentWorld, name: "folioBridge")
        config.userContentController = userContent
        config.mediaTypesRequiringUserActionForPlayback = .all

        // 3. Create FolioWebView
        let folioWebView = FolioWebView(frame: .zero, configuration: config)
        folioWebView.onHTMLDragHoverChanged = { [weak self] hovering in
            DispatchQueue.main.async {
                guard let state = self?.document?.activeMainWindowController?.workspaceState else { return }
                if state.isHTMLDropTargeted != hovering {
                    state.isHTMLDropTargeted = hovering
                }
            }
        }
        folioWebView.onDropHTMLFiles = { urls in
            DispatchQueue.main.async {
                for url in urls {
                    NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, _ in }
                }
            }
        }
        folioWebView.navigationDelegate = self
        folioWebView.uiDelegate = self
        folioWebView.translatesAutoresizingMaskIntoConstraints = false

        self.webView = folioWebView
        self.view = folioWebView
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        if !hasLoadedInitialSavedProgress {
            if let path = document?.fileURL?.path,
               let entry = ReadingProgressStore.shared.load(filePath: path),
               entry.scrollY > 40 {
                pendingRestoreScrollY = entry.scrollY
                pendingRestoreToastPercent = Int((entry.progress * 100).rounded())
            }
            hasLoadedInitialSavedProgress = true
        }
        loadDocument()
    }

    public func evaluateEditorJS(_ script: String, completion: ((Any?, (any Error)?) -> Void)? = nil) {
        guard webView != nil else {
            completion?(nil, nil)
            return
        }
        webView.evaluateJavaScript(script, in: nil, in: Self.editorContentWorld) { result in
            switch result {
            case .success(let value):
                completion?(value, nil)
            case .failure(let error):
                completion?(nil, error)
            }
        }
    }

    public func captureScrollY(completion: @escaping (Double) -> Void) {
        evaluateEditorJS("Number(window.scrollY || document.documentElement.scrollTop || 0)") { result, _ in
            DispatchQueue.main.async {
                if let num = result as? Double {
                    completion(max(0, num))
                } else if let num = result as? NSNumber {
                    completion(max(0, num.doubleValue))
                } else {
                    completion(0)
                }
            }
        }
    }

    public func loadDocument(restoreScrollY: Double? = nil, caretPoint: (Double, Double)? = nil) {
        if let y = restoreScrollY {
            pendingRestoreScrollY = y
        }
        if let pt = caretPoint {
            pendingCaretPoint = pt
        }
        currentRevision += 1
        guard let url = URL(string: "folio-doc://document/index.html?rev=\(currentRevision)") else { return }
        webView.load(URLRequest(url: url))
        webView.pageZoom = zoomLevel
        document?.activeMainWindowController?.syncDocumentStatus()
    }

    private func applyPendingScrollRestoreIfNeeded() {
        if let targetY = pendingRestoreScrollY {
            pendingRestoreScrollY = nil
            let toastArg = pendingRestoreToastPercent.map { String($0) } ?? "null"
            pendingRestoreToastPercent = nil
            if targetY > 0 {
                evaluateEditorJS("window.__folioAPI && window.__folioAPI.restoreScrollY(\(targetY), \(toastArg))")
            }
        }

        if let (cx, cy) = pendingCaretPoint {
            pendingCaretPoint = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                self?.evaluateEditorJS("window.__folioAPI && window.__folioAPI.placeCaretAtPoint(\(cx), \(cy))")
            }
        }
    }

    public func setReadingAppearance(_ appearance: ReadingAppearance) {
        evaluateEditorJS("window.__folioAPI && window.__folioAPI.setReadingAppearance(\"\(appearance.rawValue)\")")
    }

    public func setLanguage(_ languageCode: String) {
        let escaped = escapeForJavaScriptString(languageCode)
        let js = """
        window.__FOLIO_LANG__ = "\(escaped)";
        if (window.__folioAPI && typeof window.__folioAPI.setLanguage === 'function') {
            window.__folioAPI.setLanguage("\(escaped)");
        }
        """
        webView?.evaluateJavaScript(js, in: nil, in: Self.editorContentWorld)
    }

    // MARK: - WKNavigationDelegate

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        applyPendingScrollRestoreIfNeeded()
    }

    // MARK: - WKScriptMessageHandler

    public func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "folioBridge",
              let parsed = BridgeMessage.parse(from: message.body) else {
            return
        }

        guard let document = self.document else { return }

        switch parsed {
        case .ready:
            let state = document.activeMainWindowController?.workspaceState
            let isSplit = (state?.layoutMode == .split)
            setSplitMode(isSplit)
            setDesignOverlayEnabled((state?.isDesignOverlayEnabled == true) && (state?.layoutMode != .source), announce: false)
            if let appearance = state?.readingAppearance {
                setReadingAppearance(appearance)
            }
            applyPendingScrollRestoreIfNeeded()

        case .initialStats(let wordCount):
            if let state = document.activeMainWindowController?.workspaceState {
                state.breadcrumb = []
                state.selectedBreadcrumbIndex = nil
                state.wordCount = wordCount
                state.zoomLevel = zoomLevel
            }

        case .contentChanged(let bodyHTML, let wordCount, let isCheckpoint):
            let cleanUnfrozen = normalizeVisualBodyHTML(bodyHTML)
            document.updateBodyContent(cleanUnfrozen, origin: .visual, registerUndo: isCheckpoint)
            if let state = document.activeMainWindowController?.workspaceState {
                state.wordCount = wordCount
                state.zoomLevel = zoomLevel
            }

        case .selectionChanged(_, _, let breadcrumb, let activeIndex, _):
            if let state = document.activeMainWindowController?.workspaceState {
                state.breadcrumb = breadcrumb
                state.selectedBreadcrumbIndex = activeIndex ?? (breadcrumb.isEmpty ? nil : breadcrumb.count - 1)
                state.zoomLevel = zoomLevel
            }

        case .outlineChanged(let items):
            let outlineItems = items.enumerated().map { (idx, item) in
                OutlineItem(id: item.id, level: item.level, title: item.text, index: idx)
            }
            document.activeMainWindowController?.updateOutline(outlineItems)

        case .elementSelected(let tag, let elementId, let classes, let inlineStyle, let breadcrumb, let activeIndex, let textSnippet):
            if !breadcrumb.isEmpty, let state = document.activeMainWindowController?.workspaceState {
                state.breadcrumb = breadcrumb
                state.selectedBreadcrumbIndex = activeIndex ?? (breadcrumb.isEmpty ? nil : breadcrumb.count - 1)
            }
            document.activeMainWindowController?.updateInspectorElement(
                tag: tag,
                id: elementId ?? "",
                classes: classes,
                styles: inlineStyle,
                textSnippet: textSnippet
            )

        case .requestImagePaste(let mimeType, let base64Data, let suggestedName):
            handleImagePaste(mimeType: mimeType, base64: base64Data, name: suggestedName)

        case .requestSmartPaste(let plainText):
            if MarkdownToHTMLConverter.looksLikeMarkdown(plainText) {
                let html = MarkdownToHTMLConverter.convert(plainText)
                insertHTML(html)
            } else {
                insertPlainText(plainText)
            }

        case .linkClicked(let href, _):
            openResolvedLink(href: href)

        case .activeHeadingChanged(let id):
            document.activeMainWindowController?.updateActiveHeading(id)

        case .readHighlight(let action, let text, let before, let after, let color, let note, let index):
            let updatedBody: String?
            if action == "add" {
                updatedBody = HTMLHighlightPatcher.applyHighlight(
                    in: document.currentBodyHTML,
                    selectedText: text,
                    contextBefore: before,
                    contextAfter: after,
                    color: color,
                    note: note
                )
            } else if action == "remove" {
                if let idx = index {
                    updatedBody = HTMLHighlightPatcher.removeHighlight(
                        in: document.currentBodyHTML,
                        at: idx
                    )
                } else {
                    updatedBody = HTMLHighlightPatcher.removeHighlight(
                        in: document.currentBodyHTML,
                        selectedText: text,
                        contextBefore: before,
                        contextAfter: after
                    )
                }
            } else if action == "updateNote", let idx = index {
                updatedBody = HTMLHighlightPatcher.updateHighlightNote(
                    in: document.currentBodyHTML,
                    at: idx,
                    note: note
                )
            } else {
                updatedBody = nil
            }

            if let updated = updatedBody {
                document.updateBodyContent(updated, origin: .visual, registerUndo: true)
                document.activeMainWindowController?.refreshAnnotations()
            }

        case .requestImageReplace:
            handleImageReplaceRequest()

        case .exportElementPNG(let x, let y, let width, let height):
            exportElementPNG(rect: CGRect(x: x, y: y, width: width, height: height))

        case .inspectSource(let tag, let elementId, let classes, let href, let inlineStyle, let textSnippet, let outerHTMLSnippet):
            document.activeMainWindowController?.inspectElementInSource(
                tag: tag,
                id: elementId ?? "",
                classes: classes,
                href: href,
                styles: inlineStyle,
                textSnippet: textSnippet,
                outerHTMLSnippet: outerHTMLSnippet
            )

        case .readingProgress(let scrollY, let progress):
            if let state = document.activeMainWindowController?.workspaceState {
                if Int((state.readingProgress * 100).rounded()) != Int((progress * 100).rounded()) {
                    state.readingProgress = progress
                }
            }
            if let path = document.fileURL?.path {
                ReadingProgressStore.shared.saveAsync(filePath: path, scrollY: scrollY, progress: progress)
            }

        case .requestEditAtPoint(let scrollY, let cx, let cy):
            document.activeMainWindowController?.enterVisualEditingAtPoint(scrollY: scrollY, clientX: cx, clientY: cy)

        case .downloadImage(let src, let suggestedName):
            handleDownloadImage(src: src, suggestedName: suggestedName)

        case .openImageExternal(let src):
            handleOpenImageExternal(src: src)

        case .unknown(let type):
            print("[FolioBridge] Unknown message type: \(type)")
        }
    }

    private func openResolvedLink(href: String) {
        let resolved = LinkResolver.resolve(href: href, documentURL: document?.fileURL)
        switch resolved {
        case .inPageAnchor(let anchorId):
            scrollToHeading(id: anchorId)
        case .externalURL(let url):
            NSWorkspace.shared.open(url)
        case .localFile(let fileURL):
            if FileManager.default.fileExists(atPath: fileURL.path) {
                NSWorkspace.shared.open(fileURL)
            } else {
                DispatchQueue.main.async { [weak self] in
                    let alert = NSAlert()
                    alert.alertStyle = .warning
                    alert.messageText = FolioL10n.text("无法打开链接文件", "Unable to Open Linked File")
                    alert.informativeText = FolioL10n.text("未找到目标文件：\n\(fileURL.path)", "Target file not found:\n\(fileURL.path)")
                    alert.addButton(withTitle: FolioL10n.text("好", "OK"))
                    if let window = self?.view.window {
                        alert.beginSheetModal(for: window, completionHandler: nil)
                    } else {
                        alert.runModal()
                    }
                }
            }
        case .invalid:
            break
        }
    }

    // MARK: - WKNavigationDelegate

    public func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        preferences: WKWebpagePreferences,
        decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void
    ) {
        let policy = document?.securityPolicy ?? .trusted
        preferences.allowsContentJavaScript = policy.allowsPageJavaScript

        let decision = WebNavigationPolicy.decide(
            url: navigationAction.request.url,
            isMainFrame: navigationAction.targetFrame?.isMainFrame,
            isLinkActivated: navigationAction.navigationType == .linkActivated
        )
        switch decision {
        case .allowInWebView:
            decisionHandler(.allow, preferences)
        case .openExternally:
            if let url = navigationAction.request.url {
                openResolvedLink(href: url.absoluteString)
            }
            decisionHandler(.cancel, preferences)
        case .cancelSilently:
            decisionHandler(.cancel, preferences)
        }
    }

    // MARK: - WKUIDelegate

    public func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        let decision = WebNavigationPolicy.decide(
            url: navigationAction.request.url,
            isMainFrame: nil,
            isLinkActivated: navigationAction.navigationType == .linkActivated
        )
        if decision == .openExternally, let url = navigationAction.request.url {
            openResolvedLink(href: url.absoluteString)
        }
        return nil
    }

    // MARK: - Swift to JS API Invocations

    public func setSplitMode(_ enabled: Bool) {
        let flag = enabled ? "true" : "false"
        evaluateEditorJS("window.__folioAPI && window.__folioAPI.setSplitMode(\(flag))")
    }

    public func setDesignOverlayEnabled(_ enabled: Bool, announce: Bool = false) {
        let flag = enabled ? "true" : "false"
        let announceFlag = announce ? "true" : "false"
        evaluateEditorJS("window.__folioAPI && window.__folioAPI.setDesignOverlayEnabled(\(flag), \(announceFlag))")
    }

    public func setInspectorOpen(_ enabled: Bool) {
        setDesignOverlayEnabled(enabled)
    }

    public func selectBreadcrumbElement(at index: Int) {
        evaluateEditorJS("window.__folioAPI && window.__folioAPI.selectBreadcrumbIndex(\(index))")
    }

    public func requestSelectedBlockHTML(completion: @escaping (String) -> Void) {
        evaluateEditorJS("window.__folioAPI ? window.__folioAPI.getSelectedBlockHTML() : null") { result, _ in
            let str = result as? String ?? ""
            completion(str)
        }
    }

    private func normalizeVisualBodyHTML(_ rawBodyHTML: String) -> String {
        let unfrozen = HTMLRoundTripper.unfreezeScripts(in: rawBodyHTML, scriptMap: document?.model.scriptPlaceholders ?? [:])
        return HTMLRoundTripper.cleanEditorArtifacts(from: unfrozen)
    }

    public func requestCleanBody(completion: @escaping (String) -> Void) {
        evaluateEditorJS("window.__folioAPI ? window.__folioAPI.requestCleanBody() : null") { [weak self] result, _ in
            if let str = result as? String {
                let cleanUnfrozen = self?.normalizeVisualBodyHTML(str) ?? str
                self?.document?.currentBodyHTML = cleanUnfrozen
                completion(cleanUnfrozen)
            } else {
                completion(self?.document?.currentBodyHTML ?? "")
            }
        }
    }

    public func requestCleanBodySynchronously() -> String {
        return document?.currentBodyHTML ?? ""
    }

    public func applyBodySnapshot(_ bodyHTML: String) {
        let targetBody: String
        if let doc = document, doc.activeMainWindowController?.workspaceState.isVisualEditing == true {
            let (frozenBody, scriptMap) = HTMLRoundTripper.freezeScripts(in: bodyHTML)
            doc.model.scriptPlaceholders = scriptMap
            targetBody = frozenBody
        } else {
            targetBody = bodyHTML
        }
        let escaped = escapeForJavaScriptString(targetBody)
        evaluateEditorJS("window.__folioAPI && window.__folioAPI.applyBodySnapshot(\"\(escaped)\")")
    }

    public func applyFormat(_ command: String, value: String? = nil) {
        let valArg = value != nil ? "\"\(escapeForJavaScriptString(value!))\"" : "null"
        evaluateEditorJS("window.__folioAPI && window.__folioAPI.applyFormat(\"\(command)\", \(valArg))")
    }

    public func openLinkPopover() {
        evaluateEditorJS("window.__folioAPI && window.__folioAPI.openLinkPopover()")
    }

    public func insertBlock(_ kind: String, payload: String? = nil) {
        let valArg = payload != nil ? "\"\(escapeForJavaScriptString(payload!))\"" : "null"
        evaluateEditorJS("window.__folioAPI && window.__folioAPI.insertBlock(\"\(kind)\", \(valArg))")
    }

    public func scrollToHeading(id: String) {
        evaluateEditorJS("window.__folioAPI && window.__folioAPI.scrollToHeading(\"\(escapeForJavaScriptString(id))\")")
    }

    public func scrollToAnnotation(index: Int) {
        evaluateEditorJS("window.__folioAPI && window.__folioAPI.scrollToAnnotation(\(index))")
    }

    public func replaceActiveImage(src: String) {
        guard let data = try? JSONEncoder().encode(src),
              let jsonSrc = String(data: data, encoding: .utf8) else { return }
        evaluateEditorJS("window.__folioAPI && window.__folioAPI.replaceActiveImage(\(jsonSrc))")
    }

    public func locateElementInPreview(hint: SourceElementHint) {
        let dict: [String: Any] = [
            "tag": hint.tag,
            "elementID": hint.elementID ?? "",
            "classes": hint.classes,
            "href": hint.href ?? "",
            "textSnippet": hint.textSnippet ?? ""
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let json = String(data: data, encoding: .utf8) else { return }
        evaluateEditorJS("window.__folioAPI && window.__folioAPI.locateElementInPreview(\(json))")
    }

    public func navigateBack() {
        evaluateEditorJS("window.__folioAPI && window.__folioAPI.navigateBack()")
    }

    public func navigateForward() {
        evaluateEditorJS("window.__folioAPI && window.__folioAPI.navigateForward()")
    }

    public func updateStyleBlocks(_ cssList: [String]) {
        guard let data = try? JSONEncoder().encode(cssList),
              let json = String(data: data, encoding: .utf8) else { return }
        evaluateEditorJS("window.__folioAPI && window.__folioAPI.updateStyleBlocks(\(json))")
    }

    public func updateSelectedElement(jsonString: String) {
        evaluateEditorJS("window.__folioAPI && window.__folioAPI.updateSelectedElement(\(jsonString))")
    }

    // MARK: - In-Page Find API

    public func findInPage(_ query: String, completion: (((Int, Int) -> Void))? = nil) {
        guard let data = try? JSONEncoder().encode(query),
              let jsonQuery = String(data: data, encoding: .utf8) else {
            completion?(0, 0)
            return
        }
        let script = "window.__folioAPI ? window.__folioAPI.findInPage(\(jsonQuery)) : null"
        evaluateEditorJS(script) { result, _ in
            DispatchQueue.main.async {
                if let dict = result as? [String: Any],
                   let total = dict["total"] as? Int,
                   let current = dict["current"] as? Int {
                    completion?(current, total)
                } else {
                    completion?(0, 0)
                }
            }
        }
    }

    public func findNext(completion: (((Int, Int) -> Void))? = nil) {
        let script = "window.__folioAPI ? window.__folioAPI.findNext() : null"
        evaluateEditorJS(script) { result, _ in
            DispatchQueue.main.async {
                if let dict = result as? [String: Any],
                   let total = dict["total"] as? Int,
                   let current = dict["current"] as? Int {
                    completion?(current, total)
                } else {
                    completion?(0, 0)
                }
            }
        }
    }

    public func findPrevious(completion: (((Int, Int) -> Void))? = nil) {
        let script = "window.__folioAPI ? window.__folioAPI.findPrev() : null"
        evaluateEditorJS(script) { result, _ in
            DispatchQueue.main.async {
                if let dict = result as? [String: Any],
                   let total = dict["total"] as? Int,
                   let current = dict["current"] as? Int {
                    completion?(current, total)
                } else {
                    completion?(0, 0)
                }
            }
        }
    }

    public func clearFind() {
        evaluateEditorJS("window.__folioAPI && window.__folioAPI.clearFind()")
    }

    public func replaceCurrent(_ replacement: String, completion: (((Int, Int) -> Void))? = nil) {
        guard let data = try? JSONEncoder().encode(replacement),
              let jsonReplacement = String(data: data, encoding: .utf8) else {
            completion?(0, 0)
            return
        }
        let script = "window.__folioAPI ? window.__folioAPI.replaceCurrent(\(jsonReplacement)) : null"
        evaluateEditorJS(script) { result, _ in
            DispatchQueue.main.async {
                if let dict = result as? [String: Any],
                   let total = dict["total"] as? Int,
                   let current = dict["current"] as? Int {
                    completion?(current, total)
                } else {
                    completion?(0, 0)
                }
            }
        }
    }

    public func replaceAll(_ replacement: String, completion: (((Int) -> Void))? = nil) {
        guard let data = try? JSONEncoder().encode(replacement),
              let jsonReplacement = String(data: data, encoding: .utf8) else {
            completion?(0)
            return
        }
        let script = "window.__folioAPI ? window.__folioAPI.replaceAll(\(jsonReplacement)) : null"
        evaluateEditorJS(script) { result, _ in
            DispatchQueue.main.async {
                if let dict = result as? [String: Any],
                   let replaced = dict["replaced"] as? Int {
                    completion?(replaced)
                } else {
                    completion?(0)
                }
            }
        }
    }

    public func insertHTML(_ html: String) {
        guard let data = try? JSONEncoder().encode(html),
              let jsonString = String(data: data, encoding: .utf8) else { return }
        let script = "window.__folioAPI && window.__folioAPI.insertHTMLAtCursor(\(jsonString));"
        evaluateEditorJS(script)
    }

    public func insertPlainText(_ text: String) {
        guard let data = try? JSONEncoder().encode(text),
              let jsonString = String(data: data, encoding: .utf8) else { return }
        let script = "window.__folioAPI && window.__folioAPI.insertPlainTextAtCursor(\(jsonString));"
        evaluateEditorJS(script)
    }

    // MARK: - Zoom Controls

    public func zoomIn() {
        zoomLevel = ZoomMath.stepUp(from: zoomLevel)
        webView.pageZoom = zoomLevel
        updateStatusBarZoom()
    }

    public func zoomOut() {
        zoomLevel = ZoomMath.stepDown(from: zoomLevel)
        webView.pageZoom = zoomLevel
        updateStatusBarZoom()
    }

    public func zoomReset() {
        zoomLevel = ZoomMath.defaultZoom
        webView.pageZoom = ZoomMath.defaultZoom
        updateStatusBarZoom()
    }

    private func updateStatusBarZoom() {
        if let state = document?.activeMainWindowController?.workspaceState {
            state.zoomLevel = zoomLevel
        }
    }

    // MARK: - Image Paste Handling

    private func handleImageReplaceRequest() {
        guard let window = self.view.window else { return }
        let openPanel = NSOpenPanel()
        openPanel.allowedContentTypes = [.png, .jpeg, .gif, .svg, .webP]
        openPanel.prompt = FolioL10n.text("替换图片", "Replace Image")
        openPanel.canChooseFiles = true
        openPanel.canChooseDirectories = false
        openPanel.allowsMultipleSelection = false

        openPanel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = openPanel.url, let self = self else { return }
            guard let data = try? Data(contentsOf: url) else { return }

            if AppPreferences.shared.imageInsertMode == .base64 || self.document?.fileURL == nil {
                let mime = ImageAssetHelper.mimeType(forPathExtension: url.pathExtension)
                let dataURI = ImageAssetHelper.buildDataURI(mimeType: mime, data: data)
                self.replaceActiveImage(src: dataURI)
            } else {
                guard let docURL = self.document?.fileURL else { return }
                let assetsDir = docURL.deletingLastPathComponent().appendingPathComponent("assets")
                try? FileManager.default.createDirectory(at: assetsDir, withIntermediateDirectories: true)

                let ext = url.pathExtension.isEmpty ? "png" : url.pathExtension.lowercased()
                let timestamp = Int(Date().timeIntervalSince1970 * 1000)
                let fileName = "\(timestamp).\(ext)"
                let targetFile = assetsDir.appendingPathComponent(fileName)

                try? data.write(to: targetFile)
                self.replaceActiveImage(src: "assets/\(fileName)")
            }
        }
    }

    private func exportElementPNG(rect: CGRect) {
        guard let window = self.view.window, self.webView != nil else { return }
        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = [.png]
        let baseName = document?.fileURL?.deletingPathExtension().lastPathComponent ?? FolioL10n.text("未命名", "Untitled")
        savePanel.nameFieldStringValue = "\(baseName)-element.png"
        savePanel.prompt = FolioL10n.text("导出透明 PNG", "Export Transparent PNG")

        savePanel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let destinationURL = savePanel.url else { return }
            guard let self = self, let webView = self.webView else { return }
            WebSnapshotExporter.exportTransparentElementPNG(webView: webView, elementRect: rect, to: destinationURL, scale: 2.0) { result in
                DispatchQueue.main.async {
                    guard let window = self.view.window else { return }
                    switch result {
                    case .success:
                        let alert = NSAlert()
                        alert.messageText = FolioL10n.text("透明 PNG 已导出", "Transparent PNG Exported")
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

    private func handleImagePaste(mimeType: String, base64: String, name: String) {
        let mode = AppPreferences.shared.imageInsertMode
        if mode == .base64 || document?.fileURL == nil {
            // Direct Base64 embedding
            let dataURI = "data:\(mimeType);base64,\(base64)"
            insertBlock("image", payload: dataURI)
        } else {
            // Relative assets/ directory storage
            if let docURL = document?.fileURL,
               let rawData = Data(base64Encoded: base64) {
                let assetsDir = docURL.deletingLastPathComponent().appendingPathComponent("assets")
                try? FileManager.default.createDirectory(at: assetsDir, withIntermediateDirectories: true)

                let timestamp = Int(Date().timeIntervalSince1970 * 1000)
                let ext = mimeType.contains("png") ? "png" : "jpg"
                let fileName = "\(timestamp).\(ext)"
                let targetFile = assetsDir.appendingPathComponent(fileName)

                try? rawData.write(to: targetFile)
                let relativePath = "assets/\(fileName)"
                insertBlock("image", payload: relativePath)
            }
        }
    }

    private func handleOpenImageExternal(src: String) {
        let trimmed = src.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("data:image/") {
            let filename = ImageLinkDetector.suggestedFilename(for: trimmed)
            let ext = (filename as NSString).pathExtension.isEmpty ? "png" : (filename as NSString).pathExtension
            let tempDir = FileManager.default.temporaryDirectory
            let tempURL = tempDir.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)

            if let commaIndex = trimmed.firstIndex(of: ",") {
                let base64String = String(trimmed[trimmed.index(after: commaIndex)...])
                if let data = Data(base64Encoded: base64String, options: .ignoreUnknownCharacters) {
                    do {
                        try data.write(to: tempURL)
                        NSWorkspace.shared.open(tempURL)
                        return
                    } catch {
                        print("[FolioBridge] Failed to write temp image file: \(error)")
                    }
                }
            }
        } else {
            openResolvedLink(href: trimmed)
        }
    }

    private func handleDownloadImage(src: String, suggestedName: String) {
        let trimmed = src.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let defaultFilename = ImageLinkDetector.suggestedFilename(for: trimmed, alt: suggestedName)

        let panel = NSSavePanel()
        panel.title = FolioL10n.text("保存图片", "Save Image")
        panel.prompt = FolioL10n.text("保存图片", "Save Image")
        panel.nameFieldStringValue = defaultFilename
        panel.canCreateDirectories = true

        let window = self.view.window

        let performSave: (URL) -> Void = { [weak self] destinationURL in
            guard let self = self else { return }

            let lower = trimmed.lowercased()
            if lower.hasPrefix("data:") {
                guard let commaIndex = trimmed.firstIndex(of: ",") else {
                    self.showDownloadError(message: FolioL10n.text("无效的 Data URI 图片数据", "Invalid Data URI image data"))
                    return
                }
                let base64String = String(trimmed[trimmed.index(after: commaIndex)...])
                guard let data = Data(base64Encoded: base64String, options: .ignoreUnknownCharacters) else {
                    self.showDownloadError(message: FolioL10n.text("无法解析图片的 Base64 数据", "Unable to parse image Base64 data"))
                    return
                }
                do {
                    try data.write(to: destinationURL)
                    self.showDownloadSuccess(destinationURL: destinationURL)
                } catch {
                    self.showDownloadError(message: FolioL10n.text("写入文件失败：\(error.localizedDescription)", "Failed to write file: \(error.localizedDescription)"))
                }
            } else if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
                guard let url = URL(string: trimmed) else {
                    self.showDownloadError(message: FolioL10n.text("无效的图片下载 URL", "Invalid image download URL"))
                    return
                }
                URLSession.shared.dataTask(with: url) { [weak self] data, response, error in
                    DispatchQueue.main.async {
                        guard let self = self else { return }
                        if let error = error {
                            self.showDownloadError(message: FolioL10n.text("下载失败：\(error.localizedDescription)", "Download failed: \(error.localizedDescription)"))
                            return
                        }
                        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                            self.showDownloadError(message: FolioL10n.text("服务器返回异常状态码：HTTP \(http.statusCode)", "Server returned unexpected status code: HTTP \(http.statusCode)"))
                            return
                        }
                        guard let data = data else {
                            self.showDownloadError(message: FolioL10n.text("未能获取到图片数据", "Failed to retrieve image data"))
                            return
                        }
                        do {
                            try data.write(to: destinationURL)
                            self.showDownloadSuccess(destinationURL: destinationURL)
                        } catch {
                            self.showDownloadError(message: FolioL10n.text("保存文件失败：\(error.localizedDescription)", "Failed to save file: \(error.localizedDescription)"))
                        }
                    }
                }.resume()
            } else {
                let resolved = LinkResolver.resolve(href: trimmed, documentURL: self.document?.fileURL)
                switch resolved {
                case .localFile(let localURL):
                    if let baseDir = self.document?.fileURL?.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL {
                        let canonicalLocal = localURL.resolvingSymlinksInPath().standardizedFileURL
                        let basePrefix = baseDir.path.hasSuffix("/") ? baseDir.path : baseDir.path + "/"
                        guard canonicalLocal.path.hasPrefix(basePrefix) else {
                            self.showDownloadError(message: FolioL10n.text("出于安全限制，不允许读取文档目录以外的文件", "For security reasons, accessing files outside the document folder is not permitted"))
                            return
                        }
                    }
                    do {
                        if FileManager.default.fileExists(atPath: destinationURL.path) {
                            try FileManager.default.removeItem(at: destinationURL)
                        }
                        try FileManager.default.copyItem(at: localURL, to: destinationURL)
                        self.showDownloadSuccess(destinationURL: destinationURL)
                    } catch {
                        self.showDownloadError(message: FolioL10n.text("复制文件失败：\(error.localizedDescription)", "Failed to copy file: \(error.localizedDescription)"))
                    }
                default:
                    self.showDownloadError(message: FolioL10n.text("无法定位本地图片源文件：\(trimmed)", "Unable to locate local image source file: \(trimmed)"))
                }
            }
        }

        if let window = window {
            panel.beginSheetModal(for: window) { response in
                if response == .OK, let destinationURL = panel.url {
                    performSave(destinationURL)
                }
            }
        } else {
            if panel.runModal() == .OK, let destinationURL = panel.url {
                performSave(destinationURL)
            }
        }
    }

    private func showDownloadSuccess(destinationURL: URL) {
        DispatchQueue.main.async { [weak self] in
            let alert = NSAlert()
            alert.alertStyle = .informational
            alert.messageText = FolioL10n.text("图片已保存", "Image Saved")
            alert.informativeText = destinationURL.lastPathComponent
            alert.addButton(withTitle: FolioL10n.text("在访达中显示", "Show in Finder"))
            alert.addButton(withTitle: FolioL10n.text("好", "OK"))

            let handler: (NSApplication.ModalResponse) -> Void = { response in
                if response == .alertFirstButtonReturn {
                    NSWorkspace.shared.activateFileViewerSelecting([destinationURL])
                }
            }

            if let window = self?.view.window {
                alert.beginSheetModal(for: window, completionHandler: handler)
            } else {
                let response = alert.runModal()
                handler(response)
            }
        }
    }

    private func showDownloadError(message: String) {
        DispatchQueue.main.async { [weak self] in
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = FolioL10n.text("保存图片失败", "Failed to Save Image")
            alert.informativeText = message
            alert.addButton(withTitle: FolioL10n.text("好", "OK"))

            if let window = self?.view.window {
                alert.beginSheetModal(for: window, completionHandler: nil)
            } else {
                alert.runModal()
            }
        }
    }

    private func escapeForJavaScriptString(_ string: String) -> String {
        return string
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\t", with: "\\t")
    }
}
