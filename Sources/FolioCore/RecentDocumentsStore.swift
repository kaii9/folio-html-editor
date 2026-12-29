import Foundation

public final class RecentDocumentsStore: @unchecked Sendable {
    public static let shared = RecentDocumentsStore()

    private let defaults: UserDefaults
    private let storageKey: String
    private let maxEntries: Int
    private let lock = NSLock()
    private var cachedPaths: [String]?

    public init(
        defaults: UserDefaults = .standard,
        storageKey: String = "com.folio.recentDocuments.v1",
        maxEntries: Int = 15
    ) {
        self.defaults = defaults
        self.storageKey = storageKey
        self.maxEntries = max(1, maxEntries)
    }

    private func normalize(url: URL) -> String {
        return url.standardizedFileURL.path
    }

    private func getOrLoadPathsLocked() -> [String] {
        if let cached = cachedPaths {
            return cached
        }
        guard let data = defaults.data(forKey: storageKey) else {
            cachedPaths = []
            return []
        }
        do {
            let paths = try JSONDecoder().decode([String].self, from: data)
            cachedPaths = paths
            return paths
        } catch {
            cachedPaths = []
            return []
        }
    }

    private func persistLocked(_ paths: [String]) {
        cachedPaths = paths
        if let data = try? JSONEncoder().encode(paths) {
            defaults.set(data, forKey: storageKey)
        }
    }

    /// 记录最近打开的文件路径：标准化路径、去重并移至队首、截断至 maxEntries 并持久化
    public func record(url: URL) {
        let path = normalize(url: url)
        guard !path.isEmpty else { return }

        lock.lock()
        defer { lock.unlock() }

        var paths = getOrLoadPathsLocked()
        paths.removeAll { $0 == path }
        paths.insert(path, at: 0)

        if paths.count > maxEntries {
            paths = Array(paths.prefix(maxEntries))
        }

        persistLocked(paths)
    }

    /// 移除指定文件路径
    public func remove(url: URL) {
        let path = normalize(url: url)
        guard !path.isEmpty else { return }

        lock.lock()
        defer { lock.unlock() }

        var paths = getOrLoadPathsLocked()
        let originalCount = paths.count
        paths.removeAll { $0 == path }

        if paths.count != originalCount {
            persistLocked(paths)
        }
    }

    /// 文件重命名时原地替换路径（保持原顺位；若不在列表中则插入队首）
    public func replace(oldURL: URL, with newURL: URL) {
        let oldPath = normalize(url: oldURL)
        let newPath = normalize(url: newURL)
        guard !newPath.isEmpty else { return }

        lock.lock()
        defer { lock.unlock() }

        var paths = getOrLoadPathsLocked()

        if oldPath == newPath {
            if !paths.contains(newPath) {
                paths.insert(newPath, at: 0)
                if paths.count > maxEntries {
                    paths = Array(paths.prefix(maxEntries))
                }
                persistLocked(paths)
            }
            return
        }

        if let index = paths.firstIndex(of: oldPath) {
            paths[index] = newPath
            var seen = false
            paths = paths.filter { path in
                if path == newPath {
                    if !seen {
                        seen = true
                        return true
                    }
                    return false
                }
                return true
            }
        } else {
            paths.removeAll { $0 == newPath }
            paths.insert(newPath, at: 0)
        }

        if paths.count > maxEntries {
            paths = Array(paths.prefix(maxEntries))
        }

        persistLocked(paths)
    }

    /// 读取最近打开文件列表；existingOnly 为 true 时过滤掉磁盘已不存在的文件
    public func recentURLs(existingOnly: Bool = true) -> [URL] {
        lock.lock()
        defer { lock.unlock() }

        let paths = getOrLoadPathsLocked()
        let urls = paths.map { URL(fileURLWithPath: $0) }
        if existingOnly {
            return urls.filter { FileManager.default.fileExists(atPath: $0.path) }
        } else {
            return urls
        }
    }

    /// 清空全部最近打开记录
    public func clear() {
        lock.lock()
        defer { lock.unlock() }

        cachedPaths = []
        defaults.removeObject(forKey: storageKey)
    }
}
