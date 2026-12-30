import Foundation
import CryptoKit

public enum VersionSnapshotKind: String, Codable, Equatable, Sendable {
    case initial
    case autoSave
    case manual
    case preRestore

    public var displayTitle: String {
        switch self {
        case .initial: return FolioL10n.text("初始基准", "Baseline")
        case .autoSave: return FolioL10n.text("自动保存", "Auto-Save")
        case .manual: return FolioL10n.text("手动快照", "Manual Snapshot")
        case .preRestore: return FolioL10n.text("回滚前备份", "Pre-Restore Backup")
        }
    }
}

public struct VersionSnapshot: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let timestamp: TimeInterval
    public let label: String
    public let kind: VersionSnapshotKind
    public let contentSHA256: String
    public let byteCount: Int
    public let charCount: Int
    public let lineCount: Int
    public let fileName: String

    public init(
        id: String,
        timestamp: TimeInterval,
        label: String,
        kind: VersionSnapshotKind,
        contentSHA256: String,
        byteCount: Int,
        charCount: Int,
        lineCount: Int,
        fileName: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.label = label
        self.kind = kind
        self.contentSHA256 = contentSHA256
        self.byteCount = byteCount
        self.charCount = charCount
        self.lineCount = lineCount
        self.fileName = fileName
    }
}

public enum VersionSnapshotSaveOutcome: Equatable, Sendable {
    case created(VersionSnapshot)
    case deduplicated(VersionSnapshot)
}

public final class VersionSnapshotStore: @unchecked Sendable {
    public static let shared = VersionSnapshotStore()

    private let baseDirectory: URL
    private let maxSnapshotsPerDocument: Int
    private let ioQueue = DispatchQueue(label: "com.folio.versionSnapshots.io", qos: .utility)

