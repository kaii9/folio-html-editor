import Foundation
import Testing
@testable import FolioCore

@Suite struct ImageAssetHelperTests {

    @Test func testMimeTypeMappingCoversCommonFormatsAndFallback() {
        // Standard formats (lowercase, uppercase, leading dot)
        #expect(ImageAssetHelper.mimeType(forPathExtension: "png") == "image/png")
        #expect(ImageAssetHelper.mimeType(forPathExtension: "PNG") == "image/png")
        #expect(ImageAssetHelper.mimeType(forPathExtension: ".png") == "image/png")

        #expect(ImageAssetHelper.mimeType(forPathExtension: "jpg") == "image/jpeg")
        #expect(ImageAssetHelper.mimeType(forPathExtension: "jpeg") == "image/jpeg")
        #expect(ImageAssetHelper.mimeType(forPathExtension: ".JPG") == "image/jpeg")
        #expect(ImageAssetHelper.mimeType(forPathExtension: ".JPEG") == "image/jpeg")

        #expect(ImageAssetHelper.mimeType(forPathExtension: "gif") == "image/gif")
        #expect(ImageAssetHelper.mimeType(forPathExtension: ".GIF") == "image/gif")

        #expect(ImageAssetHelper.mimeType(forPathExtension: "svg") == "image/svg+xml")
        #expect(ImageAssetHelper.mimeType(forPathExtension: ".svg") == "image/svg+xml")

        #expect(ImageAssetHelper.mimeType(forPathExtension: "webp") == "image/webp")
        #expect(ImageAssetHelper.mimeType(forPathExtension: ".WEBP") == "image/webp")

        #expect(ImageAssetHelper.mimeType(forPathExtension: "avif") == "image/avif")
        #expect(ImageAssetHelper.mimeType(forPathExtension: ".avif") == "image/avif")

        // Fallbacks for unknown or other extensions
        #expect(ImageAssetHelper.mimeType(forPathExtension: "bmp") == "image/png")
        #expect(ImageAssetHelper.mimeType(forPathExtension: "tiff") == "image/png")
        #expect(ImageAssetHelper.mimeType(forPathExtension: "txt") == "image/png")
        #expect(ImageAssetHelper.mimeType(forPathExtension: "") == "image/png")
        #expect(ImageAssetHelper.mimeType(forPathExtension: "   ") == "image/png")
        #expect(ImageAssetHelper.mimeType(forPathExtension: ".unknown") == "image/png")
    }

    @Test func testBuildDataURIProducesValidBase64String() {
        let sampleBytes: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        let sampleData = Data(sampleBytes)
        let mime = "image/png"

        let uri = ImageAssetHelper.buildDataURI(mimeType: mime, data: sampleData)
        let expectedPrefix = "data:image/png;base64,"

        #expect(uri.hasPrefix(expectedPrefix))

        let base64Part = String(uri.dropFirst(expectedPrefix.count))
        let decodedData = Data(base64Encoded: base64Part)
        #expect(decodedData == sampleData)

        // Text / SVG example
        let svgData = Data("<svg xmlns='http://www.w3.org/2000/svg'></svg>".utf8)
        let svgURI = ImageAssetHelper.buildDataURI(mimeType: "image/svg+xml", data: svgData)
        #expect(svgURI.hasPrefix("data:image/svg+xml;base64,"))
        let svgBase64 = String(svgURI.dropFirst("data:image/svg+xml;base64,".count))
        #expect(Data(base64Encoded: svgBase64) == svgData)
    }

    @Test func testSanitizeAltTextStripsNewlinesAndClampsLength() {
        // Strips leading and trailing whitespace
        #expect(ImageAssetHelper.sanitizeAltText("   simple alt   ") == "simple alt")

        // Strips embedded newlines (\n, \r, \r\n)
        #expect(ImageAssetHelper.sanitizeAltText("Line1\nLine2") == "Line1Line2")
        #expect(ImageAssetHelper.sanitizeAltText("Line1\r\nLine2\rLine3") == "Line1Line2Line3")
        #expect(ImageAssetHelper.sanitizeAltText("  Header\nContent  ") == "HeaderContent")

        // Empty string
        #expect(ImageAssetHelper.sanitizeAltText("") == "")
        #expect(ImageAssetHelper.sanitizeAltText("   \n\r\n   ") == "")

        // Clamps length to at most 200 characters
        let exactly200 = String(repeating: "a", count: 200)
        #expect(ImageAssetHelper.sanitizeAltText(exactly200) == exactly200)

        let over200 = String(repeating: "b", count: 250)
        let sanitizedOver200 = ImageAssetHelper.sanitizeAltText(over200)
        #expect(sanitizedOver200.count == 200)
        #expect(sanitizedOver200 == String(repeating: "b", count: 200))

        // Newlines stripped before clamping
        let textWithNewlinesAndLength = String(repeating: "c", count: 100) + "\n\n" + String(repeating: "d", count: 150)
        let sanitizedCombo = ImageAssetHelper.sanitizeAltText(textWithNewlinesAndLength)
        #expect(sanitizedCombo.count == 200)
        #expect(sanitizedCombo == String(repeating: "c", count: 100) + String(repeating: "d", count: 100))
    }

    @Test func testWidthPercentageCSSClampsOutOfRangeValues() {
        // Below minimum (10)
        #expect(ImageAssetHelper.widthPercentageCSS(-10) == "10%")
        #expect(ImageAssetHelper.widthPercentageCSS(0) == "10%")
        #expect(ImageAssetHelper.widthPercentageCSS(5) == "10%")
        #expect(ImageAssetHelper.widthPercentageCSS(9) == "10%")

        // Lower boundary
        #expect(ImageAssetHelper.widthPercentageCSS(10) == "10%")

        // Normal in-range values
        #expect(ImageAssetHelper.widthPercentageCSS(25) == "25%")
        #expect(ImageAssetHelper.widthPercentageCSS(50) == "50%")
        #expect(ImageAssetHelper.widthPercentageCSS(75) == "75%")

        // Upper boundary
        #expect(ImageAssetHelper.widthPercentageCSS(100) == "100%")

        // Above maximum (100)
        #expect(ImageAssetHelper.widthPercentageCSS(101) == "100%")
        #expect(ImageAssetHelper.widthPercentageCSS(150) == "100%")
        #expect(ImageAssetHelper.widthPercentageCSS(999) == "100%")
    }
}
