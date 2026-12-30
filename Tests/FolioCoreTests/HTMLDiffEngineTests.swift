import Foundation
import Testing
@testable import FolioCore

@Suite struct HTMLDiffEngineTests {

    @Test func testIdenticalAndEmptyDocuments() {
        FolioL10n.withLanguage(.simplifiedChinese) {
            // 1. Both empty strings
            let emptyResult = HTMLDiffEngine.diff(old: "", new: "")
            #expect(emptyResult.allLines.isEmpty)
            #expect(emptyResult.hunks.isEmpty)
            #expect(emptyResult.stats.isIdentical == true)
            #expect(emptyResult.stats.summaryText == "内容完全一致")
            #expect(emptyResult.stats.addedLines == 0)
            #expect(emptyResult.stats.removedLines == 0)
            #expect(emptyResult.stats.unchangedLines == 0)
            #expect(emptyResult.stats.hunkCount == 0)

            // 2. Identical multi-line documents
            let content = "<html>\n<head><title>Test</title></head>\n<body>\n<p>Hello World</p>\n</body>\n</html>"
            let identicalResult = HTMLDiffEngine.diff(old: content, new: content)
            #expect(identicalResult.stats.isIdentical == true)
            #expect(identicalResult.stats.summaryText == "内容完全一致")
            #expect(identicalResult.hunks.isEmpty)
            #expect(identicalResult.stats.addedLines == 0)
            #expect(identicalResult.stats.removedLines == 0)
            #expect(identicalResult.stats.unchangedLines == 6)
            #expect(identicalResult.stats.hunkCount == 0)
            #expect(identicalResult.allLines.count == 6)

            for (idx, line) in identicalResult.allLines.enumerated() {
                #expect(line.id == idx)
                #expect(line.kind == .unchanged)
                #expect(line.oldLineNumber == idx + 1)
                #expect(line.newLineNumber == idx + 1)
            }
        }
    }

    @Test func testAddedRemovedAndModifiedLinesMaintainExactLineNumbersAndReconstruction() {
        FolioL10n.withLanguage(.simplifiedChinese) {
            let oldDoc = [
                "line 1: header",
                "line 2: remove me",
                "line 3: keep me",
                "line 4: modify old",
                "line 5: footer"
            ].joined(separator: "\n")

            let newDoc = [
                "line 0: prepended",
                "line 1: header",
                "line 3: keep me",
                "line 4: modify new",
                "line 5: footer",
                "line 6: appended"
            ].joined(separator: "\n")

            let result = HTMLDiffEngine.diff(old: oldDoc, new: newDoc, contextLines: 1)

            // 1. IDs must be strictly 0-based consecutive
            let ids = result.allLines.map(\.id)
            #expect(ids == Array(0..<result.allLines.count))

            // 2. Line kind invariants
            for line in result.allLines {
                switch line.kind {
                case .unchanged:
                    #expect(line.oldLineNumber != nil)
                    #expect(line.newLineNumber != nil)
                case .removed:
                    #expect(line.oldLineNumber != nil)
                    #expect(line.newLineNumber == nil)
                case .added:
                    #expect(line.oldLineNumber == nil)
                    #expect(line.newLineNumber != nil)
                }
            }

            // 3. Line numbers must be strictly consecutive 1-based sequences
            let oldLineNumbers = result.allLines.compactMap(\.oldLineNumber)
            #expect(oldLineNumbers == Array(1...5))

            let newLineNumbers = result.allLines.compactMap(\.newLineNumber)
            #expect(newLineNumbers == Array(1...6))

            // 4. Exact text reconstruction invariant
            let reconstructedOld = result.allLines.filter { $0.oldLineNumber != nil }.map(\.text)
            #expect(reconstructedOld == HTMLDiffEngine.splitLines(oldDoc))

            let reconstructedNew = result.allLines.filter { $0.newLineNumber != nil }.map(\.text)
            #expect(reconstructedNew == HTMLDiffEngine.splitLines(newDoc))

            // 5. Stats validation
            #expect(!result.stats.isIdentical)
            #expect(result.stats.addedLines == 3) // prepended, modify new, appended
            #expect(result.stats.removedLines == 2) // remove me, modify old
            #expect(result.stats.hunkCount == result.hunks.count)
            #expect(result.stats.summaryText == "+\(result.stats.addedLines) -\(result.stats.removedLines)（\(result.stats.hunkCount) 处变更）")
        }
    }

