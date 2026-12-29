import Foundation

public enum ImageLinkDetector {
    private static let validExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "webp", "svg", "avif", "bmp"
    ]

    /// 判断给定 URL / 路径是否指向常见图片资源（png/jpg/jpeg/gif/webp/svg/avif/bmp，支持带 query/hash 或 data:image/）
    public static func isImageURL(_ rawURL: String) -> Bool {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("data:image/") {
            return true
        }

        var cleanPath = trimmed
        if let qIdx = cleanPath.firstIndex(of: "?") {
            cleanPath = String(cleanPath[..<qIdx])
        }
        if let hIdx = cleanPath.firstIndex(of: "#") {
            cleanPath = String(cleanPath[..<hIdx])
        }

        let lastSegment = cleanPath.split(separator: "/").last.map(String.init) ?? cleanPath
        guard let dotIdx = lastSegment.lastIndex(of: ".") else { return false }
        let ext = String(lastSegment[lastSegment.index(after: dotIdx)...]).lowercased()
        return validExtensions.contains(ext)
    }

    /// 为图片下载生成合法安全的 macOS 文件名：
    /// - 优先从 URL 路径末段提取带合法图片后缀的文件名（做 percent-decoding）
    /// - 若为 data:image/<ext>;base64,... 则根据 MIME 生成后缀（如 image.png / image.svg）
    /// - 若提供了非空 alt 且原 URL 无可读文件名，则用清理后的 alt + 扩展名
    /// - 严格剔除 `/`、`:`、换行符与首尾空白，避免路径穿越或非法文件名
    public static func suggestedFilename(for src: String, alt: String? = nil) -> String {
        let trimmedSrc = src.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowerSrc = trimmedSrc.lowercased()

        // 1. 若为 data:image/<ext>;base64,...
        if lowerSrc.hasPrefix("data:image/") {
            let ext = extractDataURIExtension(from: lowerSrc) ?? "png"
            if let alt = alt {
                let cleanAlt = sanitizeFilename(alt)
                if !cleanAlt.isEmpty {
                    if cleanAlt.lowercased().hasSuffix(".\(ext)") {
                        return cleanAlt
                    } else {
                        return "\(cleanAlt).\(ext)"
                    }
                }
            }
            return "image.\(ext)"
        }

        // 2. 优先从 URL 路径末段提取带合法图片后缀的文件名（做 percent-decoding）
        var cleanPath = trimmedSrc
        if let qIdx = cleanPath.firstIndex(of: "?") {
            cleanPath = String(cleanPath[..<qIdx])
        }
        if let hIdx = cleanPath.firstIndex(of: "#") {
            cleanPath = String(cleanPath[..<hIdx])
        }

        if let lastComponent = cleanPath.split(separator: "/").last.map(String.init) {
            let decoded = lastComponent.removingPercentEncoding ?? lastComponent
            if let dotIdx = decoded.lastIndex(of: ".") {
                let ext = String(decoded[decoded.index(after: dotIdx)...]).lowercased()
                if validExtensions.contains(ext) {
                    let sanitized = sanitizeFilename(decoded)
                    if !sanitized.isEmpty && sanitized.lowercased().hasSuffix(".\(ext)") {
                        return sanitized
                    }
                }
            }
        }

        // 3. 若提供了非空 alt 且原 URL 无可读文件名，则用清理后的 alt + 扩展名
        if let alt = alt {
            let cleanAlt = sanitizeFilename(alt)
            if !cleanAlt.isEmpty {
                for validExt in validExtensions {
                    if cleanAlt.lowercased().hasSuffix(".\(validExt)") {
                        return cleanAlt
                    }
                }
                return "\(cleanAlt).png"
            }
        }

        // 4. 回退默认文件名
        return "image.png"
    }

    private static func extractDataURIExtension(from lowerSrc: String) -> String? {
        guard lowerSrc.hasPrefix("data:image/") else { return nil }
        let afterPrefix = lowerSrc.dropFirst("data:image/".count)
        guard let endIdx = afterPrefix.firstIndex(where: { $0 == ";" || $0 == "," || $0 == "+" }) else {
            return nil
        }
        let subtype = String(afterPrefix[..<endIdx])
        if validExtensions.contains(subtype) {
            return subtype
        }
        if subtype.contains("svg") { return "svg" }
        return nil
    }

    private static func sanitizeFilename(_ string: String) -> String {
        var result = ""
        for ch in string {
            if ch == "/" || ch == "\\" || ch == ":" || ch == "\t" || ch == "\0" || ch.isNewline {
                continue
            }
            result.append(ch)
        }
        var trimmed = result.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasPrefix(".") {
            trimmed.removeFirst()
        }
        while trimmed.hasSuffix(".") {
            trimmed.removeLast()
        }
        return trimmed.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
