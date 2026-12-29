import Testing
@testable import FolioCore

@Suite struct HTMLFormatterTests {

    @Test func basicIndentation() {
        let unformatted = "<html><head><title>Test</title></head><body><div><p>Hello</p></div></body></html>"
        let formatted = HTMLFormatter.format(unformatted, indentString: "  ")

        #expect(formatted.contains("<html>"))
        #expect(formatted.contains("  <head>"))
        #expect(formatted.contains("    <title>Test</title>"))
        #expect(formatted.contains("  <body>"))
        #expect(formatted.contains("    <div>"))
        #expect(formatted.contains("      <p>Hello</p>"))
    }

    @Test func preAndCodeWhitespaceStrictlyPreserved() {
        let exactCode = """
        func calculateSum(a: Int, b: Int) -> Int {
            // Indented comment
            let result = a + b
            return result
        }
        """

        let htmlWithPre = """
        <div>
          <p>代码示例：</p>
          <pre><code class="swift">\(exactCode)</code></pre>
          <p>结束</p>
        </div>
        """

        let formatted = HTMLFormatter.format(htmlWithPre, indentString: "  ")

        #expect(formatted.contains(exactCode))
    }

    @Test func styleAndScriptPreserved() {
        let exactCSS = """
        :root {
          --custom-var: 42px;
        }
        """

        let html = "<head><style>\(exactCSS)</style></head>"
        let formatted = HTMLFormatter.format(html)

        #expect(formatted.contains(exactCSS))
    }

    @Test func nestedAndSequentialProtectedBlocksRestoration() {
        let snippet1 = "let a = 1 < 2 && 3 > 2;"
        let snippet2 = "/* nested style rule */\nbody > main { color: #333; }"
        let snippet3 = "<textarea>Line 1\n  Line 2\nLine 3</textarea>"

        let raw = """
        <html><head><style>\(snippet2)</style></head><body><pre><code>\(snippet1)</code></pre>\(snippet3)<!-- comment with > and < --></body></html>
        """

        let formatted = HTMLFormatter.format(raw)

        #expect(formatted.contains(snippet1))
        #expect(formatted.contains(snippet2))
        #expect(formatted.contains(snippet3))
        #expect(formatted.contains("<!-- comment with > and < -->"))
        #expect(!formatted.contains("___FOLIO_PROT_"))
        #expect(!formatted.contains("___FOLIO_INLINE_"))
    }
}