    @Test func testHunkGroupingMergesNearbyChangesAndSplitsDistantChanges() {
        let lines30 = (1...30).map { "Line \($0)" }
        let baseDoc = lines30.joined(separator: "\n")

        // 1. Distant modifications: line 2 and line 29 -> 2 hunks with contextLines: 2
        var distantLines = lines30
        distantLines[1] = "Line 2 MODIFIED"
        distantLines[28] = "Line 29 MODIFIED"
        let distantDoc = distantLines.joined(separator: "\n")

        let distantResult = HTMLDiffEngine.diff(old: baseDoc, new: distantDoc, contextLines: 2)
        #expect(distantResult.hunks.count == 2)
        #expect(distantResult.stats.hunkCount == 2)

        // Hunk 1 should cover top region around line 2
        let hunk0 = distantResult.hunks[0]
        #expect(hunk0.oldStartLine == 1)
        #expect(hunk0.lines.contains { $0.text == "Line 2 MODIFIED" })
        #expect(hunk0.headerTitle.hasPrefix("@@ -"))

        // Hunk 2 should cover bottom region around line 29
        let hunk1 = distantResult.hunks[1]
        #expect(hunk1.lines.contains { $0.text == "Line 29 MODIFIED" })
        #expect(hunk1.oldStartLine >= 26)

        // 2. Nearby modifications: line 5 and line 8 -> merged into 1 hunk with contextLines: 2
        var nearbyLines = lines30
        nearbyLines[4] = "Line 5 MODIFIED"
        nearbyLines[7] = "Line 8 MODIFIED"
        let nearbyDoc = nearbyLines.joined(separator: "\n")

        let nearbyResult = HTMLDiffEngine.diff(old: baseDoc, new: nearbyDoc, contextLines: 2)
        #expect(nearbyResult.hunks.count == 1)
        #expect(nearbyResult.stats.hunkCount == 1)
        let mergedHunk = nearbyResult.hunks[0]
        #expect(mergedHunk.lines.contains { $0.text == "Line 5 MODIFIED" })
        #expect(mergedHunk.lines.contains { $0.text == "Line 8 MODIFIED" })
    }

    @Test func testCRLFNormalizationAndLargeDocumentPerformance() {
        // 1. CRLF normalization
        let crlfText = "header\r\n\r\nbody\r\nfooter\r\n"
        let splitCRLF = HTMLDiffEngine.splitLines(crlfText)
        #expect(splitCRLF == ["header", "", "body", "footer", ""])

        let crText = "header\rbody\rfooter"
        let splitCR = HTMLDiffEngine.splitLines(crText)
        #expect(splitCR == ["header", "body", "footer"])

        // Comparing CRLF and LF with equivalent content yields identical diff
        FolioL10n.withLanguage(.simplifiedChinese) {
            let lfText = "header\n\nbody\nfooter\n"
            let crlfDiff = HTMLDiffEngine.diff(old: crlfText, new: lfText)
            #expect(crlfDiff.stats.isIdentical)
            #expect(crlfDiff.stats.summaryText == "内容完全一致")
        }

        // 2. Large document performance (3,500 lines) with middle changes
        let largeOld = (1...3500).map { "Content line number \($0) with standard prose" }
        var largeNew = largeOld
        largeNew[1749] = "Content line number 1750 MODIFIED"
        largeNew[1750] = "Content line number 1751 MODIFIED"
        largeNew[1751] = "Content line number 1752 MODIFIED"

        let oldDocument = largeOld.joined(separator: "\n")
        let newDocument = largeNew.joined(separator: "\n")

        let startTime = Date()
        let result = HTMLDiffEngine.diff(old: oldDocument, new: newDocument, contextLines: 3)
        let elapsed = Date().timeIntervalSince(startTime)

        #expect(elapsed < 2.0)
        #expect(result.hunks.count == 1)
        #expect(result.stats.addedLines == 3)
        #expect(result.stats.removedLines == 3)
        #expect(result.hunks[0].lines.count == 3 + 3 + 6) // 3 removed, 3 added, 3 context before, 3 context after

        // Reconstruction invariant on 3500 lines
        let reconstructedOld = result.allLines.filter { $0.oldLineNumber != nil }.map(\.text)
        #expect(reconstructedOld == largeOld)

        let reconstructedNew = result.allLines.filter { $0.newLineNumber != nil }.map(\.text)
        #expect(reconstructedNew == largeNew)
    }
}
