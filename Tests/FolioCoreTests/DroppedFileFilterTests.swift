import Foundation
import Testing
@testable import FolioCore

@Suite struct DroppedFileFilterTests {

    @Test func testExtractHTMLFileURLsFiltersHTMLAndHTMCaseInsensitively() {
        let urls = [
            URL(fileURLWithPath: "/Users/test/index.html"),
            URL(fileURLWithPath: "/Users/test/page.htm"),
            URL(fileURLWithPath: "/Users/test/ARTICLE.HTML"),
            URL(fileURLWithPath: "/Users/test/Doc.Htm"),
            URL(fileURLWithPath: "/Users/test/Mixed.HtMl")
        ]
        let extracted = DroppedFileFilter.extractHTMLFileURLs(from: urls)
        #expect(extracted.count == 5)
        #expect(extracted == urls)
        #expect(DroppedFileFilter.containsHTMLFile(in: urls) == true)
    }

    @Test func testExtractHTMLFileURLsIgnoresNonHTMLImagesDirectoriesAndRemoteURLs() throws {
        // Create an actual temporary directory on disk named "folder.html" to test disk directory check
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let htmlNamedDir = tempDir.appendingPathComponent("folder.html")
        try FileManager.default.createDirectory(at: htmlNamedDir, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: tempDir)
        }

        let nonHTMLURLs = [
            URL(string: "https://example.com/test.html")!,
            URL(string: "http://example.com/page.htm")!,
            URL(fileURLWithPath: "/Users/test/image.png"),
            URL(fileURLWithPath: "/Users/test/photo.jpg"),
            URL(fileURLWithPath: "/Users/test/document.pdf"),
            URL(fileURLWithPath: "/Users/test/notes.txt"),
            URL(fileURLWithPath: "/Users/test/README.md"),
            URL(fileURLWithPath: "/Users/test/virtual_folder.html/", isDirectory: true),
            htmlNamedDir
        ]

        let extracted = DroppedFileFilter.extractHTMLFileURLs(from: nonHTMLURLs)
        #expect(extracted.isEmpty)
        #expect(DroppedFileFilter.containsHTMLFile(in: nonHTMLURLs) == false)
    }

    @Test func testExtractHTMLFileURLsDeduplicatesPreservingOrder() {
        let first = URL(fileURLWithPath: "/Users/test/first.html")
        let second = URL(fileURLWithPath: "/Users/test/second.htm")
        let third = URL(fileURLWithPath: "/Users/test/third.html")
        let firstDup = URL(fileURLWithPath: "/Users/test/first.html")
        let secondDup = URL(fileURLWithPath: "/Users/test/sub/../second.htm")

        let input = [first, second, third, firstDup, secondDup]
        let extracted = DroppedFileFilter.extractHTMLFileURLs(from: input)

        #expect(extracted.count == 3)
        #expect(extracted == [first, second, third])
        #expect(DroppedFileFilter.containsHTMLFile(in: input) == true)
    }

    @Test func testExtractHTMLFileURLsEmptyInput() {
        #expect(DroppedFileFilter.extractHTMLFileURLs(from: []).isEmpty)
        #expect(DroppedFileFilter.containsHTMLFile(in: []) == false)
    }
}
