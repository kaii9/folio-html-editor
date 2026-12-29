import Foundation

public struct ReadingAnnotation: Equatable, Identifiable, Codable, Sendable {
    public let id: String
    public let index: Int
    public let text: String
    public let note: String?
    public let color: String

    public init(id: String, index: Int, text: String, note: String?, color: String) {
        self.id = id
        self.index = index
        self.text = text
        self.note = note
        self.color = color
    }
}

public enum HTMLHighlightPatcher {

    /// 在纯净 bodyHTML 的可见文本节点区间内精准定位 `selectedText`（避开 HTML 标签内部及 script/style/template），
    /// 利用 contextBefore / contextAfter 消除重复文本歧义，包裹为 `<mark style="...">...</mark>`。
    /// 若提供了 note，则写入 `data-note="..."` 属性（进行 HTML 转义）。若未找到匹配，返回 nil。
    public static func applyHighlight(
        in bodyHTML: String,
        selectedText: String,
        contextBefore: String = "",
        contextAfter: String = "",
        color: String = "rgba(250, 204, 21, 0.35)",
        note: String? = nil
    ) -> String? {
        guard !selectedText.isEmpty,
              !selectedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        // 1. 扫描出所有不可见区域（注释、script、style、template、HTML标签）
        let nonVisiblePattern = "(?i)<!--[\\s\\S]*?-->|<script\\b[^>]*>(?:[\\s\\S]*?<\\/script>)?|<style\\b[^>]*>(?:[\\s\\S]*?<\\/style>)?|<template\\b[^>]*>(?:[\\s\\S]*?<\\/template>)?|<[^>]+>"
        guard let nonVisibleRegex = try? NSRegularExpression(pattern: nonVisiblePattern) else {
            return nil
        }

        let fullNSRange = NSRange(bodyHTML.startIndex..., in: bodyHTML)
        let nonVisibleMatches = nonVisibleRegex.matches(in: bodyHTML, range: fullNSRange)

        // 2. 计算出纯文本可见区间
        var visibleRanges: [Range<String.Index>] = []
        var currentIndex = bodyHTML.startIndex

        for match in nonVisibleMatches {
            guard let matchRange = Range(match.range, in: bodyHTML) else { continue }
            if currentIndex < matchRange.lowerBound {
                visibleRanges.append(currentIndex..<matchRange.lowerBound)
            }
            if matchRange.upperBound > currentIndex {
                currentIndex = matchRange.upperBound
            }
        }
        if currentIndex < bodyHTML.endIndex {
            visibleRanges.append(currentIndex..<bodyHTML.endIndex)
        }

        // 3. 在纯文本可见区间内查找所有匹配 selectedText 的候选位置
        var candidateRanges: [Range<String.Index>] = []
        for vRange in visibleRanges {
            var searchRange = vRange
            while let found = bodyHTML.range(of: selectedText, options: [], range: searchRange) {
                candidateRanges.append(found)
                searchRange = found.upperBound..<vRange.upperBound
            }
        }

        guard !candidateRanges.isEmpty else {
            return nil
        }

        // 4. 根据 contextBefore / contextAfter 对候选打分
        var bestRange = candidateRanges[0]
        var highestScore = -1

        for range in candidateRanges {
            let actualBefore = extractSurroundingPlainText(from: bodyHTML, before: range.lowerBound, limit: 24)
            let actualAfter = extractSurroundingPlainText(from: bodyHTML, after: range.upperBound, limit: 24)

            let score = commonSuffixLength(actualBefore, contextBefore) + commonPrefixLength(actualAfter, contextAfter)
            if score > highestScore {
                highestScore = score
                bestRange = range
            }
        }

        // 5. 替换最佳匹配项为 <mark ...>selectedText</mark>
        let markTag: String
        let trimmedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let trimmedNote = trimmedNote, !trimmedNote.isEmpty {
            let escapedNote = escapeHTMLAttribute(trimmedNote)
            markTag = "<mark style=\"background: \(color); border-radius: 3px; padding: 0 2px;\" data-note=\"\(escapedNote)\">\(selectedText)</mark>"
        } else {
            markTag = "<mark style=\"background: \(color); border-radius: 3px; padding: 0 2px;\">\(selectedText)</mark>"
        }
        var result = bodyHTML
        result.replaceSubrange(bestRange, with: markTag)
        return result
    }

