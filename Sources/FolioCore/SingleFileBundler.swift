import Foundation

public struct SingleFileBundleReport: Equatable, Sendable {
    public let bundledHTML: String
    public let inlinedImageCount: Int
    public let inlinedCSSCount: Int
    public let inlinedJSCount: Int
    public let skippedRemoteCount: Int
    public let missingResources: [String]

    public init(
        bundledHTML: String,
        inlinedImageCount: Int,
        inlinedCSSCount: Int,
        inlinedJSCount: Int,
        skippedRemoteCount: Int,
        missingResources: [String]
    ) {
        self.bundledHTML = bundledHTML
        self.inlinedImageCount = inlinedImageCount
        self.inlinedCSSCount = inlinedCSSCount
        self.inlinedJSCount = inlinedJSCount
        self.skippedRemoteCount = skippedRemoteCount
        self.missingResources = missingResources
    }
}

public enum SingleFileBundler: Sendable {
    private enum PathKind {
        case skip
        case remote
        case local(decodedPath: String)
    }

    private static func stripQueryAndHash(_ path: String) -> String {
        var result = path
        if let idx = result.firstIndex(where: { $0 == "?" || $0 == "#" }) {
            result = String(result[..<idx])
        }
        return result
    }

    private static func classifyPath(_ rawPath: String) -> PathKind {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .skip }

        let lower = trimmed.lowercased()
        if lower.hasPrefix("data:") ||
           lower.hasPrefix("blob:") ||
           lower.hasPrefix("#") ||
           lower.hasPrefix("mailto:") ||
           lower.hasPrefix("javascript:") {
            return .skip
        }

        if lower.hasPrefix("http://") ||
           lower.hasPrefix("https://") ||
           lower.hasPrefix("//") {
            return .remote
        }

