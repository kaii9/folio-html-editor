import Foundation

/// Represents a decomposed HTML document, separating the immutable shell from the editable body.
public struct HTMLDocumentModel: Equatable, Codable, Sendable {
    /// Whether the original document was an HTML fragment (no <html> or <body> tags).
    public var isFragment: Bool

    /// Preamble before <html...>, such as BOM, <!DOCTYPE ...>, comments and whitespace.
    public var preamble: String

    /// The opening <html ...> tag verbatim.
    public var htmlOpenTag: String

    /// Whitespace and comments between <html ...> and <head...>.
    public var betweenHtmlAndHead: String

    /// The complete <head>...</head> block, or empty if none.
    public var headSection: String

    /// Whitespace and comments between </head> and <body...>.
    public var betweenHeadAndBody: String

    /// The opening <body ...> tag verbatim.
    public var bodyOpenTag: String

    /// The inner HTML of the <body> element (or the fragment text).
    public var bodyInnerHTML: String

    /// Everything from </body> onward, including </html> and any trailing comments.
    public var trailing: String

    /// Script map storing placeholder IDs (e.g. "s0") to original <script> tag strings.
    public var scriptPlaceholders: [String: String]

    /// Original raw HTML string as loaded.
    public var rawOriginalHTML: String

    public init(
        isFragment: Bool = false,
        preamble: String = "",
        htmlOpenTag: String = "",
        betweenHtmlAndHead: String = "",
        headSection: String = "",
        betweenHeadAndBody: String = "",
        bodyOpenTag: String = "",
        bodyInnerHTML: String = "",
        trailing: String = "",
        scriptPlaceholders: [String: String] = [:],
        rawOriginalHTML: String = ""
    ) {
        self.isFragment = isFragment
        self.preamble = preamble
        self.htmlOpenTag = htmlOpenTag
        self.betweenHtmlAndHead = betweenHtmlAndHead
        self.headSection = headSection
        self.betweenHeadAndBody = betweenHeadAndBody
        self.bodyOpenTag = bodyOpenTag
        self.bodyInnerHTML = bodyInnerHTML
        self.trailing = trailing
        self.scriptPlaceholders = scriptPlaceholders
        self.rawOriginalHTML = rawOriginalHTML
    }
}