    public init(baseDirectory: URL? = nil, maxSnapshotsPerDocument: Int = 30) {
        if let baseDirectory = baseDirectory {
            self.baseDirectory = baseDirectory
        } else {
            if let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
                self.baseDirectory = appSupport.appendingPathComponent("Folio/Snapshots", isDirectory: true)
            } else {
                self.baseDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("FolioSnapshots", isDirectory: true)
            }
        }
        self.maxSnapshotsPerDocument = max(1, maxSnapshotsPerDocument)
    }

    public static func documentKey(for fileURL: URL) -> String {
        let path = fileURL.standardizedFileURL.path
        let digest = SHA256.hash(data: Data(path.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    @discardableResult
    public func saveSnapshot(
        html: String,
        for fileURL: URL,
        kind: VersionSnapshotKind,
        customLabel: String? = nil,
        timestamp: TimeInterval = Date().timeIntervalSince1970
    ) -> VersionSnapshotSaveOutcome? {
        ioQueue.sync {
            saveSnapshotLocked(html: html, for: fileURL, kind: kind, customLabel: customLabel, timestamp: timestamp)
        }
    }

    public func saveSnapshotAsync(
        html: String,
        for fileURL: URL,
        kind: VersionSnapshotKind,
        customLabel: String? = nil,
        timestamp: TimeInterval = Date().timeIntervalSince1970,
        completion: ((VersionSnapshotSaveOutcome?) -> Void)? = nil
    ) {
        ioQueue.async {
            let outcome = self.saveSnapshotLocked(html: html, for: fileURL, kind: kind, customLabel: customLabel, timestamp: timestamp)
            if let completion = completion {
                DispatchQueue.main.async {
                    completion(outcome)
                }
            }
        }
    }

    public func listSnapshots(for fileURL: URL) -> [VersionSnapshot] {
        ioQueue.sync {
            let docDir = baseDirectory.appendingPathComponent(Self.documentKey(for: fileURL), isDirectory: true)
            return readIndexLocked(docDir: docDir)
        }
    }

    public func loadSnapshotContent(id: String, for fileURL: URL) -> String? {
        ioQueue.sync {
            let docDir = baseDirectory.appendingPathComponent(Self.documentKey(for: fileURL), isDirectory: true)
            let snapshots = readIndexLocked(docDir: docDir)
            guard let record = snapshots.first(where: { $0.id == id }) else { return nil }
            let safeFileName = (record.fileName as NSString).lastPathComponent
            let htmlURL = docDir.appendingPathComponent(safeFileName)
            guard let data = try? Data(contentsOf: htmlURL) else { return nil }
            return String(data: data, encoding: .utf8)
        }
    }

    public func deleteSnapshot(id: String, for fileURL: URL) {
        ioQueue.sync {
            let docDir = baseDirectory.appendingPathComponent(Self.documentKey(for: fileURL), isDirectory: true)
            var snapshots = readIndexLocked(docDir: docDir)
            guard let index = snapshots.firstIndex(where: { $0.id == id }) else { return }
            let removed = snapshots.remove(at: index)
            let safeFileName = (removed.fileName as NSString).lastPathComponent
            let htmlURL = docDir.appendingPathComponent(safeFileName)
            try? FileManager.default.removeItem(at: htmlURL)
            writeIndexLocked(snapshots, to: docDir)
        }
    }

    public func clearSnapshots(for fileURL: URL) {
        ioQueue.sync {
            let docDir = baseDirectory.appendingPathComponent(Self.documentKey(for: fileURL), isDirectory: true)
            try? FileManager.default.removeItem(at: docDir)
        }
    }

    public func migrateSnapshots(from oldURL: URL, to newURL: URL) {
        ioQueue.sync {
            let oldKey = Self.documentKey(for: oldURL)
            let newKey = Self.documentKey(for: newURL)
            guard oldKey != newKey else { return }

            let oldDir = baseDirectory.appendingPathComponent(oldKey, isDirectory: true)
            let newDir = baseDirectory.appendingPathComponent(newKey, isDirectory: true)

            let fm = FileManager.default
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: oldDir.path, isDirectory: &isDir), isDir.boolValue else {
                return
            }

            var newIsDir: ObjCBool = false
            let newExists = fm.fileExists(atPath: newDir.path, isDirectory: &newIsDir) && newIsDir.boolValue

            if !newExists {
                try? fm.moveItem(at: oldDir, to: newDir)
                return
            }

            // Both directories exist: merge
            let oldSnapshots = readIndexLocked(docDir: oldDir)
            var newSnapshots = readIndexLocked(docDir: newDir)

            var existingIDs = Set(newSnapshots.map(\.id))
            for snap in oldSnapshots {
                let safeName = (snap.fileName as NSString).lastPathComponent
                let oldHtml = oldDir.appendingPathComponent(safeName)
                let newHtml = newDir.appendingPathComponent(safeName)
                if fm.fileExists(atPath: oldHtml.path) && !fm.fileExists(atPath: newHtml.path) {
                    try? fm.copyItem(at: oldHtml, to: newHtml)
                }
                if !existingIDs.contains(snap.id) {
                    newSnapshots.append(snap)
                    existingIDs.insert(snap.id)
                }
            }

            newSnapshots.sort { $0.timestamp > $1.timestamp }

            while newSnapshots.count > maxSnapshotsPerDocument {
                var candidateIndex: Int?
                for i in stride(from: newSnapshots.count - 1, through: 0, by: -1) {
                    if newSnapshots[i].kind != .initial {
                        candidateIndex = i
                        break
                    }
                }
                let indexToRemove = candidateIndex ?? (newSnapshots.count - 1)
                let removed = newSnapshots.remove(at: indexToRemove)
                let safeName = (removed.fileName as NSString).lastPathComponent
                let fileToRemove = newDir.appendingPathComponent(safeName)
                try? fm.removeItem(at: fileToRemove)
            }

            writeIndexLocked(newSnapshots, to: newDir)
            try? fm.removeItem(at: oldDir)
        }
    }

    public func flushPendingWritesForTesting() {
        ioQueue.sync {}
    }

    // MARK: - Private Helpers

    private func readIndexLocked(docDir: URL) -> [VersionSnapshot] {
        let indexPath = docDir.appendingPathComponent("index.json")
        guard let data = try? Data(contentsOf: indexPath) else { return [] }
        guard var snapshots = try? JSONDecoder().decode([VersionSnapshot].self, from: data) else { return [] }
        snapshots.sort { $0.timestamp > $1.timestamp }
        return snapshots
    }

    private func writeIndexLocked(_ snapshots: [VersionSnapshot], to docDir: URL) {
        let indexPath = docDir.appendingPathComponent("index.json")
        do {
            try FileManager.default.createDirectory(at: docDir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(snapshots)
            try data.write(to: indexPath, options: .atomic)
        } catch {
            // Write failure ignored
        }
    }

    private func saveSnapshotLocked(
        html: String,
        for fileURL: URL,
        kind: VersionSnapshotKind,
        customLabel: String?,
        timestamp: TimeInterval
    ) -> VersionSnapshotSaveOutcome? {
        let data = Data(html.utf8)
        let fingerprint = FileContentFingerprint(data: data)
        let charCount = html.count
        let lineCount = html.isEmpty ? 0 : SourceLineIndex(text: html).lineStarts.count
        let key = Self.documentKey(for: fileURL)
        let docDir = baseDirectory.appendingPathComponent(key, isDirectory: true)
        var snapshots = readIndexLocked(docDir: docDir)

        // Deduplication check against the latest snapshot (sorted by timestamp descending)
        if let latest = snapshots.first, latest.contentSHA256 == fingerprint.sha256Hex {
            let trimmedCustomLabel = customLabel?.trimmingCharacters(in: .whitespacesAndNewlines)
            let hasCustomLabel = trimmedCustomLabel != nil && !trimmedCustomLabel!.isEmpty
            if kind != .manual || !hasCustomLabel {
                return .deduplicated(latest)
            }
        }

        let trimmedCustomLabel = customLabel?.trimmingCharacters(in: .whitespacesAndNewlines)
        let label: String
        if let trimmed = trimmedCustomLabel, !trimmed.isEmpty {
            label = trimmed
        } else {
            label = kind.displayTitle
        }

        let id = UUID().uuidString
        let fileName = "\(id).html"
        let newSnapshot = VersionSnapshot(
            id: id,
            timestamp: timestamp,
            label: label,
            kind: kind,
            contentSHA256: fingerprint.sha256Hex,
            byteCount: fingerprint.size,
            charCount: charCount,
            lineCount: lineCount,
            fileName: fileName
        )

        do {
            try FileManager.default.createDirectory(at: docDir, withIntermediateDirectories: true)
            let htmlURL = docDir.appendingPathComponent(fileName)
            try data.write(to: htmlURL, options: .atomic)
        } catch {
            return nil
        }

        snapshots.insert(newSnapshot, at: 0)
        snapshots.sort { $0.timestamp > $1.timestamp }

        while snapshots.count > maxSnapshotsPerDocument {
            var candidateIndex: Int?
            for i in stride(from: snapshots.count - 1, through: 0, by: -1) {
                if snapshots[i].kind != .initial {
                    candidateIndex = i
                    break
                }
            }
            let indexToRemove = candidateIndex ?? (snapshots.count - 1)
            let removed = snapshots.remove(at: indexToRemove)
            let safeName = (removed.fileName as NSString).lastPathComponent
            let fileToRemove = docDir.appendingPathComponent(safeName)
            try? FileManager.default.removeItem(at: fileToRemove)
        }

        writeIndexLocked(snapshots, to: docDir)
        return .created(newSnapshot)
    }
}
