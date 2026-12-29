import Testing
import Foundation
@testable import FolioCore

@Suite struct SourceLocatorTests {

    @Test func testFindRangeByIDAndByTextSnippet() {
        let html = """
        <!DOCTYPE html>
        <html>
        <head>
          <title>测试文档</title>
        </head>
        <body>
          <h1 id="title">文档主标题</h1>
          <h2 id="arch">架构设计</h2>
          <p class="lead">Go 并发模型详解</p>
          <p>这是后续总结内容。</p>
        </body>
        </html>
        """

        let nsHTML = html as NSString

        // 1. 定位 id="arch"
        let archRange = SourceLocator.findRange(
            in: html,
            tag: "h2",
            elementID: "arch",
            textSnippet: nil
        )
        #expect(archRange != nil)
        if let range = archRange {
            let matched = nsHTML.substring(with: range)
            #expect(matched == "<h2 id=\"arch\">架构设计</h2>")
        }

        // 2. 定位 id: nil, textSnippet: "Go 并发模型详解"
        let snippetRange = SourceLocator.findRange(
            in: html,
            tag: "p",
            elementID: nil,
            textSnippet: "Go 并发模型详解"
        )
        #expect(snippetRange != nil)
        if let range = snippetRange {
            let matched = nsHTML.substring(with: range)
            #expect(matched == "<p class=\"lead\">Go 并发模型详解</p>")
        }

        // 3. 不存在的 id 与文本片段
        let notFoundRange = SourceLocator.findRange(
            in: html,
            tag: "div",
            elementID: "non_existent_id",
            textSnippet: "完全不存在的文本片段"
        )
        #expect(notFoundRange == nil)
    }

    @Test func testFindRangeDistinguishesDuplicateTextButtonsByClassAndOuterHTML() {
        let html = """
        <!DOCTYPE html>
        <html>
        <body>
          <div class="top-nav">
            <a class="next-stage" id="next-stage" href="#orientation">从材料与业务开始</a>
          </div>
          <div class="hero-actions"><a class="button" href="#route">查看学习顺序</a><a class="button secondary" href="#orientation">从材料与业务开始</a><button class="quiet" id="print-guide">打印 / 保存为 PDF</button></div>
        </body>
        </html>
        """
        let nsHTML = html as NSString

        // 查找按钮 1：查看学习顺序
        let btn1Range = SourceLocator.findRange(
            in: html,
            tag: "a",
            classes: ["button"],
            href: "#route",
            textSnippet: "查看学习顺序",
            outerHTMLSnippet: "<a class=\"button\" href=\"#route\">查看学习顺序</a>"
        )
        #expect(btn1Range != nil)
        if let r1 = btn1Range {
            #expect(nsHTML.substring(with: r1) == "<a class=\"button\" href=\"#route\">查看学习顺序</a>")
        }

        // 查找按钮 2：同行重复文案按钮「从材料与业务开始」（区别于第一处 next-stage）
        let btn2Range = SourceLocator.findRange(
            in: html,
            tag: "a",
            classes: ["button", "secondary"],
            href: "#orientation",
            textSnippet: "从材料与业务开始",
            outerHTMLSnippet: "<a class=\"button secondary\" href=\"#orientation\">从材料与业务开始</a>"
        )
        #expect(btn2Range != nil)
        if let r2 = btn2Range {
            #expect(nsHTML.substring(with: r2) == "<a class=\"button secondary\" href=\"#orientation\">从材料与业务开始</a>")
        }

        // 查找按钮 3：打印 / 保存为 PDF
        let btn3Range = SourceLocator.findRange(
            in: html,
            tag: "button",
            elementID: "print-guide",
            classes: ["quiet"],
            textSnippet: "打印 / 保存为 PDF",
            outerHTMLSnippet: "<button class=\"quiet\" id=\"print-guide\">打印 / 保存为 PDF</button>"
        )
        #expect(btn3Range != nil)
        if let r3 = btn3Range {
            #expect(nsHTML.substring(with: r3) == "<button class=\"quiet\" id=\"print-guide\">打印 / 保存为 PDF</button>")
        }
    }

    @Test func testFindRangeByOuterHTMLSnippetCleansEditorArtifacts() {
        let html = """
        <!DOCTYPE html>
        <html>
        <body>
          <a class="button secondary" href="#orientation">从材料与业务开始</a>
        </body>
        </html>
        """
        let nsHTML = html as NSString

        let snippetWithArtifacts = "<a class=\"button secondary\" href=\"#orientation\" data-folio-ce=\"true\" contenteditable=\"true\">从材料与业务开始</a>"
        let range = SourceLocator.findRange(
            in: html,
            tag: "a",
            classes: ["button", "secondary"],
            href: "#orientation",
            textSnippet: "从材料与业务开始",
            outerHTMLSnippet: snippetWithArtifacts
        )
        #expect(range != nil)
        if let r = range {
            #expect(nsHTML.substring(with: r) == "<a class=\"button secondary\" href=\"#orientation\">从材料与业务开始</a>")
        }
    }

