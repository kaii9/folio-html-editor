import Foundation

public struct StyleBlock: Equatable, Identifiable, Codable, Sendable {
    public let id: String
    public let index: Int
    public let openTag: String
    public var css: String

    public init(id: String, index: Int, openTag: String, css: String) {
        self.id = id
        self.index = index
        self.openTag = openTag
        self.css = css
    }
}

public struct CSSVariable: Equatable, Identifiable, Codable, Sendable {
    public let name: String     // 如 "--accent"
    public var value: String    // 如 "#0071e3"
    public var isColor: Bool
    public var id: String { name }

    public init(name: String, value: String, isColor: Bool) {
        self.name = name
        self.value = value
        self.isColor = isColor
    }
}

public enum StyleBlockManager {

    /// Extracts all `<style>` blocks from a `<head>...</head>` section string.
    public static func extractStyleBlocks(from headSection: String) -> [StyleBlock] {
        let pattern = "(?i)(<style\\b([^>]*)>)([\\s\\S]*?)<\\/style\\s*>"
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return []
        }

        var blocks: [StyleBlock] = []
        var index = 0

        let matches = regex.matches(in: headSection, range: NSRange(headSection.startIndex..., in: headSection))
        for match in matches {
            guard let openTagRange = Range(match.range(at: 1), in: headSection),
                  let attrRange = Range(match.range(at: 2), in: headSection),
                  let contentRange = Range(match.range(at: 3), in: headSection) else {
                continue
            }

            let openTag = String(headSection[openTagRange])
            let attributes = String(headSection[attrRange])
            let css = String(headSection[contentRange])

            let id = extractID(from: attributes) ?? "style-\(index)"

            blocks.append(StyleBlock(
                id: id,
                index: index,
                openTag: openTag,
                css: css
            ))

            index += 1
        }

