import Foundation

public enum ResolvedLink: Equatable, Sendable {
    case inPageAnchor(String)
    case externalURL(URL)
    case localFile(URL)
    case invalid
}

public enum LinkResolver {
    public static func resolve(href: String, documentURL: URL?) -> ResolvedLink {
        // 1. 去除首尾空白；若为空返回 .invalid
        let trimmed = href.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .invalid }

        // 2. 若以 "#" 开头：返回 .inPageAnchor(decodedAnchor)（去掉 # 并 removingPercentEncoding ?? raw；若去掉 # 后为空返回 .invalid）
        if trimmed.hasPrefix("#") {
            let rawAnchor = String(trimmed.dropFirst())
            let decoded = rawAnchor.removingPercentEncoding ?? rawAnchor
            guard !decoded.isEmpty else { return .invalid }
            return .inPageAnchor(decoded)
        }

        // 3. 若忽略大小写以 "javascript:" 或 "data:" 开头：返回 .invalid
        let lowercased = trimmed.lowercased()
        if lowercased.hasPrefix("javascript:") || lowercased.hasPrefix("data:") {
            return .invalid
        }

        // 4. 若忽略大小写以 "folio-doc://" 开头
        if lowercased.hasPrefix("folio-doc://") {
            var comp = URLComponents(string: trimmed)
            if comp == nil, let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) {
                comp = URLComponents(string: encoded)
            }
            guard let components = comp else {
                return .invalid
            }
            var path = components.path
            while path.hasPrefix("/") {
                path.removeFirst()
            }
            let decodedPath = path.removingPercentEncoding ?? path
            if decodedPath.isEmpty || decodedPath == "index.html" {
                if let fragment = components.fragment, !fragment.isEmpty {
                    let decodedFragment = fragment.removingPercentEncoding ?? fragment
                    return .inPageAnchor(decodedFragment)
                } else {
                    return .invalid
                }
            } else {
                guard let docURL = documentURL else { return .invalid }
                let baseDir = docURL.deletingLastPathComponent()
                let resolved = resolvePath(decodedPath, relativeTo: baseDir)
                return .localFile(resolved)
            }
        }

        // 5. 若忽略大小写以 "file://" 开头
        if lowercased.hasPrefix("file://") {
            var withoutFragmentAndQuery = trimmed
            if let idx = withoutFragmentAndQuery.firstIndex(where: { $0 == "#" || $0 == "?" }) {
                withoutFragmentAndQuery = String(withoutFragmentAndQuery[..<idx])
            }

            if let url = URL(string: withoutFragmentAndQuery), url.isFileURL {
                return .localFile(url.standardizedFileURL)
            } else {
                var rawPath = withoutFragmentAndQuery
                let lower = rawPath.lowercased()
                if lower.hasPrefix("file://localhost") {
                    rawPath = String(rawPath.dropFirst("file://localhost".count))
                } else if lower.hasPrefix("file://") {
                    rawPath = String(rawPath.dropFirst("file://".count))
                }
                let decodedPath = rawPath.removingPercentEncoding ?? rawPath
                if decodedPath.hasPrefix("/") {
                    return .localFile(URL(fileURLWithPath: decodedPath).standardizedFileURL)
                } else {
                    return .invalid
                }
            }
        }

        // 6. 若匹配其他显式协议头（正则 ^[a-zA-Z][a-zA-Z0-9+.-]*:）
        if trimmed.range(of: "^[a-zA-Z][a-zA-Z0-9+.-]*:", options: .regularExpression) != nil {
            if let url = URL(string: trimmed) {
                return .externalURL(url)
            } else if let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed),
                      let url = URL(string: encoded) {
                return .externalURL(url)
            } else {
                return .invalid
            }
        }

        // 7. 其余情况视为本地相对路径或绝对路径
        var rawPath = trimmed
        if let idx = rawPath.firstIndex(where: { $0 == "#" || $0 == "?" }) {
            rawPath = String(rawPath[..<idx])
        }
        let decoded = rawPath.removingPercentEncoding ?? rawPath
        guard !decoded.isEmpty else { return .invalid }

        if decoded.hasPrefix("/") {
            return .localFile(URL(fileURLWithPath: decoded).standardizedFileURL)
        } else if let docURL = documentURL {
            let baseDir = docURL.deletingLastPathComponent()
            let resolved = resolvePath(decoded, relativeTo: baseDir)
            return .localFile(resolved)
        } else {
            return .invalid
        }
    }

    private static func resolvePath(_ path: String, relativeTo baseDir: URL) -> URL {
        return URL(fileURLWithPath: path, relativeTo: baseDir).standardizedFileURL
    }
}
