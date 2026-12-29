import Foundation

public struct OutlineItem: Equatable, Identifiable, Codable, Sendable {
    public let id: String
    public let level: Int
    public let title: String
    public let index: Int
    public let rawTag: String

    public init(id: String, level: Int, title: String, index: Int, rawTag: String = "") {
        self.id = id
        self.level = level
        self.title = title
        self.index = index
        self.rawTag = rawTag
    }
}

public enum OutlineExtractor {

    /// Extracts H1-H4 headings from the given HTML string.
    public static func extract(from html: String) -> [OutlineItem] {
        let pattern = "(?i)<h([1-4])\\b([^>]*)>([\\s\\S]*?)<\\/h\\1>"
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return []
        }

        var items: [OutlineItem] = []
        var index = 0

        let matches = regex.matches(in: html, range: NSRange(html.startIndex..., in: html))
        for match in matches {
            guard let fullRange = Range(match.range, in: html),
                  let levelRange = Range(match.range(at: 1), in: html),
                  let attrRange = Range(match.range(at: 2), in: html),
                  let contentRange = Range(match.range(at: 3), in: html) else {
                continue
            }

            let levelStr = String(html[levelRange])
            let level = Int(levelStr) ?? 1
            let attributes = String(html[attrRange])
            let innerHTML = String(html[contentRange])
            let rawTag = String(html[fullRange])

            // Determine ID: check for existing id="..." attribute
            let id = extractID(from: attributes) ?? "folio-h-\(index)"
            let plainTitle = stripHTMLAndDecode(innerHTML)

            items.append(OutlineItem(
                id: id,
                level: level,
                title: plainTitle.isEmpty ? "（无标题）" : plainTitle,
                index: index,
                rawTag: rawTag
            ))

            index += 1
        }

        return items
    }

    /// Ensures that all H1-H4 elements in the HTML possess an `id` attribute.
    /// If an element lacks an `id`, injects a stable `id="folio-h-N"`.
    public static func ensureHeadingIDs(in html: String) -> (html: String, items: [OutlineItem]) {
        let pattern = "(?i)<h([1-4])(\\b[^>]*)>([\\s\\S]*?)<\\/h\\1>"
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return (html, [])
        }

        var result = ""
        var items: [OutlineItem] = []
        var currentIndex = html.startIndex
        var index = 0

        let matches = regex.matches(in: html, range: NSRange(html.startIndex..., in: html))
        for match in matches {
            guard let fullRange = Range(match.range, in: html),
                  let levelRange = Range(match.range(at: 1), in: html),
                  let attrRange = Range(match.range(at: 2), in: html),
                  let contentRange = Range(match.range(at: 3), in: html) else {
                continue
            }

            result.append(contentsOf: html[currentIndex..<fullRange.lowerBound])

            let level = Int(html[levelRange]) ?? 1
            let attributes = String(html[attrRange])
            let innerHTML = String(html[contentRange])
            let plainTitle = stripHTMLAndDecode(innerHTML)

            let headingID: String
            let updatedTag: String

            if let existingID = extractID(from: attributes) {
                headingID = existingID
                updatedTag = String(html[fullRange])
            } else {
                headingID = "folio-h-\(index)"
                // Inject id into opening tag
                updatedTag = "<h\(level)\(attributes) id=\"\(headingID)\">\(innerHTML)</h\(level)>"
            }

            result.append(updatedTag)

            items.append(OutlineItem(
                id: headingID,
                level: level,
                title: plainTitle.isEmpty ? "（无标题）" : plainTitle,
                index: index,
                rawTag: updatedTag
            ))

            currentIndex = fullRange.upperBound
            index += 1
        }

        result.append(contentsOf: html[currentIndex...])
        return (result, items)
    }

    // MARK: - Helper Methods

    private static func extractID(from attributes: String) -> String? {
        let idPattern = "(?i)\\bid=[\"']?([^\"'\\s>]+)[\"']?"
        guard let regex = try? NSRegularExpression(pattern: idPattern),
              let match = regex.firstMatch(in: attributes, range: NSRange(attributes.startIndex..., in: attributes)),
              let range = Range(match.range(at: 1), in: attributes) else {
            return nil
        }
        return String(attributes[range])
    }

    /// Strips HTML tags and unescapes basic HTML entities.
    public static func stripHTMLAndDecode(_ html: String) -> String {
        // Strip tags
        let tagPattern = "<[^>]+>"
        var text = html
        if let tagRegex = try? NSRegularExpression(pattern: tagPattern) {
            text = tagRegex.stringByReplacingMatches(
                in: text,
                range: NSRange(text.startIndex..., in: text),
                withTemplate: ""
            )
        }

        // Decode common HTML entities
        let entityMap: [(String, String)] = [
            ("&nbsp;", " "),
            ("&amp;", "&"),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&quot;", "\""),
            ("&#39;", "'"),
            ("&apos;", "'")
        ]
        for (entity, replacement) in entityMap {
            text = text.replacingOccurrences(of: entity, with: replacement)
        }

        // Normalize whitespace
        let wsPattern = "\\s+"
        if let wsRegex = try? NSRegularExpression(pattern: wsPattern) {
            text = wsRegex.stringByReplacingMatches(
                in: text,
                range: NSRange(text.startIndex..., in: text),
                withTemplate: " "
            )
        }

        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
