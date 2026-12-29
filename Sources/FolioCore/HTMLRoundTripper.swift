import Foundation

public enum HTMLRoundTripper {

    // MARK: - Decomposition

    /// Decomposes an HTML string into an `HTMLDocumentModel`.
    /// Preserves exact bytes of preamble, tags, head, body tags, and trailing content.
    public static func decompose(_ html: String) -> HTMLDocumentModel {
        // Check for <body> tag
        let bodyOpenPattern = "(?i)<body(\\s[^>]*)?>"
        guard let bodyOpenRegex = try? NSRegularExpression(pattern: bodyOpenPattern),
              let bodyOpenMatch = bodyOpenRegex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let bodyOpenRange = Range(bodyOpenMatch.range, in: html) else {
            // No <body> tag found -> treat as fragment
            return HTMLDocumentModel(
                isFragment: true,
                bodyInnerHTML: html,
                rawOriginalHTML: html
            )
        }

        // Check for closing </body> tag after body open
        let searchAfterBodyOpen = html[bodyOpenRange.upperBound...]
        let bodyClosePattern = "(?i)<\\/body\\s*>"
        guard let bodyCloseRegex = try? NSRegularExpression(pattern: bodyClosePattern) else {
            return HTMLDocumentModel(isFragment: true, bodyInnerHTML: html, rawOriginalHTML: html)
        }

        let searchRange = NSRange(searchAfterBodyOpen.startIndex..., in: html)
        let bodyCloseMatches = bodyCloseRegex.matches(in: html, range: searchRange)
        guard let lastBodyCloseMatch = bodyCloseMatches.last,
              let bodyCloseRange = Range(lastBodyCloseMatch.range, in: html) else {
            // Missing </body> -> fragment
            return HTMLDocumentModel(isFragment: true, bodyInnerHTML: html, rawOriginalHTML: html)
        }

        let bodyOpenTag = String(html[bodyOpenRange])
        let bodyInnerHTML = String(html[bodyOpenRange.upperBound..<bodyCloseRange.lowerBound])
        let trailing = String(html[bodyCloseRange.lowerBound...])

        // Inspect content before <body ...>
        let beforeBody = html[..<bodyOpenRange.lowerBound]

        // Check for <html ...> tag
        let htmlOpenPattern = "(?i)<html(\\s[^>]*)?>"
        let htmlOpenRegex = try? NSRegularExpression(pattern: htmlOpenPattern)
        let htmlOpenMatch = htmlOpenRegex?.firstMatch(in: html, range: NSRange(beforeBody.startIndex..., in: html))

        let preamble: String
        let htmlOpenTag: String
        let afterHtml: Substring

        if let htmlMatch = htmlOpenMatch, let htmlRange = Range(htmlMatch.range, in: html) {
            preamble = String(html[..<htmlRange.lowerBound])
            htmlOpenTag = String(html[htmlRange])
            afterHtml = html[htmlRange.upperBound..<bodyOpenRange.lowerBound]
        } else {
            preamble = ""
            htmlOpenTag = ""
            afterHtml = beforeBody
        }

        // Check for <head ...> and </head> in afterHtml
        let headOpenPattern = "(?i)<head(\\s[^>]*)?>"
        let headClosePattern = "(?i)<\\/head\\s*>"

        var betweenHtmlAndHead = ""
        var headSection = ""
        var betweenHeadAndBody = ""

        if let headOpenRegex = try? NSRegularExpression(pattern: headOpenPattern),
           let headOpenMatch = headOpenRegex.firstMatch(in: html, range: NSRange(afterHtml.startIndex..., in: html)),
           let headOpenRange = Range(headOpenMatch.range, in: html),
           let headCloseRegex = try? NSRegularExpression(pattern: headClosePattern),
           let headCloseMatch = headCloseRegex.firstMatch(in: html, range: NSRange(headOpenRange.upperBound..<afterHtml.endIndex, in: html)),
           let headCloseRange = Range(headCloseMatch.range, in: html) {

            betweenHtmlAndHead = String(afterHtml[..<headOpenRange.lowerBound])
            headSection = String(html[headOpenRange.lowerBound..<headCloseRange.upperBound])
            betweenHeadAndBody = String(html[headCloseRange.upperBound..<bodyOpenRange.lowerBound])
        } else {
            // No explicit <head> block
            betweenHeadAndBody = String(afterHtml)
        }

        return HTMLDocumentModel(
            isFragment: false,
            preamble: preamble,
            htmlOpenTag: htmlOpenTag,
            betweenHtmlAndHead: betweenHtmlAndHead,
            headSection: headSection,
            betweenHeadAndBody: betweenHeadAndBody,
            bodyOpenTag: bodyOpenTag,
            bodyInnerHTML: bodyInnerHTML,
            trailing: trailing,
            scriptPlaceholders: [:],
            rawOriginalHTML: html
        )
    }