        return blocks
    }

    /// Replaces the CSS content of the `<style>` block at `targetIndex` within `headSection`.
    public static func replaceStyleBlock(in headSection: String, at targetIndex: Int, with newCSS: String) -> String {
        let pattern = "(?i)(<style\\b[^>]*>)([\\s\\S]*?)(<\\/style\\s*>)"
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return headSection
        }

        var result = ""
        var currentIndex = headSection.startIndex
        var currentIndexInMatches = 0

        let matches = regex.matches(in: headSection, range: NSRange(headSection.startIndex..., in: headSection))
        for match in matches {
            guard let fullRange = Range(match.range, in: headSection),
                  let openTagRange = Range(match.range(at: 1), in: headSection),
                  let closeTagRange = Range(match.range(at: 3), in: headSection) else {
                continue
            }

            result.append(contentsOf: headSection[currentIndex..<fullRange.lowerBound])

            let openTag = String(headSection[openTagRange])
            let closeTag = String(headSection[closeTagRange])

            if currentIndexInMatches == targetIndex {
                result.append(openTag)
                result.append(newCSS)
                result.append(closeTag)
            } else {
                result.append(contentsOf: headSection[fullRange])
            }

            currentIndex = fullRange.upperBound
            currentIndexInMatches += 1
        }

        result.append(contentsOf: headSection[currentIndex...])
        return result
    }

    /// Replaces the CSS content of all `<style>` blocks with the corresponding strings in `newCSSList`.
    public static func replaceStyleBlocks(in headSection: String, with newCSSList: [String]) -> String {
        var currentHead = headSection
        for (index, newCSS) in newCSSList.enumerated() {
            currentHead = replaceStyleBlock(in: currentHead, at: index, with: newCSS)
        }
        return currentHead
    }

    /// Appends a new `<style>` block into `headSection` right before `</head>`.
    public static func appendStyleBlock(to headSection: String, css: String, id: String? = nil) -> String {
        let idAttr = id != nil ? " id=\"\(id!)\"" : ""
        let newStyleTag = "\n  <style\(idAttr)>\n\(css)\n  </style>\n"

        let headClosePattern = "(?i)<\\/head\\s*>"
        if let regex = try? NSRegularExpression(pattern: headClosePattern),
           let match = regex.firstMatch(in: headSection, range: NSRange(headSection.startIndex..., in: headSection)),
           let range = Range(match.range, in: headSection) {
            var updated = headSection
            updated.insert(contentsOf: newStyleTag, at: range.lowerBound)
            return updated
        }

        // If no </head> found, append to end
        return headSection + newStyleTag
    }

    private static func extractID(from attributes: String) -> String? {
        let idPattern = "(?i)\\bid=[\"']?([^\"'\\s>]+)[\"']?"
        guard let regex = try? NSRegularExpression(pattern: idPattern),
              let match = regex.firstMatch(in: attributes, range: NSRange(attributes.startIndex..., in: attributes)),
              let range = Range(match.range(at: 1), in: attributes) else {
            return nil
        }
        return String(attributes[range])
    }

    // MARK: - CSS Variables & Class Rules

    /// Determines whether a CSS value string represents a color.
    public static func isColorValue(_ str: String) -> Bool {
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("#") {
            let hex = String(trimmed.dropFirst())
            let hexDigits = CharacterSet(charactersIn: "0123456789abcdefABCDEF")
            if (hex.count == 3 || hex.count == 4 || hex.count == 6 || hex.count == 8) &&
                hex.unicodeScalars.allSatisfy({ hexDigits.contains($0) }) {
                return true
            }
        }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("rgb(") || lower.hasPrefix("rgba(") || lower.hasPrefix("hsl(") || lower.hasPrefix("hsla(") {
            return true
        }
        return false
    }

    /// Extracts all `:root` CSS variables from top-level `:root { ... }` blocks across `<style>` elements.
    /// Media queries such as `@media (prefers-color-scheme: dark)` are excluded.
    public static func extractRootVariables(from headSection: String) -> [CSSVariable] {
        let blocks = extractStyleBlocks(from: headSection)
        var result: [CSSVariable] = []
        var seen = Set<String>()

        let declPattern = "(?<![a-zA-Z0-9_-])(--[a-zA-Z0-9_-]+)\\s*:\\s*([^;}\\n]+)"
        guard let declRegex = try? NSRegularExpression(pattern: declPattern) else {
            return []
        }

        for block in blocks {
            let bodyRanges = findTopLevelRootBodyRanges(in: block.css)
            for range in bodyRanges {
                let body = String(block.css[range])
                let nsBody = body as NSString
                let matches = declRegex.matches(in: body, range: NSRange(location: 0, length: nsBody.length))
                for match in matches {
                    guard let nameRange = Range(match.range(at: 1), in: body),
                          let valRange = Range(match.range(at: 2), in: body) else {
                        continue
                    }
                    let name = String(body[nameRange])
                    let val = String(body[valRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !seen.contains(name) else { continue }
                    seen.insert(name)
                    result.append(CSSVariable(name: name, value: val, isColor: isColorValue(val)))
                }
            }
        }

        return result
    }

    /// Replaces the declaration value of `name` inside top-level `:root { ... }` blocks in `<style>` elements.
    public static func updateRootVariable(in headSection: String, name: String, newValue: String) -> String {
        let blocks = extractStyleBlocks(from: headSection)
        guard !blocks.isEmpty else { return headSection }

        let escapedName = NSRegularExpression.escapedPattern(for: name)
        let pattern = "(?<![a-zA-Z0-9_-])(\(escapedName)\\s*:\\s*)([^;}\\n]+)"
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return headSection
        }

        var currentHead = headSection

        for block in blocks {
            var css = block.css
            let bodyRanges = findTopLevelRootBodyRanges(in: css)
            guard !bodyRanges.isEmpty else { continue }

            var blockModified = false

            // Process body ranges in reverse order to preserve string indices
            for bodyRange in bodyRanges.reversed() {
                let nsRange = NSRange(bodyRange, in: css)
                let matches = regex.matches(in: css, range: nsRange)
                guard !matches.isEmpty else { continue }

                // Process matches in reverse order
                for match in matches.reversed() {
                    guard let valRange = Range(match.range(at: 2), in: css) else { continue }
                    css.replaceSubrange(valRange, with: newValue)
                    blockModified = true
                }
            }

            if blockModified {
                currentHead = replaceStyleBlock(in: currentHead, at: block.index, with: css)
            }
        }

        return currentHead
    }

    /// Inserts or updates a class rule in the last `<style>` block of `<head>`.
    public static func upsertClassRule(in headSection: String, className: String, declarations: [String: String]) -> String {
        var cleanClass = className.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanClass.hasPrefix(".") {
            cleanClass.removeFirst()
        }
        guard !cleanClass.isEmpty, !declarations.isEmpty else {
            return headSection
        }

        let blocks = extractStyleBlocks(from: headSection)
        if blocks.isEmpty {
            var declLines: [String] = []
            for key in declarations.keys.sorted() {
                guard let val = declarations[key] else { continue }
                declLines.append("  \(key): \(val);")
            }
            let ruleCSS = ".\(cleanClass) {\n" + declLines.joined(separator: "\n") + "\n}\n"
            return appendStyleBlock(to: headSection, css: ruleCSS)
        }

        guard let lastBlock = blocks.last else { return headSection }
        var lastCSS = lastBlock.css

        let escapedClass = NSRegularExpression.escapedPattern(for: cleanClass)
        let classRulePattern = "(?<![a-zA-Z0-9_-])\\.\(escapedClass)(?![a-zA-Z0-9_-])\\s*\\{([^}]*)\\}"
        guard let classRegex = try? NSRegularExpression(pattern: classRulePattern) else {
            return headSection
        }

        let nsLastCSS = lastCSS as NSString
        let matches = classRegex.matches(in: lastCSS, range: NSRange(location: 0, length: nsLastCSS.length))

        if let match = matches.first,
           let bodyRange = Range(match.range(at: 1), in: lastCSS) {
            var updatedBody = String(lastCSS[bodyRange])
            for key in declarations.keys.sorted() {
                guard let val = declarations[key] else { continue }
                let escapedProp = NSRegularExpression.escapedPattern(for: key)
                let propPattern = "(?<![a-zA-Z0-9_-])(\(escapedProp)\\s*:\\s*)([^;}\\n]+)"
                guard let propRegex = try? NSRegularExpression(pattern: propPattern) else { continue }
                let nsBody = updatedBody as NSString
                let propMatches = propRegex.matches(in: updatedBody, range: NSRange(location: 0, length: nsBody.length))
                if let firstProp = propMatches.first,
                   let valRange = Range(firstProp.range(at: 2), in: updatedBody) {
                    updatedBody.replaceSubrange(valRange, with: val)
                } else {
                    let trimmed = updatedBody.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty && !trimmed.hasSuffix(";") {
                        updatedBody.append(";")
                    }
                    if !updatedBody.hasSuffix("\n") {
                        updatedBody.append("\n")
                    }
                    updatedBody.append("  \(key): \(val);\n")
                }
            }
            lastCSS.replaceSubrange(bodyRange, with: updatedBody)
            return replaceStyleBlock(in: headSection, at: lastBlock.index, with: lastCSS)
        } else {
            var declLines: [String] = []
            for key in declarations.keys.sorted() {
                guard let val = declarations[key] else { continue }
                declLines.append("  \(key): \(val);")
            }
            let ruleCSS = ".\(cleanClass) {\n" + declLines.joined(separator: "\n") + "\n}\n"
            if !lastCSS.isEmpty && !lastCSS.hasSuffix("\n") {
                lastCSS.append("\n")
            }
            if !lastCSS.hasSuffix("\n\n") && !lastCSS.isEmpty {
                lastCSS.append("\n")
            }
            lastCSS.append(ruleCSS)
            return replaceStyleBlock(in: headSection, at: lastBlock.index, with: lastCSS)
        }
    }

    // MARK: - Helpers

    /// Finds the range of the body (inside `{` and `}`) of all top-level `:root` rules in CSS.
    private static func findTopLevelRootBodyRanges(in css: String) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        var index = css.startIndex
        var depth = 0
        var inComment = false
        var selectorBuffer = ""

        while index < css.endIndex {
            let remainder = css[index...]

            if inComment {
                if remainder.hasPrefix("*/") {
                    inComment = false
                    index = css.index(index, offsetBy: 2)
                } else {
                    index = css.index(after: index)
                }
                continue
            } else if remainder.hasPrefix("/*") {
                inComment = true
                index = css.index(index, offsetBy: 2)
                continue
            }

            if remainder.first == "\"" || remainder.first == "'" {
                let quote = remainder.first!
                index = css.index(after: index)
                while index < css.endIndex {
                    if css[index] == "\\" {
                        index = css.index(after: index)
                        if index < css.endIndex {
                            index = css.index(after: index)
                        }
                    } else if css[index] == quote {
                        index = css.index(after: index)
                        break
                    } else {
                        index = css.index(after: index)
                    }
                }
                continue
            }

            let char = css[index]

            if char == "{" {
                if depth == 0 {
                    let trimmedSel = selectorBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
                    let rootPattern = "(?<![a-zA-Z0-9_-]):root(?![a-zA-Z0-9_-])"
                    let isRoot = (try? NSRegularExpression(pattern: rootPattern))?
                        .firstMatch(in: trimmedSel, range: NSRange(location: 0, length: (trimmedSel as NSString).length)) != nil

                    let bodyStart = css.index(after: index)
                    var innerDepth = 1
                    var scanIdx = bodyStart
                    var innerComment = false

                    while scanIdx < css.endIndex && innerDepth > 0 {
                        let sub = css[scanIdx...]
                        if innerComment {
                            if sub.hasPrefix("*/") {
                                innerComment = false
                                scanIdx = css.index(scanIdx, offsetBy: 2)
                            } else {
                                scanIdx = css.index(after: scanIdx)
                            }
                            continue
                        } else if sub.hasPrefix("/*") {
                            innerComment = true
                            scanIdx = css.index(scanIdx, offsetBy: 2)
                            continue
                        }

                        if sub.first == "\"" || sub.first == "'" {
                            let q = sub.first!
                            scanIdx = css.index(after: scanIdx)
                            while scanIdx < css.endIndex {
                                if css[scanIdx] == "\\" {
                                    scanIdx = css.index(after: scanIdx)
                                    if scanIdx < css.endIndex {
                                        scanIdx = css.index(after: scanIdx)
                                    }
                                } else if css[scanIdx] == q {
                                    scanIdx = css.index(after: scanIdx)
                                    break
                                } else {
                                    scanIdx = css.index(after: scanIdx)
                                }
                            }
                            continue
                        }

                        if sub.first == "{" {
                            innerDepth += 1
                            scanIdx = css.index(after: scanIdx)
                        } else if sub.first == "}" {
                            innerDepth -= 1
                            if innerDepth == 0 {
                                if isRoot {
                                    ranges.append(bodyStart..<scanIdx)
                                }
                                index = scanIdx
                                break
                            }
                            scanIdx = css.index(after: scanIdx)
                        } else {
                            scanIdx = css.index(after: scanIdx)
                        }
                    }

                    selectorBuffer = ""
                    depth = 0
                    if index < css.endIndex {
                        index = css.index(after: index)
                    }
                    continue
                } else {
                    depth += 1
                }
            } else if char == "}" {
                depth = max(0, depth - 1)
                selectorBuffer = ""
            } else if char == ";" && depth == 0 {
                selectorBuffer = ""
            } else if depth == 0 {
                selectorBuffer.append(char)
            }

            index = css.index(after: index)
        }

        return ranges
    }
}
