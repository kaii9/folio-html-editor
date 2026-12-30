import Foundation

public enum DiffLineKind: String, Equatable, Sendable {
    case unchanged
    case removed
    case added
}

public struct HTMLDiffLine: Equatable, Sendable, Identifiable {
    public let id: Int
    public let kind: DiffLineKind
    public let oldLineNumber: Int?
    public let newLineNumber: Int?
    public let text: String

    public init(id: Int, kind: DiffLineKind, oldLineNumber: Int?, newLineNumber: Int?, text: String) {
        self.id = id
        self.kind = kind
        self.oldLineNumber = oldLineNumber
        self.newLineNumber = newLineNumber
        self.text = text
    }
}

public struct HTMLDiffHunk: Equatable, Sendable, Identifiable {
    public let id: Int
    public let oldStartLine: Int
    public let oldLineCount: Int
    public let newStartLine: Int
    public let newLineCount: Int
    public let lines: [HTMLDiffLine]

    public var headerTitle: String {
        "@@ -\(oldStartLine),\(oldLineCount) +\(newStartLine),\(newLineCount) @@"
    }

    public init(id: Int, oldStartLine: Int, oldLineCount: Int, newStartLine: Int, newLineCount: Int, lines: [HTMLDiffLine]) {
        self.id = id
        self.oldStartLine = oldStartLine
        self.oldLineCount = oldLineCount
        self.newStartLine = newStartLine
        self.newLineCount = newLineCount
        self.lines = lines
    }
}

public struct HTMLDiffStats: Equatable, Sendable {
    public let addedLines: Int
    public let removedLines: Int
    public let unchangedLines: Int
    public let hunkCount: Int

    public var isIdentical: Bool {
        addedLines == 0 && removedLines == 0
    }

    public var summaryText: String {
        if isIdentical {
            return FolioL10n.text("内容完全一致", "No changes")
        }
        return FolioL10n.isChinese
            ? "+\(addedLines) -\(removedLines)（\(hunkCount) 处变更）"
            : "+\(addedLines) -\(removedLines) (\(hunkCount) \(hunkCount == 1 ? "change" : "changes"))"
    }

    public init(addedLines: Int, removedLines: Int, unchangedLines: Int, hunkCount: Int) {
        self.addedLines = addedLines
        self.removedLines = removedLines
        self.unchangedLines = unchangedLines
        self.hunkCount = hunkCount
    }
}

public struct HTMLDiffResult: Equatable, Sendable {
    public let allLines: [HTMLDiffLine]
    public let hunks: [HTMLDiffHunk]
    public let stats: HTMLDiffStats

    public init(allLines: [HTMLDiffLine], hunks: [HTMLDiffHunk], stats: HTMLDiffStats) {
        self.allLines = allLines
        self.hunks = hunks
        self.stats = stats
    }
}

public enum HTMLDiffEngine {
    public static func splitLines(_ text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        var normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        normalized = normalized.replacingOccurrences(of: "\r", with: "\n")
        return normalized.components(separatedBy: "\n")
    }

