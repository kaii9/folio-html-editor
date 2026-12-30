import AppKit
import FolioCore

public final class HTMLDocument: NSDocument {

    public var model: HTMLDocumentModel
    public var currentBodyHTML: String
    public var activeMainWindowController: MainWindowController?
    public var securityPolicy: DocumentSecurityPolicy = .trusted
    public private(set) var securityReport: HTMLSecurityReport = HTMLSecurityReport(findings: [], externalDomains: [])
    public private(set) var shouldPromptSecurityReview: Bool = false
    public private(set) var contentSHA256ForSecurity: String = ""
    private var fileWatcher: FileWatcher?
    public private(set) var contentVersion: UInt64 = 0

    public private(set) var initialSessionHTML: String = ""
    private var hasLoadedDiskContent: Bool = false
    private var isRenamingFile: Bool = false
    private var recordedInitialSnapshotURLPath: String? = nil

    public func markContentModified() {
        contentVersion &+= 1
    }

    public override var fileURL: URL? {
        didSet {
            if let url = fileURL {
                RecentDocumentsStore.shared.record(url: url)
                NSDocumentController.shared.noteNewRecentDocumentURL(url)
                fileWatcher = FileWatcher(fileURL: url)
                fileWatcher?.onFileDidChangeExternally = { [weak self] in
                    self?.activeMainWindowController?.showExternalChangeBanner()
                }
                if !isRenamingFile && hasLoadedDiskContent {
                    if shouldPromptSecurityReview {
                        if let remembered = DocumentTrustStore.shared.decision(for: url, contentSHA256: contentSHA256ForSecurity) {
                            securityPolicy = remembered
                            shouldPromptSecurityReview = false
                        }
                    }
                    if recordedInitialSnapshotURLPath != url.standardizedFileURL.path {
                        let baseline = initialSessionHTML.isEmpty ? HTMLRoundTripper.recompose(model: model, newBodyInnerHTML: currentBodyHTML) : initialSessionHTML
                        recordedInitialSnapshotURLPath = url.standardizedFileURL.path
                        VersionSnapshotStore.shared.saveSnapshotAsync(html: baseline, for: url, kind: .initial)
                    }
                }
            } else {
                fileWatcher = nil
                recordedInitialSnapshotURLPath = nil
            }
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                let window = self.activeMainWindowController?.window
                window?.title = self.displayName
                window?.tab.title = self.displayName
                self.activeMainWindowController?.syncDocumentStatus()
            }
        }
    }

    public func renameFile(to proposedName: String) throws -> URL {
        guard let oldURL = fileURL else {
            throw NSError(domain: "FolioErrorDomain", code: 1003, userInfo: [
                NSLocalizedDescriptionKey: FolioL10n.text("尚未保存的文档无法直接重命名", "Unsaved documents cannot be renamed directly")
            ])
        }

        let resolution = FileRenameHelper.resolveTargetURL(currentURL: oldURL, proposedInput: proposedName)
        let newURL: URL
        switch resolution {
        case .failure(.sameName):
            return oldURL
        case .failure(let error):
            throw error
        case .success(let targetURL):
            newURL = targetURL
        }

        fileWatcher?.stopWatching()

        do {
            try FileManager.default.moveItem(at: oldURL, to: newURL)
        } catch {
            fileWatcher = FileWatcher(fileURL: oldURL)
            fileWatcher?.onFileDidChangeExternally = { [weak self] in
                self?.activeMainWindowController?.showExternalChangeBanner()
            }
            throw error
        }

        VersionSnapshotStore.shared.migrateSnapshots(from: oldURL, to: newURL)
        DocumentTrustStore.shared.migrate(from: oldURL, to: newURL)
        isRenamingFile = true
        defer { isRenamingFile = false }
        recordedInitialSnapshotURLPath = newURL.standardizedFileURL.path
        self.fileURL = newURL

        if let progress = ReadingProgressStore.shared.load(filePath: oldURL.path) {
            ReadingProgressStore.shared.save(filePath: newURL.path, scrollY: progress.scrollY, progress: progress.progress, timestamp: progress.updatedAt)
            ReadingProgressStore.shared.remove(filePath: oldURL.path)
        }

        RecentDocumentsStore.shared.replace(oldURL: oldURL, with: newURL)
        return newURL
    }

    public override init() {
        let blankHTML = SummaryTemplates.blank.html
        let decomposed = HTMLRoundTripper.decompose(blankHTML)
        self.model = decomposed
        self.currentBodyHTML = decomposed.bodyInnerHTML
        self.initialSessionHTML = blankHTML
        super.init()
        evaluateSecurityForLoadedHTML(blankHTML, fileURL: nil)
    }

    public func loadTemplate(_ template: SummaryTemplate) {
        let decomposed = HTMLRoundTripper.decompose(template.html)
        self.model = decomposed
        self.currentBodyHTML = decomposed.bodyInnerHTML
        self.markContentModified()
        self.undoManager?.removeAllActions()
        self.updateChangeCount(.changeDone)
        self.activeMainWindowController?.refreshAnnotations()
    }

    public override class var autosavesInPlace: Bool {
        return true
    }

    public override func makeWindowControllers() {
        let windowController = MainWindowController(document: self)
        self.activeMainWindowController = windowController
        addWindowController(windowController)
    }

    public override func data(ofType typeName: String) throws -> Data {
        // Collect latest clean body from active controller if available
        let latestBody = activeMainWindowController?.requestCleanBodySynchronously() ?? currentBodyHTML
        self.currentBodyHTML = latestBody

        let recomposed = HTMLRoundTripper.recompose(model: model, newBodyInnerHTML: latestBody)
        guard let data = recomposed.data(using: .utf8) else {
            throw NSError(domain: "FolioErrorDomain", code: 1001, userInfo: [
                NSLocalizedDescriptionKey: FolioL10n.text("无法将文档编码为 UTF-8 格式", "Unable to encode document as UTF-8")
            ])
        }
        return data
    }

    public override func read(from data: Data, ofType typeName: String) throws {
        let htmlString: String
        if let utf8 = String(data: data, encoding: .utf8) {
            htmlString = utf8
        } else if let latin1 = String(data: data, encoding: .isoLatin1) {
            htmlString = latin1
        } else if let windows = String(data: data, encoding: .windowsCP1252) {
            htmlString = windows
        } else {
            throw NSError(domain: "FolioErrorDomain", code: 1002, userInfo: [
                NSLocalizedDescriptionKey: FolioL10n.text("无法识别的文件编码", "Unrecognized file encoding")
            ])
        }

        let decomposed = HTMLRoundTripper.decompose(htmlString)
        self.model = decomposed
        self.currentBodyHTML = decomposed.bodyInnerHTML
        self.initialSessionHTML = htmlString
        self.hasLoadedDiskContent = true
        evaluateSecurityForLoadedHTML(htmlString, fileURL: self.fileURL)
        if let url = self.fileURL {
            self.recordedInitialSnapshotURLPath = url.standardizedFileURL.path
            VersionSnapshotStore.shared.saveSnapshotAsync(html: htmlString, for: url, kind: .initial)
        } else {
            self.recordedInitialSnapshotURLPath = nil
        }
        self.markContentModified()
    }

    public override func save(to url: URL, ofType typeName: String, for saveOperation: NSDocument.SaveOperationType, completionHandler: @escaping ((any Error)?) -> Void) {
        let isVisual = activeMainWindowController?.workspaceState.isVisualEditing == true
        let layoutMode = activeMainWindowController?.workspaceState.layoutMode ?? .read

        if isVisual && layoutMode != .source, let webEditor = activeMainWindowController?.webEditorVC {
            webEditor.requestCleanBody { [weak self] cleanBody in
                guard let self = self else { return }
                self.currentBodyHTML = cleanBody
                self.markContentModified()
                self.performSuperSave(to: url, ofType: typeName, for: saveOperation, completionHandler: completionHandler)
            }
        } else if (layoutMode == .source || layoutMode == .split),
                  let srcText = activeMainWindowController?.sourceEditorVC?.textView.string {
            let decomposed = HTMLRoundTripper.decompose(srcText)
            self.model = decomposed
            self.currentBodyHTML = decomposed.bodyInnerHTML
            self.markContentModified()
            performSuperSave(to: url, ofType: typeName, for: saveOperation, completionHandler: completionHandler)
        } else {
            performSuperSave(to: url, ofType: typeName, for: saveOperation, completionHandler: completionHandler)
        }
    }

    public override func updateChangeCount(_ change: NSDocument.ChangeType) {
        super.updateChangeCount(change)
        DispatchQueue.main.async { [weak self] in
            self?.activeMainWindowController?.syncDocumentStatus()
        }
    }

    private func performSuperSave(to url: URL, ofType typeName: String, for saveOperation: NSDocument.SaveOperationType, completionHandler: @escaping ((any Error)?) -> Void) {
        super.save(to: url, ofType: typeName, for: saveOperation, completionHandler: completionHandler)
    }

    public override func write(to url: URL, ofType typeName: String, for saveOperation: NSDocument.SaveOperationType, originalContentsURL absoluteOriginalContentsURL: URL?) throws {
        // Mark internal save to prevent FileWatcher from triggering on self-save
        fileWatcher?.markInternalSave()

        // Auto backup if enabled
        if AppPreferences.shared.autoBackup && FileManager.default.fileExists(atPath: url.path) {
            let bakURL = url.deletingPathExtension().appendingPathExtension("bak")
            try? FileManager.default.removeItem(at: bakURL)
            try? FileManager.default.copyItem(at: url, to: bakURL)
        }

        try super.write(to: url, ofType: typeName, for: saveOperation, originalContentsURL: absoluteOriginalContentsURL)
        let savedHTML = HTMLRoundTripper.recompose(model: model, newBodyInnerHTML: currentBodyHTML)
        let newSHA = FileContentFingerprint(data: Data(savedHTML.utf8)).sha256Hex
        let newReport = HTMLSecurityScanner.scan(html: savedHTML)
        self.contentSHA256ForSecurity = newSHA
        self.securityReport = newReport
        if AppPreferences.shared.autoScanUnknownHTML && !newReport.isClean {
            DocumentTrustStore.shared.save(policy: securityPolicy, for: url, contentSHA256: newSHA)
        }
        let normalizedPath = url.standardizedFileURL.path
        let snapshotKind: VersionSnapshotKind = (recordedInitialSnapshotURLPath == nil) ? .initial : .autoSave
        recordedInitialSnapshotURLPath = normalizedPath
        hasLoadedDiskContent = true
        VersionSnapshotStore.shared.saveSnapshotAsync(html: savedHTML, for: url, kind: snapshotKind)
        fileWatcher?.syncBaselineFromDisk()
    }

    public func reloadFromDisk() {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return }
        try? read(from: data, ofType: "public.html")
        markContentModified()
        let fullHTML = HTMLRoundTripper.recompose(model: model, newBodyInnerHTML: currentBodyHTML)
        activeMainWindowController?.sourceEditorVC?.setText(fullHTML)
        activeMainWindowController?.refreshInspectorStyles()
        activeMainWindowController?.webEditorVC?.loadDocument()
        undoManager?.removeAllActions()
        updateChangeCount(.changeCleared)
        fileWatcher?.syncBaselineFromDisk()
        activeMainWindowController?.refreshAnnotations()
        activeMainWindowController?.syncSecurityState(promptIfNeeded: true)
    }

    // MARK: - Security Policy & Evaluation

    public func evaluateSecurityForLoadedHTML(_ htmlString: String, fileURL: URL?) {
        let sha = FileContentFingerprint(data: Data(htmlString.utf8)).sha256Hex
        self.contentSHA256ForSecurity = sha
        let report = HTMLSecurityScanner.scan(html: htmlString)
        self.securityReport = report

        if !AppPreferences.shared.autoScanUnknownHTML {
            self.securityPolicy = .trusted
            self.shouldPromptSecurityReview = false
        } else if report.isClean {
            self.securityPolicy = .trusted
            self.shouldPromptSecurityReview = false
        } else if let url = fileURL, let remembered = DocumentTrustStore.shared.decision(for: url, contentSHA256: sha) {
            self.securityPolicy = remembered
            self.shouldPromptSecurityReview = false
        } else {
            self.securityPolicy = .isolated
            self.shouldPromptSecurityReview = true
        }
    }

    public func applySecurityPolicy(_ policy: DocumentSecurityPolicy, rememberForFile: Bool) {
        let policyChanged = (self.securityPolicy != policy)
        self.securityPolicy = policy
        self.shouldPromptSecurityReview = false

        if rememberForFile, let url = fileURL {
            let sha: String
            if !contentSHA256ForSecurity.isEmpty {
                sha = contentSHA256ForSecurity
            } else {
                let fullHTML = currentFullHTMLSnapshot()
                sha = FileContentFingerprint(data: Data(fullHTML.utf8)).sha256Hex
            }
            DocumentTrustStore.shared.save(policy: policy, for: url, contentSHA256: sha)
        }

        activeMainWindowController?.handleSecurityPolicyApplied(policy, needsReload: policyChanged)
    }

    public enum ContentUpdateOrigin {
        case visual
        case source
        case undo
        case external
    }

    // MARK: - Content Updates

    /// Updates the entire HTML source (including head, style blocks, and body), synchronizing source editor, visual editor, and inspector.
    public func updateFullSource(_ newSource: String, origin: ContentUpdateOrigin = .source, registerUndo: Bool = true) {
        let newDecomposed = HTMLRoundTripper.decompose(newSource)
        let oldModel = self.model
        let oldBody = self.currentBodyHTML

        let oldFull = HTMLRoundTripper.recompose(model: oldModel, newBodyInnerHTML: oldBody)
        let newFull = HTMLRoundTripper.recompose(model: newDecomposed, newBodyInnerHTML: newDecomposed.bodyInnerHTML)

        if oldFull == newFull {
            return
        }

        self.markContentModified()

        if registerUndo {
            undoManager?.registerUndo(withTarget: self) { target in
                let previousFull = HTMLRoundTripper.recompose(model: oldModel, newBodyInnerHTML: oldBody)
                target.updateFullSource(previousFull, origin: .undo, registerUndo: true)
            }
        }

        let headChanged = (oldModel.headSection != newDecomposed.headSection ||
                           oldModel.htmlOpenTag != newDecomposed.htmlOpenTag ||
                           oldModel.bodyOpenTag != newDecomposed.bodyOpenTag ||
                           oldModel.trailing != newDecomposed.trailing)
        let oldStyleCount = StyleBlockManager.extractStyleBlocks(from: oldModel.headSection).count

        self.model = newDecomposed
        self.currentBodyHTML = newDecomposed.bodyInnerHTML
        self.updateChangeCount(.changeDone)

        if origin != .source {
            activeMainWindowController?.sourceEditorVC?.setText(newFull)
        }

        if origin != .visual {
            if headChanged {
                let newBlocks = StyleBlockManager.extractStyleBlocks(from: newDecomposed.headSection)
                activeMainWindowController?.refreshInspectorStyles()
                if oldModel.htmlOpenTag == newDecomposed.htmlOpenTag &&
                    oldModel.bodyOpenTag == newDecomposed.bodyOpenTag &&
                    oldModel.trailing == newDecomposed.trailing &&
                    newBlocks.count == oldStyleCount &&
                    newBlocks.count > 0 &&
                    newDecomposed.bodyInnerHTML == oldBody {
                    activeMainWindowController?.webEditorVC?.updateStyleBlocks(newBlocks.map { $0.css })
                } else {
                    activeMainWindowController?.webEditorVC?.loadDocument()
                }
            } else {
                activeMainWindowController?.webEditorVC?.applyBodySnapshot(newDecomposed.bodyInnerHTML)
            }
        }

        activeMainWindowController?.refreshAnnotations()
    }

    /// Updates the body HTML and records an undo action in the document undoManager.
    public func updateBodyContent(_ newBody: String, origin: ContentUpdateOrigin = .visual, registerUndo: Bool = true) {
        guard newBody != currentBodyHTML else { return }

        self.markContentModified()

        if registerUndo {
            let previousBody = currentBodyHTML
            undoManager?.registerUndo(withTarget: self) { target in
                target.updateBodyContent(previousBody, origin: .undo, registerUndo: true)
            }
        }

        self.currentBodyHTML = newBody
        self.updateChangeCount(.changeDone)

        // Only push to WebEditor if update did NOT come from Visual editor
        if origin != .visual {
            activeMainWindowController?.webEditorVC?.applyBodySnapshot(newBody)
        }

        // Keep Split/Source editor in sync
        if origin != .source {
            let fullHTML = HTMLRoundTripper.recompose(model: model, newBodyInnerHTML: newBody)
            activeMainWindowController?.sourceEditorVC?.setText(fullHTML)
        }

        activeMainWindowController?.refreshAnnotations()
    }

    // MARK: - Version Snapshot Management

    public func currentFullHTMLSnapshot() -> String {
        let layoutMode = activeMainWindowController?.workspaceState.layoutMode
        if (layoutMode == .source || layoutMode == .split),
           let sourceVC = activeMainWindowController?.sourceEditorVC,
           sourceVC.hasUserEditedSinceLastSync {
            return sourceVC.textView.string
        }
        let latestBody = activeMainWindowController?.requestCleanBodySynchronously() ?? currentBodyHTML
        return HTMLRoundTripper.recompose(model: model, newBodyInnerHTML: latestBody)
    }

    public func captureLatestFullHTML(completion: @escaping (String) -> Void) {
        let isVisual = activeMainWindowController?.workspaceState.isVisualEditing == true
        let layoutMode = activeMainWindowController?.workspaceState.layoutMode ?? .read
        if isVisual && layoutMode != .source, let webEditor = activeMainWindowController?.webEditorVC {
            webEditor.requestCleanBody { [weak self] cleanBody in
                guard let self = self else { return }
                let fullHTML = HTMLRoundTripper.recompose(model: self.model, newBodyInnerHTML: cleanBody)
                if Thread.isMainThread {
                    completion(fullHTML)
                } else {
                    DispatchQueue.main.async {
                        completion(fullHTML)
                    }
                }
            }
        } else {
            let fullHTML = currentFullHTMLSnapshot()
            if Thread.isMainThread {
                completion(fullHTML)
            } else {
                DispatchQueue.main.async {
                    completion(fullHTML)
                }
            }
        }
    }

    public func listVersionSnapshots() -> [VersionSnapshot] {
        guard let url = fileURL else { return [] }
        return VersionSnapshotStore.shared.listSnapshots(for: url)
    }

    public func loadVersionSnapshotHTML(id: String) -> String? {
        guard let url = fileURL else { return nil }
        return VersionSnapshotStore.shared.loadSnapshotContent(id: id, for: url)
    }

    public func createManualVersionSnapshot(
        label: String? = nil,
        completion: @escaping (VersionSnapshotSaveOutcome?) -> Void
    ) {
        guard let url = fileURL else {
            if Thread.isMainThread {
                completion(nil)
            } else {
                DispatchQueue.main.async {
                    completion(nil)
                }
            }
            return
        }

        captureLatestFullHTML { latestHTML in
            VersionSnapshotStore.shared.saveSnapshotAsync(
                html: latestHTML,
                for: url,
                kind: .manual,
                customLabel: label,
                completion: completion
            )
        }
    }

    public func deleteVersionSnapshot(id: String) {
        guard let url = fileURL else { return }
        VersionSnapshotStore.shared.deleteSnapshot(id: id, for: url)
    }

    public func restoreVersionSnapshot(
        id: String,
        completion: @escaping (Bool) -> Void
    ) {
        guard let url = fileURL,
              let snapshotHTML = VersionSnapshotStore.shared.loadSnapshotContent(id: id, for: url) else {
            if Thread.isMainThread {
                completion(false)
            } else {
                DispatchQueue.main.async {
                    completion(false)
                }
            }
            return
        }

        captureLatestFullHTML { [weak self] currentHTML in
            guard let self = self, let url = self.fileURL else {
                if Thread.isMainThread {
                    completion(false)
                } else {
                    DispatchQueue.main.async {
                        completion(false)
                    }
                }
                return
            }

            VersionSnapshotStore.shared.saveSnapshotAsync(html: currentHTML, for: url, kind: .preRestore)

            let apply = {
                self.updateFullSource(snapshotHTML, origin: .external, registerUndo: true)
                completion(true)
            }

            if Thread.isMainThread {
                apply()
            } else {
                DispatchQueue.main.async {
                    apply()
                }
            }
        }
    }
}
