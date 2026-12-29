import Foundation
import Testing
@testable import FolioCore

@Suite struct ReadingProgressStoreTests {

    private func makeIsolatedStore(maxEntries: Int = 200) -> (ReadingProgressStore, UserDefaults, String) {
        let suiteName = "ReadingProgressStoreTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let store = ReadingProgressStore(defaults: defaults, storageKey: "test.reading.progress", maxEntries: maxEntries)
        return (store, defaults, suiteName)
    }

    @Test func testSaveAndLoadNormalizedFilePath() {
        let (store, defaults, suiteName) = makeIsolatedStore()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let basePath = "/tmp/folio/documents/sample.html"
        let equivalentPath = "/tmp/folio/documents/../documents/./sample.html"

        store.save(filePath: basePath, scrollY: 320.0, progress: 0.45, timestamp: 1000.0)

        let loaded = store.load(filePath: equivalentPath)
        #expect(loaded != nil)
        #expect(loaded?.scrollY == 320.0)
        #expect(loaded?.progress == 0.45)
        #expect(loaded?.updatedAt == 1000.0)
    }

    @Test func testScrollNearTopClearsSavedProgress() {
        let (store, defaults, suiteName) = makeIsolatedStore()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let filePath = "/tmp/folio/documents/guide.html"

        // First save substantial progress
        store.save(filePath: filePath, scrollY: 450.0, progress: 0.60, timestamp: 1000.0)
        #expect(store.load(filePath: filePath) != nil)

        // Scroll back near top: scrollY < 20 && progress < 0.01
        store.save(filePath: filePath, scrollY: 10.0, progress: 0.005, timestamp: 1010.0)
        #expect(store.load(filePath: filePath) == nil)
    }

    @Test func testLRUEvictionCapsEntryCount() {
        let (store, defaults, suiteName) = makeIsolatedStore(maxEntries: 3)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let file1 = "/tmp/doc1.html"
        let file2 = "/tmp/doc2.html"
        let file3 = "/tmp/doc3.html"
        let file4 = "/tmp/doc4.html"

        store.save(filePath: file1, scrollY: 100, progress: 0.2, timestamp: 100.0)
        store.save(filePath: file2, scrollY: 200, progress: 0.3, timestamp: 200.0)
        store.save(filePath: file3, scrollY: 300, progress: 0.4, timestamp: 300.0)

        #expect(store.load(filePath: file1) != nil)
        #expect(store.load(filePath: file2) != nil)
        #expect(store.load(filePath: file3) != nil)

        // Adding 4th with timestamp 400.0 should evict file1 (oldest timestamp 100.0)
        store.save(filePath: file4, scrollY: 400, progress: 0.5, timestamp: 400.0)

        #expect(store.load(filePath: file1) == nil)
        #expect(store.load(filePath: file2) != nil)
        #expect(store.load(filePath: file3) != nil)
        #expect(store.load(filePath: file4) != nil)
    }

    @Test func testSaveAsyncUpdatesImmediatelyAndPersistsAcrossInstances() {
        let (store, defaults, suiteName) = makeIsolatedStore()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let filePath = "/tmp/folio/documents/async_guide.html"

        store.saveAsync(filePath: filePath, scrollY: 680.0, progress: 0.42, timestamp: 2000.0)

        // 1. Immediately readable from memory cache
        let immediate = store.load(filePath: filePath)
        #expect(immediate != nil)
        #expect(immediate?.scrollY == 680.0)
        #expect(immediate?.progress == 0.42)
        #expect(immediate?.updatedAt == 2000.0)

        // 2. Flush pending writes to ensure background queue completes
        store.flushPendingWritesForTesting()

        // 3. Construct a brand new instance and verify persistence
        let newStore = ReadingProgressStore(defaults: defaults, storageKey: "test.reading.progress")
        let persisted = newStore.load(filePath: filePath)
        #expect(persisted != nil)
        #expect(persisted?.scrollY == 680.0)
        #expect(persisted?.progress == 0.42)
        #expect(persisted?.updatedAt == 2000.0)
    }
}
