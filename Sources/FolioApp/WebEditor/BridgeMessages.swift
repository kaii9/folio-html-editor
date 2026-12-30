import Foundation
import FolioCore

public struct OutlineChangedItem: Codable, Equatable, Sendable {
    public let id: String
    public let level: Int
    public let text: String

    public init(id: String, level: Int, text: String) {
        self.id = id
        self.level = level
        self.text = text
    }
}

public enum BridgeMessage {
    case ready
    case initialStats(wordCount: Int)
    case contentChanged(bodyHTML: String, wordCount: Int, isCheckpoint: Bool)
    case selectionChanged(formats: [String], inTable: Bool, breadcrumb: [String], activeBreadcrumbIndex: Int?, linkHref: String?)
    case outlineChanged(items: [OutlineChangedItem])
    case elementSelected(tag: String, elementId: String?, classes: [String], inlineStyle: [String: String], breadcrumb: [String], activeBreadcrumbIndex: Int?, textSnippet: String?)
    case requestImagePaste(mimeType: String, base64Data: String, suggestedName: String)
    case requestSmartPaste(plainText: String)
    case linkClicked(href: String, isExternal: Bool)
    case activeHeadingChanged(id: String)
    case readHighlight(action: String, text: String, contextBefore: String, contextAfter: String, color: String, note: String?, index: Int?)
    case requestImageReplace
    case exportElementPNG(x: Double, y: Double, width: Double, height: Double)
    case inspectSource(tag: String, elementId: String?, classes: [String], href: String?, inlineStyle: [String: String], textSnippet: String?, outerHTMLSnippet: String?)
    case readingProgress(scrollY: Double, progress: Double)
    case requestEditAtPoint(scrollY: Double, clientX: Double, clientY: Double)
    case downloadImage(src: String, suggestedName: String)
    case openImageExternal(src: String)
    case unknown(type: String)

