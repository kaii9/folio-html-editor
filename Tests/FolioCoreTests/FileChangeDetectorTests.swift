import Foundation
import Testing
@testable import FolioCore

@Suite struct FileChangeDetectorTests {

    @Test func testFingerprintIdenticalForSameContentDifferentTimestamps() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("FolioTest_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let testFile = tempDir.appendingPathComponent("doc.html")
        let content = "<html><body><p>Hello Folio</p></body></html>"
        try content.write(to: testFile, atomically: true, encoding: .utf8)

        let initialFingerprint = FileContentFingerprint.fromFile(at: testFile)
        #expect(initialFingerprint != nil)

        // Modify file attributes (modificationDate) without changing content
        let oneHourAgo = Date().addingTimeInterval(-3600)
        try FileManager.default.setAttributes([.modificationDate: oneHourAgo], ofItemAtPath: testFile.path)

        let modifiedDateFingerprint = FileContentFingerprint.fromFile(at: testFile)
        #expect(modifiedDateFingerprint != nil)
        #expect(initialFingerprint == modifiedDateFingerprint)

        // Overwrite file with exact same bytes
        try content.write(to: testFile, atomically: true, encoding: .utf8)

        let overwrittenFingerprint = FileContentFingerprint.fromFile(at: testFile)
        #expect(overwrittenFingerprint != nil)
        #expect(initialFingerprint == overwrittenFingerprint)
    }

    @Test func testFingerprintDetectsRealContentModification() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("FolioTest_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let testFile = tempDir.appendingPathComponent("doc.html")
        let content = "<html><body><p>Hello Folio</p></body></html>"
        try content.write(to: testFile, atomically: true, encoding: .utf8)

        let initialFingerprint = FileContentFingerprint.fromFile(at: testFile)
        #expect(initialFingerprint != nil)
        #expect(initialFingerprint?.sha256Hex.isEmpty == false)
        #expect(initialFingerprint?.sha256Hex.count == 64)

        // Modify 1 character
        let modifiedContent = "<html><body><p>Hello Folio!</p></body></html>"
        try modifiedContent.write(to: testFile, atomically: true, encoding: .utf8)

        let modifiedFingerprint = FileContentFingerprint.fromFile(at: testFile)
        #expect(modifiedFingerprint != nil)
        #expect(modifiedFingerprint?.sha256Hex.isEmpty == false)
        #expect(modifiedFingerprint?.sha256Hex.count == 64)
        #expect(initialFingerprint != modifiedFingerprint)
    }
}