    /// 在纯净 bodyHTML 中精准定位 `<mark ...>selectedText</mark>`（优先匹配 contextBefore/contextAfter），
    /// 剥离外层 `<mark ...>` 与 `</mark>` 恢复纯文本。若未找到返回 nil。
    public static func removeHighlight(
        in bodyHTML: String,
        selectedText: String,
        contextBefore: String = "",
        contextAfter: String = ""
    ) -> String? {
        guard !selectedText.isEmpty,
              !selectedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        let markPattern = "(?i)<mark\\b[^>]*>([\\s\\S]*?)<\\/mark\\s*>"
        guard let markRegex = try? NSRegularExpression(pattern: markPattern) else {
            return nil
        }

        let fullNSRange = NSRange(bodyHTML.startIndex..., in: bodyHTML)
        let matches = markRegex.matches(in: bodyHTML, range: fullNSRange)

        struct Candidate {
            let fullRange: Range<String.Index>
            let innerText: String
            let score: Int
        }

        var candidates: [Candidate] = []

        for match in matches {
            guard let fullRange = Range(match.range, in: bodyHTML),
                  let innerNSRange = Range(match.range(at: 1), in: bodyHTML) else {
                continue
            }

            let innerText = String(bodyHTML[innerNSRange])
            guard innerText == selectedText else {
                continue
            }

            let actualBefore = extractSurroundingPlainText(from: bodyHTML, before: fullRange.lowerBound, limit: 24)
            let actualAfter = extractSurroundingPlainText(from: bodyHTML, after: fullRange.upperBound, limit: 24)

            let score = commonSuffixLength(actualBefore, contextBefore) + commonPrefixLength(actualAfter, contextAfter)
            candidates.append(Candidate(fullRange: fullRange, innerText: innerText, score: score))
        }

        guard !candidates.isEmpty else {
            return nil
        }

        // 选取最高分（若打分相同取第一个）
        var bestCandidate = candidates[0]
        for candidate in candidates.dropFirst() {
            if candidate.score > bestCandidate.score {
                bestCandidate = candidate
            }
        }

        var result = bodyHTML
        result.replaceSubrange(bestCandidate.fullRange, with: bestCandidate.innerText)
        return result
    }