    // MARK: - Script Freezing & Unfreezing

    /// Scans an HTML string, replaces all `<script>` tags with inert `<template>` tags,
    /// and returns the frozen HTML alongside a mapping of placeholder ID to original script tag.
    public static func freezeScripts(in html: String, prefix: String = "s") -> (frozenHTML: String, scriptMap: [String: String]) {
        let scriptPattern = "(?i)<script\\b[^>]*>[\\s\\S]*?<\\/script\\s*>|<script\\b[^>]*\\/>"
        guard let regex = try? NSRegularExpression(pattern: scriptPattern) else {
            return (html, [:])
        }

        var result = ""
        var scriptMap: [String: String] = [:]
        var currentIndex = html.startIndex
        var counter = 0

        let matches = regex.matches(in: html, range: NSRange(html.startIndex..., in: html))
        for match in matches {
            guard let matchRange = Range(match.range, in: html) else { continue }

            // Append content before this script
            result.append(contentsOf: html[currentIndex..<matchRange.lowerBound])

            let originalScript = String(html[matchRange])
            let scriptID = "\(prefix)\(counter)"
            counter += 1
            scriptMap[scriptID] = originalScript

            let placeholder = "<template data-folio-script-id=\"\(scriptID)\"></template>"
            result.append(placeholder)

            currentIndex = matchRange.upperBound
        }

        // Append remaining content
        result.append(contentsOf: html[currentIndex...])

        return (result, scriptMap)
    }

    /// Restores `<template data-folio-script-id="...">` tags back to their original `<script>` tags.
    public static func unfreezeScripts(in html: String, scriptMap: [String: String]) -> String {
        let templatePattern = "(?i)<template\\s+[^>]*?data-folio-script-id=[\"']?([^\"'\\s>]+)[\"']?[^>]*>[\\s\\S]*?<\\/template\\s*>|<template\\s+[^>]*?data-folio-script-id=[\"']?([^\"'\\s>]+)[\"']?[^>]*\\/>"
        guard let regex = try? NSRegularExpression(pattern: templatePattern) else {
            return html
        }

        var result = ""
        var currentIndex = html.startIndex

        let matches = regex.matches(in: html, range: NSRange(html.startIndex..., in: html))
        for match in matches {
            guard let matchRange = Range(match.range, in: html) else { continue }

            result.append(contentsOf: html[currentIndex..<matchRange.lowerBound])

            // Check group 1 or group 2 for script ID
            var scriptID: String?
            if match.numberOfRanges > 1, let r1 = Range(match.range(at: 1), in: html) {
                scriptID = String(html[r1])
            } else if match.numberOfRanges > 2, let r2 = Range(match.range(at: 2), in: html) {
                scriptID = String(html[r2])
            }

            if let id = scriptID, let originalScript = scriptMap[id] {
                result.append(originalScript)
            } else {
                // Fallback: preserve template if not in map
                result.append(contentsOf: html[matchRange])
            }

            currentIndex = matchRange.upperBound
        }

        result.append(contentsOf: html[currentIndex...])
        return result
    }

    // MARK: - Cleaning Editor Artifacts

    /// Strips editor-injected attributes (`data-folio-*`, `contenteditable`) and UI root tags.
    public static func cleanEditorArtifacts(from html: String) -> String {
        var cleaned = html

        // 1. Remove __folio_ui_root__ container if inadvertently placed inside body
        let uiRootPattern = "(?i)<div\\b[^>]*\\bid=[\"']__folio_ui_root__[\"'][^>]*>[\\s\\S]*?<\\/div\\s*>"
        if let uiRegex = try? NSRegularExpression(pattern: uiRootPattern) {
            cleaned = uiRegex.stringByReplacingMatches(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned), withTemplate: "")
        }

