import Foundation

public struct ReadingProgressEntry: Codable, Equatable, Sendable {
    public let scrollY: Double
    public let progress: Double
    public let updatedAt: TimeInterval

    public init(scrollY: Double, progress: Double, updatedAt: TimeInterval = Date().timeIntervalSince1970) {
        self.scrollY = max(0, scrollY)
        self.progress = min(max(0, progress), 1.0)
        self.updatedAt = updatedAt
    }
}

public final class ReadingProgressStore: @unchecked Sendable {
    public static let shared = ReadingProgressStore()

    private let defaults: UserDefaults
    private let storageKey: String
    private let maxEntries: Int
    private let lock = NSLock()
    private let ioQueue = DispatchQueue(label: "com.folio.readingProgress.io", qos: .utility)
    private var cachedEntries: [String: ReadingProgressEntry]?

    public init(defaults: UserDefaults = .standard, storageKey: String = "com.folio.readingProgress.v1", maxEntries: Int = 200) {
        self.defaults = defaults
        self.storageKey = storageKey
        self.maxEntries = max(1, maxEntries)
    }

    private func normalizePath(_ path: String) -> String? {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return URL(fileURLWithPath: trimmed).standardizedFileURL.path
    }

    private func getOrLoadEntriesLocked() -> [String: ReadingProgressEntry] {
        if let cached = cachedEntries {
            return cached
        }
        guard let data = defaults.data(forKey: storageKey) else {
            cachedEntries = [:]
            return [:]
        }
        do {
            let entries = try JSONDecoder().decode([String: ReadingProgressEntry].self, from: data)
            cachedEntries = entries
            return entries
        } catch {
            cachedEntries = [:]
            return [:]
        }
    }

    private func writeSnapshotToDefaults(_ entries: [String: ReadingProgressEntry]) {
        do {
            let data = try JSONEncoder().encode(entries)
            defaults.set(data, forKey: storageKey)
        } catch {
            // No-op if encoding fails
        }
    }

    private func updateEntriesLocked(normalizedPath: String, scrollY: Double, progress: Double, timestamp: TimeInterval) -> (hasChanges: Bool, snapshot: [String: ReadingProgressEntry]) {
        var entries = getOrLoadEntriesLocked()

        if scrollY < 20 && progress < 0.01 {
            if entries.removeValue(forKey: normalizedPath) != nil {
                cachedEntries = entries
                return (true, entries)
            }
            return (false, entries)
        }

        entries[normalizedPath] = ReadingProgressEntry(scrollY: scrollY, progress: progress, updatedAt: timestamp)

        if entries.count > maxEntries {
            let sortedByAge = entries.sorted { $0.value.updatedAt < $1.value.updatedAt }
            let excess = entries.count - maxEntries
            for i in 0..<excess {
                entries.removeValue(forKey: sortedByAge[i].key)
            }
        }

        cachedEntries = entries
        return (true, entries)
    }

    public func save(filePath: String, scrollY: Double, progress: Double, timestamp: TimeInterval = Date().timeIntervalSince1970) {
        guard let normalizedPath = normalizePath(filePath) else { return }

        lock.lock()
        let result = updateEntriesLocked(normalizedPath: normalizedPath, scrollY: scrollY, progress: progress, timestamp: timestamp)
        lock.unlock()

        if result.hasChanges {
            ioQueue.sync {
                self.writeSnapshotToDefaults(result.snapshot)
            }
        }
    }

    /// 立即更新内存缓存，并在低优先级后台串行队列持久化至 UserDefaults（严禁阻塞主线程滚动）
    public func saveAsync(filePath: String, scrollY: Double, progress: Double, timestamp: TimeInterval = Date().timeIntervalSince1970) {
        guard let normalizedPath = normalizePath(filePath) else { return }

        lock.lock()
        let result = updateEntriesLocked(normalizedPath: normalizedPath, scrollY: scrollY, progress: progress, timestamp: timestamp)
        lock.unlock()

        if result.hasChanges {
            ioQueue.async {
                self.writeSnapshotToDefaults(result.snapshot)
            }
        }
    }

    public func load(filePath: String) -> ReadingProgressEntry? {
        guard let normalizedPath = normalizePath(filePath) else { return nil }

        lock.lock()
        defer { lock.unlock() }

        let entries = getOrLoadEntriesLocked()
        return entries[normalizedPath]
    }

    public func remove(filePath: String) {
        guard let normalizedPath = normalizePath(filePath) else { return }

        lock.lock()
        var entries = getOrLoadEntriesLocked()
        let removed = entries.removeValue(forKey: normalizedPath) != nil
        if removed {
            cachedEntries = entries
        }
        let snapshot = entries
        lock.unlock()

        if removed {
            ioQueue.sync {
                self.writeSnapshotToDefaults(snapshot)
            }
        }
    }

    public func flushPendingWritesForTesting() {
        ioQueue.sync {}
    }
}
