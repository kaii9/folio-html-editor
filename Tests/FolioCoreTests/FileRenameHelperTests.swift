import Foundation
import Testing
@testable import FolioCore

@Suite struct FileRenameHelperTests {

    @Test func testStemStripsHTMLAndHTMExtensionsOnly() {
        #expect(FileRenameHelper.stem(for: "document.html") == "document")
        #expect(FileRenameHelper.stem(for: "document.htm") == "document")
        #expect(FileRenameHelper.stem(for: "DOCUMENT.HTML") == "DOCUMENT")
        #expect(FileRenameHelper.stem(for: "DOCUMENT.HTM") == "DOCUMENT")
        #expect(FileRenameHelper.stem(for: "my.notes.html") == "my.notes")
        #expect(FileRenameHelper.stem(for: "readme.txt") == "readme.txt")
        #expect(FileRenameHelper.stem(for: "archive.html.bak") == "archive.html.bak")
        #expect(FileRenameHelper.stem(for: "noextension") == "noextension")
    }

    @Test func testResolveTargetURLPreservesExtensionAndRejectsInvalidNames() {
        let currentHTML = URL(fileURLWithPath: "/Users/test/Documents/article.html")
        let currentHTM = URL(fileURLWithPath: "/Users/test/Documents/legacy.htm")

        // 1. Rejects empty names
        #expect(FileRenameHelper.resolveTargetURL(currentURL: currentHTML, proposedInput: "") == .failure(.emptyName))
        #expect(FileRenameHelper.resolveTargetURL(currentURL: currentHTML, proposedInput: "   \n\t  ") == .failure(.emptyName))

        // 2. Rejects invalid characters and special directories
        let invalidInputs = ["foo/bar", "foo\\bar", "foo:bar", "foo\nbar", "foo\r\nbar", "foo\0bar", ".", ".."]
        for invalid in invalidInputs {
            #expect(FileRenameHelper.resolveTargetURL(currentURL: currentHTML, proposedInput: invalid) == .failure(.invalidCharacters))
        }

        // 3. Auto inherits extension from current file
        let res1 = FileRenameHelper.resolveTargetURL(currentURL: currentHTML, proposedInput: "new_article", fileExists: { _ in false })
        switch res1 {
        case .success(let url):
            #expect(url.lastPathComponent == "new_article.html")
            #expect(url.deletingLastPathComponent().path == currentHTML.deletingLastPathComponent().path)
        case .failure:
            Issue.record("Expected success with .html extension")
        }

        let res2 = FileRenameHelper.resolveTargetURL(currentURL: currentHTM, proposedInput: "new_legacy", fileExists: { _ in false })
        switch res2 {
        case .success(let url):
            #expect(url.lastPathComponent == "new_legacy.htm")
        case .failure:
            Issue.record("Expected success with .htm extension")
        }

        // 4. Respects explicit user-supplied extension
        let res3 = FileRenameHelper.resolveTargetURL(currentURL: currentHTML, proposedInput: "custom.htm", fileExists: { _ in false })
        switch res3 {
        case .success(let url):
            #expect(url.lastPathComponent == "custom.htm")
        case .failure:
            Issue.record("Expected success with custom .htm extension")
        }
    }

    @Test func testResolveTargetURLDetectsConflictAndSameName() {
        let currentURL = URL(fileURLWithPath: "/Users/test/Documents/report.html")

        // 1. Same name
        #expect(FileRenameHelper.resolveTargetURL(currentURL: currentURL, proposedInput: "report", fileExists: { _ in false }) == .failure(.sameName))
        #expect(FileRenameHelper.resolveTargetURL(currentURL: currentURL, proposedInput: "report.html", fileExists: { _ in false }) == .failure(.sameName))
        #expect(FileRenameHelper.resolveTargetURL(currentURL: currentURL, proposedInput: "  report.html  ", fileExists: { _ in false }) == .failure(.sameName))

        // 2. Conflict with existing file
        let conflictResult = FileRenameHelper.resolveTargetURL(
            currentURL: currentURL,
            proposedInput: "existing_summary",
            fileExists: { url in url.lastPathComponent == "existing_summary.html" }
        )
        #expect(conflictResult == .failure(.alreadyExists("existing_summary.html")))
    }

    @Test func testResolveTargetURLAllowsCaseOnlyRename() {
        let currentURL = URL(fileURLWithPath: "/Users/test/Documents/mySummary.html")

        // Changing case on case-insensitive filesystem: fileExists is true for that path, but it should still succeed
        let result = FileRenameHelper.resolveTargetURL(
            currentURL: currentURL,
            proposedInput: "Mysummary.html",
            fileExists: { _ in true }
        )

        switch result {
        case .success(let url):
            #expect(url.lastPathComponent == "Mysummary.html")
        case .failure(let error):
            Issue.record("Expected success for case-only rename, got error: \(error)")
        }
    }
}
