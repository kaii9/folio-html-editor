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
        super.openDocument(withContentsOf: url, display: displayDocument) { document, documentWasAlreadyOpen, error in
            if document != nil && error == nil {
                RecentDocumentsStore.shared.record(url: url)
            }
            completionHandler(document, documentWasAlreadyOpen, error)
        }
    }

    /// Creates a new document populated with a template.
    public func openNewDocument(with template: SummaryTemplate) {
        let doc = HTMLDocument()
        doc.loadTemplate(template)
        addDocument(doc)
        doc.makeWindowControllers()
        doc.showWindows()
    }
}
