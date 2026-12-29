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

    private func readEntriesLocked() -> [String: ReadingProgressEntry] {
        guard let data = defaults.data(forKey: storageKey) else { return [:] }
        do {
            return try JSONDecoder().decode([String: ReadingProgressEntry].self, from: data)
        } catch {
            return [:]
        }
    }

    private func writeEntriesLocked(_ entries: [String: ReadingProgressEntry]) {
        do {
            let data = try JSONEncoder().encode(entries)
            defaults.set(data, forKey: storageKey)
        } catch {
            // No-op if encoding fails
        }
    }

    public func save(filePath: String, scrollY: Double, progress: Double, timestamp: TimeInterval = Date().timeIntervalSince1970) {
        guard let normalizedPath = normalizePath(filePath) else { return }

        lock.lock()
        defer { lock.unlock() }

        if scrollY < 20 && progress < 0.01 {
            var entries = readEntriesLocked()
            if entries.removeValue(forKey: normalizedPath) != nil {
                writeEntriesLocked(entries)
            }
            return
        }

        var entries = readEntriesLocked()
        entries[normalizedPath] = ReadingProgressEntry(scrollY: scrollY, progress: progress, updatedAt: timestamp)

        if entries.count > maxEntries {
            let sortedByAge = entries.sorted { $0.value.updatedAt < $1.value.updatedAt }
            let excess = entries.count - maxEntries
            for i in 0..<excess {
                entries.removeValue(forKey: sortedByAge[i].key)
            }
        }

        writeEntriesLocked(entries)
    }

    public func load(filePath: String) -> ReadingProgressEntry? {
        guard let normalizedPath = normalizePath(filePath) else { return nil }

        lock.lock()
        defer { lock.unlock() }

        let entries = readEntriesLocked()
        return entries[normalizedPath]
    }

    public func remove(filePath: String) {
        guard let normalizedPath = normalizePath(filePath) else { return }

        lock.lock()
        defer { lock.unlock() }

        var entries = readEntriesLocked()
        if entries.removeValue(forKey: normalizedPath) != nil {
            writeEntriesLocked(entries)
        }
    }
}
