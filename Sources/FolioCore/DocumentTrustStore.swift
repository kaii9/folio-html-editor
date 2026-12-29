import Foundation

public struct DocumentTrustRecord: Codable, Equatable, Sendable {
    public let policy: DocumentSecurityPolicy
    public let contentSHA256: String
    public let updatedAt: TimeInterval

    public init(policy: DocumentSecurityPolicy, contentSHA256: String, updatedAt: TimeInterval = Date().timeIntervalSince1970) {
        self.policy = policy
        self.contentSHA256 = contentSHA256
        self.updatedAt = updatedAt
    }
}

public final class DocumentTrustStore: @unchecked Sendable {
    public static let shared = DocumentTrustStore()

    private let defaults: UserDefaults
    private let storageKey: String
    private let maxEntries: Int
    private let lock = NSLock()
    private var cachedEntries: [String: DocumentTrustRecord]?

    public init(
        defaults: UserDefaults = .standard,
        storageKey: String = "com.folio.documentTrust.v1",
        maxEntries: Int = 300
    ) {
        self.defaults = defaults
        self.storageKey = storageKey
        self.maxEntries = max(1, maxEntries)
    }

    private func normalizeURL(_ url: URL) -> String {
        url.standardizedFileURL.path
    }

    private func getOrLoadEntriesLocked() -> [String: DocumentTrustRecord] {
        if let cached = cachedEntries {
            return cached
        }
        guard let data = defaults.data(forKey: storageKey) else {
            cachedEntries = [:]
            return [:]
        }
        do {
            let entries = try JSONDecoder().decode([String: DocumentTrustRecord].self, from: data)
            cachedEntries = entries
            return entries
        } catch {
            cachedEntries = [:]
            return [:]
        }
    }

    private func persistLocked(_ entries: [String: DocumentTrustRecord]) {
        cachedEntries = entries
        if let data = try? JSONEncoder().encode(entries) {
            defaults.set(data, forKey: storageKey)
        }
    }

    /// 仅当路径匹配且 contentSHA256 完全一致时才返回已记住策略；内容变动返回 nil（触发重新扫描）
    public func decision(for fileURL: URL, contentSHA256: String) -> DocumentSecurityPolicy? {
        lock.lock()
        defer { lock.unlock() }

        let key = normalizeURL(fileURL)
        let entries = getOrLoadEntriesLocked()
        guard let record = entries[key], record.contentSHA256 == contentSHA256 else {
            return nil
        }
        return record.policy
    }

    public func save(
        policy: DocumentSecurityPolicy,
        for fileURL: URL,
        contentSHA256: String,
        timestamp: TimeInterval = Date().timeIntervalSince1970
    ) {
        lock.lock()
        defer { lock.unlock() }

        let key = normalizeURL(fileURL)
        var entries = getOrLoadEntriesLocked()
        entries[key] = DocumentTrustRecord(policy: policy, contentSHA256: contentSHA256, updatedAt: timestamp)

        if entries.count > maxEntries {
            let sortedByAge = entries.sorted { $0.value.updatedAt < $1.value.updatedAt }
            let excess = entries.count - maxEntries
            for i in 0..<excess {
                entries.removeValue(forKey: sortedByAge[i].key)
            }
        }

        persistLocked(entries)
    }

    public func migrate(from oldURL: URL, to newURL: URL) {
        lock.lock()
        defer { lock.unlock() }

        let oldKey = normalizeURL(oldURL)
        let newKey = normalizeURL(newURL)
        guard oldKey != newKey else { return }

        var entries = getOrLoadEntriesLocked()
        if let record = entries.removeValue(forKey: oldKey) {
            entries[newKey] = record
            persistLocked(entries)
        }
    }

    public func remove(for fileURL: URL) {
        lock.lock()
        defer { lock.unlock() }

        let key = normalizeURL(fileURL)
        var entries = getOrLoadEntriesLocked()
        if entries.removeValue(forKey: key) != nil {
            persistLocked(entries)
        }
    }

    public func clearAll() {
        lock.lock()
        defer { lock.unlock() }

        cachedEntries = [:]
        defaults.removeObject(forKey: storageKey)
    }

    public func count() -> Int {
        lock.lock()
        defer { lock.unlock() }

        return getOrLoadEntriesLocked().count
    }
}