    /// 提取 bodyHTML 中按出现顺序的所有 `<mark ...>...</mark>` 高亮与批注。
    public static func extractAnnotations(from bodyHTML: String) -> [ReadingAnnotation] {
        let markPattern = "(?i)<mark\\b([^>]*)>([\\s\\S]*?)<\\/mark\\s*>"
        guard let markRegex = try? NSRegularExpression(pattern: markPattern) else {
            return []
        }

        let fullNSRange = NSRange(bodyHTML.startIndex..., in: bodyHTML)
        let matches = markRegex.matches(in: bodyHTML, range: fullNSRange)

        var annotations: [ReadingAnnotation] = []

        for (index, match) in matches.enumerated() {
            guard let attrsRange = Range(match.range(at: 1), in: bodyHTML),
                  let innerRange = Range(match.range(at: 2), in: bodyHTML) else {
                continue
            }

            let attrs = String(bodyHTML[attrsRange])
            let innerHTML = String(bodyHTML[innerRange])
            let text = stripHTMLTags(innerHTML).trimmingCharacters(in: .whitespacesAndNewlines)

            // 提取 data-note（做 HTML 实体反转义）
            var note: String? = nil
            let notePattern = "(?i)data-note\\s*=\\s*(\"([^\"]*)\"|'([^']*)')"
            if let noteRegex = try? NSRegularExpression(pattern: notePattern),
               let noteMatch = noteRegex.firstMatch(in: attrs, range: NSRange(attrs.startIndex..., in: attrs)) {
                let valNSRange = noteMatch.range(at: 2).location != NSNotFound ? noteMatch.range(at: 2) : noteMatch.range(at: 3)
                if let valRange = Range(valNSRange, in: attrs) {
                    let rawVal = String(attrs[valRange])
                    let unescaped = unescapeHTMLAttribute(rawVal)
                    let trimmed = unescaped.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        note = unescaped
                    }
                }
            }

            // 提取 background: 颜色（缺省回退 "rgba(250, 204, 21, 0.35)"）
            var color = "rgba(250, 204, 21, 0.35)"
            let colorPattern = "(?i)background:\\s*([^;\"']+)"
            if let colorRegex = try? NSRegularExpression(pattern: colorPattern),
               let colorMatch = colorRegex.firstMatch(in: attrs, range: NSRange(attrs.startIndex..., in: attrs)),
               let colorRange = Range(colorMatch.range(at: 1), in: attrs) {
                let matchedColor = String(attrs[colorRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !matchedColor.isEmpty {
                    color = matchedColor
                }
            }

            annotations.append(
                ReadingAnnotation(
                    id: "ann-\(index)",
                    index: index,
                    text: text,
                    note: note,
                    color: color
                )
            )
        }

        return annotations
    }

    /// 精确定位第 targetIndex 个 `<mark ...>...</mark>`，若 note 非空则更新或插入 data-note="\(escapedNote)"，
    /// 若 note 为 nil 或空则移除 data-note="..." 属性；越界返回 nil。
    public static func updateHighlightNote(
        in bodyHTML: String,
        at targetIndex: Int,
        note: String?
    ) -> String? {
        guard targetIndex >= 0 else { return nil }

        let markPattern = "(?i)<mark\\b([^>]*)>([\\s\\S]*?)<\\/mark\\s*>"
        guard let markRegex = try? NSRegularExpression(pattern: markPattern) else {
            return nil
        }

        let fullNSRange = NSRange(bodyHTML.startIndex..., in: bodyHTML)
        let matches = markRegex.matches(in: bodyHTML, range: fullNSRange)

        guard targetIndex < matches.count else {
            return nil
        }

        let targetMatch = matches[targetIndex]
        guard let fullRange = Range(targetMatch.range, in: bodyHTML),
              let attrsRange = Range(targetMatch.range(at: 1), in: bodyHTML),
              let innerRange = Range(targetMatch.range(at: 2), in: bodyHTML) else {
            return nil
        }

        var attrs = String(bodyHTML[attrsRange])
        let trimmedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)

        let noteAttrPattern = "(?i)\\s*data-note\\s*=\\s*(\"[^\"]*\"|'[^']*')"
        let noteAttrRegex = try? NSRegularExpression(pattern: noteAttrPattern)

        if let trimmedNote = trimmedNote, !trimmedNote.isEmpty {
            let escapedNote = escapeHTMLAttribute(trimmedNote)
            let newAttrString = " data-note=\"\(escapedNote)\""
            if let noteAttrRegex = noteAttrRegex,
               let existingMatch = noteAttrRegex.firstMatch(in: attrs, range: NSRange(attrs.startIndex..., in: attrs)),
               let existingRange = Range(existingMatch.range, in: attrs) {
                attrs.replaceSubrange(existingRange, with: newAttrString)
            } else {
                attrs.append(newAttrString)
            }
        } else {
            // 移除 data-note
            if let noteAttrRegex = noteAttrRegex {
                let range = NSRange(attrs.startIndex..., in: attrs)
                attrs = noteAttrRegex.stringByReplacingMatches(in: attrs, options: [], range: range, withTemplate: "")
            }
        }

        let newOpenTag = "<mark\(attrs)>"
        let openTagRange = fullRange.lowerBound..<innerRange.lowerBound

        var result = bodyHTML
        result.replaceSubrange(openTagRange, with: newOpenTag)
        return result
    }

