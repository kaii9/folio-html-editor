import Foundation

public enum SourceLocator {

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
