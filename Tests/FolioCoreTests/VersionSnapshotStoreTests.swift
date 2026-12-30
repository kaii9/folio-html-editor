import Foundation
import Testing
@testable import FolioCore

@Suite struct VersionSnapshotStoreTests {

    private func makeIsolatedStore(maxSnapshots: Int = 30) -> (VersionSnapshotStore, URL) {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioSnapshotTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let store = VersionSnapshotStore(baseDirectory: tempDir, maxSnapshotsPerDocument: maxSnapshots)
        return (store, tempDir)
    }

    @Test func testSaveLoadListAndDeduplication() {
        FolioL10n.withLanguage(.simplifiedChinese) {
            let (store, tempDir) = makeIsolatedStore()
            defer { try? FileManager.default.removeItem(at: tempDir) }

            let fileURL = URL(fileURLWithPath: "/tmp/folio_tests/document.html")
            let html1 = "<html><body><h1>Version 1</h1></body></html>"

            // 1. Initial snapshot creation
            let outcome1 = store.saveSnapshot(html: html1, for: fileURL, kind: .initial)
            #expect(outcome1 != nil)
            guard case let .created(snap1) = outcome1 else {
                Issue.record("Expected .created outcome for initial snapshot")
                return
            }
            #expect(snap1.kind == .initial)
            #expect(snap1.label == "初始基准")
            #expect(snap1.charCount == html1.count)
            #expect(snap1.byteCount == Data(html1.utf8).count)
            #expect(snap1.lineCount == 1)
            #expect(store.listSnapshots(for: fileURL).count == 1)

            let loaded1 = store.loadSnapshotContent(id: snap1.id, for: fileURL)
            #expect(loaded1 == html1)

            // 2. Deduplication with autoSave on identical content
            let outcome2 = store.saveSnapshot(html: html1, for: fileURL, kind: .autoSave)
            #expect(outcome2 == .deduplicated(snap1))
            #expect(store.listSnapshots(for: fileURL).count == 1)

            // 3. Saving modified content returns .created
            let html2 = "<html><body><h1>Version 2</h1>\n<p>Added line</p></body></html>"
            let outcome3 = store.saveSnapshot(html: html2, for: fileURL, kind: .autoSave)
            guard case let .created(snap2) = outcome3 else {
                Issue.record("Expected .created outcome for modified content")
                return
            }
            #expect(snap2.kind == .autoSave)
            #expect(snap2.label == "自动保存")
            #expect(snap2.lineCount == 2)
            #expect(store.listSnapshots(for: fileURL).count == 2)

            let loaded2 = store.loadSnapshotContent(id: snap2.id, for: fileURL)
            #expect(loaded2 == html2)

            // 4. .manual without custom label deduplicates on identical content
            let outcome4a = store.saveSnapshot(html: html2, for: fileURL, kind: .manual, customLabel: nil)
            #expect(outcome4a == .deduplicated(snap2))
            #expect(store.listSnapshots(for: fileURL).count == 2)

            let outcome4b = store.saveSnapshot(html: html2, for: fileURL, kind: .manual, customLabel: "   ")
            #expect(outcome4b == .deduplicated(snap2))
            #expect(store.listSnapshots(for: fileURL).count == 2)

            // 5. .manual with non-empty custom label creates a new snapshot even if content is identical
            let outcome5 = store.saveSnapshot(html: html2, for: fileURL, kind: .manual, customLabel: "里程碑 v1.0")
            guard case let .created(snap3) = outcome5 else {
                Issue.record("Expected .created outcome for manual snapshot with custom label")
                return
            }
            #expect(snap3.kind == .manual)
            #expect(snap3.label == "里程碑 v1.0")
            #expect(snap3.contentSHA256 == snap2.contentSHA256)
            #expect(store.listSnapshots(for: fileURL).count == 3)

            let loaded3 = store.loadSnapshotContent(id: snap3.id, for: fileURL)
            #expect(loaded3 == html2)
        }
    }