    /// 精确定位第 targetIndex 个 `<mark ...>inner</mark>`，替换为 inner（保留原文本）；越界返回 nil。
    public static func removeHighlight(in bodyHTML: String, at targetIndex: Int) -> String? {
        guard targetIndex >= 0 else { return nil }

        let markPattern = "(?i)<mark\\b[^>]*>([\\s\\S]*?)<\\/mark\\s*>"
        guard let markRegex = try? NSRegularExpression(pattern: markPattern) else {
            return nil
        }

        let fullNSRange = NSRange(bodyHTML.startIndex..., in: bodyHTML)
        let matches = markRegex.matches(in: bodyHTML, range: fullNSRange)

        guard targetIndex < matches.count else {
            return nil
        }

        let targetMatch = matches[targetIndex]
        guard let fullRange = Range(targetMatch.range, in: bodyHTML),
              let innerRange = Range(targetMatch.range(at: 1), in: bodyHTML) else {
            return nil
        }

        let innerText = String(bodyHTML[innerRange])
        var result = bodyHTML
        result.replaceSubrange(fullRange, with: innerText)
        return result
    }

    // MARK: - Private Helpers

    private static func escapeHTMLAttribute(_ string: String) -> String {
        return string
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private static func unescapeHTMLAttribute(_ string: String) -> String {
        return string
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    private static func extractSurroundingPlainText(
        from html: String,
        before index: String.Index,
        limit: Int
    ) -> String {
        let distance = html.distance(from: html.startIndex, to: index)
        let offset = min(500, distance)
        var windowStart = html.index(index, offsetBy: -offset)

        if let lastOpen = html[..<windowStart].lastIndex(of: "<") {
            let nextClose = html[lastOpen...].firstIndex(of: ">")
            if let nextClose = nextClose, nextClose > windowStart {
                windowStart = lastOpen
            }
        }

        let slice = String(html[windowStart..<index])
        let plain = stripHTMLTags(slice)
        return String(plain.suffix(limit))
    }

    private static func extractSurroundingPlainText(
        from html: String,
        after index: String.Index,
        limit: Int
    ) -> String {
        let distanceAfter = html.distance(from: index, to: html.endIndex)
        let offset = min(500, distanceAfter)
        var windowEnd = html.index(index, offsetBy: offset)

        if let nextOpen = html[index..<windowEnd].lastIndex(of: "<") {
            let nextClose = html[nextOpen...].firstIndex(of: ">")
            if let nextClose = nextClose, nextClose > windowEnd {
                windowEnd = html.index(after: nextClose)
            }
        }

        let slice = String(html[index..<windowEnd])
        let plain = stripHTMLTags(slice)
        return String(plain.prefix(limit))
    }

    private static func stripHTMLTags(_ string: String) -> String {
        let tagPattern = "<[^>]+>"
        guard let regex = try? NSRegularExpression(pattern: tagPattern) else { return string }
        let range = NSRange(string.startIndex..., in: string)
        return regex.stringByReplacingMatches(in: string, options: [], range: range, withTemplate: "")
    }

    private static func commonSuffixLength(_ a: String, _ b: String) -> Int {
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        var count = 0
        var iterA = a.reversed().makeIterator()
        var iterB = b.reversed().makeIterator()
        while let charA = iterA.next(), let charB = iterB.next() {
            if charA == charB {
                count += 1
            } else {
                break
            }
        }
        return count
    }

    private static func commonPrefixLength(_ a: String, _ b: String) -> Int {
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        var count = 0
        var iterA = a.makeIterator()
        var iterB = b.makeIterator()
        while let charA = iterA.next(), let charB = iterB.next() {
            if charA == charB {
                count += 1
            } else {
                break
            }
        }
        return count
    }
}
