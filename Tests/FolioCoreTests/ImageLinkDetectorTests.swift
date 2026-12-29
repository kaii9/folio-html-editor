import Foundation
import Testing
@testable import FolioCore

@Suite struct ImageLinkDetectorTests {

    @Test func testIsImageURLRecognizesCommonImageExtensionsWithQueryAndDataURI() {
        // True cases
        #expect(ImageLinkDetector.isImageURL("https://example.com/image.gif"))
        #expect(ImageLinkDetector.isImageURL("/local/path/banner.webp"))
        #expect(ImageLinkDetector.isImageURL("https://assets.example.com/photo.png?v=1&width=800"))
        #expect(ImageLinkDetector.isImageURL("assets/icons.svg#icon-user"))
        #expect(ImageLinkDetector.isImageURL("data:image/png;base64,iVBORw0KGgoAAAANSUhEUg=="))
        #expect(ImageLinkDetector.isImageURL("data:image/webp;base64,UklGRiQAAABXRUJQVlA4IBgAAAAwAQCdASoBAAEAAQAcJaQAA3AA/v39gAA="))
        #expect(ImageLinkDetector.isImageURL("pic.jpeg"))
        #expect(ImageLinkDetector.isImageURL("hero.avif"))
        #expect(ImageLinkDetector.isImageURL("graphic.bmp"))

        // False cases
        #expect(!ImageLinkDetector.isImageURL("https://example.com/index.html"))
        #expect(!ImageLinkDetector.isImageURL("docs/README.md"))
        #expect(!ImageLinkDetector.isImageURL("https://example.com/blog/2026/how-to-code"))
        #expect(!ImageLinkDetector.isImageURL("https://example.com/download.zip?file=test"))
        #expect(!ImageLinkDetector.isImageURL(""))
        #expect(!ImageLinkDetector.isImageURL("   "))
    }

    @Test func testSuggestedFilenameExtractsDecodedNameFromRemoteAndLocalURL() {
        let name1 = ImageLinkDetector.suggestedFilename(for: "https://assets.zouht.com/img/blog/4399-04.gif")
        #expect(name1 == "4399-04.gif")

        let name2 = ImageLinkDetector.suggestedFilename(for: "assets/%E6%BC%94%E7%A4%BA.png?t=1")
        #expect(name2 == "演示.png")

        let name3 = ImageLinkDetector.suggestedFilename(for: "/var/folders/k3/img.JPEG#preview")
        #expect(name3 == "img.JPEG")
    }

    @Test func testSuggestedFilenameHandlesDataURIAndAltFallback() {
        let nameWithAlt = ImageLinkDetector.suggestedFilename(
            for: "data:image/webp;base64,AAA",
            alt: "cat 命令演示"
        )
        #expect(nameWithAlt == "cat 命令演示.webp")

        let nameWithoutAlt = ImageLinkDetector.suggestedFilename(
            for: "data:image/png;base64,iVBORw0KGgoAAAANSUhEUg=="
        )
        #expect(nameWithoutAlt == "image.png")

        let nameEmptyAlt = ImageLinkDetector.suggestedFilename(
            for: "data:image/png;base64,iVBORw0KGgoAAAANSUhEUg==",
            alt: "   "
        )
        #expect(nameEmptyAlt == "image.png")

        let nameSvgWithAlt = ImageLinkDetector.suggestedFilename(
            for: "data:image/svg+xml;base64,PHN2Zz48L3N2Zz4=",
            alt: "架构图"
        )
        #expect(nameSvgWithAlt == "架构图.svg")
    }

    @Test func testSuggestedFilenameSanitizesPathSeparatorsAndNewlines() {
        let badAlt1 = "../../etc/pass:wd\nfile"
        let sanitized1 = ImageLinkDetector.suggestedFilename(for: "data:image/png;base64,AAA", alt: badAlt1)
        #expect(!sanitized1.contains("/"))
        #expect(!sanitized1.contains("\\"))
        #expect(!sanitized1.contains(":"))
        #expect(!sanitized1.contains("\n"))
        #expect(!sanitized1.contains("\r"))
        #expect(!sanitized1.hasPrefix(".."))
        #expect(sanitized1 == "etcpasswdfile.png")

        let badAlt2 = "folder/sub:name\r\ntest"
        let sanitized2 = ImageLinkDetector.suggestedFilename(for: "https://example.com/api/unknown-format", alt: badAlt2)
        #expect(!sanitized2.contains("/"))
        #expect(!sanitized2.contains(":"))
        #expect(!sanitized2.contains("\r"))
        #expect(!sanitized2.contains("\n"))
        #expect(sanitized2.hasSuffix(".png"))
        #expect(sanitized2 == "foldersubnametest.png")
    }
}
