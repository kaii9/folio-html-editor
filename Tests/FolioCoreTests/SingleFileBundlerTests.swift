import Foundation
import Testing
@testable import FolioCore

@Suite struct SingleFileBundlerTests {

    @Test func testBundlesLocalImageCSSWithNestedURLAndJSIntoSingleFile() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("SingleFileBundlerTest-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let stylesDir = tempDir.appendingPathComponent("styles")
        let assetsDir = tempDir.appendingPathComponent("assets")
        try FileManager.default.createDirectory(at: stylesDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: assetsDir, withIntermediateDirectories: true)

        let dummyPNG = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        try dummyPNG.write(to: tempDir.appendingPathComponent("图片.png"))
        try dummyPNG.write(to: assetsDir.appendingPathComponent("bg.png"))

        let cssContent = "body { background: url('../assets/bg.png'); color: #333; }"
        try cssContent.write(to: stylesDir.appendingPathComponent("main.css"), atomically: true, encoding: .utf8)

        let jsContent = "console.log('hello </script> world');"
        try jsContent.write(to: tempDir.appendingPathComponent("app.js"), atomically: true, encoding: .utf8)

        let originalHTML = """
        <!DOCTYPE html>
        <html>
        <head>
          <link rel="stylesheet" href="styles/main.css">
          <link rel="stylesheet" href="https://cdn.example.com/a.css">
        </head>
        <body>
          <img src="图片.png" alt="中文" class="photo" width="120">
          <img src="data:image/png;base64,AAAA" alt="inlined">
          <script src="app.js"></script>
        </body>
        </html>
        """

        let report = SingleFileBundler.bundle(html: originalHTML, baseDirectoryURL: tempDir)

        #expect(report.inlinedImageCount == 2)
        #expect(report.inlinedCSSCount == 1)
        #expect(report.inlinedJSCount == 1)
        #expect(report.skippedRemoteCount == 1)
        #expect(report.missingResources.isEmpty)

        #expect(report.bundledHTML.contains("data:image/png;base64,"))
        #expect(report.bundledHTML.contains("<style data-bundled-from=\"styles/main.css\">"))
        #expect(report.bundledHTML.contains("<script data-bundled-from=\"app.js\">"))
        #expect(report.bundledHTML.contains("<\\/script> world"))
        #expect(report.bundledHTML.contains("https://cdn.example.com/a.css"))
        #expect(report.bundledHTML.contains("alt=\"中文\""))
        #expect(report.bundledHTML.contains("class=\"photo\""))
        #expect(report.bundledHTML.contains("width=\"120\""))
        #expect(report.bundledHTML.contains("data:image/png;base64,AAAA"))
    }