    @Test func testFindRangeDisambiguatesByHrefAndClassesWithoutOuterHTML() {
        let html = """
        <!DOCTYPE html>
        <html>
        <body>
          <div class="top-nav">
            <a class="next-stage" id="next-stage" href="#orientation">从材料与业务开始</a>
          </div>
          <div class="hero-actions">
            <a class="button" href="#route">查看学习顺序</a>
            <a class="button secondary" href="#orientation">从材料与业务开始</a>
            <button class="quiet" id="print-guide">打印 / 保存为 PDF</button>
          </div>
        </body>
        </html>
        """
        let nsHTML = html as NSString

        // 不传 outerHTMLSnippet，仅通过 tag + classes + href + textSnippet 消歧
        let range = SourceLocator.findRange(
            in: html,
            tag: "a",
            classes: ["button", "secondary"],
            href: "#orientation",
            textSnippet: "从材料与业务开始"
        )
        #expect(range != nil)
        if let r = range {
            let matched = nsHTML.substring(with: r)
            #expect(matched == "<a class=\"button secondary\" href=\"#orientation\">从材料与业务开始</a>")
        }
    }

    @Test func testToggleHTMLCommentWrapAndUnwrap() {
        let original = "  <p>Hello</p>\n"
        let range = NSRange(location: 2, length: 10)

        // 第一次切换：包裹注释
        let firstToggle = SourceLocator.toggleHTMLComment(in: original, selectedRange: range)
        #expect(firstToggle.newText == "  <!-- <p>Hello</p> -->\n")

        // 第二次切换：剥离注释还原
        let secondToggle = SourceLocator.toggleHTMLComment(in: firstToggle.newText, selectedRange: firstToggle.newSelection)
        #expect(secondToggle.newText == original)

        // 多行注释包裹与还原
        let multiLine = "  <h1>标题</h1>\n  <p>段落</p>\n"
        let multiRange = NSRange(location: 2, length: (multiLine as NSString).length - 4)
        let multiWrapped = SourceLocator.toggleHTMLComment(in: multiLine, selectedRange: multiRange)
        #expect(multiWrapped.newText.contains("<!--"))
        #expect(multiWrapped.newText.contains("-->"))

        let multiUnwrapped = SourceLocator.toggleHTMLComment(in: multiWrapped.newText, selectedRange: multiWrapped.newSelection)
        #expect(multiUnwrapped.newText == multiLine)
    }

    @Test func testIndentAndUnindentMultipleLines() {
        let lines = "第一行内容\n第二行内容\n"
        let nsLines = lines as NSString
        let fullRange = NSRange(location: 0, length: nsLines.length)

        // 缩进 2 空格
        let indented = SourceLocator.indentLines(in: lines, selectedRange: fullRange, unindent: false, indentUnit: "  ")
        #expect(indented.newText == "  第一行内容\n  第二行内容\n")

        // 反缩进 2 空格还原
        let unindented = SourceLocator.indentLines(in: indented.newText, selectedRange: indented.newSelection, unindent: true, indentUnit: "  ")
        #expect(unindented.newText == lines)

        // 验证无缩进行反缩进不崩溃、不误删正文字符
        let noIndent = "无前导空白的行\n同样无缩进\n"
        let safeUnindent = SourceLocator.indentLines(in: noIndent, selectedRange: NSRange(location: 0, length: (noIndent as NSString).length), unindent: true)
        #expect(safeUnindent.newText == noIndent)

        // 单空格与 Tab 反缩进测试
        let tabIndented = "\tTab缩进行\n 一格空格行\n"
        let tabUnindented = SourceLocator.indentLines(in: tabIndented, selectedRange: NSRange(location: 0, length: (tabIndented as NSString).length), unindent: true)
        #expect(tabUnindented.newText == "Tab缩进行\n一格空格行\n")
    }

    @Test func testExtractElementHintInsideOpeningTagAndInnerText() {
        let html = """
        <!DOCTYPE html>
        <html>
        <body>
          <h2 id="sec-1" class="title">架构设计</h2>
        </body>
        </html>
        """
        let nsHTML = html as NSString
        let openTagRange = nsHTML.range(of: "<h2 id=\"sec-1\" class=\"title\">")
        #expect(openTagRange.location != NSNotFound)
        let textRange = nsHTML.range(of: "架构设计")
        #expect(textRange.location != NSNotFound)

        // 1. 点击在开标签内部
        let tagClickOffset = openTagRange.location + 8
        let hintFromTag = SourceLocator.extractElementHint(in: html, atUTF16Offset: tagClickOffset)
        #expect(hintFromTag != nil)
        if let h1 = hintFromTag {
            #expect(h1.tag == "h2")
            #expect(h1.elementID == "sec-1")
            #expect(h1.classes == ["title"])
            #expect(h1.textSnippet == "架构设计")
            #expect(nsHTML.substring(with: h1.sourceRange) == "<h2 id=\"sec-1\" class=\"title\">架构设计</h2>")
        }

        // 2. 点击在正文文字内部
        let textClickOffset = textRange.location + 2
        let hintFromText = SourceLocator.extractElementHint(in: html, atUTF16Offset: textClickOffset)
        #expect(hintFromText != nil)
        if let h2 = hintFromText {
            #expect(h2.tag == "h2")
            #expect(h2.elementID == "sec-1")
            #expect(h2.classes == ["title"])
            #expect(h2.textSnippet == "架构设计")
            #expect(nsHTML.substring(with: h2.sourceRange) == "<h2 id=\"sec-1\" class=\"title\">架构设计</h2>")
        }
    }