    public static func diff(old: String, new: String, contextLines: Int = 3) -> HTMLDiffResult {
        let oldLines = splitLines(old)
        let newLines = splitLines(new)

        if oldLines.isEmpty && newLines.isEmpty {
            let stats = HTMLDiffStats(addedLines: 0, removedLines: 0, unchangedLines: 0, hunkCount: 0)
            return HTMLDiffResult(allLines: [], hunks: [], stats: stats)
        }

        var prefixCount = 0
        while prefixCount < oldLines.count && prefixCount < newLines.count && oldLines[prefixCount] == newLines[prefixCount] {
            prefixCount += 1
        }

        var suffixCount = 0
        while suffixCount < (oldLines.count - prefixCount) && suffixCount < (newLines.count - prefixCount) && oldLines[oldLines.count - 1 - suffixCount] == newLines[newLines.count - 1 - suffixCount] {
            suffixCount += 1
        }

        let oldMiddle = Array(oldLines[prefixCount..<(oldLines.count - suffixCount)])
        let newMiddle = Array(newLines[prefixCount..<(newLines.count - suffixCount)])

        if oldMiddle.isEmpty && newMiddle.isEmpty {
            var allLines: [HTMLDiffLine] = []
            allLines.reserveCapacity(oldLines.count)
            for i in 0..<oldLines.count {
                allLines.append(HTMLDiffLine(
                    id: i,
                    kind: .unchanged,
                    oldLineNumber: i + 1,
                    newLineNumber: i + 1,
                    text: oldLines[i]
                ))
            }
            let stats = HTMLDiffStats(addedLines: 0, removedLines: 0, unchangedLines: oldLines.count, hunkCount: 0)
            return HTMLDiffResult(allLines: allLines, hunks: [], stats: stats)
        }

        var allLines: [HTMLDiffLine] = []
        allLines.reserveCapacity(oldLines.count + newLines.count)
        var currentId = 0
        var currentOldLine = 1
        var currentNewLine = 1

        // 1. Prefix
        for i in 0..<prefixCount {
            allLines.append(HTMLDiffLine(
                id: currentId,
                kind: .unchanged,
                oldLineNumber: currentOldLine,
                newLineNumber: currentNewLine,
                text: oldLines[i]
            ))
            currentId += 1
            currentOldLine += 1
            currentNewLine += 1
        }

        // 2. Middle
        if oldMiddle.count + newMiddle.count > 6000 {
            for text in oldMiddle {
                allLines.append(HTMLDiffLine(
                    id: currentId,
                    kind: .removed,
                    oldLineNumber: currentOldLine,
                    newLineNumber: nil,
                    text: text
                ))
                currentId += 1
                currentOldLine += 1
            }
            for text in newMiddle {
                allLines.append(HTMLDiffLine(
                    id: currentId,
                    kind: .added,
                    oldLineNumber: nil,
                    newLineNumber: currentNewLine,
                    text: text
                ))
                currentId += 1
                currentNewLine += 1
            }
        } else {
            let diff = newMiddle.difference(from: oldMiddle)
            var removals = Set<Int>()
            for change in diff.removals {
                if case let .remove(offset, _, _) = change {
                    removals.insert(offset)
                }
            }
            var insertions = Set<Int>()
            for change in diff.insertions {
                if case let .insert(offset, _, _) = change {
                    insertions.insert(offset)
                }
            }

            var oldIdx = 0
            var newIdx = 0

            while oldIdx < oldMiddle.count || newIdx < newMiddle.count {
                if (oldIdx < oldMiddle.count && removals.contains(oldIdx)) || (newIdx < newMiddle.count && insertions.contains(newIdx)) {
                    while oldIdx < oldMiddle.count && removals.contains(oldIdx) {
                        allLines.append(HTMLDiffLine(
                            id: currentId,
                            kind: .removed,
                            oldLineNumber: currentOldLine,
                            newLineNumber: nil,
                            text: oldMiddle[oldIdx]
                        ))
                        currentId += 1
                        currentOldLine += 1
                        oldIdx += 1
                    }
                    while newIdx < newMiddle.count && insertions.contains(newIdx) {
                        allLines.append(HTMLDiffLine(
                            id: currentId,
                            kind: .added,
                            oldLineNumber: nil,
                            newLineNumber: currentNewLine,
                            text: newMiddle[newIdx]
                        ))
                        currentId += 1
                        currentNewLine += 1
                        newIdx += 1
                    }
                } else {
                    allLines.append(HTMLDiffLine(
                        id: currentId,
                        kind: .unchanged,
                        oldLineNumber: currentOldLine,
                        newLineNumber: currentNewLine,
                        text: oldMiddle[oldIdx]
                    ))
                    currentId += 1
                    currentOldLine += 1
                    currentNewLine += 1
                    oldIdx += 1
                    newIdx += 1
                }
            }
        }

        // 3. Suffix
        let suffixStartIndex = oldLines.count - suffixCount
        for i in suffixStartIndex..<oldLines.count {
            allLines.append(HTMLDiffLine(
                id: currentId,
                kind: .unchanged,
                oldLineNumber: currentOldLine,
                newLineNumber: currentNewLine,
                text: oldLines[i]
            ))
            currentId += 1
            currentOldLine += 1
            currentNewLine += 1
        }

        // 4. Hunk Grouping
        let ctx = max(0, contextLines)
        let changedIndices = allLines.indices.filter { allLines[$0].kind != .unchanged }

        var intervals: [ClosedRange<Int>] = []
        for idx in changedIndices {
            let start = max(0, idx - ctx)
            let end = min(allLines.count - 1, idx + ctx)
            if let last = intervals.last {
                if start <= last.upperBound + 1 {
                    intervals[intervals.count - 1] = last.lowerBound...max(last.upperBound, end)
                } else {
                    intervals.append(start...end)
                }
            } else {
                intervals.append(start...end)
            }
        }

        var hunks: [HTMLDiffHunk] = []
        hunks.reserveCapacity(intervals.count)

        for (hunkIndex, range) in intervals.enumerated() {
            let hunkLines = Array(allLines[range])
            let hunkOldLines = hunkLines.compactMap { $0.oldLineNumber }
            let hunkNewLines = hunkLines.compactMap { $0.newLineNumber }
            let oldLineCount = hunkOldLines.count
            let newLineCount = hunkNewLines.count

            let oldStartLine: Int
            if let firstOld = hunkOldLines.first {
                oldStartLine = firstOld
            } else {
                var found: Int?
                if range.lowerBound > 0 {
                    for i in stride(from: range.lowerBound - 1, through: 0, by: -1) {
                        if let oldNum = allLines[i].oldLineNumber {
                            found = oldNum
                            break
                        }
                    }
                }
                oldStartLine = found ?? 0
            }

            let newStartLine: Int
            if let firstNew = hunkNewLines.first {
                newStartLine = firstNew
            } else {
                var found: Int?
                if range.lowerBound > 0 {
                    for i in stride(from: range.lowerBound - 1, through: 0, by: -1) {
                        if let newNum = allLines[i].newLineNumber {
                            found = newNum
                            break
                        }
                    }
                }
                newStartLine = found ?? 0
            }

            hunks.append(HTMLDiffHunk(
                id: hunkIndex,
                oldStartLine: oldStartLine,
                oldLineCount: oldLineCount,
                newStartLine: newStartLine,
                newLineCount: newLineCount,
                lines: hunkLines
            ))
        }

        let addedCount = allLines.filter { $0.kind == .added }.count
        let removedCount = allLines.filter { $0.kind == .removed }.count
        let unchangedCount = allLines.filter { $0.kind == .unchanged }.count

        let stats = HTMLDiffStats(
            addedLines: addedCount,
            removedLines: removedCount,
            unchangedLines: unchangedCount,
            hunkCount: hunks.count
        )

        return HTMLDiffResult(allLines: allLines, hunks: hunks, stats: stats)
    }
}
