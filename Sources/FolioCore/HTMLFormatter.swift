import Foundation

public enum HTMLFormatter {

    private static let voidTags: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input",
        "link", "meta", "param", "source", "track", "wbr", "!doctype"
    ]

    private static let blockTags: Set<String> = [
        "html", "head", "body", "div", "p", "h1", "h2", "h3", "h4", "h5", "h6",
        "ul", "ol", "li", "table", "thead", "tbody", "tfoot", "tr", "th", "td",
        "blockquote", "section", "article", "header", "footer", "nav", "aside",
        "main", "figure", "figcaption", "details", "summary", "form", "fieldset",
        "hr", "title", "link", "meta", "!doctype"
    ]

    /// Formats an HTML string with clean indentation without altering whitespace inside
    /// `<pre>`, `<code>`, `<style>`, `<script>`, `<textarea>`, or comments.
    public static func format(_ html: String, indentString: String = "  ") -> String {
        var workingHTML = html
        var protectedList: [(token: String, original: String)] = []
        var protIndex = 0

        // 1. Protect <pre> blocks (and any nested <code> within <pre>)
        protectPattern("(?i)<pre\\b[^>]*>[\\s\\S]*?<\\/pre\\s*>", in: &workingHTML, list: &protectedList, counter: &protIndex)

        // 2. Protect <style> blocks
        protectPattern("(?i)<style\\b[^>]*>[\\s\\S]*?<\\/style\\s*>", in: &workingHTML, list: &protectedList, counter: &protIndex)

        // 3. Protect <script> blocks
        protectPattern("(?i)<script\\b[^>]*>[\\s\\S]*?<\\/script\\s*>", in: &workingHTML, list: &protectedList, counter: &protIndex)

        // 4. Protect <textarea> blocks
        protectPattern("(?i)<textarea\\b[^>]*>[\\s\\S]*?<\\/textarea\\s*>", in: &workingHTML, list: &protectedList, counter: &protIndex)

        // 5. Protect standalone <code> blocks
        protectPattern("(?i)<code\\b[^>]*>[\\s\\S]*?<\\/code\\s*>", in: &workingHTML, list: &protectedList, counter: &protIndex)

        // 6. Protect HTML comments
        protectPattern("<!--[\\s\\S]*?-->", in: &workingHTML, list: &protectedList, counter: &protIndex)

        // 2. Collapse simple single-line elements like <h1...>title</h1> or <p...>short text</p>
        // so they don't get awkwardly split onto 3 lines
        let inlineSimplePattern = "(?i)<(h[1-6]|p|title|summary|li|th|td|a|span|strong|em|b|i|u|mark)\\b([^>]*)>([^<\\r\\n]+)<\\/\\1>"
        if let simpleRegex = try? NSRegularExpression(pattern: inlineSimplePattern) {
            let matches = simpleRegex.matches(in: workingHTML, range: NSRange(workingHTML.startIndex..., in: workingHTML))
            for match in matches.reversed() {
                guard let r = Range(match.range, in: workingHTML) else { continue }
                let token = "___FOLIO_INLINE_\(protIndex)___"
                protIndex += 1
                protectedList.append((token: token, original: String(workingHTML[r])))
                workingHTML.replaceSubrange(r, with: token)
            }
        }

        // 3. Tokenize by tags and text
        let tokenPattern = "(<[^>]+>|___FOLIO_[A-Z0-9_]+___)"
        guard let tokenRegex = try? NSRegularExpression(pattern: tokenPattern) else {
            return restoreProtected(workingHTML, list: protectedList)
        }

        var lines: [String] = []
        var indentLevel = 0
        var lastIndex = workingHTML.startIndex

        let matches = tokenRegex.matches(in: workingHTML, range: NSRange(workingHTML.startIndex..., in: workingHTML))
        for match in matches {
            guard let matchRange = Range(match.range, in: workingHTML) else { continue }

            // Text between previous token and current token
            let between = String(workingHTML[lastIndex..<matchRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !between.isEmpty {
                lines.append(String(repeating: indentString, count: indentLevel) + between)
            }

            let token = String(workingHTML[matchRange])
            lastIndex = matchRange.upperBound

            if token.starts(with: "___FOLIO_") {
                // Atomic protected token
                lines.append(String(repeating: indentString, count: indentLevel) + token)
                continue
            }

            // Inspect HTML tag
            let (tagName, isClosing, isSelfClosing) = parseTag(token)

            if isClosing {
                if blockTags.contains(tagName) {
                    indentLevel = max(0, indentLevel - 1)
                }
                lines.append(String(repeating: indentString, count: indentLevel) + token)
            } else if isSelfClosing || voidTags.contains(tagName) {
                lines.append(String(repeating: indentString, count: indentLevel) + token)
            } else {
                // Opening tag
                lines.append(String(repeating: indentString, count: indentLevel) + token)
                if blockTags.contains(tagName) {
                    indentLevel += 1
                }
            }
        }

        // Trailing text after last token
        let trailingText = String(workingHTML[lastIndex...]).trimmingCharacters(in: .whitespacesAndNewlines)
        if !trailingText.isEmpty {
            lines.append(String(repeating: indentString, count: indentLevel) + trailingText)
        }

        let formatted = lines.joined(separator: "\n")

        // 4. Restore protected blocks in reverse order
        return restoreProtected(formatted, list: protectedList)
    }

    // MARK: - Helpers

    private static func protectPattern(_ pattern: String, in text: inout String, list: inout [(token: String, original: String)], counter: inout Int) {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        for match in matches.reversed() {
            guard let r = Range(match.range, in: text) else { continue }
            let token = "___FOLIO_PROT_\(counter)___"
            counter += 1
            list.append((token: token, original: String(text[r])))
            text.replaceSubrange(r, with: token)
        }
    }

    private static func restoreProtected(_ text: String, list: [(token: String, original: String)]) -> String {
        var restored = text
        for item in list.reversed() {
            restored = restored.replacingOccurrences(of: item.token, with: item.original)
        }
        return restored
    }

    private static func parseTag(_ tag: String) -> (name: String, isClosing: Bool, isSelfClosing: Bool) {
        var trimmed = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("<") && trimmed.hasSuffix(">") else {
            return ("", false, false)
        }

        trimmed.removeFirst()
        trimmed.removeLast()
        trimmed = trimmed.trimmingCharacters(in: .whitespacesAndNewlines)

        let isSelfClosing = trimmed.hasSuffix("/")
        if isSelfClosing {
            trimmed.removeLast()
            trimmed = trimmed.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let isClosing = trimmed.hasPrefix("/")
        if isClosing {
            trimmed.removeFirst()
            trimmed = trimmed.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // Extract tag name (first word)
        let name = trimmed.split(separator: " ").first?.lowercased() ?? ""
        return (name, isClosing, isSelfClosing)
    }
}
