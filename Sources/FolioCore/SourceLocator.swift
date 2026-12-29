import Foundation

public struct SourceElementHint: Equatable, Sendable {
    public let tag: String
    public let elementID: String?
    public let classes: [String]
    public let href: String?
    public let textSnippet: String?
    public let sourceRange: NSRange

    public init(
        tag: String,
        elementID: String? = nil,
        classes: [String] = [],
        href: String? = nil,
        textSnippet: String? = nil,
        sourceRange: NSRange
    ) {
        self.tag = tag
        self.elementID = elementID
        self.classes = classes
        self.href = href
        self.textSnippet = textSnippet
        self.sourceRange = sourceRange
    }
}

public enum SourceLocator {

    private static let voidTags: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input",
        "link", "meta", "param", "source", "track", "wbr"
    ]

    private static let ignoredContainers: Set<String> = [
        "html", "head", "body"
    ]

    /// 根据源码中的 UTF-16 字符偏移，提取包含该位置的最内层可见 HTML 元素特征（用于源码 -> 预览反向定位）
    public static func extractElementHint(in html: String, atUTF16Offset offset: Int) -> SourceElementHint? {
        let nsHTML = html as NSString
        guard nsHTML.length > 0 else { return nil }

        let clampedOffset = max(0, min(offset, nsHTML.length - 1))

        // 1. 若 offset 位于 <head>...</head>、<style>...</style>、<script>...</script> 或 <!-- ... --> 内部，直接返回 nil
        let ignoredRanges = findIgnoredRanges(in: nsHTML)
        for range in ignoredRanges {
            if range.location <= clampedOffset && clampedOffset < range.location + range.length {
                return nil
            }
        }

        // 2. 确定向前回扫和向后扫描的窗口范围
        let lookbackStart = max(0, clampedOffset - 2000)
        let scanEnd = min(nsHTML.length, max(clampedOffset + 300, clampedOffset + 1))
        let scanRange = NSRange(location: lookbackStart, length: scanEnd - lookbackStart)

        // 匹配 HTML 开标签与闭标签
        let tagPattern = "(</([a-zA-Z0-9_:-]+)\\s*>)|(<([a-zA-Z0-9_:-]+)((?:\\s+[^\\s\"'>/=]+(?:\\s*=\\s*(?:\"[^\"]*\"|'[^']*'|[^\\s>]+))?)*)\\s*(/?)>)"
        guard let tagRegex = try? NSRegularExpression(pattern: tagPattern, options: .caseInsensitive) else {
            return nil
        }

        let allMatches = tagRegex.matches(in: html, range: scanRange)

        // 过滤掉位于被忽略区域内部的标签
        let validMatches = allMatches.filter { match in
            for ig in ignoredRanges {
                if match.range.location >= ig.location && (match.range.location + match.range.length) <= (ig.location + ig.length) {
                    return false
                }
            }
            return true
        }

        // 3. 优先检查：如果 offset 正好落在某个开标签或自闭合标签 <tag ...> 的 < 和 > 之间，则直接选中该标签！
        for match in validMatches {
            if match.range.location <= clampedOffset && clampedOffset < match.range.location + match.range.length {
                // 如果是开标签或自闭合标签 (group 3)
                if match.range(at: 3).location != NSNotFound {
                    let tagName = nsHTML.substring(with: match.range(at: 4)).lowercased()
                    if ignoredContainers.contains(tagName) {
                        return nil
                    }

                    let isSelfClosing = (match.range(at: 6).location != NSNotFound && match.range(at: 6).length > 0) || voidTags.contains(tagName)
                    let fullTagStr = nsHTML.substring(with: match.range)
                    let (elementID, classes, href) = extractAttributes(from: fullTagStr)

                    if isSelfClosing {
                        return SourceElementHint(
                            tag: tagName,
                            elementID: elementID,
                            classes: classes,
                            href: href,
                            textSnippet: nil,
                            sourceRange: match.range
                        )
                    } else {
                        if let (closeRange, closeEnd) = findMatchingCloseTag(in: nsHTML, for: tagName, startingAt: match.range.location + match.range.length, maxDistance: 1200) {
                            let sourceRange = NSRange(location: match.range.location, length: closeEnd - match.range.location)
                            let innerRange = NSRange(
                                location: match.range.location + match.range.length,
                                length: closeRange.location - (match.range.location + match.range.length)
                            )
                            let rawInner = nsHTML.substring(with: innerRange)
                            let snippet = extractTextSnippet(from: rawInner)
                            return SourceElementHint(
                                tag: tagName,
                                elementID: elementID,
                                classes: classes,
                                href: href,
                                textSnippet: snippet,
                                sourceRange: sourceRange
                            )
                        } else {
                            return SourceElementHint(
                                tag: tagName,
                                elementID: elementID,
                                classes: classes,
                                href: href,
                                textSnippet: nil,
                                sourceRange: match.range
                            )
                        }
                    }
                }
            }
        }

        // 4. 使用轻量栈匹配未闭合的最近开标签（忽略 html, head, body 顶层容器）
        struct OpenTagItem {
            let tagName: String
            let range: NSRange
            let tagString: String
        }
        var stack: [OpenTagItem] = []

        for match in validMatches {
            // 只处理在 offset 之前开始的标签
            guard match.range.location <= clampedOffset else { break }

            if match.range(at: 1).location != NSNotFound {
                // 闭标签 </tag>
                let closeName = nsHTML.substring(with: match.range(at: 2)).lowercased()
                if ignoredContainers.contains(closeName) { continue }

                // 只有当闭标签完全在 offset 之前结束时才出栈；若 offset 正好在闭标签内，则不出栈保留对应元素
                if match.range.location + match.range.length <= clampedOffset {
                    if let idx = stack.lastIndex(where: { $0.tagName == closeName }) {
                        stack.removeSubrange(idx...)
                    }
                }
            } else if match.range(at: 3).location != NSNotFound {
                // 开标签 <tag ...>
                let openName = nsHTML.substring(with: match.range(at: 4)).lowercased()
                if ignoredContainers.contains(openName) { continue }

                let isSelfClosing = (match.range(at: 6).location != NSNotFound && match.range(at: 6).length > 0) || voidTags.contains(openName)
                if isSelfClosing {
                    // 自闭合标签不入栈
                    continue
                }

                let fullTagStr = nsHTML.substring(with: match.range)
                stack.append(OpenTagItem(tagName: openName, range: match.range, tagString: fullTagStr))
            }
        }

        guard let target = stack.last else {
            return nil
        }

        let (elementID, classes, href) = extractAttributes(from: target.tagString)

        // 向后（最多扫描 1200 字符）查找对应闭合标签 </tagName>
        if let (closeRange, closeEnd) = findMatchingCloseTag(in: nsHTML, for: target.tagName, startingAt: target.range.location + target.range.length, maxDistance: 1200) {
            let sourceRange = NSRange(location: target.range.location, length: closeEnd - target.range.location)
            let innerRange = NSRange(
                location: target.range.location + target.range.length,
                length: closeRange.location - (target.range.location + target.range.length)
            )
            let rawInner = nsHTML.substring(with: innerRange)
            let snippet = extractTextSnippet(from: rawInner)
            return SourceElementHint(
                tag: target.tagName,
                elementID: elementID,
                classes: classes,
                href: href,
                textSnippet: snippet,
                sourceRange: sourceRange
            )
        } else {
            return SourceElementHint(
                tag: target.tagName,
                elementID: elementID,
                classes: classes,
                href: href,
                textSnippet: nil,
                sourceRange: target.range
            )
        }
    }

    private static func findIgnoredRanges(in nsHTML: NSString) -> [NSRange] {
        let ignoredPatterns = [
            "<!--[\\s\\S]*?(?:-->|$)",
            "<head\\b[^>]*>(?:(?!<body\\b)[\\s\\S])*?(?:</head>|(?=<body\\b)|$)",
            "<style\\b[^>]*>[\\s\\S]*?(?:</style>|$)",
            "<script\\b[^>]*>[\\s\\S]*?(?:</script>|$)"
        ]
        var ranges: [NSRange] = []
        let fullRange = NSRange(location: 0, length: nsHTML.length)
        for pattern in ignoredPatterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { continue }
            for match in regex.matches(in: nsHTML as String, range: fullRange) {
                ranges.append(match.range)
            }
        }
        return ranges
    }

    private static func extractAttributes(from tagStr: String) -> (elementID: String?, classes: [String], href: String?) {
        var elementID: String?
        var classes: [String] = []
        var href: String?

        let attrPattern = "\\b(id|class|href)\\s*=\\s*(\"([^\"]*)\"|'([^']*)'|([^\\s>]+))"
        if let regex = try? NSRegularExpression(pattern: attrPattern, options: .caseInsensitive) {
            let nsTag = tagStr as NSString
            let matches = regex.matches(in: tagStr, range: NSRange(location: 0, length: nsTag.length))
            for match in matches {
                guard match.numberOfRanges >= 6 else { continue }
                let name = nsTag.substring(with: match.range(at: 1)).lowercased()
                let valRange: NSRange
                if match.range(at: 3).location != NSNotFound {
                    valRange = match.range(at: 3)
                } else if match.range(at: 4).location != NSNotFound {
                    valRange = match.range(at: 4)
                } else if match.range(at: 5).location != NSNotFound {
                    valRange = match.range(at: 5)
                } else {
                    continue
                }
                let val = nsTag.substring(with: valRange).trimmingCharacters(in: .whitespacesAndNewlines)

                if name == "id" {
                    if !val.isEmpty { elementID = val }
                } else if name == "class" {
                    classes = val.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
                } else if name == "href" {
                    if !val.isEmpty { href = val }
                }
            }
        }
        return (elementID, classes, href)
    }

    private static func extractTextSnippet(from rawInner: String) -> String? {
        let noTags = rawInner.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        let compressed = noTags.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !compressed.isEmpty else { return nil }
        return String(compressed.prefix(32))
    }

    private static func findMatchingCloseTag(
        in nsHTML: NSString,
        for tagName: String,
        startingAt searchStart: Int,
        maxDistance: Int = 1200
    ) -> (closeRange: NSRange, closeEnd: Int)? {
        let scanLen = min(maxDistance, nsHTML.length - searchStart)
        guard scanLen > 0 else { return nil }
        let scanRange = NSRange(location: searchStart, length: scanLen)

        let escapedTag = NSRegularExpression.escapedPattern(for: tagName)
        let pattern = "(<!--[\\s\\S]*?-->)|(<\\s*/\\s*\(escapedTag)\\s*>)|(<\\s*\(escapedTag)\\b(?:\\s+[^\\s\"'>/=]+(?:\\s*=\\s*(?:\"[^\"]*\"|'[^']*'|[^\\s>]+))?)*\\s*(/?)>)"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            return nil
        }

        var depth = 1
        let matches = regex.matches(in: nsHTML as String, range: scanRange)
        for match in matches {
            if match.range(at: 1).location != NSNotFound {
                // 注释，跳过
                continue
            } else if match.range(at: 2).location != NSNotFound {
                // 闭标签 </tagName>
                depth -= 1
                if depth == 0 {
                    let closeRange = match.range(at: 2)
                    let closeEnd = closeRange.location + closeRange.length
                    return (closeRange, closeEnd)
                }
            } else if match.range(at: 3).location != NSNotFound {
                // 开标签 <tagName...>
                let isSelfClosing = (match.range(at: 4).location != NSNotFound && match.range(at: 4).length > 0) || voidTags.contains(tagName)
                if !isSelfClosing {
                    depth += 1
                }
            }
        }
        return nil
    }

    /// 根据元素 tag、id、classes、href、textSnippet 与 outerHTMLSnippet 在完整 HTML 源码中定位最匹配的元素范围（UTF-16 NSRange）
    public static func findRange(
        in html: String,
        tag: String,
        elementID: String? = nil,
        classes: [String] = [],
        href: String? = nil,
        textSnippet: String? = nil,
        outerHTMLSnippet: String? = nil
    ) -> NSRange? {
        let nsHTML = html as NSString
        guard nsHTML.length > 0 else { return nil }

        let cleanTag = tag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let rawID = elementID?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanID = (rawID?.isEmpty == false) ? rawID : nil
        let rawHref = href?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanHref = (rawHref?.isEmpty == false) ? rawHref : nil
        let cleanClasses = classes
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        // 搜索起点 searchStart：优先在 <body 之后搜索，未找到再退回全文 0
        var searchStart = 0
        let bodyRange = nsHTML.range(of: "<body", options: .caseInsensitive)
        if bodyRange.location != NSNotFound {
            searchStart = bodyRange.location
        }
        let bodySearchRange = NSRange(location: searchStart, length: nsHTML.length - searchStart)
        let fullSearchRange = NSRange(location: 0, length: nsHTML.length)

        // 优先级 0（精确 outerHTMLSnippet 匹配）：
        // 若 outerHTMLSnippet 去除首尾空白后非空（且长度 <= 600）：
        // 先用 HTMLRoundTripper.cleanEditorArtifacts(from: rawOuter) 清理临时属性；
        // 若在 body 范围内直接找到完全匹配的 range，立即返回该精确 range！
        if let rawOuter = outerHTMLSnippet?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rawOuter.isEmpty,
           rawOuter.count <= 600 {
            let cleanedOuter = HTMLRoundTripper.cleanEditorArtifacts(from: rawOuter).trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanedOuter.isEmpty {
                let foundInBody = nsHTML.range(of: cleanedOuter, options: [], range: bodySearchRange)
                if foundInBody.location != NSNotFound {
                    return foundInBody
                }
                if searchStart > 0 {
                    let foundInFull = nsHTML.range(of: cleanedOuter, options: [], range: fullSearchRange)
                    if foundInFull.location != NSNotFound {
                        return foundInFull
                    }
                }
            }
        }

        // 优先级 1（elementID 匹配）：
        // 用正则匹配 <tag ... id="elementID" ...>，尝试在同一元素区间内向前找到 < 开头、向后找到对应的 </tag>
        // （若在 600 字符内找到闭合标签则返回完整 <tag...>...</tag> 范围，否则返回开标签或所在行 lineRange）。
        if let id = cleanID {
            let escapedID = NSRegularExpression.escapedPattern(for: id)
            let tagPattern = cleanTag.isEmpty ? "[a-zA-Z0-9_-]+" : NSRegularExpression.escapedPattern(for: cleanTag)
            let pattern = "<(?:\(tagPattern))\\b[^>]*\\bid\\s*=\\s*[\"']\(escapedID)[\"'][^>]*>"
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                let matches = regex.matches(in: html, range: bodySearchRange).isEmpty
                    ? regex.matches(in: html, range: fullSearchRange)
                    : regex.matches(in: html, range: bodySearchRange)

                if let openMatch = matches.first {
                    let openRange = openMatch.range
                    let openStr = nsHTML.substring(with: openRange)
                    let matchedTagName: String
                    if !cleanTag.isEmpty {
                        matchedTagName = cleanTag
                    } else if let tagRegex = try? NSRegularExpression(pattern: "^<([a-zA-Z0-9_-]+)"),
                              let tagMatch = tagRegex.firstMatch(in: openStr, range: NSRange(location: 0, length: (openStr as NSString).length)) {
                        matchedTagName = (openStr as NSString).substring(with: tagMatch.range(at: 1)).lowercased()
                    } else {
                        matchedTagName = ""
                    }

                    if !matchedTagName.isEmpty {
                        let scanStart = openRange.location + openRange.length
                        let scanLength = min(600, nsHTML.length - scanStart)
                        if scanLength > 0 {
                            let scanRange = NSRange(location: scanStart, length: scanLength)
                            let closePattern = "</\\s*\(NSRegularExpression.escapedPattern(for: matchedTagName))\\s*>"
                            if let closeRegex = try? NSRegularExpression(pattern: closePattern, options: .caseInsensitive),
                               let closeMatch = closeRegex.firstMatch(in: html, range: scanRange) {
                                let fullRange = NSRange(
                                    location: openRange.location,
                                    length: (closeMatch.range.location + closeMatch.range.length) - openRange.location
                                )
                                return fullRange
                            }
                        }
                    }
                    return openRange
                }
            }

            let genericIDPattern = "\\bid\\s*=\\s*[\"']\(escapedID)[\"']"
            if let genericRegex = try? NSRegularExpression(pattern: genericIDPattern, options: .caseInsensitive) {
                let matches = genericRegex.matches(in: html, range: bodySearchRange).isEmpty
                    ? genericRegex.matches(in: html, range: fullSearchRange)
                    : genericRegex.matches(in: html, range: bodySearchRange)
                if let firstMatch = matches.first {
                    return nsHTML.lineRange(for: firstMatch.range)
                }
            }
        }

        // 优先级 2（多维消歧匹配：tag + classes + href + textSnippet）：
        // 当 textSnippet（去除首尾空白并截前 24 字符）在 body 内存在 1 个或多个匹配位置时：
        // 对每个候选位置，向前在最多 300 字符内查找最近的 <\(cleanTag)\b[^>]*> 开标签
        // （若找到开标签，同时尝试向后在 600 字符内找 </\(cleanTag)> 构成候选元素区间 candidateRange），按如下规则打分：
        // - 匹配 <tag 开标签：+2
        // - 若 href 非空且开标签包含 href="\(href)" 或 href='\(href)'：+5
        // - 对 classes 中每个非空类名，若开标签包含该类名：+3
        // 选取最高分候选（分数相同时取首个）：若成功构成完整 <tag...>...</tag> 区间则返回该精确区间；否则返回其所在整行 lineRange。
        if let snippet = textSnippet?.trimmingCharacters(in: .whitespacesAndNewlines), !snippet.isEmpty {
            let cleanSnippet = String(snippet.prefix(24))
            if !cleanSnippet.isEmpty {
                var matchPositions: [NSRange] = []
                var scanLocation = bodySearchRange.location
                let scanEnd = bodySearchRange.location + bodySearchRange.length

                while scanLocation < scanEnd {
                    let remainingRange = NSRange(location: scanLocation, length: scanEnd - scanLocation)
                    let found = nsHTML.range(of: cleanSnippet, options: [], range: remainingRange)
                    if found.location == NSNotFound { break }
                    matchPositions.append(found)
                    scanLocation = found.location + max(1, found.length)
                }

                if matchPositions.isEmpty && searchStart > 0 {
                    scanLocation = 0
                    while scanLocation < nsHTML.length {
                        let remainingRange = NSRange(location: scanLocation, length: nsHTML.length - scanLocation)
                        let found = nsHTML.range(of: cleanSnippet, options: [], range: remainingRange)
                        if found.location == NSNotFound { break }
                        matchPositions.append(found)
                        scanLocation = found.location + max(1, found.length)
                    }
                }

                if !matchPositions.isEmpty {
                    struct Candidate {
                        let pos: NSRange
                        let score: Int
                        let candidateRange: NSRange?
                    }

                    var candidates: [Candidate] = []
                    let tagPattern = cleanTag.isEmpty ? "[a-zA-Z0-9_-]+" : NSRegularExpression.escapedPattern(for: cleanTag)
                    let openTagRegex = try? NSRegularExpression(pattern: "<(\(tagPattern))\\b[^>]*>", options: .caseInsensitive)

                    for pos in matchPositions {
                        let lookbackStart = max(0, pos.location >= 300 ? pos.location - 300 : 0)
                        let lookbackRange = NSRange(location: lookbackStart, length: pos.location - lookbackStart)

                        var bestOpenMatch: NSTextCheckingResult?
                        if let regex = openTagRegex {
                            let openMatches = regex.matches(in: html, range: lookbackRange)
                            bestOpenMatch = openMatches.last
                        }

                        if let openMatch = bestOpenMatch {
                            var score = 2
                            let openStr = nsHTML.substring(with: openMatch.range)

                            if let href = cleanHref {
                                if openStr.contains("href=\"\(href)\"") || openStr.contains("href='\(href)'") {
                                    score += 5
                                }
                            }

                            for cls in cleanClasses {
                                let escapedCls = NSRegularExpression.escapedPattern(for: cls)
                                let clsPattern = "\\bclass\\s*=\\s*[\"'][^\"']*\\b\(escapedCls)\\b[^\"']*[\"']"
                                if let clsRegex = try? NSRegularExpression(pattern: clsPattern, options: .caseInsensitive),
                                   clsRegex.firstMatch(in: openStr, range: NSRange(location: 0, length: (openStr as NSString).length)) != nil {
                                    score += 3
                                }
                            }

                            let matchedTagName: String
                            if !cleanTag.isEmpty {
                                matchedTagName = cleanTag
                            } else if openMatch.numberOfRanges > 1 {
                                matchedTagName = (html as NSString).substring(with: openMatch.range(at: 1)).lowercased()
                            } else {
                                matchedTagName = ""
                            }

                            var candidateRange: NSRange?
                            if !matchedTagName.isEmpty {
                                let scanStart = openMatch.range.location + openMatch.range.length
                                let scanLength = min(600, nsHTML.length - scanStart)
                                if scanLength > 0 {
                                    let scanRange = NSRange(location: scanStart, length: scanLength)
                                    let closePattern = "</\\s*\(NSRegularExpression.escapedPattern(for: matchedTagName))\\s*>"
                                    if let closeRegex = try? NSRegularExpression(pattern: closePattern, options: .caseInsensitive),
                                       let closeMatch = closeRegex.firstMatch(in: html, range: scanRange) {
                                        candidateRange = NSRange(
                                            location: openMatch.range.location,
                                            length: (closeMatch.range.location + closeMatch.range.length) - openMatch.range.location
                                        )
                                    }
                                }
                            }

                            candidates.append(Candidate(pos: pos, score: score, candidateRange: candidateRange))
                        } else {
                            candidates.append(Candidate(pos: pos, score: 0, candidateRange: nil))
                        }
                    }

                    if let best = candidates.max(by: { $0.score < $1.score }) {
                        if let exact = best.candidateRange {
                            return exact
                        } else {
                            return nsHTML.lineRange(for: best.pos)
                        }
                    }
                }
            }
        }

        // 优先级 3（兼容兜底）：
        // 若上述均未命中但 textSnippet 在全文存在，返回其所在整行 lineRange；
        // 若 textSnippet 为空但 href 非空，查找含该 href 的标签行返回。
        if let snippet = textSnippet?.trimmingCharacters(in: .whitespacesAndNewlines), !snippet.isEmpty {
            let cleanSnippet = String(snippet.prefix(24))
            let fallbackMatch = nsHTML.range(of: cleanSnippet, options: [], range: fullSearchRange)
            if fallbackMatch.location != NSNotFound {
                return nsHTML.lineRange(for: fallbackMatch)
            }
        }

        if let href = cleanHref {
            let escapedHref = NSRegularExpression.escapedPattern(for: href)
            let hrefPattern = "\\bhref\\s*=\\s*[\"']\(escapedHref)[\"']"
            if let hrefRegex = try? NSRegularExpression(pattern: hrefPattern, options: .caseInsensitive) {
                let matches = hrefRegex.matches(in: html, range: bodySearchRange).isEmpty
                    ? hrefRegex.matches(in: html, range: fullSearchRange)
                    : hrefRegex.matches(in: html, range: bodySearchRange)
                if let firstMatch = matches.first {
                    return nsHTML.lineRange(for: firstMatch.range)
                }
            }
        }

        return nil
    }

    /// 对选中范围所在整行（或多行）切换 HTML 注释 <!-- ... -->
    public static func toggleHTMLComment(
        in text: String,
        selectedRange: NSRange
    ) -> (newText: String, newSelection: NSRange) {
        let nsText = text as NSString
        guard nsText.length > 0 else {
            return ("<!--  -->", NSRange(location: 0, length: 9))
        }

        let safeLocation = max(0, min(selectedRange.location, nsText.length))
        let safeLength = max(0, min(selectedRange.length, nsText.length - safeLocation))
        let safeSelectedRange = NSRange(location: safeLocation, length: safeLength)

        let lineRange = nsText.lineRange(for: safeSelectedRange)
        let lineContent = nsText.substring(with: lineRange)

        // 分离行尾换行符
        var body = lineContent
        var trailingNewline = ""
        if body.hasSuffix("\r\n") {
            body.removeLast(2)
            trailingNewline = "\r\n"
        } else if body.hasSuffix("\n") {
            body.removeLast(1)
            trailingNewline = "\n"
        } else if body.hasSuffix("\r") {
            body.removeLast(1)
            trailingNewline = "\r"
        }

        // 保留前导空白 leadingWS
        let leadingWS = String(body.prefix(while: { $0 == " " || $0 == "\t" }))
        let core = String(body.dropFirst(leadingWS.count))

        let newLineContent: String
        if core.hasPrefix("<!--") && core.hasSuffix("-->") && core.count >= 7 {
            // 剥离 <!-- 和 -->（以及紧邻的一格可选空格），保持缩进不变
            var inner = String(core.dropFirst(4).dropLast(3))
            if inner.hasPrefix(" ") && inner.hasSuffix(" ") {
                inner.removeFirst()
                inner.removeLast()
            } else {
                if inner.hasPrefix(" ") { inner.removeFirst() }
                if inner.hasSuffix(" ") { inner.removeLast() }
            }
            newLineContent = leadingWS + inner + trailingNewline
        } else {
            // 包裹为 "\(leadingWS)<!-- \(core) -->"
            newLineContent = "\(leadingWS)<!-- \(core) -->\(trailingNewline)"
        }

        let newText = nsText.replacingCharacters(in: lineRange, with: newLineContent)
        let newSelection = NSRange(location: lineRange.location, length: (newLineContent as NSString).length)
        return (newText, newSelection)
    }

    /// 对选中范围覆盖的所有行执行缩进或反缩进（默认 2 空格）
    public static func indentLines(
        in text: String,
        selectedRange: NSRange,
        unindent: Bool,
        indentUnit: String = "  "
    ) -> (newText: String, newSelection: NSRange) {
        let nsText = text as NSString
        if nsText.length == 0 {
            if unindent {
                return (text, selectedRange)
            } else {
                return (indentUnit, NSRange(location: 0, length: (indentUnit as NSString).length))
            }
        }

        let safeLocation = max(0, min(selectedRange.location, nsText.length))
        let safeLength = max(0, min(selectedRange.length, nsText.length - safeLocation))
        let safeRange = NSRange(location: safeLocation, length: safeLength)

        let lineRange = nsText.lineRange(for: safeRange)
        var currentPos = lineRange.location
        let endPos = lineRange.location + lineRange.length
        var newLines: [String] = []

        while currentPos < endPos {
            var lineStart = 0
            var lineEnd = 0
            var contentsEnd = 0
            nsText.getLineStart(&lineStart, end: &lineEnd, contentsEnd: &contentsEnd, for: NSRange(location: currentPos, length: 0))

            let lineContent = nsText.substring(with: NSRange(location: lineStart, length: contentsEnd - lineStart))
            let lineTerminator = nsText.substring(with: NSRange(location: contentsEnd, length: lineEnd - contentsEnd))

            let processedLine: String
            if unindent {
                if lineContent.hasPrefix(indentUnit) {
                    processedLine = String(lineContent.dropFirst(indentUnit.count))
                } else if lineContent.hasPrefix("\t") {
                    processedLine = String(lineContent.dropFirst(1))
                } else if lineContent.hasPrefix(" ") {
                    processedLine = String(lineContent.dropFirst(1))
                } else {
                    processedLine = lineContent
                }
            } else {
                processedLine = indentUnit + lineContent
            }

            newLines.append(processedLine + lineTerminator)
            currentPos = max(currentPos + 1, lineEnd)
        }

        let replacedBlock = newLines.joined()
        let newText = nsText.replacingCharacters(in: lineRange, with: replacedBlock)
        let newSelection = NSRange(location: lineRange.location, length: (replacedBlock as NSString).length)
        return (newText, newSelection)
    }
}
