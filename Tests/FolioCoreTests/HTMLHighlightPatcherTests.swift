import Testing
@testable import FolioCore

@Suite struct HTMLHighlightPatcherTests {

    @Test func testApplyHighlightWrapsVisibleTextOnly() {
        let inputHTML = """
        <p class="note" data-note="并发">Go 并发模型很强</p><script>const s = "并发";</script>
        """

        let result = HTMLHighlightPatcher.applyHighlight(in: inputHTML, selectedText: "并发")
        #expect(result != nil)

        guard let updated = result else { return }

        // 断言仅正文中的 "并发" 被包裹为 <mark ...>并发</mark>
        let expected = """
        <p class="note" data-note="并发">Go <mark style="background: rgba(250, 204, 21, 0.35); border-radius: 3px; padding: 0 2px;">并发</mark>模型很强</p><script>const s = "并发";</script>
        """
        #expect(updated == expected)

        // 再次确认 data-note 与 script 未被破坏
        #expect(updated.contains("data-note=\"并发\""))
        #expect(updated.contains("<script>const s = \"并发\";</script>"))
    }

    @Test func testApplyHighlightDisambiguatesByContext() {
        let inputHTML = "<p>第一段讨论事务隔离</p><p>第二段讨论事务提交</p>"

        let result = HTMLHighlightPatcher.applyHighlight(
            in: inputHTML,
            selectedText: "事务",
            contextBefore: "第二段讨论",
            contextAfter: "提交"
        )
        #expect(result != nil)

        guard let updated = result else { return }

        // 第一处未被包裹，第二处被包裹
        let expected = "<p>第一段讨论事务隔离</p><p>第二段讨论<mark style=\"background: rgba(250, 204, 21, 0.35); border-radius: 3px; padding: 0 2px;\">事务</mark>提交</p>"
        #expect(updated == expected)
    }

    @Test func testRemoveHighlightUnwrapsMatchingMark() {
        let original = """
        <p class="note" data-note="并发">Go 并发模型很强</p><script>const s = "并发";</script>
        """

        let highlighted = HTMLHighlightPatcher.applyHighlight(in: original, selectedText: "并发")
        #expect(highlighted != nil)

        guard let highlighted = highlighted else { return }

        let restored = HTMLHighlightPatcher.removeHighlight(in: highlighted, selectedText: "并发")
        #expect(restored != nil)

        // 断言还原为与原 HTML 逐字节一致
        #expect(restored == original)
    }

    @Test func testApplyHighlightCustomColorAndEmptyText() {
        let html = "<p>Hello World</p>"
        #expect(HTMLHighlightPatcher.applyHighlight(in: html, selectedText: "") == nil)
        #expect(HTMLHighlightPatcher.applyHighlight(in: html, selectedText: "   ") == nil)
        #expect(HTMLHighlightPatcher.applyHighlight(in: html, selectedText: "NotFound") == nil)

        let customColor = "rgba(74, 222, 128, 0.28)"
        let result = HTMLHighlightPatcher.applyHighlight(in: html, selectedText: "World", color: customColor)
        #expect(result == "<p>Hello <mark style=\"background: rgba(74, 222, 128, 0.28); border-radius: 3px; padding: 0 2px;\">World</mark></p>")
    }

    @Test func testApplyHighlightWithNoteEscapesAttributesAndExtracts() {
        let inputHTML = "<p>Rust 的所有权机制保证了内存安全</p>"
        let noteContent = "\"引号\" & <tag> 测试"

        let highlighted = HTMLHighlightPatcher.applyHighlight(
            in: inputHTML,
            selectedText: "所有权机制",
            note: noteContent
        )
        #expect(highlighted != nil)

        guard let html = highlighted else { return }

        // 断言属性中做了 HTML 转义
        #expect(html.contains("data-note=\"&quot;引号&quot; &amp; &lt;tag&gt; 测试\""))

        // 提取批注，断言精确无损还原
        let annotations = HTMLHighlightPatcher.extractAnnotations(from: html)
        #expect(annotations.count == 1)
        #expect(annotations[0].index == 0)
        #expect(annotations[0].id == "ann-0")
        #expect(annotations[0].text == "所有权机制")
        #expect(annotations[0].note == noteContent)
        #expect(annotations[0].color == "rgba(250, 204, 21, 0.35)")
    }

    @Test func testUpdateHighlightNoteAddsModifiesAndClearsNote() {
        let inputHTML = "<p><mark style=\"background: rgba(250, 204, 21, 0.35);\">第一项</mark> 与 <mark style=\"background: rgba(74, 222, 128, 0.28);\" data-note=\"原有笔记\">第二项</mark></p>"

        // 1. 给 index 0 添加 note
        let added = HTMLHighlightPatcher.updateHighlightNote(in: inputHTML, at: 0, note: "新增笔记")
        #expect(added != nil)
        guard let added = added else { return }

        let annotations1 = HTMLHighlightPatcher.extractAnnotations(from: added)
        #expect(annotations1.count == 2)
        #expect(annotations1[0].note == "新增笔记")
        #expect(annotations1[1].note == "原有笔记")

        // 2. 修改 index 1 的 note
        let modified = HTMLHighlightPatcher.updateHighlightNote(in: added, at: 1, note: "修改后的笔记")
        #expect(modified != nil)
        guard let modified = modified else { return }

        let annotations2 = HTMLHighlightPatcher.extractAnnotations(from: modified)
        #expect(annotations2[0].note == "新增笔记")
        #expect(annotations2[1].note == "修改后的笔记")

        // 3. 清空 index 1 的 note
        let cleared = HTMLHighlightPatcher.updateHighlightNote(in: modified, at: 1, note: nil)
        #expect(cleared != nil)
        guard let cleared = cleared else { return }

        let annotations3 = HTMLHighlightPatcher.extractAnnotations(from: cleared)
        #expect(annotations3[0].note == "新增笔记")
        #expect(annotations3[1].note == nil)

        // 4. 越界测试
        #expect(HTMLHighlightPatcher.updateHighlightNote(in: inputHTML, at: 99, note: "越界") == nil)
        #expect(HTMLHighlightPatcher.updateHighlightNote(in: inputHTML, at: -1, note: "越界") == nil)
    }

    @Test func testRemoveHighlightByIndexUnwrapsExactMark() {
        let inputHTML = "<p><mark style=\"background: #ff0;\">第一段</mark> 中间文字 <mark style=\"background: #0f0;\">第二段</mark> 结尾</p>"

        // 移除 index 1（第二段）
        let result1 = HTMLHighlightPatcher.removeHighlight(in: inputHTML, at: 1)
        #expect(result1 != nil)
        guard let result1 = result1 else { return }

        #expect(result1 == "<p><mark style=\"background: #ff0;\">第一段</mark> 中间文字 第二段 结尾</p>")

        // 移除 index 0（第一段）
        let result0 = HTMLHighlightPatcher.removeHighlight(in: inputHTML, at: 0)
        #expect(result0 != nil)
        guard let result0 = result0 else { return }

        #expect(result0 == "<p>第一段 中间文字 <mark style=\"background: #0f0;\">第二段</mark> 结尾</p>")

        // 越界测试
        #expect(HTMLHighlightPatcher.removeHighlight(in: inputHTML, at: 2) == nil)
        #expect(HTMLHighlightPatcher.removeHighlight(in: inputHTML, at: -1) == nil)
    }
}