        // 2. Remove internal scripts (e.g. capture script)
        let internalScriptPattern = "(?i)<script\\b[^>]*\\bdata-folio-internal=[\"']true[\"'][^>]*>[\\s\\S]*?<\\/script\\s*>"
        if let scriptRegex = try? NSRegularExpression(pattern: internalScriptPattern) {
            cleaned = scriptRegex.stringByReplacingMatches(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned), withTemplate: "")
        }

        // 2.1 Remove pristine chrome store template if present
        let chromeStorePattern = "(?i)<template[^>]*id\\s*=\\s*[\"']__folio_pristine_chrome_store__[\"'][^>]*>[\\s\\S]*?<\\/template\\s*>"
        if let storeRegex = try? NSRegularExpression(pattern: chromeStorePattern) {
            cleaned = storeRegex.stringByReplacingMatches(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned), withTemplate: "")
        }

        // 3. Remove data-folio-* attributes (e.g. data-folio-ce, data-folio-id, data-folio-had-ce, etc.)
        let dataFolioPattern = "\\s+data-folio-[a-zA-Z0-9_-]+(?:=(?:\"[^\"]*\"|'[^']*'|[^\\s>]*))?"
        if let dataRegex = try? NSRegularExpression(pattern: dataFolioPattern) {
            cleaned = dataRegex.stringByReplacingMatches(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned), withTemplate: "")
        }

        // 4. Remove contenteditable attributes
        let cePattern = "\\s+contenteditable(?:=(?:\"[^\"]*\"|'[^']*'|[^\\s>]*))?"
        if let ceRegex = try? NSRegularExpression(pattern: cePattern) {
            cleaned = ceRegex.stringByReplacingMatches(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned), withTemplate: "")
        }

        return cleaned
    }

    // MARK: - Editable & Recomposition

    /// Builds the HTML string to load into WKWebView for Visual editing.
    /// Scripts in body are frozen into <template> nodes, and <meta name="folio-mode" content="edit"> is injected into <head>.
    public static func buildEditableHTML(from model: HTMLDocumentModel) -> (editableHTML: String, scriptMap: [String: String]) {
        let (frozenBody, scriptMap) = freezeScripts(in: model.bodyInnerHTML)

        if model.isFragment {
            let wrapped = """
            <!DOCTYPE html>
            <html>
            <head>
              <meta charset="utf-8">
              <meta name="viewport" content="width=device-width, initial-scale=1.0">
              <meta name="folio-mode" content="edit">
              <style>
                body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif; line-height: 1.6; padding: 2rem; color: #1d1d1f; background: #ffffff; }
                @media (prefers-color-scheme: dark) { body { color: #f5f5f7; background: #1c1c1e; } }
              </style>
            </head>
            <body data-folio-fragment="true">
            \(frozenBody)
            </body>
            </html>
            """
            return (wrapped, scriptMap)
        }

        // In full document, freeze any head scripts as well so initialization scripts don't mutate the DOM
        var editableHead = model.headSection
        if !editableHead.isEmpty {
            // Neutralize scripts in <head> by renaming type
            let headScriptPattern = "(?i)<script(\\b[^>]*)>"
            if let headScriptRegex = try? NSRegularExpression(pattern: headScriptPattern) {
                editableHead = headScriptRegex.stringByReplacingMatches(
                    in: editableHead,
                    range: NSRange(editableHead.startIndex..., in: editableHead),
                    withTemplate: "<script type=\"text/folio-frozen\"$1>"
                )
            }

            // Inject meta tag
            let headOpenPattern = "(?i)<head(\\s[^>]*)?>"
            if let headRegex = try? NSRegularExpression(pattern: headOpenPattern),
               let match = headRegex.firstMatch(in: editableHead, range: NSRange(editableHead.startIndex..., in: editableHead)),
               let range = Range(match.range, in: editableHead) {
                editableHead.insert(contentsOf: "\n  <meta name=\"folio-mode\" content=\"edit\">", at: range.upperBound)
            }
        }

        let fullHTML = model.preamble +
                       model.htmlOpenTag +
                       model.betweenHtmlAndHead +
                       editableHead +
                       model.betweenHeadAndBody +
                       model.bodyOpenTag +
                       frozenBody +
                       model.trailing

        return (fullHTML, scriptMap)
    }

    private static let chromeCaptureScript = """
    <script data-folio-internal="true">(function(){try{var map=new Map();var entries=[];var idx=0;var nodes=document.querySelectorAll("aside, nav, [popover], #resume-toast, header");for(var i=0;i<nodes.length;i++){var el=nodes[i];if(el.hasAttribute("data-folio-chrome-id")||(el.closest&&el.closest("[data-folio-chrome-id]"))){continue;}var tag=el.tagName?el.tagName.toUpperCase():"";if(tag==="HEADER"){if(el.closest&&el.closest("main, article"))continue;if(!el.querySelector("button, input, select, nav"))continue;}else if(tag==="ASIDE"||tag==="NAV"){var insideMain=el.closest?el.closest("main, article"):null;if(insideMain){var parentAside=el.closest?el.closest("aside"):null;if(!parentAside||insideMain.contains(parentAside))continue;}}var cid="c"+idx;idx++;map.set(cid,el.outerHTML);entries.push([cid,el.outerHTML]);el.setAttribute("data-folio-chrome-id",cid);}window.__folioPristineChrome=map;var store=document.getElementById("__folio_pristine_chrome_store__");if(!store){store=document.createElement("template");store.id="__folio_pristine_chrome_store__";store.setAttribute("data-folio-internal","true");document.documentElement.appendChild(store);}store.textContent=JSON.stringify(entries);}catch(e){}if(document.currentScript){document.currentScript.remove();}})();</script>
    """

    /// 构建保留页面脚本运行的交互式编辑 HTML：
    /// - 注入 `<meta name="folio-mode" content="edit">`
    /// - 不冻结 `<head>` 与 `<body>` 内的原 `<script>`，使目录、搜索、筛选、折叠等交互在编辑模式下继续工作
    /// - 在 `<body>` 首个原 `<script>` 之前（或 `<body>` 末尾）注入自清理快照脚本（`data-folio-internal="true"`），
    ///   在页面脚本执行前抓取侧栏/顶栏等非正文 chrome 的原始 `outerHTML` 存入 `window.__folioPristineChrome`
    public static func buildInteractiveEditableHTML(from model: HTMLDocumentModel) -> String {
        let captureScript = chromeCaptureScript

        var interactiveBody = model.bodyInnerHTML
        let scriptPattern = "(?i)<script\\b"
        if let regex = try? NSRegularExpression(pattern: scriptPattern),
           let match = regex.firstMatch(in: interactiveBody, range: NSRange(interactiveBody.startIndex..., in: interactiveBody)),
           let range = Range(match.range, in: interactiveBody) {
            interactiveBody.insert(contentsOf: captureScript, at: range.lowerBound)
        } else {
            interactiveBody.append(captureScript)
        }

        if model.isFragment {
            let wrapped = """
            <!DOCTYPE html>
            <html>
            <head>
              <meta charset="utf-8">
              <meta name="viewport" content="width=device-width, initial-scale=1.0">
              <meta name="folio-mode" content="edit">
              <style>
                body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif; line-height: 1.6; padding: 2rem; color: #1d1d1f; background: #ffffff; }
                @media (prefers-color-scheme: dark) { body { color: #f5f5f7; background: #1c1c1e; } }
              </style>
            </head>
            <body data-folio-fragment="true">
            \(interactiveBody)
            </body>
            </html>
            """
            return wrapped
        }

        var editableHead = model.headSection
        if !editableHead.isEmpty {
            let headOpenPattern = "(?i)<head(\\s[^>]*)?>"
            if let headRegex = try? NSRegularExpression(pattern: headOpenPattern),
               let match = headRegex.firstMatch(in: editableHead, range: NSRange(editableHead.startIndex..., in: editableHead)),
               let range = Range(match.range, in: editableHead) {
                editableHead.insert(contentsOf: "\n  <meta name=\"folio-mode\" content=\"edit\">", at: range.upperBound)
            }
        }

        return model.preamble +
               model.htmlOpenTag +
               model.betweenHtmlAndHead +
               editableHead +
               model.betweenHeadAndBody +
               model.bodyOpenTag +
               interactiveBody +
               model.trailing
    }

    /// Recomposes an updated body inner HTML with the original document shell.
    /// Unfreezes scripts and strips all editor artifacts.
    public static func recompose(model: HTMLDocumentModel, newBodyInnerHTML: String) -> String {
        // 1. Unfreeze scripts
        let unfrozen = unfreezeScripts(in: newBodyInnerHTML, scriptMap: model.scriptPlaceholders)

        // 2. Clean editor artifacts
        let cleanedBody = cleanEditorArtifacts(from: unfrozen)

        // 3. Return fragment or reassembled document
        if model.isFragment {
            return cleanedBody
        }

        return model.preamble +
               model.htmlOpenTag +
               model.betweenHtmlAndHead +
               model.headSection +
               model.betweenHeadAndBody +
               model.bodyOpenTag +
               cleanedBody +
               model.trailing
    }
}
