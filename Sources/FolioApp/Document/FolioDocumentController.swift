import AppKit
import FolioCore

public final class FolioDocumentController: NSDocumentController {

    public override init() {
        super.init()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    public override var defaultType: String? {
        return "public.html"
    }

    public override func documentClass(forType typeName: String) -> AnyClass? {
        return HTMLDocument.self
    }

    public override func typeForContents(of url: URL) throws -> String {
        let ext = url.pathExtension.lowercased()
        if ext == "html" || ext == "htm" {
            return "public.html"
        }
        return (try? super.typeForContents(of: url)) ?? "public.html"
    }

    public override func openDocument(withContentsOf url: URL, display displayDocument: Bool, completionHandler: @escaping (NSDocument?, Bool, (any Error)?) -> Void) {
        let hostWindow = currentHostWindow()
        super.openDocument(withContentsOf: url, display: displayDocument) { [weak self] document, documentWasAlreadyOpen, error in
            if let document, error == nil {
                RecentDocumentsStore.shared.record(url: url)
                if !documentWasAlreadyOpen {
                    self?.attachToHostWindowIfNeeded(newDocument: document, hostWindow: hostWindow)
                }
            }
            completionHandler(document, documentWasAlreadyOpen, error)
        }
    }

    /// Creates a new document populated with a template.
    public func openNewDocument(with template: SummaryTemplate) {
        let hostWindow = currentHostWindow()
        let doc = HTMLDocument()
        doc.loadTemplate(template)
        addDocument(doc)
        doc.makeWindowControllers()
        doc.showWindows()
        attachToHostWindowIfNeeded(newDocument: doc, hostWindow: hostWindow)
    }

    public override func openUntitledDocumentAndDisplay(_ displayDocument: Bool) throws -> NSDocument {
        let hostWindow = currentHostWindow()
        let doc = try super.openUntitledDocumentAndDisplay(displayDocument)
        attachToHostWindowIfNeeded(newDocument: doc, hostWindow: hostWindow)
        return doc
    }

    public override func newDocument(_ sender: Any?) {
        let hostWindow = currentHostWindow()
        super.newDocument(sender)
        if let doc = documents.last {
            attachToHostWindowIfNeeded(newDocument: doc, hostWindow: hostWindow)
        }
    }

    // MARK: - Window Tabbing Helpers

    private func currentHostWindow() -> NSWindow? {
        (NSApp.keyWindow?.windowController as? MainWindowController)?.window
            ?? NSApp.orderedWindows.first(where: { $0.windowController is MainWindowController && $0.isVisible })
    }

    private func attachToHostWindowIfNeeded(newDocument: NSDocument, hostWindow: NSWindow?) {
        guard let newWindow = (newDocument.windowControllers.first as? MainWindowController)?.window else {
            return
        }

        if AppPreferences.shared.windowOpenMode == .separateWindows {
            newWindow.tabbingMode = .disallowed
            return
        }

        guard AppPreferences.shared.windowOpenMode == .tabbedSingleWindow,
              let hostWindow,
              newWindow !== hostWindow else {
            return
        }

        if hostWindow.tabGroup == nil || hostWindow.tabGroup !== newWindow.tabGroup {
            hostWindow.addTabbedWindow(newWindow, ordered: .above)
        }
        if hostWindow.tabGroup?.isTabBarVisible == false {
            hostWindow.toggleTabBar(nil)
        }
        newWindow.makeKeyAndOrderFront(nil)
    }
}
