import Testing
import Foundation
@testable import FolioCore

@Suite struct EndToEndPipelineTests {

    @Test func testVisualEditScriptRoundTripNeverDropsBodyScripts() {
        let originalHTML = """
        <!DOCTYPE html>
        <html lang="zh-CN">
        <head>
          <meta charset="utf-8">
          <title>测试脚本持久化</title>
        </head>
        <body>
          <h1 data-folio-ce="true">原主标题</h1>
          <p>这是正文内容。</p>
          <script>
            const a = 10;
            const b = 5;
            if (a > b && message.includes("Folio")) {
              console.log("Safe script preservation: " + (a > b));
            }
          </script>
          <p>结尾段落。</p>
        </body>
        </html>
        """

        var model = HTMLRoundTripper.decompose(originalHTML)
        #expect(!model.isFragment)

        // 1. Build editable HTML (freezes <body> scripts to <template data-folio-script-id="...">)
        let (editableHTML, scriptMap) = HTMLRoundTripper.buildEditableHTML(from: model)
        #expect(editableHTML.contains("<template data-folio-script-id=\"s0\"></template>"))
        #expect(!editableHTML.contains("console.log(\"Safe script preservation"))
        model.scriptPlaceholders = scriptMap

        // 2. Simulate visual edit: user edits heading, editor strips data-folio-ce but preserves data-folio-script-id
        let simulatedEditedBody = """
        <h1>新主标题（已完成修改）</h1>
        <p>这是正文内容。</p>
        <template data-folio-script-id="s0"></template>
        <p>结尾段落。</p>
        """

        // 3. Swift normalization pipeline: unfreeze scripts using scriptMap + clean artifacts + recompose
        let unfrozen = HTMLRoundTripper.unfreezeScripts(in: simulatedEditedBody, scriptMap: model.scriptPlaceholders)
        let cleanBody = HTMLRoundTripper.cleanEditorArtifacts(from: unfrozen)
        let recomposed = HTMLRoundTripper.recompose(model: model, newBodyInnerHTML: cleanBody)

        // 4. Assert: Original script code (including 'a > b' and JS strings) preserved verbatim
        #expect(recomposed.contains("新主标题（已完成修改）"))
        #expect(!recomposed.contains("原主标题"))
        #expect(!recomposed.contains("<template data-folio-script-id"))
        #expect(!recomposed.contains("data-folio-ce"))
        #expect(recomposed.contains("const a = 10;"))
        #expect(recomposed.contains("const b = 5;"))
        #expect(recomposed.contains("if (a > b && message.includes(\"Folio\")) {"))
        #expect(recomposed.contains("console.log(\"Safe script preservation: \" + (a > b));"))
    }