    public static func parse(from jsonObject: Any) -> BridgeMessage? {
        guard let dict = jsonObject as? [String: Any],
              let type = dict["type"] as? String else {
            return nil
        }

        switch type {
        case "ready":
            return .ready

        case "initialStats":
            let wordCount = dict["wordCount"] as? Int ?? 0
            return .initialStats(wordCount: wordCount)

        case "contentChanged":
            let body = dict["bodyHTML"] as? String ?? ""
            let wordCount = dict["wordCount"] as? Int ?? 0
            let isCheckpoint = dict["isCheckpoint"] as? Bool ?? false
            return .contentChanged(bodyHTML: body, wordCount: wordCount, isCheckpoint: isCheckpoint)

        case "selectionChanged":
            let formats = dict["formats"] as? [String] ?? []
            let inTable = dict["inTable"] as? Bool ?? false
            let breadcrumb = dict["breadcrumb"] as? [String] ?? []
            let activeBreadcrumbIndex = (dict["activeBreadcrumbIndex"] as? NSNumber)?.intValue ?? (dict["activeBreadcrumbIndex"] as? Int)
            let linkHref = dict["linkHref"] as? String
            return .selectionChanged(formats: formats, inTable: inTable, breadcrumb: breadcrumb, activeBreadcrumbIndex: activeBreadcrumbIndex, linkHref: linkHref)

        case "outlineChanged":
            var items: [OutlineChangedItem] = []
            if let rawItems = dict["items"] as? [[String: Any]] {
                for item in rawItems {
                    let id = item["id"] as? String ?? ""
                    let level = item["level"] as? Int ?? 1
                    let text = item["text"] as? String ?? ""
                    items.append(OutlineChangedItem(id: id, level: level, text: text))
                }
            }
            return .outlineChanged(items: items)

        case "elementSelected":
            let tag = dict["tag"] as? String ?? "p"
            let elementId = dict["elementId"] as? String
            let classes = dict["classes"] as? [String] ?? []
            let style = dict["inlineStyle"] as? [String: String] ?? [:]
            let breadcrumb = dict["breadcrumb"] as? [String] ?? []
            let activeBreadcrumbIndex = (dict["activeBreadcrumbIndex"] as? NSNumber)?.intValue ?? (dict["activeBreadcrumbIndex"] as? Int)
            let textSnippet = dict["textSnippet"] as? String
            return .elementSelected(tag: tag, elementId: elementId, classes: classes, inlineStyle: style, breadcrumb: breadcrumb, activeBreadcrumbIndex: activeBreadcrumbIndex, textSnippet: textSnippet)

        case "requestImagePaste":
            let mime = dict["mimeType"] as? String ?? "image/png"
            let base64 = dict["base64Data"] as? String ?? ""
            let name = dict["suggestedName"] as? String ?? "image.png"
            return .requestImagePaste(mimeType: mime, base64Data: base64, suggestedName: name)

        case "requestSmartPaste":
            let plainText = dict["plainText"] as? String ?? ""
            return .requestSmartPaste(plainText: plainText)

        case "linkClicked":
            let href = dict["href"] as? String ?? ""
            let isExternal = dict["isExternal"] as? Bool ?? false
            return .linkClicked(href: href, isExternal: isExternal)

        case "activeHeadingChanged":
            let id = dict["id"] as? String ?? ""
            return .activeHeadingChanged(id: id)

        case "readHighlight":
            let action = dict["action"] as? String ?? "add"
            let text = dict["text"] as? String ?? ""
            let contextBefore = dict["contextBefore"] as? String ?? ""
            let contextAfter = dict["contextAfter"] as? String ?? ""
            let color = dict["color"] as? String ?? "rgba(250, 204, 21, 0.35)"
            let note = dict["note"] as? String
            let index = (dict["index"] as? NSNumber)?.intValue ?? (dict["index"] as? Int)
            return .readHighlight(action: action, text: text, contextBefore: contextBefore, contextAfter: contextAfter, color: color, note: note, index: index)

        case "requestImageReplace":
            return .requestImageReplace

        case "exportElementPNG":
            let x = (dict["x"] as? NSNumber)?.doubleValue ?? (dict["x"] as? Double ?? 0)
            let y = (dict["y"] as? NSNumber)?.doubleValue ?? (dict["y"] as? Double ?? 0)
            let width = (dict["width"] as? NSNumber)?.doubleValue ?? (dict["width"] as? Double ?? 0)
            let height = (dict["height"] as? NSNumber)?.doubleValue ?? (dict["height"] as? Double ?? 0)
            return .exportElementPNG(x: x, y: y, width: width, height: height)

        case "inspectSource":
            let tag = dict["tag"] as? String ?? "p"
            let elementId = dict["elementId"] as? String
            let classes = dict["classes"] as? [String] ?? []
            let href = dict["href"] as? String
            let style = dict["inlineStyle"] as? [String: String] ?? [:]
            let textSnippet = dict["textSnippet"] as? String
            let outerHTMLSnippet = dict["outerHTMLSnippet"] as? String
            return .inspectSource(tag: tag, elementId: elementId, classes: classes, href: href, inlineStyle: style, textSnippet: textSnippet, outerHTMLSnippet: outerHTMLSnippet)

        case "readingProgress":
            let scrollY = (dict["scrollY"] as? NSNumber)?.doubleValue ?? (dict["scrollY"] as? Double ?? 0)
            let progress = (dict["progress"] as? NSNumber)?.doubleValue ?? (dict["progress"] as? Double ?? 0)
            return .readingProgress(scrollY: scrollY, progress: progress)

        case "requestEditAtPoint":
            let scrollY = (dict["scrollY"] as? NSNumber)?.doubleValue ?? (dict["scrollY"] as? Double ?? 0)
            let clientX = (dict["clientX"] as? NSNumber)?.doubleValue ?? (dict["clientX"] as? Double ?? 0)
            let clientY = (dict["clientY"] as? NSNumber)?.doubleValue ?? (dict["clientY"] as? Double ?? 0)
            return .requestEditAtPoint(scrollY: scrollY, clientX: clientX, clientY: clientY)

        case "downloadImage":
            let src = dict["src"] as? String ?? ""
            let suggestedName = dict["suggestedName"] as? String ?? ""
            return .downloadImage(src: src, suggestedName: suggestedName)

        case "openImageExternal":
            let src = dict["src"] as? String ?? ""
            return .openImageExternal(src: src)

        default:
            return .unknown(type: type)
        }
    }
}