        let cleaned = stripQueryAndHash(trimmed)
        guard !cleaned.isEmpty else { return .skip }
        let decoded = cleaned.removingPercentEncoding ?? cleaned
        return .local(decodedPath: decoded)
    }

    private static func resolveSafeAssetURL(decodedPath: String, relativeTo targetDir: URL, rootBaseDir: URL) -> URL? {
        let canonicalRoot = rootBaseDir.resolvingSymlinksInPath().standardizedFileURL
        let rawResolved: URL
        if decodedPath.hasPrefix("/") {
            rawResolved = URL(fileURLWithPath: decodedPath).standardizedFileURL
        } else {
            rawResolved = targetDir.appendingPathComponent(decodedPath).standardizedFileURL
        }
        let resolved = rawResolved.resolvingSymlinksInPath().standardizedFileURL
        let basePrefix = canonicalRoot.path.hasSuffix("/") ? canonicalRoot.path : canonicalRoot.path + "/"
        if resolved.path != canonicalRoot.path && !resolved.path.hasPrefix(basePrefix) {
            return nil
        }
        return resolved
    }

    private static func mimeType(for fileURL: URL) -> String {
        let ext = fileURL.pathExtension.lowercased()
        switch ext {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "svg": return "image/svg+xml"
        case "webp": return "image/webp"
        case "ico": return "image/x-icon"
        case "woff": return "font/woff"
        case "woff2": return "font/woff2"
        case "ttf": return "font/ttf"
        case "otf": return "font/otf"
        case "css": return "text/css"
        case "js": return "text/javascript"
        default: return "application/octet-stream"
        }
    }

    private static func extractAttribute(_ attrName: String, from tag: String) -> (value: String, range: NSRange)? {
        let pattern = "(?i)\\b\(attrName)\\s*=\\s*(?:'([^']*)'|\"([^\"]*)\"|([^\\s>]+))"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let nsTag = tag as NSString
        guard let match = regex.firstMatch(in: tag, range: NSRange(location: 0, length: nsTag.length)) else {
            return nil
        }
        for g in 1...3 {
            let r = match.range(at: g)
            if r.location != NSNotFound {
                return (nsTag.substring(with: r), match.range)
            }
        }
        return nil
    }

    private static func inlineCSSURLs(
        css: String,
        cssDir: URL,
        rootBaseDir: URL?,
        inlinedImageCount: inout Int,
        missingResources: inout [String]
    ) -> String {
        let pattern = "(?i)\\burl\\(\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s'\")]*))\\s*\\)"
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return css
        }

        let nsCSS = css as NSString
        let matches = regex.matches(in: css, range: NSRange(location: 0, length: nsCSS.length))
        guard !matches.isEmpty else { return css }

        var replacements: [(range: NSRange, replacement: String)] = []

        for match in matches {
            var rawURL: String?
            for g in 1...3 {
                let r = match.range(at: g)
                if r.location != NSNotFound {
                    rawURL = nsCSS.substring(with: r)
                    break
                }
            }
            guard let urlStr = rawURL else { continue }
            let kind = classifyPath(urlStr)
            switch kind {
            case .skip, .remote:
                continue
            case .local(let decodedPath):
                guard let root = rootBaseDir else {
                    continue
                }
                guard let fileURL = resolveSafeAssetURL(decodedPath: decodedPath, relativeTo: cssDir, rootBaseDir: root) else {
                    missingResources.append(urlStr)
                    continue
                }
                guard let data = try? Data(contentsOf: fileURL) else {
                    missingResources.append(urlStr)
                    continue
                }
                let mime = mimeType(for: fileURL)
                let base64 = data.base64EncodedString()
                let dataURI = "data:\(mime);base64,\(base64)"
                replacements.append((range: match.range, replacement: "url(\"\(dataURI)\")"))
                inlinedImageCount += 1
            }
        }

        var result = css
        for item in replacements.reversed() {
            result = (result as NSString).replacingCharacters(in: item.range, with: item.replacement)
        }
        return result
    }

    /// 将 HTML 引用的本地相对图片、CSS（含 CSS 内 url(...) 图片/字体）与 JS 内联为单个独立 HTML 文件。
    /// - Parameters:
    ///   - html: 原始 HTML 源码
    ///   - baseDirectoryURL: 原 HTML 所在目录（若为 nil，则跳过所有相对本地路径并直接返回原 HTML）
    public static func bundle(html: String, baseDirectoryURL: URL?) -> SingleFileBundleReport {
        let baseDir = baseDirectoryURL?.standardizedFileURL

        var inlinedImageCount = 0
        var inlinedCSSCount = 0
        var inlinedJSCount = 0
        var skippedRemoteCount = 0
        var missingResources: [String] = []

        var currentHTML = html

        // 1. Process inline <style>...</style> blocks in original HTML
        if let styleRegex = try? NSRegularExpression(pattern: "(?i)(<style\\b[^>]*>)([\\s\\S]*?)(</style\\s*>)") {
            let ns = currentHTML as NSString
            let matches = styleRegex.matches(in: currentHTML, range: NSRange(location: 0, length: ns.length))
            var replacements: [(range: NSRange, replacement: String)] = []
            for match in matches {
                let openTag = ns.substring(with: match.range(at: 1))
                let cssContent = ns.substring(with: match.range(at: 2))
                let closeTag = ns.substring(with: match.range(at: 3))
                if let root = baseDir {
                    let inlined = inlineCSSURLs(
                        css: cssContent,
                        cssDir: root,
                        rootBaseDir: root,
                        inlinedImageCount: &inlinedImageCount,
                        missingResources: &missingResources
                    )
                    if inlined != cssContent {
                        replacements.append((range: match.range, replacement: openTag + inlined + closeTag))
                    }
                }
            }
            for rep in replacements.reversed() {
                currentHTML = (currentHTML as NSString).replacingCharacters(in: rep.range, with: rep.replacement)
            }
        }

        // 2. Process <link ...> stylesheet tags
        if let linkRegex = try? NSRegularExpression(pattern: "(?i)<link\\b([^>]*)>") {
            let ns = currentHTML as NSString
            let matches = linkRegex.matches(in: currentHTML, range: NSRange(location: 0, length: ns.length))
            var replacements: [(range: NSRange, replacement: String)] = []
            for match in matches {
                let tag = ns.substring(with: match.range)
                guard let relAttr = extractAttribute("rel", from: tag) else {
                    continue
                }
                let trimmedRel = relAttr.value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let isStylesheet = trimmedRel == "stylesheet" || trimmedRel.split(separator: " ").contains("stylesheet")
                guard isStylesheet else {
                    continue
                }
                guard let hrefAttr = extractAttribute("href", from: tag) else {
                    continue
                }
                let rawHref = hrefAttr.value
                let kind = classifyPath(rawHref)
                switch kind {
                case .skip:
                    continue
                case .remote:
                    skippedRemoteCount += 1
                case .local(let decodedPath):
                    guard let root = baseDir else {
                        continue
                    }
                    guard let fileURL = resolveSafeAssetURL(decodedPath: decodedPath, relativeTo: root, rootBaseDir: root) else {
                        missingResources.append(rawHref)
                        continue
                    }
                    guard let cssContent = try? String(contentsOf: fileURL, encoding: .utf8) else {
                        missingResources.append(rawHref)
                        continue
                    }
                    let cssDir = fileURL.deletingLastPathComponent().standardizedFileURL
                    let inlinedCSS = inlineCSSURLs(
                        css: cssContent,
                        cssDir: cssDir,
                        rootBaseDir: root,
                        inlinedImageCount: &inlinedImageCount,
                        missingResources: &missingResources
                    )
                    let safeAttr = rawHref.replacingOccurrences(of: "\"", with: "&quot;")
                    let styleTag = "<style data-bundled-from=\"\(safeAttr)\">\n\(inlinedCSS)\n</style>"
                    replacements.append((range: match.range, replacement: styleTag))
                    inlinedCSSCount += 1
                }
            }
            for rep in replacements.reversed() {
                currentHTML = (currentHTML as NSString).replacingCharacters(in: rep.range, with: rep.replacement)
            }
        }

        // 3. Process <img ...> tags
        if let imgRegex = try? NSRegularExpression(pattern: "(?i)<img\\b([^>]*)>") {
            let ns = currentHTML as NSString
            let matches = imgRegex.matches(in: currentHTML, range: NSRange(location: 0, length: ns.length))
            var replacements: [(range: NSRange, replacement: String)] = []
            for match in matches {
                var tag = ns.substring(with: match.range)
                guard let srcAttr = extractAttribute("src", from: tag) else {
                    continue
                }
                let rawSrc = srcAttr.value
                let kind = classifyPath(rawSrc)
                switch kind {
                case .skip:
                    continue
                case .remote:
                    skippedRemoteCount += 1
                case .local(let decodedPath):
                    guard let root = baseDir else {
                        continue
                    }
                    guard let fileURL = resolveSafeAssetURL(decodedPath: decodedPath, relativeTo: root, rootBaseDir: root) else {
                        missingResources.append(rawSrc)
                        continue
                    }
                    guard let data = try? Data(contentsOf: fileURL) else {
                        missingResources.append(rawSrc)
                        continue
                    }
                    let mime = mimeType(for: fileURL)
                    let base64 = data.base64EncodedString()
                    let dataURI = "data:\(mime);base64,\(base64)"
                    let newSrcAttr = "src=\"\(dataURI)\""
                    tag = (tag as NSString).replacingCharacters(in: srcAttr.range, with: newSrcAttr)
                    replacements.append((range: match.range, replacement: tag))
                    inlinedImageCount += 1
                }
            }
            for rep in replacements.reversed() {
                currentHTML = (currentHTML as NSString).replacingCharacters(in: rep.range, with: rep.replacement)
            }
        }

        // 4. Process <script ...>...</script> tags
        if let scriptRegex = try? NSRegularExpression(pattern: "(?i)<script\\b([^>]*)>([\\s\\S]*?)</script\\s*>") {
            let ns = currentHTML as NSString
            let matches = scriptRegex.matches(in: currentHTML, range: NSRange(location: 0, length: ns.length))
            var replacements: [(range: NSRange, replacement: String)] = []
            for match in matches {
                let openAttrs = ns.substring(with: match.range(at: 1))
                guard let srcAttr = extractAttribute("src", from: openAttrs) else {
                    continue
                }
                let rawSrc = srcAttr.value
                let kind = classifyPath(rawSrc)
                switch kind {
                case .skip:
                    continue
                case .remote:
                    skippedRemoteCount += 1
                case .local(let decodedPath):
                    guard let root = baseDir else {
                        continue
                    }
                    guard let fileURL = resolveSafeAssetURL(decodedPath: decodedPath, relativeTo: root, rootBaseDir: root) else {
                        missingResources.append(rawSrc)
                        continue
                    }
                    guard var jsContent = try? String(contentsOf: fileURL, encoding: .utf8) else {
                        missingResources.append(rawSrc)
                        continue
                    }
                    jsContent = jsContent.replacingOccurrences(of: "(?i)</script", with: "<\\\\/script", options: .regularExpression)
                    let safeAttr = rawSrc.replacingOccurrences(of: "\"", with: "&quot;")
                    let scriptTag = "<script data-bundled-from=\"\(safeAttr)\">\n\(jsContent)\n</script>"
                    replacements.append((range: match.range, replacement: scriptTag))
                    inlinedJSCount += 1
                }
            }
            for rep in replacements.reversed() {
                currentHTML = (currentHTML as NSString).replacingCharacters(in: rep.range, with: rep.replacement)
            }
        }

        return SingleFileBundleReport(
            bundledHTML: currentHTML,
            inlinedImageCount: inlinedImageCount,
            inlinedCSSCount: inlinedCSSCount,
            inlinedJSCount: inlinedJSCount,
            skippedRemoteCount: skippedRemoteCount,
            missingResources: missingResources
        )
    }
}