    @Test func testComplexHTMLFullToolchainPipeline() {
        let complexHTML = """
        <!DOCTYPE html>
        <html lang="zh-CN">
        <head>
          <meta charset="utf-8">
          <title>分布式系统架构设计总结</title>
          <style id="theme-vars">
            :root {
              --main-color: #007aff;
              --font-size: 16px;
            }
          </style>
          <style id="custom-layout">
            .container { max-width: 960px; margin: 0 auto; }
            .highlight-box { border-left: 4px solid var(--main-color); }
          </style>
        </head>
        <body>
          <h1 id="main-title">分布式系统架构设计总结</h1>
          <p class="intro">本文档汇总高并发场景下的核心架构设计方案。</p>
          <h2 id="chap-1">1. 核心理论与一致性协议</h2>
          <p>深入分析 Raft 与 Paxos 协议在工业界的应用。</p>
          <h3 id="raft-detail">1.1 Raft 领导者选举</h3>
          <p>领导者选举心跳超时与随机化选举时钟机制。</p>
          <h3 id="paxos-detail">1.2 Paxos 算法细节</h3>
          <p>两阶段提交与多数派决议机制。</p>
          <h2 id="chap-2">2. 性能评估与基准测试</h2>
          <p>基准测试吞吐量达到 100K QPS。</p>
          <table class="benchmark-table">
            <thead><tr><th>指标</th><th>数值</th></tr></thead>
            <tbody><tr><td>QPS</td><td>125,000</td></tr></tbody>
          </table>
          <pre><code class="language-go">func BenchmarkRaft(b *testing.B) {
              if count > 0 { b.Log("Ready") }
          }</code></pre>
          <p>参考相关文档：<a href="file:///Users/kai/Downloads/Project/%E6%9E%B6%E6%9E%84%E8%AE%BE%E8%AE%A1/docs/%E5%88%86%E5%B8%83%E5%BC%8F%E8%AE%BE%E8%AE%A1.md">架构设计指南</a>，以及本地笔记 <a href="./notes/readme.md">阅读笔记</a> 与章节跳转 <a href="#chap-1">第一章</a>。</p>
          <script>
            const chartData = [10, 20, 35, 50];
            console.log("Chart points count:", chartData.length);
          </script>
        </body>
        </html>
        """

        // 1. HTMLRoundTripper decompose + recompose: Lossless round trip
        let model = HTMLRoundTripper.decompose(complexHTML)
        #expect(!model.isFragment)
        let recomposed = HTMLRoundTripper.recompose(model: model, newBodyInnerHTML: model.bodyInnerHTML)
        #expect(recomposed == complexHTML)

        // 2. OutlineExtractor.extract: Accurately extracts all heading levels
        let outline = OutlineExtractor.extract(from: complexHTML)
        #expect(outline.count == 5)
        #expect(outline[0].title == "分布式系统架构设计总结" && outline[0].level == 1 && outline[0].id == "main-title")
        #expect(outline[1].title == "1. 核心理论与一致性协议" && outline[1].level == 2 && outline[1].id == "chap-1")
        #expect(outline[2].title == "1.1 Raft 领导者选举" && outline[2].level == 3 && outline[2].id == "raft-detail")
        #expect(outline[3].title == "1.2 Paxos 算法细节" && outline[3].level == 3 && outline[3].id == "paxos-detail")
        #expect(outline[4].title == "2. 性能评估与基准测试" && outline[4].level == 2 && outline[4].id == "chap-2")

        // 3. StyleBlockManager: Root variables and class rule updates
        let rootVars = StyleBlockManager.extractRootVariables(from: model.headSection)
        #expect(rootVars.contains(where: { $0.name == "--main-color" && $0.value == "#007aff" }))
        #expect(rootVars.contains(where: { $0.name == "--font-size" && $0.value == "16px" }))

        let updatedHead1 = StyleBlockManager.updateRootVariable(in: model.headSection, name: "--main-color", newValue: "#34c759")
        #expect(updatedHead1.contains("--main-color: #34c759;"))
        #expect(!updatedHead1.contains("--main-color: #007aff;"))
        #expect(updatedHead1.contains("--font-size: 16px;"))

        let updatedHead2 = StyleBlockManager.upsertClassRule(
            in: updatedHead1,
            className: "benchmark-table",
            declarations: ["border-collapse": "collapse", "width": "100%"]
        )
        #expect(updatedHead2.contains(".benchmark-table {"))
        #expect(updatedHead2.contains("border-collapse: collapse;"))
        #expect(updatedHead2.contains("width: 100%;"))

        // 4. LinkResolver.resolve: Percent-encoded file://, relative path, and anchor
        let docURL = URL(fileURLWithPath: "/Users/kai/Downloads/Project/index.html")

        let link1 = "file:///Users/kai/Downloads/Project/%E6%9E%B6%E6%9E%84%E8%AE%BE%E8%AE%A1/docs/%E5%88%86%E5%B8%83%E5%BC%8F%E8%AE%BE%E8%AE%A1.md"
        let res1 = LinkResolver.resolve(href: link1, documentURL: docURL)
        guard case .localFile(let url1) = res1 else {
            Issue.record("Expected .localFile for res1, got \(res1)")
            return
        }
        #expect(url1.path == "/Users/kai/Downloads/Project/架构设计/docs/分布式设计.md")

        let link2 = "./notes/readme.md"
        let res2 = LinkResolver.resolve(href: link2, documentURL: docURL)
        guard case .localFile(let url2) = res2 else {
            Issue.record("Expected .localFile for res2, got \(res2)")
            return
        }
        #expect(url2.path == "/Users/kai/Downloads/Project/notes/readme.md")

        let link3 = "#chap-1"
        let res3 = LinkResolver.resolve(href: link3, documentURL: docURL)
        #expect(res3 == .inPageAnchor("chap-1"))

        // 5. HTMLHighlightPatcher: Apply and remove highlight without breaking script/style
        let highlighted = HTMLHighlightPatcher.applyHighlight(
            in: complexHTML,
            selectedText: "高并发",
            contextBefore: "本文档汇总",
            contextAfter: "场景下的核心架构"
        )
        #expect(highlighted != nil)
        guard let hlHTML = highlighted else { return }
        #expect(hlHTML.contains("<mark style=\"background: rgba(250, 204, 21, 0.35); border-radius: 3px; padding: 0 2px;\">高并发</mark>"))
        #expect(hlHTML.contains("<script>\n    const chartData = [10, 20, 35, 50];"))

        let unhighlighted = HTMLHighlightPatcher.removeHighlight(
            in: hlHTML,
            selectedText: "高并发",
            contextBefore: "本文档汇总",
            contextAfter: "场景下的核心架构"
        )
        #expect(unhighlighted == complexHTML)

        // 6. SourceLocator.findRange: Locate by element ID and text snippet
        let nsHTML = complexHTML as NSString
        let rangeByID = SourceLocator.findRange(in: complexHTML, tag: "h2", elementID: "chap-1", textSnippet: nil)
        #expect(rangeByID != nil)
        if let r = rangeByID {
            let line = nsHTML.substring(with: r)
            #expect(line.contains("<h2 id=\"chap-1\">1. 核心理论与一致性协议</h2>"))
        }

        let rangeBySnippet = SourceLocator.findRange(in: complexHTML, tag: "p", elementID: nil, textSnippet: "深入分析 Raft 与 Paxos")
        #expect(rangeBySnippet != nil)
        if let r = rangeBySnippet {
            let line = nsHTML.substring(with: r)
            #expect(line.contains("<p>深入分析 Raft 与 Paxos 协议在工业界的应用。</p>"))
        }
    }

