import Foundation
import Testing
@testable import FolioCore

@Suite struct SourceLineIndexTests {

    @Test func testEmptyAndSingleLine() {
        let empty = SourceLineIndex(text: "")
        #expect(empty.lineStarts == [0])
        #expect(empty.lineNumber(forUTF16Offset: 0) == 1)
        #expect(empty.lineIndexRange(for: NSRange(location: 0, length: 0)) == 0...0)

        let single = SourceLineIndex(text: "<p>Hello</p>")
        #expect(single.lineStarts == [0])
        #expect(single.lineNumber(forUTF16Offset: 0) == 1)
        #expect(single.lineNumber(forUTF16Offset: 11) == 1)
        #expect(single.lineNumber(forUTF16Offset: 999) == 1)
    }

    @Test func testLFAndTrailingNewline() {
        let index = SourceLineIndex(text: "line1\nline2\n")
        #expect(index.lineStarts == [0, 6, 12])
        #expect(index.lineNumber(forUTF16Offset: 0) == 1)
        #expect(index.lineNumber(forUTF16Offset: 5) == 1)
        #expect(index.lineNumber(forUTF16Offset: 6) == 2)
        #expect(index.lineNumber(forUTF16Offset: 11) == 2)
        #expect(index.lineNumber(forUTF16Offset: 12) == 3)
    }

    @Test func testCRLFAndStandaloneCR() {
        let crlf = SourceLineIndex(text: "a\r\nb\r\nc")
        #expect(crlf.lineStarts == [0, 3, 6])
        #expect(crlf.lineNumber(forUTF16Offset: 0) == 1)
        #expect(crlf.lineNumber(forUTF16Offset: 2) == 1)
        #expect(crlf.lineNumber(forUTF16Offset: 3) == 2)
        #expect(crlf.lineNumber(forUTF16Offset: 6) == 3)

        let cr = SourceLineIndex(text: "a\rb\rc")
        #expect(cr.lineStarts == [0, 2, 4])
        #expect(cr.lineNumber(forUTF16Offset: 2) == 2)
        #expect(cr.lineNumber(forUTF16Offset: 4) == 3)
    }

    @Test func testUTF16SurrogateEmojiAndCJKOffsets() {
        // "你好" = 2 UTF-16 units, '\n' = 1 -> line 2 starts at 3
        // "🚀" = 2 UTF-16 units (surrogate pair), '\n' = 1 -> line 3 starts at 6
        let index = SourceLineIndex(text: "你好\n🚀\nend")
        #expect(index.lineStarts == [0, 3, 6])
        #expect(index.lineNumber(forUTF16Offset: 0) == 1)
        #expect(index.lineNumber(forUTF16Offset: 3) == 2)
        #expect(index.lineNumber(forUTF16Offset: 4) == 2)
        #expect(index.lineNumber(forUTF16Offset: 6) == 3)
        #expect(index.lineIndexRange(for: NSRange(location: 3, length: 4)) == 1...2)
    }

    @Test func testLargeDocumentLineLookup() {
        let lines = (1...3500).map { "<div>line-\($0)</div>" }
        let doc = lines.joined(separator: "\n")
        let index = SourceLineIndex(text: doc)
        #expect(index.lineStarts.count == 3500)
        #expect(index.lineNumber(forUTF16Offset: index.lineStarts[0]) == 1)
        #expect(index.lineNumber(forUTF16Offset: index.lineStarts[1499]) == 1500)
        #expect(index.lineNumber(forUTF16Offset: index.lineStarts[3499]) == 3500)
        // "<div>line-1500</div>\n" is 21 UTF-16 code units per line -> 60 chars span 3 lines (1499...1501), 64 chars span 4 lines (1499...1502)
        #expect(index.lineIndexRange(for: NSRange(location: index.lineStarts[1499], length: 60)) == 1499...1501)
        #expect(index.lineIndexRange(for: NSRange(location: index.lineStarts[1499], length: 64)) == 1499...1502)
    }
}