    @Test func testPruningPreservesInitialWhenPossibleAndDeletesDiskFiles() throws {
        let (store, tempDir) = makeIsolatedStore(maxSnapshots: 3)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileURL = URL(fileURLWithPath: "/tmp/folio_tests/pruning_doc.html")
        let docKey = VersionSnapshotStore.documentKey(for: fileURL)
        let docDir = tempDir.appendingPathComponent(docKey, isDirectory: true)

        // Save 1 .initial
        let out0 = store.saveSnapshot(html: "<html>Initial Content</html>", for: fileURL, kind: .initial, timestamp: 100)
        guard case let .created(initialSnap) = out0 else {
            Issue.record("Expected .created outcome for initial snapshot")
            return
        }

        // Save 4 distinct .autoSave snapshots
        let out1 = store.saveSnapshot(html: "<html>Auto 1</html>", for: fileURL, kind: .autoSave, timestamp: 200)
        let out2 = store.saveSnapshot(html: "<html>Auto 2</html>", for: fileURL, kind: .autoSave, timestamp: 300)
        let out3 = store.saveSnapshot(html: "<html>Auto 3</html>", for: fileURL, kind: .autoSave, timestamp: 400)
        let out4 = store.saveSnapshot(html: "<html>Auto 4</html>", for: fileURL, kind: .autoSave, timestamp: 500)

        guard case let .created(snap1) = out1,
              case let .created(snap2) = out2,
              case let .created(snap3) = out3,
              case let .created(snap4) = out4 else {
            Issue.record("Expected .created outcomes for auto saves")
            return
        }

        // Verify list count capped at 3
        let list = store.listSnapshots(for: fileURL)
        #expect(list.count == 3)

        // .initial must be preserved
        #expect(list.contains(where: { $0.id == initialSnap.id && $0.kind == .initial }))

        // Newest auto-saves must be kept (timestamp 500 and 400)
        #expect(list.contains(where: { $0.id == snap4.id }))
        #expect(list.contains(where: { $0.id == snap3.id }))

        // Older auto-saves (timestamp 200 and 300) must be evicted
        #expect(!list.contains(where: { $0.id == snap1.id }))
        #expect(!list.contains(where: { $0.id == snap2.id }))

        // Verify disk files
        let diskFiles = try FileManager.default.contentsOfDirectory(atPath: docDir.path)
        let htmlFiles = Set(diskFiles.filter { $0.hasSuffix(".html") })
        #expect(htmlFiles.count == 3)
        #expect(htmlFiles.contains(initialSnap.fileName))
        #expect(htmlFiles.contains(snap3.fileName))
        #expect(htmlFiles.contains(snap4.fileName))
        #expect(!htmlFiles.contains(snap1.fileName))
        #expect(!htmlFiles.contains(snap2.fileName))
    }

    @Test func testMigrateSnapshotsAcrossRename() {
        let (store, tempDir) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let oldURL = URL(fileURLWithPath: "/tmp/folio_tests/original_document.html")
        let newURL = URL(fileURLWithPath: "/tmp/folio_tests/renamed_document.html")

        let html = "<html><body><h1>Migrated Document</h1></body></html>"
        let out = store.saveSnapshot(html: html, for: oldURL, kind: .initial)
        guard case let .created(snap) = out else {
            Issue.record("Expected .created outcome")
            return
        }
        #expect(store.listSnapshots(for: oldURL).count == 1)

        // Migrate
        store.migrateSnapshots(from: oldURL, to: newURL)

        // Old URL should have no snapshots, new URL should have the migrated snapshot
        #expect(store.listSnapshots(for: oldURL).isEmpty)
        let newList = store.listSnapshots(for: newURL)
        #expect(newList.count == 1)
        #expect(newList.first?.id == snap.id)

        let loaded = store.loadSnapshotContent(id: snap.id, for: newURL)
        #expect(loaded == html)
    }

    @Test func testDeleteAndClearSnapshotsAndAsyncSave() async {
        let (store, tempDir) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileURL = URL(fileURLWithPath: "/tmp/folio_tests/delete_clear_doc.html")

        let out1 = store.saveSnapshot(html: "<html>1</html>", for: fileURL, kind: .initial, timestamp: 100)
        let out2 = store.saveSnapshot(html: "<html>2</html>", for: fileURL, kind: .autoSave, timestamp: 200)

        guard case let .created(s1) = out1, case let .created(s2) = out2 else {
            Issue.record("Expected .created outcomes")
            return
        }
        #expect(store.listSnapshots(for: fileURL).count == 2)

        // 1. Delete s1
        store.deleteSnapshot(id: s1.id, for: fileURL)
        let afterDelete = store.listSnapshots(for: fileURL)
        #expect(afterDelete.count == 1)
        #expect(afterDelete.first?.id == s2.id)
        #expect(store.loadSnapshotContent(id: s1.id, for: fileURL) == nil)
        #expect(store.loadSnapshotContent(id: s2.id, for: fileURL) == "<html>2</html>")

        // 2. Clear snapshots
        store.clearSnapshots(for: fileURL)
        #expect(store.listSnapshots(for: fileURL).isEmpty)
        #expect(store.loadSnapshotContent(id: s2.id, for: fileURL) == nil)

        // 3. saveSnapshotAsync + flushPendingWritesForTesting
        let asyncHTML = "<html><body>Async Snapshot Content</body></html>"
        await withCheckedContinuation { continuation in
            store.saveSnapshotAsync(html: asyncHTML, for: fileURL, kind: .manual, customLabel: "Async Label") { outcome in
                #expect(outcome != nil)
                continuation.resume()
            }
        }

        store.flushPendingWritesForTesting()

        let asyncList = store.listSnapshots(for: fileURL)
        #expect(asyncList.count == 1)
        #expect(asyncList.first?.label == "Async Label")
        #expect(store.loadSnapshotContent(id: asyncList[0].id, for: fileURL) == asyncHTML)
    }
}
