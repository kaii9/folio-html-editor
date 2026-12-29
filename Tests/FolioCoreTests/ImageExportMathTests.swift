import Testing
@testable import FolioCore

@Suite struct ImageExportMathTests {

    @Test func testClampedScaleBounds() {
        #expect(ImageExportMath.clampedScale(0.5) == 1.0)
        #expect(ImageExportMath.clampedScale(-1.0) == 1.0)
        #expect(ImageExportMath.clampedScale(0.0) == 1.0)
        #expect(ImageExportMath.clampedScale(1.0) == 1.0)
        #expect(ImageExportMath.clampedScale(2.0) == 2.0)
        #expect(ImageExportMath.clampedScale(2.5) == 2.5)
        #expect(ImageExportMath.clampedScale(3.0) == 3.0)
        #expect(ImageExportMath.clampedScale(3.1) == 3.0)
        #expect(ImageExportMath.clampedScale(10.0) == 3.0)
    }

    @Test func testComputeVerticalTilesSingleAndMultiPage() {
        // Short page (single tile)
        let shortTiles = ImageExportMath.computeVerticalTiles(
            contentWidth: 800,
            contentHeight: 600,
            viewportHeight: 800
        )
        #expect(shortTiles.count == 1)
        #expect(shortTiles[0].x == 0.0)
        #expect(shortTiles[0].y == 0.0)
        #expect(shortTiles[0].width == 800.0)
        #expect(shortTiles[0].height == 600.0)

        // Long page (height = 5200, viewportHeight = 800)
        let longTiles = ImageExportMath.computeVerticalTiles(
            contentWidth: 1024,
            contentHeight: 5200,
            viewportHeight: 800
        )
        #expect(longTiles.count == 7)

        var expectedY = 0.0
        for tile in longTiles {
            #expect(tile.x == 0.0)
            #expect(tile.width == 1024.0)
            #expect(tile.y == expectedY)
            #expect(tile.height > 0.0)
            expectedY += tile.height
        }
        #expect(expectedY == 5200.0)

        if let lastTile = longTiles.last {
            #expect(lastTile.y + lastTile.height == 5200.0)
            #expect(lastTile.height == 400.0)
        }
    }

    @Test func testComputeVerticalTilesCapsAtMaxTotalHeight() {
        let maxTotal = ImageExportMath.defaultMaxTotalHeight
        let tiles = ImageExportMath.computeVerticalTiles(
            contentWidth: 800,
            contentHeight: 100000,
            viewportHeight: 800,
            maxTotalHeight: maxTotal
        )
        #expect(!tiles.isEmpty)

        let totalCoveredHeight = tiles.reduce(0.0) { $0 + $1.height }
        #expect(totalCoveredHeight == maxTotal)

        if let lastTile = tiles.last {
            #expect(lastTile.y + lastTile.height == maxTotal)
        }
    }

    @Test func testComputeVerticalTilesHandlesInvalidDimensions() {
        #expect(ImageExportMath.computeVerticalTiles(contentWidth: 0, contentHeight: 1000, viewportHeight: 800).isEmpty)
        #expect(ImageExportMath.computeVerticalTiles(contentWidth: -100, contentHeight: 1000, viewportHeight: 800).isEmpty)
        #expect(ImageExportMath.computeVerticalTiles(contentWidth: 800, contentHeight: 0, viewportHeight: 800).isEmpty)
        #expect(ImageExportMath.computeVerticalTiles(contentWidth: 800, contentHeight: -500, viewportHeight: 800).isEmpty)
        #expect(ImageExportMath.computeVerticalTiles(contentWidth: 0, contentHeight: 0, viewportHeight: 800).isEmpty)
        #expect(ImageExportMath.computeVerticalTiles(contentWidth: -10, contentHeight: -10, viewportHeight: 800).isEmpty)
    }
}
