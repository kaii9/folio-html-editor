import Foundation
import WebKit
import FolioCore

public final class FolioURLSchemeHandler: NSObject, WKURLSchemeHandler {

    public weak var document: HTMLDocument?

    public init(document: HTMLDocument? = nil) {
        self.document = document
        super.init()
    }

    public func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url else {
            failTask(urlSchemeTask, code: 400, message: FolioL10n.text("无效的 URL", "Invalid URL"))
            return
        }

        let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        // Handle main document: "index.html" or empty path
        if path == "index.html" || path.isEmpty {
            handleMainDocument(urlSchemeTask: urlSchemeTask)
            return
        }

        // Handle local relative sub-resources (images, styles, fonts)
        handleRelativeAsset(path: path, urlSchemeTask: urlSchemeTask)
    }

    public func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        // Required protocol method - task was stopped/cancelled
    }

    // MARK: - Handlers

    private func handleMainDocument(urlSchemeTask: WKURLSchemeTask) {
        guard let doc = self.document else {
            failTask(urlSchemeTask, code: 500, message: FolioL10n.text("文档尚未就绪", "Document not ready"))
            return
        }

        let isPreview = (doc.activeMainWindowController?.isCurrentlyPreviewMode) ?? false

        var renderModel = doc.model
        renderModel.bodyInnerHTML = doc.currentBodyHTML

        let htmlString: String
        if isPreview {
            htmlString = HTMLRoundTripper.recompose(model: renderModel, newBodyInnerHTML: doc.currentBodyHTML)
        } else {
            doc.model.scriptPlaceholders = [:]
            htmlString = HTMLRoundTripper.buildInteractiveEditableHTML(from: renderModel)
        }

        guard let data = htmlString.data(using: .utf8) else {
            failTask(urlSchemeTask, code: 500, message: FolioL10n.text("HTML 编码错误", "HTML encoding error"))
            return
        }

        let policy = doc.securityPolicy
        var headers: [String: String] = [
            "Content-Type": "text/html; charset=utf-8",
            "Cache-Control": "no-cache, no-store, must-revalidate"
        ]
        if let csp = policy.contentSecurityPolicyHeader() {
            headers["Content-Security-Policy"] = csp
        }

        let response = HTTPURLResponse(
            url: urlSchemeTask.request.url!,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: headers
        )!

        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    private func handleRelativeAsset(path: String, urlSchemeTask: WKURLSchemeTask) {
        guard let doc = self.document,
              let docURL = doc.fileURL else {
            // Unsaved document has no local folder on disk
            failTask(urlSchemeTask, code: 404, message: FolioL10n.text("未保存文档无法通过相对路径读取本地资源", "Unsaved documents cannot load local resources via relative paths"))
            return
        }

        let decodedPath = path.removingPercentEncoding ?? path
        let baseDir = docURL.deletingLastPathComponent().standardizedFileURL
        let resolvedFile = baseDir.appendingPathComponent(decodedPath).standardizedFileURL
        let baseDirPrefix = baseDir.path.hasSuffix("/") ? baseDir.path : baseDir.path + "/"
        guard resolvedFile.path == baseDir.path || resolvedFile.path.hasPrefix(baseDirPrefix) else {
            failTask(urlSchemeTask, code: 403, message: FolioL10n.text("越权访问被禁止", "Access denied"))
            return
        }

        if !doc.securityPolicy.allowsExternalNetwork {
            guard DocumentSecurityPolicy.isSafeRelativeAssetExtension(resolvedFile.pathExtension) else {
                failTask(urlSchemeTask, code: 403, message: FolioL10n.text("安全隔离模式下禁止作为子资源读取该类型文件", "Reading this file type as a subresource is blocked in security isolation mode"))
                return
            }
        }

        guard FileManager.default.fileExists(atPath: resolvedFile.path),
              let fileData = try? Data(contentsOf: resolvedFile) else {
            failTask(urlSchemeTask, code: 404, message: FolioL10n.text("文件未找到: \(decodedPath)", "File not found: \(decodedPath)"))
            return
        }

        let mimeType = mimeTypeForExtension(resolvedFile.pathExtension)
        let response = HTTPURLResponse(
            url: urlSchemeTask.request.url!,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: [
                "Content-Type": mimeType,
                "Content-Length": "\(fileData.count)"
            ]
        )!

        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(fileData)
        urlSchemeTask.didFinish()
    }

    private func failTask(_ task: WKURLSchemeTask, code: Int, message: String) {
        let response = HTTPURLResponse(
            url: task.request.url ?? URL(string: "folio-doc://document/")!,
            statusCode: code,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "text/plain; charset=utf-8"]
        )!
        task.didReceive(response)
        if let data = message.data(using: .utf8) {
            task.didReceive(data)
        }
        task.didFinish()
    }

    private func mimeTypeForExtension(_ ext: String) -> String {
        switch ext.lowercased() {
        case "html", "htm": return "text/html; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "js": return "text/javascript; charset=utf-8"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "svg": return "image/svg+xml"
        case "webp": return "image/webp"
        case "pdf": return "application/pdf"
        case "json": return "application/json"
        case "woff": return "font/woff"
        case "woff2": return "font/woff2"
        case "ttf": return "font/ttf"
        case "otf": return "font/otf"
        default: return "application/octet-stream"
        }
    }
}
