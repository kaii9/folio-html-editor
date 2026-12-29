import Foundation

public enum MarkdownToHTMLConverter {
    /// 判断纯文本是否具有明显的 Markdown 结构（且本身不是以 HTML 标签开头）
    public static func looksLikeMarkdown(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return false
        }

        // 若以 `<` 开头且包含 `>`（像原始 HTML），不作为 Markdown 处理
        if trimmed.hasPrefix("<") && trimmed.contains(">") {
            return false
        }

        // 围栏代码块
        if trimmed.contains("```") {
            return true
        }

        let lines = trimmed.components(separatedBy: .newlines)
        for line in lines {
            let lineTrimmed = line.trimmingCharacters(in: .whitespaces)
            if lineTrimmed.isEmpty { continue }

            // ATX 标题 (#{1,6} )
            if let match = lineTrimmed.range(of: #"^#{1,6}\s"#, options: .regularExpression) {
                if !match.isEmpty { return true }
            }

            // 列表 ([-*+] ) 或 (\d+\. )
            if let match = lineTrimmed.range(of: #"^([*+-]|\d+\.)\s"#, options: .regularExpression) {
                if !match.isEmpty { return true }
            }

            // 引用 (> )
            if lineTrimmed.hasPrefix("> ") || lineTrimmed == ">" {
                return true
            }
        }

        // 行内语法：**bold**、`code`、[label](url)
        if trimmed.range(of: #"\*\*[^*\n]+\*\*"#, options: .regularExpression) != nil {
            return true
        }
        if trimmed.range(of: #"`[^`\n]+`"#, options: .regularExpression) != nil {
            return true
        }
        if trimmed.range(of: #"\[[^\]\n]+\]\([^)\n]+\)"#, options: .regularExpression) != nil {
            return true
        }

