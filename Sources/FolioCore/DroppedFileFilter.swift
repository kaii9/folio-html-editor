import Foundation

public enum DroppedFileFilter {
    /// 从拖入的 URL 列表中筛选出本地 `.html` / `.htm` 文件 URL（忽略大小写，按标准化路径去重并保持顺序）
    public static func extractHTMLFileURLs(from urls: [URL]) -> [URL] {
        var seenPaths = Set<String>()
        var result: [URL] = []

        for url in urls {
            guard url.isFileURL else { continue }
            guard !url.hasDirectoryPath else { continue }

            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
                continue
            }

            let ext = url.pathExtension.lowercased()
            guard ext == "html" || ext == "htm" else { continue }

            let standardizedPath = url.standardizedFileURL.path
            if seenPaths.insert(standardizedPath).inserted {
                result.append(url)
            }
        }

        return result
    }

    /// 判断 URL 列表是否包含至少一个本地 HTML 文件
    public static func containsHTMLFile(in urls: [URL]) -> Bool {
        return !extractHTMLFileURLs(from: urls).isEmpty
    }
}
