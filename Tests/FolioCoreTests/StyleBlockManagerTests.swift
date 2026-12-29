import Testing
@testable import FolioCore

@Suite struct StyleBlockManagerTests {

    @Test func extractStyleBlocks() {
        let headSection = """
        <head>
          <meta charset="utf-8">
          <style id="theme-vars">
            :root { --bg: #fff; }
          </style>
          <title>测试</title>
          <style type="text/css">
            body { margin: 0; }
          </style>
        </head>
        """

        let blocks = StyleBlockManager.extractStyleBlocks(from: headSection)
        #expect(blocks.count == 2)

        #expect(blocks[0].id == "theme-vars")
        #expect(blocks[0].css.contains("--bg: #fff;"))

        #expect(blocks[1].id == "style-1")
        #expect(blocks[1].css.contains("body { margin: 0; }"))
    }

    @Test func replaceStyleBlock() {
        let headSection = """
        <head>
          <style id="base">:root { --accent: blue; }</style>
          <style id="components">.btn { padding: 4px; }</style>
        </head>
        """

        let updated = StyleBlockManager.replaceStyleBlock(
            in: headSection,
            at: 1,
            with: ".btn { padding: 8px; border-radius: 4px; }"
        )

        #expect(updated.contains("<style id=\"base\">:root { --accent: blue; }</style>"))
        #expect(updated.contains("<style id=\"components\">.btn { padding: 8px; border-radius: 4px; }</style>"))
        #expect(!updated.contains("padding: 4px;"))
    }

    @Test func appendStyleBlock() {
        let headSection = "<head><meta charset=\"utf-8\"><title>页面</title></head>"
        let updated = StyleBlockManager.appendStyleBlock(to: headSection, css: "body { background: #000; }", id: "dark-mode")

        #expect(updated.contains("<style id=\"dark-mode\">"))
        #expect(updated.contains("body { background: #000; }"))
        #expect(updated.hasSuffix("</head>"))
    }

    @Test func testExtractAndUpdateRootVariables() {
        let headSection = """
        <head>
          <meta charset="utf-8">
          <style id="theme-vars">
            :root { --bg: #ffffff; --accent: #0071e3; --radius: 8px; }
            @media (prefers-color-scheme: dark) { :root { --bg: #1c1c1e; } }
          </style>
        </head>
        """

        let vars = StyleBlockManager.extractRootVariables(from: headSection)
        #expect(vars.count == 3)

        let bgVar = vars.first(where: { $0.name == "--bg" })
        #expect(bgVar != nil)
        #expect(bgVar?.value == "#ffffff")
        #expect(bgVar?.isColor == true)

        let accentVar = vars.first(where: { $0.name == "--accent" })
        #expect(accentVar != nil)
        #expect(accentVar?.value == "#0071e3")
        #expect(accentVar?.isColor == true)

        let radiusVar = vars.first(where: { $0.name == "--radius" })
        #expect(radiusVar != nil)
        #expect(radiusVar?.value == "8px")
        #expect(radiusVar?.isColor == false)

        let updatedHead = StyleBlockManager.updateRootVariable(in: headSection, name: "--accent", newValue: "#2563eb")
        #expect(updatedHead.contains("--accent: #2563eb;"))
        #expect(updatedHead.contains("@media (prefers-color-scheme: dark) { :root { --bg: #1c1c1e; } }"))
        #expect(!updatedHead.contains("--accent: #0071e3;"))
    }

    @Test func testUpsertClassRuleUpdatesExistingAndAppendsNew() {
        let headSection = """
        <head>
          <style>
            .card { padding: 12px; }
          </style>
        </head>
        """

        // 1. Update existing .card rule
        let updated = StyleBlockManager.upsertClassRule(
            in: headSection,
            className: "card",
            declarations: ["padding": "20px", "border-radius": "12px"]
        )
        #expect(updated.contains("padding: 20px"))
        #expect(updated.contains("border-radius: 12px"))

        // 2. Append new rule to existing <style>
        let withCallout = StyleBlockManager.upsertClassRule(
            in: updated,
            className: "callout-custom",
            declarations: ["background-color": "#f0f0f0"]
        )
        #expect(withCallout.contains(".callout-custom {"))
        #expect(withCallout.contains("background-color: #f0f0f0;"))
        #expect(withCallout.contains("</style>"))

        // 3. Upsert into empty <head></head>
        let emptyHead = "<head></head>"
        let created = StyleBlockManager.upsertClassRule(
            in: emptyHead,
            className: "banner",
            declarations: ["margin": "0px"]
        )
        #expect(created.contains("<style>"))
        #expect(created.contains(".banner {"))
        #expect(created.contains("margin: 0px;"))
        #expect(created.contains("</style>"))
    }

    @Test func testCSSVariableColorDetection() {
        #expect(StyleBlockManager.isColorValue("#fff"))
        #expect(StyleBlockManager.isColorValue("#ffffff"))
        #expect(StyleBlockManager.isColorValue("#ffffff80"))
        #expect(StyleBlockManager.isColorValue("rgb(255, 0, 0)"))
        #expect(StyleBlockManager.isColorValue("rgba(0, 0, 0, 0.5)"))
        #expect(StyleBlockManager.isColorValue("hsl(120, 100%, 50%)"))
        #expect(StyleBlockManager.isColorValue("hsla(120, 100%, 50%, 0.8)"))
        #expect(!StyleBlockManager.isColorValue("16px"))
        #expect(!StyleBlockManager.isColorValue("bold"))
        #expect(!StyleBlockManager.isColorValue("sans-serif"))
    }
}
