import Foundation

public enum FileRenameError: LocalizedError, Equatable, Sendable {
    case emptyName
    case invalidCharacters
    case sameName
    case alreadyExists(String)

    public var errorDescription: String? {
        switch self {
        case .emptyName:
            return FolioL10n.text("文件名不能为空", "Filename cannot be empty")
        case .invalidCharacters:
            return FolioL10n.text("文件名不能包含 /、\\、: 或换行符", "Filename cannot contain /, \\, : or newlines")
        case .sameName:
            return FolioL10n.text("新文件名与当前名称相同", "New filename is the same as current name")
        case .alreadyExists(let name):
            return FolioL10n.text("同目录下已存在同名文件：\(name)", "A file with the same name already exists in this folder: \(name)")
        }
    }
}

public enum FileRenameHelper {
    /// 提取用于编辑框预填的文件名主干（去除 .html / .htm 后缀，保留其余字符）
    public static func stem(for filename: String) -> String {
        let lower = filename.lowercased()
        if lower.hasSuffix(".html") {
            return String(filename.dropLast(5))
        } else if lower.hasSuffix(".htm") {
            return String(filename.dropLast(4))
        } else {
            return filename
        }
    }

    /// 校验用户输入的新文件名并生成同目录下的目标 URL：
    /// - 去除首尾空白；空值返回 .failure(.emptyName)
    /// - 含 `/`, `\`, `:`, `\0`, 换行符或本身为 `.` / `..` 返回 .failure(.invalidCharacters)
    /// - 若用户未输入 `.html`/`.htm` 后缀，自动沿用原文件后缀（原为 htm 则用 .htm，否则默认 .html）
    /// - 与原路径完全一致返回 .failure(.sameName)
    /// - 忽略大小写比较若非纯大小写变更且 `fileExists(targetURL)` 为 true，返回 .failure(.alreadyExists(finalName))
    public static func resolveTargetURL(
        currentURL: URL,
        proposedInput: String,
        fileExists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }
    ) -> Result<URL, FileRenameError> {
        let trimmed = proposedInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return .failure(.emptyName)
        }

        if trimmed == "." || trimmed == ".." || trimmed.contains(where: {
            $0 == "/" || $0 == "\\" || $0 == ":" || $0 == "\0" || $0.isNewline
        }) {
            return .failure(.invalidCharacters)
        }

        let lowerTrimmed = trimmed.lowercased()
        let finalName: String
        if lowerTrimmed.hasSuffix(".html") || lowerTrimmed.hasSuffix(".htm") {
            finalName = trimmed
        } else {
            let currentExt = currentURL.pathExtension.lowercased()
            let ext = (currentExt == "htm") ? ".htm" : ".html"
            finalName = trimmed + ext
        }

        let directoryURL = currentURL.deletingLastPathComponent()
        let targetURL = directoryURL.appendingPathComponent(finalName)

        if targetURL.standardizedFileURL.path == currentURL.standardizedFileURL.path {
            return .failure(.sameName)
        }

        let isCaseOnly = (targetURL.standardizedFileURL.path.caseInsensitiveCompare(currentURL.standardizedFileURL.path) == .orderedSame)
        if !isCaseOnly && fileExists(targetURL) {
            return .failure(.alreadyExists(finalName))
        }

        return .success(targetURL)
    }
}
