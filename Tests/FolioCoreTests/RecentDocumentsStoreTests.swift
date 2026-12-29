import Foundation
import Testing
@testable import FolioCore

@Suite struct RecentDocumentsStoreTests {

    private func makeIsolatedStore(maxEntries: Int = 15) -> (RecentDocumentsStore, UserDefaults, String) {
        let suiteName = "RecentDocumentsStoreTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let store = RecentDocumentsStore(defaults: defaults, storageKey: "test.recent.documents", maxEntries: maxEntries)
        return (store, defaults, suiteName)
    }

    @Test func testRecordDeduplicatesMovesToFrontAndPersists() {
        let (store, defaults, suiteName) = makeIsolatedStore()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let urlA = URL(fileURLWithPath: "/tmp/docA.html")
        let urlB = URL(fileURLWithPath: "/tmp/docB.html")

        store.record(url: urlA)
        store.record(url: urlB)
        store.record(url: urlA)

        let urls = store.recentURLs(existingOnly: false)
        #expect(urls.count == 2)
        #expect(urls[0].standardizedFileURL.path == urlA.standardizedFileURL.path)
        #expect(urls[1].standardizedFileURL.path == urlB.standardizedFileURL.path)

        // Verify persistence across new instance
        let newStore = RecentDocumentsStore(defaults: defaults, storageKey: "test.recent.documents")
        let persistedURLs = newStore.recentURLs(existingOnly: false)
        #expect(persistedURLs.count == 2)
        #expect(persistedURLs[0].standardizedFileURL.path == urlA.standardizedFileURL.path)
        #expect(persistedURLs[1].standardizedFileURL.path == urlB.standardizedFileURL.path)
    }

    @Test func testRecordCapsAtMaxEntries() {
        let (store, defaults, suiteName) = makeIsolatedStore(maxEntries: 3)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let url1 = URL(fileURLWithPath: "/tmp/doc1.html")
        let url2 = URL(fileURLWithPath: "/tmp/doc2.html")
        let url3 = URL(fileURLWithPath: "/tmp/doc3.html")
        let url4 = URL(fileURLWithPath: "/tmp/doc4.html")

        store.record(url: url1)
        store.record(url: url2)
        store.record(url: url3)
        store.record(url: url4)

        let urls = store.recentURLs(existingOnly: false)
        #expect(urls.count == 3)
        #expect(urls[0].standardizedFileURL.path == url4.standardizedFileURL.path)
        #expect(urls[1].standardizedFileURL.path == url3.standardizedFileURL.path)
        #expect(urls[2].standardizedFileURL.path == url2.standardizedFileURL.path)
    }

    @Test func testReplaceUpdatesRenamedURLInPlace() {
        let (store, defaults, suiteName) = makeIsolatedStore(maxEntries: 5)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let urlA = URL(fileURLWithPath: "/tmp/docA.html")
        let urlB = URL(fileURLWithPath: "/tmp/docB.html")
        let urlC = URL(fileURLWithPath: "/tmp/docC.html")
        let urlBNew = URL(fileURLWithPath: "/tmp/docB_renamed.html")

        store.record(url: urlA)
        store.record(url: urlB)
        store.record(url: urlC)
        // Current order: C, B, A

        store.replace(oldURL: urlB, with: urlBNew)
        var urls = store.recentURLs(existingOnly: false)
        #expect(urls.count == 3)
        #expect(urls[0].standardizedFileURL.path == urlC.standardizedFileURL.path)
        #expect(urls[1].standardizedFileURL.path == urlBNew.standardizedFileURL.path)
        #expect(urls[2].standardizedFileURL.path == urlA.standardizedFileURL.path)

        // Replace an URL that is not currently in the list -> should insert at front
        let urlX = URL(fileURLWithPath: "/tmp/docX.html")
        let urlXNew = URL(fileURLWithPath: "/tmp/docX_renamed.html")
        store.replace(oldURL: urlX, with: urlXNew)

        urls = store.recentURLs(existingOnly: false)
        #expect(urls.count == 4)
        #expect(urls[0].standardizedFileURL.path == urlXNew.standardizedFileURL.path)
    }

    @Test func testRecentURLsFiltersMissingFilesWhenExistingOnlyIsTrue() {
        let (store, defaults, suiteName) = makeIsolatedStore()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // Create a real temporary file that exists on disk
        let tempDir = FileManager.default.temporaryDirectory
        let existingFile = tempDir.appendingPathComponent("existing_test_\(UUID().uuidString).html")
        try? "test".write(to: existingFile, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: existingFile) }

        let missingFile = URL(fileURLWithPath: "/tmp/non_existent_file_\(UUID().uuidString).html")

        store.record(url: missingFile)
        store.record(url: existingFile)

        let allURLs = store.recentURLs(existingOnly: false)
        #expect(allURLs.count == 2)

        let existingURLs = store.recentURLs(existingOnly: true)
        #expect(existingURLs.count == 1)
        #expect(existingURLs[0].standardizedFileURL.path == existingFile.standardizedFileURL.path)

        store.clear()
        #expect(store.recentURLs(existingOnly: false).isEmpty)
    }
}
