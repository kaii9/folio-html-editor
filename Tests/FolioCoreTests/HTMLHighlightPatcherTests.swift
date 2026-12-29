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
}