    @Test func testRelativePathSecurityBoundaryLogic() {
        let baseDir = URL(fileURLWithPath: "/Users/kai/docs").standardizedFileURL
        let baseDirPrefix = baseDir.path.hasSuffix("/") ? baseDir.path : baseDir.path + "/"

        // 1. Equal to base directory
        let sameDir = baseDir
        let isSameAllowed = sameDir.path == baseDir.path || sameDir.path.hasPrefix(baseDirPrefix)
        #expect(isSameAllowed)

        // 2. Allowed child file inside base directory
        let childAsset = baseDir.appendingPathComponent("assets/图片.png").standardizedFileURL
        let isChildAllowed = childAsset.path == baseDir.path || childAsset.path.hasPrefix(baseDirPrefix)
        #expect(isChildAllowed)
        #expect(childAsset.path == "/Users/kai/docs/assets/图片.png")

        // 3. Similar prefix attack: /Users/kai/docs-secret/a.png must be forbidden
        let siblingAttack = URL(fileURLWithPath: "/Users/kai/docs-secret/a.png").standardizedFileURL
        let isSiblingAllowed = siblingAttack.path == baseDir.path || siblingAttack.path.hasPrefix(baseDirPrefix)
        #expect(!isSiblingAllowed)

        // 4. Directory traversal attack escaping baseDir
        let traversalAttack = baseDir.appendingPathComponent("../docs-secret/a.png").standardizedFileURL
        let isTraversalAllowed = traversalAttack.path == baseDir.path || traversalAttack.path.hasPrefix(baseDirPrefix)
        #expect(!isTraversalAllowed)

        // 5. Percent-encoded Chinese relative path decoding and validation
        let percentEncodedPath = "assets/%E5%9B%BE%E7%89%87.png"
        let decodedPath = percentEncodedPath.removingPercentEncoding ?? percentEncodedPath
        let resolvedDecoded = baseDir.appendingPathComponent(decodedPath).standardizedFileURL
        let isDecodedAllowed = resolvedDecoded.path == baseDir.path || resolvedDecoded.path.hasPrefix(baseDirPrefix)
        #expect(isDecodedAllowed)
        #expect(resolvedDecoded.path == "/Users/kai/docs/assets/图片.png")
    }

