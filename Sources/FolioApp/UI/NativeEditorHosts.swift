import AppKit
import SwiftUI

public struct SourceEditorHost: NSViewControllerRepresentable {
    public let controller: SourceEditorViewController

    public init(controller: SourceEditorViewController) {
        self.controller = controller
    }

    public func makeNSViewController(context: Context) -> SourceEditorViewController {
        return controller
    }

    public func updateNSViewController(_ nsViewController: SourceEditorViewController, context: Context) {
        // Persistent host: do not rebuild controller or clear contents
    }
}

public struct WebEditorHost: NSViewControllerRepresentable {
    public let controller: WebEditorViewController

    public init(controller: WebEditorViewController) {
        self.controller = controller
    }

    public func makeNSViewController(context: Context) -> WebEditorViewController {
        return controller
    }

    public func updateNSViewController(_ nsViewController: WebEditorViewController, context: Context) {
        // Persistent host: do not rebuild controller or clear contents
    }
}