    @Test func testRecordsMissingLocalResourcesWithoutCrashing() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("SingleFileBundlerTest-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let originalHTML = """
        <!DOCTYPE html>
        <html>
        <head>
          <link rel="stylesheet" href="missing-styles.css">
        </head>
        <body>
          <img src="missing-image.png" alt="Missing">
          <script src="missing-script.js"></script>
        </body>
        </html>
        """

        let report = SingleFileBundler.bundle(html: originalHTML, baseDirectoryURL: tempDir)

        #expect(report.inlinedImageCount == 0)
        #expect(report.inlinedCSSCount == 0)
        #expect(report.inlinedJSCount == 0)
        #expect(report.missingResources.contains("missing-styles.css"))
        #expect(report.missingResources.contains("missing-image.png"))
        #expect(report.missingResources.contains("missing-script.js"))

        #expect(report.bundledHTML.contains("<link rel=\"stylesheet\" href=\"missing-styles.css\">"))
        #expect(report.bundledHTML.contains("<img src=\"missing-image.png\" alt=\"Missing\">"))
        #expect(report.bundledHTML.contains("<script src=\"missing-script.js\"></script>"))
    }

    @Test func testRejectsParentDirectoryTraversalOutsideBaseDir() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("SingleFileBundlerTest-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let baseDir = tempDir.appendingPathComponent("base")
        let siblingDir = tempDir.appendingPathComponent("sibling")
        try FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: siblingDir, withIntermediateDirectories: true)

        let secretData = Data([0x01, 0x02, 0x03, 0x04])
        try secretData.write(to: siblingDir.appendingPathComponent("secret.png"))
        try "body { color: red; }".write(to: siblingDir.appendingPathComponent("secret.css"), atomically: true, encoding: .utf8)
        try "var secret = true;".write(to: siblingDir.appendingPathComponent("secret.js"), atomically: true, encoding: .utf8)

        let originalHTML = """
        <!DOCTYPE html>
        <html>
        <head>
          <link rel="stylesheet" href="../../etc/passwd">
          <link rel="stylesheet" href="../sibling/secret.css">
        </head>
        <body>
          <img src="../../etc/passwd" alt="passwd">
          <img src="../sibling/secret.png" alt="secret">
          <script src="../sibling/secret.js"></script>
        </body>
        </html>
        """

        let report = SingleFileBundler.bundle(html: originalHTML, baseDirectoryURL: baseDir)

        #expect(report.inlinedImageCount == 0)
        #expect(report.inlinedCSSCount == 0)
        #expect(report.inlinedJSCount == 0)
        #expect(report.missingResources.contains("../../etc/passwd"))
        #expect(report.missingResources.contains("../sibling/secret.css"))
        #expect(report.missingResources.contains("../sibling/secret.png"))
        #expect(report.missingResources.contains("../sibling/secret.js"))

        #expect(!report.bundledHTML.contains("body { color: red; }"))
        #expect(!report.bundledHTML.contains("var secret = true;"))
        #expect(report.bundledHTML.contains("<link rel=\"stylesheet\" href=\"../../etc/passwd\">"))
        #expect(report.bundledHTML.contains("<link rel=\"stylesheet\" href=\"../sibling/secret.css\">"))
        #expect(report.bundledHTML.contains("<img src=\"../../etc/passwd\" alt=\"passwd\">"))
        #expect(report.bundledHTML.contains("<img src=\"../sibling/secret.png\" alt=\"secret\">"))
        #expect(report.bundledHTML.contains("<script src=\"../sibling/secret.js\"></script>"))
    }

    @Test func testNilBaseDirectoryReturnsOriginalHTMLUnchanged() {
        let originalHTML = """
        <!DOCTYPE html>
        <html>
        <head>
          <link rel="stylesheet" href="styles.css">
          <link rel="stylesheet" href="https://cdn.example.com/app.css">
        </head>
        <body>
          <img src="avatar.png" alt="Avatar">
          <script src="main.js"></script>
        </body>
        </html>
        """

        let report = SingleFileBundler.bundle(html: originalHTML, baseDirectoryURL: nil)

        #expect(report.bundledHTML == originalHTML)
        #expect(report.inlinedImageCount == 0)
        #expect(report.inlinedCSSCount == 0)
        #expect(report.inlinedJSCount == 0)
        #expect(report.missingResources.isEmpty)
    }

    @Test func testInlinesStyleBlockRelativeURLs() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("SingleFileBundlerTest-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dummyPNG = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        try dummyPNG.write(to: tempDir.appendingPathComponent("banner.png"))

        let originalHTML = """
        <!DOCTYPE html>
        <html>
        <head>
          <style>
            .banner { background-image: url("banner.png"); }
          </style>
        </head>
        <body>
          <div class="banner"></div>
        </body>
        </html>
        """

        let report = SingleFileBundler.bundle(html: originalHTML, baseDirectoryURL: tempDir)

        #expect(report.inlinedImageCount == 1)
        #expect(report.inlinedCSSCount == 0)
        #expect(report.missingResources.isEmpty)
        #expect(report.bundledHTML.contains("data:image/png;base64,"))
    }
}