    @Test func testCRLFDocumentRoundTrip() {
        let crlfHTML = "<!DOCTYPE html>\r\n<html>\r\n<head>\r\n  <title>CRLF 测试</title>\r\n</head>\r\n<body>\r\n  <h1>标题行</h1>\r\n  <p>内容段落 1</p>\r\n  <p>内容段落 2</p>\r\n</body>\r\n</html>\r\n"

        // Lossless round trip with CRLF
        let model = HTMLRoundTripper.decompose(crlfHTML)
        let recomposed = HTMLRoundTripper.recompose(model: model, newBodyInnerHTML: model.bodyInnerHTML)
        #expect(recomposed == crlfHTML)
    }

    @Test func testP0AndP1CorePipelineIntegration() throws {
        // 1. HTMLHighlightPatcher: applyHighlight(with note) -> extractAnnotations -> updateHighlightNote -> removeHighlight(at:)
        let initialBody = "<p>现代分布式系统需要强一致性存储。</p><p>第二段落说明。</p>"
        let highlighted = HTMLHighlightPatcher.applyHighlight(
            in: initialBody,
            selectedText: "强一致性",
            contextBefore: "系统需要",
            contextAfter: "存储。",
            color: "rgba(250, 204, 21, 0.35)",
            note: "核心考点"
        )
        #expect(highlighted != nil)
        guard let highlightedBody = highlighted else { return }
        #expect(highlightedBody.contains("<mark style=\"background: rgba(250, 204, 21, 0.35); border-radius: 3px; padding: 0 2px;\" data-note=\"核心考点\">强一致性</mark>"))

        let initialAnnotations = HTMLHighlightPatcher.extractAnnotations(from: highlightedBody)
        #expect(initialAnnotations.count == 1)
        #expect(initialAnnotations[0].text == "强一致性")
        #expect(initialAnnotations[0].note == "核心考点")
        #expect(initialAnnotations[0].index == 0)

        let updatedNoteBody = HTMLHighlightPatcher.updateHighlightNote(
            in: highlightedBody,
            at: 0,
            note: "更新后的笔记"
        )
        #expect(updatedNoteBody != nil)
        guard let noteUpdated = updatedNoteBody else { return }
        #expect(noteUpdated.contains("data-note=\"更新后的笔记\""))

        let updatedAnnotations = HTMLHighlightPatcher.extractAnnotations(from: noteUpdated)
        #expect(updatedAnnotations.count == 1)
        #expect(updatedAnnotations[0].note == "更新后的笔记")

        let removedBody = HTMLHighlightPatcher.removeHighlight(in: noteUpdated, at: 0)
        #expect(removedBody == initialBody)

        // 2. SourceLocator: extractElementHint -> findRange round trip
        let sampleHTML = """
        <!DOCTYPE html>
        <html>
        <head><title>定位测试</title></head>
        <body>
          <div id="container" class="layout-main">
            <a href="https://example.com" class="btn primary">点击跳转</a>
            <p id="target-p" class="desc highlight">源码反向定位精准测试内容</p>
          </div>
        </body>
        </html>
        """
        let nsHTML = sampleHTML as NSString
        let matchRange = nsHTML.range(of: "反向定位精准")
        #expect(matchRange.location != NSNotFound)

        let hint = SourceLocator.extractElementHint(in: sampleHTML, atUTF16Offset: matchRange.location)
        #expect(hint != nil)
        guard let validHint = hint else { return }
        #expect(validHint.tag == "p")
        #expect(validHint.elementID == "target-p")
        #expect(validHint.classes.contains("desc"))
        #expect(validHint.classes.contains("highlight"))
        #expect(validHint.textSnippet?.contains("反向定位精准") == true)

        let locatedRange = SourceLocator.findRange(
            in: sampleHTML,
            tag: validHint.tag,
            elementID: validHint.elementID,
            classes: validHint.classes,
            href: validHint.href,
            textSnippet: validHint.textSnippet
        )
        #expect(locatedRange != nil)
        #expect(locatedRange == validHint.sourceRange)
        if let r = locatedRange {
            #expect(nsHTML.substring(with: r) == "<p id=\"target-p\" class=\"desc highlight\">源码反向定位精准测试内容</p>")
        }

        // 3. ImageAssetHelper & SingleFileBundler: Real temporary directory asset inlining
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("FolioE2ETest-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: tempDir)
        }

        let imgData = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        let imgURL = tempDir.appendingPathComponent("sample.png")
        try imgData.write(to: imgURL)

        let dataURI = ImageAssetHelper.buildDataURI(
            mimeType: ImageAssetHelper.mimeType(forPathExtension: "png"),
            data: imgData
        )
        #expect(dataURI.hasPrefix("data:image/png;base64,"))

        let cssText = "body { background: #fff; } .highlight { color: red; }"
        let cssURL = tempDir.appendingPathComponent("style.css")
        try cssText.write(to: cssURL, atomically: true, encoding: .utf8)

        let jsText = "console.log('inlined script');"
        let jsURL = tempDir.appendingPathComponent("app.js")
        try jsText.write(to: jsURL, atomically: true, encoding: .utf8)

        let htmlToBundle = """
        <!DOCTYPE html>
        <html>
        <head>
          <link rel="stylesheet" href="style.css">
          <script src="app.js"></script>
        </head>
        <body>
          <img src="sample.png" alt="测试">
          <img src="https://example.com/remote.png" alt="远程">
        </body>
        </html>
        """

        let bundleReport = SingleFileBundler.bundle(html: htmlToBundle, baseDirectoryURL: tempDir)
        #expect(bundleReport.inlinedCSSCount == 1)
        #expect(bundleReport.inlinedJSCount == 1)
        #expect(bundleReport.inlinedImageCount == 1)
        #expect(bundleReport.skippedRemoteCount == 1)
        #expect(bundleReport.missingResources.isEmpty)
        #expect(bundleReport.bundledHTML.contains("<style data-bundled-from=\"style.css\">"))
        #expect(bundleReport.bundledHTML.contains("body { background: #fff; }"))
        #expect(bundleReport.bundledHTML.contains("<script data-bundled-from=\"app.js\">"))
        #expect(bundleReport.bundledHTML.contains("console.log('inlined script');"))
        #expect(bundleReport.bundledHTML.contains("data:image/png;base64,"))
        #expect(bundleReport.bundledHTML.contains("https://example.com/remote.png"))

        // 4. ImageExportMath: clampedScale and computeVerticalTiles full coverage
        #expect(ImageExportMath.clampedScale(0.5) == 1.0)
        #expect(ImageExportMath.clampedScale(2.5) == 2.5)
        #expect(ImageExportMath.clampedScale(5.0) == 3.0)
        #expect(ImageExportMath.clampedScale(Double.nan) == 2.0)

        let tiles = ImageExportMath.computeVerticalTiles(
            contentWidth: 800,
            contentHeight: 4500,
            viewportHeight: 2000,
            maxTileHeight: 2000
        )
        #expect(tiles.count == 3)
        #expect(tiles[0] == SnapshotTileRect(x: 0, y: 0, width: 800, height: 2000))
        #expect(tiles[1] == SnapshotTileRect(x: 0, y: 2000, width: 800, height: 2000))
        #expect(tiles[2] == SnapshotTileRect(x: 0, y: 4000, width: 800, height: 500))
        let totalTileHeight = tiles.reduce(0.0) { $0 + $1.height }
        #expect(totalTileHeight == 4500)
    }
}