        return false
    }

    /// 将 Markdown 转换为干净语义 HTML（支持标题、围栏代码块、引用、无序/有序/待办列表、分割线、段落及行内粗体/斜体/删除线/代码/安全链接）
    public static func convert(_ markdown: String) -> String {
        let normalized = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        let lines = normalized.components(separatedBy: "\n")
        var resultBlocks: [String] = []

        var i = 0
        while i < lines.count {
            let rawLine = lines[i]
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                i += 1
                continue
            }

            // 1. 围栏代码块
            if trimmed.hasPrefix("```") {
                var codeLines: [String] = []
                i += 1
                while i < lines.count {
                    let cLine = lines[i]
                    if cLine.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                        i += 1
                        break
                    }
                    codeLines.append(cLine)
                    i += 1
                }
                let codeContent = escapeHTML(codeLines.joined(separator: "\n"))
                resultBlocks.append("<pre><code>\(codeContent)</code></pre>")
                continue
            }

            // 2. ATX 标题 (#..######)
            if let headingMatch = matchHeading(trimmed) {
                let (level, text) = headingMatch
                let inlineHTML = parseInline(text)
                resultBlocks.append("<h\(level)>\(inlineHTML)</h\(level)>")
                i += 1
                continue
            }

            // 3. 分割线 (--- / *** / ___)
            if isHorizontalRule(trimmed) {
                resultBlocks.append("<hr>")
                i += 1
                continue
            }

            // 4. 引用块 (连续 > 行)
            if isBlockquoteLine(trimmed) {
                var quoteLines: [String] = []
                while i < lines.count {
                    let qTrimmed = lines[i].trimmingCharacters(in: .whitespaces)
                    if isBlockquoteLine(qTrimmed) {
                        if qTrimmed.hasPrefix("> ") {
                            quoteLines.append(String(qTrimmed.dropFirst(2)))
                        } else if qTrimmed.hasPrefix(">") {
                            quoteLines.append(String(qTrimmed.dropFirst(1)).trimmingCharacters(in: .whitespaces))
                        }
                        i += 1
                    } else {
                        break
                    }
                }
                let quoteText = quoteLines.joined(separator: "\n")
                let inlineHTML = parseInline(quoteText)
                resultBlocks.append("<blockquote><p>\(inlineHTML)</p></blockquote>")
                continue
            }

            // 5. 待办列表 (- [ ] / - [x] / - [X])
            if isTaskListItem(trimmed) {
                var taskItemsHTML: [String] = []
                while i < lines.count {
                    let tTrimmed = lines[i].trimmingCharacters(in: .whitespaces)
                    guard let (checked, content) = parseTaskListItem(tTrimmed) else {
                        break
                    }
                    let checkAttr = checked ? " checked" : ""
                    let inlineHTML = parseInline(content)
                    taskItemsHTML.append("<li><input type=\"checkbox\"\(checkAttr)> \(inlineHTML)</li>")
                    i += 1
                }
                resultBlocks.append("<ul class=\"task-list\">\(taskItemsHTML.joined())</ul>")
                continue
            }

            // 6. 无序列表 (- / * / +)
            if isUnorderedListItem(trimmed) {
                var listItemsHTML: [String] = []
                while i < lines.count {
                    let uTrimmed = lines[i].trimmingCharacters(in: .whitespaces)
                    if isTaskListItem(uTrimmed) {
                        break
                    }
                    guard let content = parseUnorderedListItem(uTrimmed) else {
                        break
                    }
                    let inlineHTML = parseInline(content)
                    listItemsHTML.append("<li>\(inlineHTML)</li>")
                    i += 1
                }
                resultBlocks.append("<ul>\(listItemsHTML.joined())</ul>")
                continue
            }

            // 7. 有序列表 (1. )
            if isOrderedListItem(trimmed) {
                var listItemsHTML: [String] = []
                while i < lines.count {
                    let oTrimmed = lines[i].trimmingCharacters(in: .whitespaces)
                    guard let content = parseOrderedListItem(oTrimmed) else {
                        break
                    }
                    let inlineHTML = parseInline(content)
                    listItemsHTML.append("<li>\(inlineHTML)</li>")
                    i += 1
                }
                resultBlocks.append("<ol>\(listItemsHTML.joined())</ol>")
                continue
            }

            // 8. 普通段落 (连续非空普通行)
            var paragraphLines: [String] = []
            while i < lines.count {
                let pLine = lines[i]
                let pTrimmed = pLine.trimmingCharacters(in: .whitespaces)
                if pTrimmed.isEmpty ||
                    pTrimmed.hasPrefix("```") ||
                    matchHeading(pTrimmed) != nil ||
                    isHorizontalRule(pTrimmed) ||
                    isBlockquoteLine(pTrimmed) ||
                    isTaskListItem(pTrimmed) ||
                    isUnorderedListItem(pTrimmed) ||
                    isOrderedListItem(pTrimmed) {
                    break
                }
                paragraphLines.append(pLine)
                i += 1
            }
            if !paragraphLines.isEmpty {
                let pContent = paragraphLines.joined(separator: "\n")
                let inlineHTML = parseInline(pContent)
                resultBlocks.append("<p>\(inlineHTML)</p>")
            }
        }

        return resultBlocks.joined(separator: "\n")
    }

    // MARK: - 行内解析

    public static func parseInline(_ text: String) -> String {
        // 1. 先进行基础 HTML 转义
        var escaped = escapeHTML(text)

        // 2. 保护行内 `code`，避免内部被后续规则误匹配
        var codeSnippets: [String] = []
        let codePattern = #"`([^`\n]+)`"#
        if let regex = try? NSRegularExpression(pattern: codePattern) {
            let matches = regex.matches(in: escaped, range: NSRange(escaped.startIndex..., in: escaped))
            for match in matches.reversed() {
                guard let codeRange = Range(match.range(at: 1), in: escaped),
                      let fullRange = Range(match.range(at: 0), in: escaped) else { continue }
                let codeContent = String(escaped[codeRange])
                let placeholder = "\u{1B}CODE_\(codeSnippets.count)\u{1B}"
                codeSnippets.append(codeContent)
                escaped.replaceSubrange(fullRange, with: placeholder)
            }
        }

        // 3. 安全链接解析: [label](url)
        let linkPattern = #"\[([^\]\n]+)\]\(([^)\n]+)\)"#
        if let linkRegex = try? NSRegularExpression(pattern: linkPattern) {
            let matches = linkRegex.matches(in: escaped, range: NSRange(escaped.startIndex..., in: escaped))
            for match in matches.reversed() {
                guard let labelRange = Range(match.range(at: 1), in: escaped),
                      let urlRange = Range(match.range(at: 2), in: escaped),
                      let fullRange = Range(match.range(at: 0), in: escaped) else { continue }

                let label = String(escaped[labelRange])
                let rawUrl = String(escaped[urlRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                let lowerUrl = rawUrl.lowercased()

                let replacement: String
                if lowerUrl.hasPrefix("javascript:") || lowerUrl.hasPrefix("data:") {
                    replacement = label
                } else {
                    replacement = "<a href=\"\(rawUrl)\">\(label)</a>"
                }
                escaped.replaceSubrange(fullRange, with: replacement)
            }
        }

        // 4. 粗体: **bold**
        let boldPattern = #"\*\*([^*\n]+)\*\*"#
        if let boldRegex = try? NSRegularExpression(pattern: boldPattern) {
            escaped = boldRegex.stringByReplacingMatches(
                in: escaped,
                range: NSRange(escaped.startIndex..., in: escaped),
                withTemplate: "<strong>$1</strong>"
            )
        }

        // 5. 删除线: ~~del~~
        let delPattern = #"~~([^~\n]+)~~"#
        if let delRegex = try? NSRegularExpression(pattern: delPattern) {
            escaped = delRegex.stringByReplacingMatches(
                in: escaped,
                range: NSRange(escaped.startIndex..., in: escaped),
                withTemplate: "<del>$1</del>"
            )
        }

        // 6. 斜体: *italic*
        let italicPattern = #"\*([^*\n]+)\*"#
        if let italicRegex = try? NSRegularExpression(pattern: italicPattern) {
            escaped = italicRegex.stringByReplacingMatches(
                in: escaped,
                range: NSRange(escaped.startIndex..., in: escaped),
                withTemplate: "<em>$1</em>"
            )
        }

        // 7. 还原行内代码
        for (index, code) in codeSnippets.enumerated() {
            let placeholder = "\u{1B}CODE_\(index)\u{1B}"
            escaped = escaped.replacingOccurrences(of: placeholder, with: "<code>\(code)</code>")
        }

        return escaped
    }

    // MARK: - 辅助判断与转换

    private static func escapeHTML(_ text: String) -> String {
        return text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private static func matchHeading(_ line: String) -> (level: Int, text: String)? {
        guard let regex = try? NSRegularExpression(pattern: #"^(#{1,6})\s+(.*)$"#),
              let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let hashesRange = Range(match.range(at: 1), in: line),
              let textRange = Range(match.range(at: 2), in: line) else {
            return nil
        }
        let level = line[hashesRange].count
        let text = String(line[textRange]).trimmingCharacters(in: .whitespaces)
        return (level, text)
    }

    private static func isHorizontalRule(_ line: String) -> Bool {
        let trimmed = line.replacingOccurrences(of: " ", with: "")
        if trimmed.count < 3 { return false }
        let first = trimmed.first
        if first != "-" && first != "*" && first != "_" { return false }
        return trimmed.allSatisfy { $0 == first }
    }

    private static func isBlockquoteLine(_ line: String) -> Bool {
        return line.hasPrefix("> ") || line == ">"
    }

    private static func isTaskListItem(_ line: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: #"^[-*+]\s+\[([ xX])\]\s*(.*)$"#) else {
            return false
        }
        return regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil
    }

    private static func parseTaskListItem(_ line: String) -> (checked: Bool, content: String)? {
        guard let regex = try? NSRegularExpression(pattern: #"^[-*+]\s+\[([ xX])\]\s*(.*)$"#),
              let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let checkRange = Range(match.range(at: 1), in: line),
              let contentRange = Range(match.range(at: 2), in: line) else {
            return nil
        }
        let mark = String(line[checkRange]).lowercased()
        let checked = (mark == "x")
        let content = String(line[contentRange]).trimmingCharacters(in: .whitespaces)
        return (checked, content)
    }

    private static func isUnorderedListItem(_ line: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: #"^[-*+]\s+(.*)$"#) else {
            return false
        }
        return regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil
    }

    private static func parseUnorderedListItem(_ line: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"^[-*+]\s+(.*)$"#),
              let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let contentRange = Range(match.range(at: 1), in: line) else {
            return nil
        }
        return String(line[contentRange]).trimmingCharacters(in: .whitespaces)
    }

    private static func isOrderedListItem(_ line: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: #"^\d+\.\s+(.*)$"#) else {
            return false
        }
        return regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil
    }

    private static func parseOrderedListItem(_ line: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"^\d+\.\s+(.*)$"#),
              let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let contentRange = Range(match.range(at: 1), in: line) else {
            return nil
        }
        return String(line[contentRange]).trimmingCharacters(in: .whitespaces)
    }
}
