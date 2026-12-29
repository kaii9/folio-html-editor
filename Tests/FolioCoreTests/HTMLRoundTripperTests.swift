import Testing
import Foundation
@testable import FolioCore

@Suite struct HTMLRoundTripperTests {

    @Test func standardDocumentDecompositionAndLosslessRecompose() {
        let originalHTML = """
        <!DOCTYPE html>
        <html lang="zh-CN" class="dark">
        <head>
          <meta charset="utf-8">
          <title>测试文档</title>
          <style>body { color: red; }</style>
        </head>
        <body class="main-body" data-theme="dark">
          <h1>标题</h1>
          <p>正文内容</p>
        </body>
        </html>
        """

        let model = HTMLRoundTripper.decompose(originalHTML)
        #expect(!model.isFragment)
        #expect(model.preamble.contains("<!DOCTYPE html>"))
        #expect(model.htmlOpenTag == "<html lang=\"zh-CN\" class=\"dark\">")
        #expect(model.headSection.contains("<title>测试文档</title>"))
        #expect(model.bodyOpenTag == "<body class=\"main-body\" data-theme=\"dark\">")
        #expect(model.bodyInnerHTML.contains("<h1>标题</h1>"))
        #expect(model.trailing.contains("</html>"))

        let recomposed = HTMLRoundTripper.recompose(model: model, newBodyInnerHTML: model.bodyInnerHTML)
        #expect(recomposed == originalHTML)
    }

    @Test func fragmentDecompositionAndRecompose() {
        let fragmentHTML = """
        <div class="card">
          <h2>片段标题</h2>
          <p>这是纯 HTML 片段，没有 html 或 body 标签。</p>
        </div>
        """

        let model = HTMLRoundTripper.decompose(fragmentHTML)
        #expect(model.isFragment)
        #expect(model.bodyInnerHTML == fragmentHTML)

        let recomposed = HTMLRoundTripper.recompose(model: model, newBodyInnerHTML: model.bodyInnerHTML)
        #expect(recomposed == fragmentHTML)
    }

    @Test func scriptFreezingAndRestoration() {
        let bodyWithScripts = """
        <p>段落 1</p>
        <script>
          const message = "Hello Folio";
          console.log(message);
        </script>
        <p>段落 2</p>
        <script src="https://example.com/lib.js" async></script>
        """

        let (frozen, scriptMap) = HTMLRoundTripper.freezeScripts(in: bodyWithScripts)
        #expect(!frozen.contains("<script>"))
        #expect(frozen.contains("<template data-folio-script-id=\"s0\"></template>"))
        #expect(frozen.contains("<template data-folio-script-id=\"s1\"></template>"))
        #expect(scriptMap.count == 2)

        let restored = HTMLRoundTripper.unfreezeScripts(in: frozen, scriptMap: scriptMap)
        #expect(restored == bodyWithScripts)
    }

    @Test func editorArtifactCleaning() {
        let dirtyBody = """
        <div id="__folio_ui_root__"><button>Floating UI</button></div>
        <p data-folio-id="p-1" contenteditable="true" class="lead">正常正文</p>
        <h2 contenteditable="false" data-folio-block="h2">标题</h2>
        """

        let cleaned = HTMLRoundTripper.cleanEditorArtifacts(from: dirtyBody)
        #expect(!cleaned.contains("__folio_ui_root__"))
        #expect(!cleaned.contains("data-folio-id"))
        #expect(!cleaned.contains("data-folio-block"))
        #expect(!cleaned.contains("contenteditable"))
        #expect(cleaned.contains("<p class=\"lead\">正常正文</p>"))
        #expect(cleaned.contains("<h2>标题</h2>"))
    }

    @Test func cleanEditorArtifactsPreservesGreaterThanComparison() {
        let codeWithGreaterThan = """
        <pre><code class="language-swift">
        if a > b && count > 0 {
            return true
        }
        </code></pre>
        <p>结论：3 > 2 且 alpha > beta</p>
        """

        let cleaned = HTMLRoundTripper.cleanEditorArtifacts(from: codeWithGreaterThan)
        #expect(cleaned.contains("a > b"))
        #expect(cleaned.contains("count > 0"))
        #expect(cleaned.contains("3 > 2"))
        #expect(cleaned.contains("alpha > beta"))
    }

