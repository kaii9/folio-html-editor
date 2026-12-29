import Testing
@testable import FolioCore

@Suite struct MarkdownToHTMLConverterTests {

    @Test func testLooksLikeMarkdownDetection() {
        #expect(MarkdownToHTMLConverter.looksLikeMarkdown("## 标题\n- 条目") == true)
        #expect(MarkdownToHTMLConverter.looksLikeMarkdown("使用 **粗体** 和 `go test`") == true)
        #expect(MarkdownToHTMLConverter.looksLikeMarkdown("这是一段普通中文句子。") == false)
        #expect(MarkdownToHTMLConverter.looksLikeMarkdown("<div class=\"card\"><p>已有 HTML</p></div>") == false)
        #expect(MarkdownToHTMLConverter.looksLikeMarkdown("") == false)
        #expect(MarkdownToHTMLConverter.looksLikeMarkdown("   \n\t  ") == false)
    }

    @Test func testConvertHeadingsListsTaskListsAndCodeBlocks() {
        let input = """
        ## 核心结论
        - [x] 已完成
        - [ ] 待办
        ```go
        if a < b && c > d {}
        ```
        """

        let html = MarkdownToHTMLConverter.convert(input)

        #expect(html.contains("<h2>核心结论</h2>"))
        #expect(html.contains("<ul class=\"task-list\">"))
        #expect(html.contains("<li><input type=\"checkbox\" checked> 已完成</li>"))
        #expect(html.contains("<li><input type=\"checkbox\"> 待办</li>"))
        #expect(html.contains("<pre><code>if a &lt; b &amp;&amp; c &gt; d {}</code></pre>"))
    }

    @Test func testConvertInlineFormattingAndSafeLinks() {
        let input = "参考 **重点** 与 `main.go`，见 [文档](https://example.com) 及 [恶意](javascript:alert(1))"
        let html = MarkdownToHTMLConverter.convert(input)

        #expect(html.contains("<strong>重点</strong>"))
        #expect(html.contains("<code>main.go</code>"))
        #expect(html.contains("<a href=\"https://example.com\">文档</a>"))
        #expect(!html.contains("javascript:"))
        #expect(html.contains("恶意"))
    }

    @Test func testConvertBlockquoteOrderedListAndHorizontalRule() {
        let input = """
        > 这是一段引用文本
        > 第二行引用

        ---

        1. 第一项
        2. 第二项
        """

        let html = MarkdownToHTMLConverter.convert(input)

        #expect(html.contains("<blockquote><p>这是一段引用文本\n第二行引用</p></blockquote>"))
        #expect(html.contains("<hr>"))
        #expect(html.contains("<ol><li>第一项</li><li>第二项</li></ol>"))
    }
}
