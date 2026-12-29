import Foundation
import Testing
@testable import FolioCore

@Suite struct DocumentTrustStoreTests {

    private func makeIsolatedStore(maxEntries: Int = 300) -> (DocumentTrustStore, UserDefaults, String) {
        let suiteName = "DocumentTrustStoreTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let store = DocumentTrustStore(defaults: defaults, storageKey: "test.document.trust", maxEntries: maxEntries)
        return (store, defaults, suiteName)
    }

    @Test func testSaveAndLoadMatchesExactSHAAndInvalidatesOnContentChange() {
        let (store, defaults, suiteName) = makeIsolatedStore()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let fileURL = URL(fileURLWithPath: "/tmp/folio/tests/document.html")
        let equivalentURL = URL(fileURLWithPath: "/tmp/folio/tests/../tests/./document.html")
        let originalSHA = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        let modifiedSHA = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"

        // 未存储前返回 nil
        #expect(store.decision(for: fileURL, contentSHA256: originalSHA) == nil)

        // 存储安全隔离策略
        store.save(policy: .isolated, for: fileURL, contentSHA256: originalSHA, timestamp: 1000.0)

        // 相同 SHA 且等价路径应当成功匹配
        let remembered = store.decision(for: equivalentURL, contentSHA256: originalSHA)
        #expect(remembered == .isolated)

        // 文件内容发生改动（SHA 变化），应失效返回 nil
        let afterContentChange = store.decision(for: fileURL, contentSHA256: modifiedSHA)
        #expect(afterContentChange == nil)

        // 未知路径返回 nil
        let otherURL = URL(fileURLWithPath: "/tmp/folio/tests/other.html")
        #expect(store.decision(for: otherURL, contentSHA256: originalSHA) == nil)
    }

    @Test func testMigrateAcrossRenameAndRemoveAndClearAll() {
        let (store, defaults, suiteName) = makeIsolatedStore()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let oldURL = URL(fileURLWithPath: "/tmp/docs/chapter1.html")
        let newURL = URL(fileURLWithPath: "/tmp/docs/chapter1_renamed.html")
        let sha = "8f434346648f6b96df89dda901c5176b10a6d83961dd3c1ac88b59b2dc327aa4"

        store.save(policy: .scriptsOnly, for: oldURL, contentSHA256: sha)
        #expect(store.count() == 1)
        #expect(store.decision(for: oldURL, contentSHA256: sha) == .scriptsOnly)

        // 迁移到新路径
        store.migrate(from: oldURL, to: newURL)
        #expect(store.count() == 1)
        #expect(store.decision(for: oldURL, contentSHA256: sha) == nil)
        #expect(store.decision(for: newURL, contentSHA256: sha) == .scriptsOnly)

        // 单条删除
        store.remove(for: newURL)
        #expect(store.count() == 0)
        #expect(store.decision(for: newURL, contentSHA256: sha) == nil)

        // 批量添加与清空
        let u1 = URL(fileURLWithPath: "/tmp/a.html")
        let u2 = URL(fileURLWithPath: "/tmp/b.html")
        store.save(policy: .trusted, for: u1, contentSHA256: "sha_a")
        store.save(policy: .isolated, for: u2, contentSHA256: "sha_b")
        #expect(store.count() == 2)

        store.clearAll()
        #expect(store.count() == 0)
        #expect(store.decision(for: u1, contentSHA256: "sha_a") == nil)
        #expect(store.decision(for: u2, contentSHA256: "sha_b") == nil)
    }

    @Test func testLRUEvictionCapsEntryCount() {
        let (store, defaults, suiteName) = makeIsolatedStore(maxEntries: 2)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let doc1 = URL(fileURLWithPath: "/tmp/doc1.html")
        let doc2 = URL(fileURLWithPath: "/tmp/doc2.html")
        let doc3 = URL(fileURLWithPath: "/tmp/doc3.html")

        store.save(policy: .isolated, for: doc1, contentSHA256: "sha1", timestamp: 100.0)
        store.save(policy: .scriptsOnly, for: doc2, contentSHA256: "sha2", timestamp: 200.0)
        #expect(store.count() == 2)

        // 插入第 3 个（时间戳 300），应淘汰最旧的 doc1（时间戳 100）
        store.save(policy: .trusted, for: doc3, contentSHA256: "sha3", timestamp: 300.0)
        #expect(store.count() == 2)

        #expect(store.decision(for: doc1, contentSHA256: "sha1") == nil)
        #expect(store.decision(for: doc2, contentSHA256: "sha2") == .scriptsOnly)
        #expect(store.decision(for: doc3, contentSHA256: "sha3") == .trusted)
    }
}
