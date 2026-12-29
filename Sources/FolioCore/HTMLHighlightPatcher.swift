import Foundation

public enum HTMLHighlightPatcher {

    /// 在纯净 bodyHTML 的可见文本节点区间内精准定位 `selectedText`（避开 HTML 标签内部及 script/style/template），
    /// 利用 contextBefore / contextAfter 消除重复文本歧义，包裹为 `<mark style="...">...</mark>`。
    /// 若未找到匹配，返回 nil。
    public static func applyHighlight(
        in bodyHTML: String,
        selectedText: String,
        contextBefore: String = "",
        contextAfter: String = "",
        color: String = "rgba(250, 204, 21, 0.35)"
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
        let markTag = "<mark style=\"background: \(color); border-radius: 3px; padding: 0 2px;\">\(selectedText)</mark>"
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

    // MARK: - Private Helpers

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