    @Test func testExtractElementHintDistinguishesMinifiedInlineButtons() {
        let html = """
        <div class="hero-actions"><a class="button" href="#route">查看学习顺序</a><a class="button secondary" href="#orientation">从材料与业务开始</a><button class="quiet" id="print-guide">打印 / 保存为 PDF</button></div>
        """
        let nsHTML = html as NSString

        let btn1TextRange = nsHTML.range(of: "查看学习顺序")
        let btn2TextRange = nsHTML.range(of: "从材料与业务开始")
        let btn3TextRange = nsHTML.range(of: "打印 / 保存为 PDF")

        // 按钮 1
        let hint1 = SourceLocator.extractElementHint(in: html, atUTF16Offset: btn1TextRange.location + 1)
        #expect(hint1 != nil)
        if let h = hint1 {
            #expect(h.tag == "a")
            #expect(h.classes == ["button"])
            #expect(h.href == "#route")
            #expect(h.textSnippet == "查看学习顺序")
            #expect(nsHTML.substring(with: h.sourceRange) == "<a class=\"button\" href=\"#route\">查看学习顺序</a>")
        }

        // 按钮 2
        let hint2 = SourceLocator.extractElementHint(in: html, atUTF16Offset: btn2TextRange.location + 1)
        #expect(hint2 != nil)
        if let h = hint2 {
            #expect(h.tag == "a")
            #expect(h.classes == ["button", "secondary"])
            #expect(h.href == "#orientation")
            #expect(h.textSnippet == "从材料与业务开始")
            #expect(nsHTML.substring(with: h.sourceRange) == "<a class=\"button secondary\" href=\"#orientation\">从材料与业务开始</a>")
        }

        // 按钮 3
        let hint3 = SourceLocator.extractElementHint(in: html, atUTF16Offset: btn3TextRange.location + 1)
        #expect(hint3 != nil)
        if let h = hint3 {
            #expect(h.tag == "button")
            #expect(h.classes == ["quiet"])
            #expect(h.elementID == "print-guide")
            #expect(h.textSnippet == "打印 / 保存为 PDF")
            #expect(nsHTML.substring(with: h.sourceRange) == "<button class=\"quiet\" id=\"print-guide\">打印 / 保存为 PDF</button>")
        }
    }

    @Test func testExtractElementHintIgnoresHeadStyleAndScriptRegions() {
        let html = """
        <!DOCTYPE html>
        <html>
        <head>
          <title>测试文档</title>
          <style>
            body { font-size: 14px; }
          </style>
        </head>
        <body>
          <!-- 这是 HTML 注释 -->
          <script>
            console.log("hello");
          </script>
          <p>正文内容</p>
        </body>
        </html>
        """
        let nsHTML = html as NSString

        // 点击在 <head> 内 (<title>)
        let titleRange = nsHTML.range(of: "测试文档")
        #expect(SourceLocator.extractElementHint(in: html, atUTF16Offset: titleRange.location) == nil)

        // 点击在 <style> 内
        let styleRange = nsHTML.range(of: "font-size")
        #expect(SourceLocator.extractElementHint(in: html, atUTF16Offset: styleRange.location) == nil)

        // 点击在注释内
        let commentRange = nsHTML.range(of: "HTML 注释")
        #expect(SourceLocator.extractElementHint(in: html, atUTF16Offset: commentRange.location) == nil)

        // 点击在 <script> 内
        let scriptRange = nsHTML.range(of: "console.log")
        #expect(SourceLocator.extractElementHint(in: html, atUTF16Offset: scriptRange.location) == nil)

        // 点击在正文内应正常定位
        let pRange = nsHTML.range(of: "正文内容")
        let pHint = SourceLocator.extractElementHint(in: html, atUTF16Offset: pRange.location)
        #expect(pHint != nil)
        #expect(pHint?.tag == "p")
    }

    @Test func testExtractElementHintHandlesSelfClosingImageTag() {
        let html = """
        <div class="gallery">
          <img class="hero-img" src="a.png" alt="示例">
        </div>
        """
        let nsHTML = html as NSString
        let imgRange = nsHTML.range(of: "<img class=\"hero-img\" src=\"a.png\" alt=\"示例\">")
        #expect(imgRange.location != NSNotFound)

        // 点击在 img 标签内
        let imgOffset = imgRange.location + 10
        let hint = SourceLocator.extractElementHint(in: html, atUTF16Offset: imgOffset)
        #expect(hint != nil)
        if let h = hint {
            #expect(h.tag == "img")
            #expect(h.classes == ["hero-img"])
            #expect(h.textSnippet == nil)
            #expect(h.sourceRange == imgRange)
        }
    }
}