    @Test func sampleSummaryFixtureRoundTrip() throws {
        let thisFilePath = URL(fileURLWithPath: #filePath)
        let packageRoot = thisFilePath
            .deletingLastPathComponent() // FolioCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // package root
        let fixtureURL = packageRoot.appendingPathComponent("Fixtures/sample-summary.html")

        #expect(FileManager.default.fileExists(atPath: fixtureURL.path))

        let originalHTML = try String(contentsOf: fixtureURL, encoding: .utf8)
        var model = HTMLRoundTripper.decompose(originalHTML)
        #expect(!model.isFragment)

        // Build editable HTML
        let (editableHTML, scriptMap) = HTMLRoundTripper.buildEditableHTML(from: model)
        #expect(editableHTML.contains("<meta name=\"folio-mode\" content=\"edit\">"))
        #expect(!editableHTML.contains("<script>\n    document.addEventListener"))
        model.scriptPlaceholders = scriptMap

        // Recompose with frozen body (testing round trip with unfreeze)
        let (frozenBody, _) = HTMLRoundTripper.freezeScripts(in: model.bodyInnerHTML)
        let recomposed = HTMLRoundTripper.recompose(model: model, newBodyInnerHTML: frozenBody)

        #expect(recomposed == originalHTML)
    }

    @Test func simulatedEditDiffAndUndoOnSampleSummary() throws {
        let thisFilePath = URL(fileURLWithPath: #filePath)
        let packageRoot = thisFilePath
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let fixtureURL = packageRoot.appendingPathComponent("Fixtures/sample-summary.html")

        let originalHTML = try String(contentsOf: fixtureURL, encoding: .utf8)
        var model = HTMLRoundTripper.decompose(originalHTML)

        let (_, scriptMap) = HTMLRoundTripper.buildEditableHTML(from: model)
        model.scriptPlaceholders = scriptMap

        let (frozenBody, _) = HTMLRoundTripper.freezeScripts(in: model.bodyInnerHTML)

        // Simulate user editing one heading and one paragraph, plus editor attributes added
        let editedBody = frozenBody
            .replacingOccurrences(of: "2026 年度技术与业务复盘总结", with: "2026 年度技术与业务复盘总结（已更新）")
            .replacingOccurrences(of: "记录关键成果、架构演进与未来规划", with: "记录关键成果、架构演进与未来规划（新增备忘说明）")
            + "<div id=\"__folio_ui_root__\"><div class=\"folio-floating-toolbar\"></div></div>"

        // Recompose
        let savedHTML = HTMLRoundTripper.recompose(model: model, newBodyInnerHTML: editedBody)

        // Verify edited text is present
        #expect(savedHTML.contains("2026 年度技术与业务复盘总结（已更新）"))
        #expect(savedHTML.contains("记录关键成果、架构演进与未来规划（新增备忘说明）"))

        // Verify zero editor artifacts in saved file
        #expect(!savedHTML.contains("contenteditable"))
        #expect(!savedHTML.contains("__folio_ui_root__"))
        #expect(!savedHTML.contains("data-folio-"))

        // Verify head and scripts remain 100% untouched
        #expect(savedHTML.contains(model.headSection))
        #expect(savedHTML.contains("<script id=\"sample-head\"") || savedHTML.contains("console.log(\"Head script loaded: Folio Sample\");"))
        #expect(savedHTML.contains("console.log(\"Body script active: sample summary rendered.\");"))

        // Simulate Undo
        let undoHTML = HTMLRoundTripper.recompose(model: model, newBodyInnerHTML: frozenBody)
        #expect(undoHTML == originalHTML, "Undo must restore document to 100% exact original byte-for-byte")
    }

    @Test func testHeadStyleOnlyEditPreservesBodyAndDiffersFullHTML() {
        let originalHTML = """
        <!DOCTYPE html>
        <html>
        <head>
          <title>Test Head Style Edit</title>
          <style>:root { --bg: #fff; }</style>
        </head>
        <body>
          <p>Hello</p>
        </body>
        </html>
        """

        let model1 = HTMLRoundTripper.decompose(originalHTML)
        #expect(model1.headSection.contains("--bg: #fff;"))
        #expect(model1.bodyInnerHTML.contains("<p>Hello</p>"))

        let editedHTML = originalHTML.replacingOccurrences(of: "--bg: #fff;", with: "--bg: #111;")
        let model2 = HTMLRoundTripper.decompose(editedHTML)

        #expect(model1.bodyInnerHTML == model2.bodyInnerHTML)
        #expect(model1.headSection != model2.headSection)
        #expect(model2.headSection.contains("--bg: #111;"))

        let recomposed = HTMLRoundTripper.recompose(model: model2, newBodyInnerHTML: model2.bodyInnerHTML)
        #expect(recomposed == editedHTML)
        #expect(recomposed.contains("--bg: #111;"))
        #expect(recomposed.contains("<p>Hello</p>"))
    }

    @Test func testStyleAndScriptBlockExtractionDoesNotCorruptProse() {
        let html = """
        <!DOCTYPE html>
        <html>
        <head>
          <style>body { color: #333; margin: 0; }</style>
        </head>
        <body>
          <p>color from class style</p>
          <script>
            let x = 10;
          </script>
        </body>
        </html>
        """

        let model = HTMLRoundTripper.decompose(html)
        let recomposed = HTMLRoundTripper.recompose(model: model, newBodyInnerHTML: model.bodyInnerHTML)
        #expect(recomposed == html)
        #expect(recomposed.contains("<p>color from class style</p>"))

        let blocks = StyleBlockManager.extractStyleBlocks(from: model.headSection)
        #expect(blocks.count == 1)
        #expect(blocks[0].css.contains("color: #333;"))
    }

    @Test func testBuildInteractiveEditableHTMLPreservesScriptsAndInjectsChromeCapture() {
        let originalHTML = """
        <!DOCTYPE html>
        <html>
        <head>
          <meta charset="utf-8">
          <title>交互式文档</title>
          <script>console.log("head script");</script>
        </head>
        <body>
          <header><button>收起目录</button></header>
          <aside><nav><a href="#s1">1</a></nav></aside>
          <main><p>正文</p></main>
          <script>initTOC();</script>
        </body>
        </html>
        """

        let model = HTMLRoundTripper.decompose(originalHTML)
        let interactiveHTML = HTMLRoundTripper.buildInteractiveEditableHTML(from: model)

        #expect(interactiveHTML.contains("<meta name=\"folio-mode\" content=\"edit\">"))
        #expect(!interactiveHTML.contains("text/folio-frozen"))
        #expect(!interactiveHTML.contains("data-folio-script-id"))
        #expect(interactiveHTML.contains("<script>initTOC();</script>"))
        #expect(interactiveHTML.contains("data-folio-internal=\"true\""))

        guard let captureRange = interactiveHTML.range(of: "data-folio-internal=\"true\""),
              let tocRange = interactiveHTML.range(of: "<script>initTOC();</script>") else {
            Issue.record("Missing capture script or original TOC script in interactive HTML")
            return
        }

        #expect(captureRange.lowerBound < tocRange.lowerBound)
    }

    @Test func testCleanEditorArtifactsStripsInternalCaptureScriptAndChromeID() {
        let dirtyHTML = """
        <header data-folio-chrome-id="c0" data-folio-noneditable="true" contenteditable="false"><button>收起目录</button></header>
        <main contenteditable="true" data-folio-ce="true">
          <p>正常正文</p>
        </main>
        <script data-folio-internal="true">(function(){var map = new Map();})();</script>
        <script>initTOC();</script>
        """

        let cleaned = HTMLRoundTripper.cleanEditorArtifacts(from: dirtyHTML)

        #expect(!cleaned.contains("data-folio-internal=\"true\""))
        #expect(!cleaned.contains("data-folio-chrome-id"))
        #expect(!cleaned.contains("data-folio-noneditable"))
        #expect(!cleaned.contains("data-folio-ce"))
        #expect(!cleaned.contains("contenteditable"))
        #expect(cleaned.contains("<p>正常正文</p>"))
        #expect(cleaned.contains("<script>initTOC();</script>"))
    }
}
