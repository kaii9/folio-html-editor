import Testing
@testable import FolioCore

@Suite struct OutlineExtractorTests {

    @Test func extractHeadingsWithExistingAndGeneratedIDs() {
        let sampleHTML = """
        <header>
          <h1 id="custom-main-title">文档总览 <code>v2.0</code></h1>
        </header>
        <section>
          <h2>第一章：背景与目标</h2>
          <p>正文内容...</p>
          <h3>1.1 痛点分析 &amp; 核心诉求</h3>
          <h4>1.1.1 细节剖析</h4>
          <h5>五级标题（应被忽略）</h5>
        </section>
        """

        let outline = OutlineExtractor.extract(from: sampleHTML)
        #expect(outline.count == 4)

        // H1 with custom id
        #expect(outline[0].id == "custom-main-title")
        #expect(outline[0].level == 1)
        #expect(outline[0].title == "文档总览 v2.0")

        // H2 with generated id
        #expect(outline[1].id == "folio-h-1")
        #expect(outline[1].level == 2)
        #expect(outline[1].title == "第一章：背景与目标")

        // H3 with unescaped entity
        #expect(outline[2].id == "folio-h-2")
        #expect(outline[2].level == 3)
        #expect(outline[2].title == "1.1 痛点分析 & 核心诉求")

        // H4
        #expect(outline[3].id == "folio-h-3")
        #expect(outline[3].level == 4)
        #expect(outline[3].title == "1.1.1 细节剖析")
    }

    @Test func ensureHeadingIDs() {
        let htmlWithoutIDs = """
        <h1>主标题</h1>
        <p>测试</p>
        <h2 id="already-set">已有 ID 标题</h2>
        <h2>缺少 ID 标题</h2>
        """

        let (updatedHTML, items) = OutlineExtractor.ensureHeadingIDs(in: htmlWithoutIDs)
        #expect(updatedHTML.contains("<h1 id=\"folio-h-0\">主标题</h1>"))
        #expect(updatedHTML.contains("<h2 id=\"already-set\">已有 ID 标题</h2>"))
        #expect(updatedHTML.contains("<h2 id=\"folio-h-2\">缺少 ID 标题</h2>"))
        #expect(items.count == 3)
        #expect(items[0].id == "folio-h-0")
        #expect(items[1].id == "already-set")
        #expect(items[2].id == "folio-h-2")
    }
}
