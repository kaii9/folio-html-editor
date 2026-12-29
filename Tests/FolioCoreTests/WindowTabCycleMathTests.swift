import Foundation
import CoreGraphics
import Testing
@testable import FolioCore

@Suite struct WindowTabCycleMathTests {

    @Test func testNextTargetIDCyclesForwardAndBackwardAcrossMultipleWindows() {
        let windowIDs = ["win-A", "win-B", "win-C"]

        // Forward cycling
        #expect(WindowTabCycleMath.nextTargetID(orderedIDs: windowIDs, currentID: "win-A", backward: false) == "win-B")
        #expect(WindowTabCycleMath.nextTargetID(orderedIDs: windowIDs, currentID: "win-B", backward: false) == "win-C")
        #expect(WindowTabCycleMath.nextTargetID(orderedIDs: windowIDs, currentID: "win-C", backward: false) == "win-A")

        // Backward cycling
        #expect(WindowTabCycleMath.nextTargetID(orderedIDs: windowIDs, currentID: "win-A", backward: true) == "win-C")
        #expect(WindowTabCycleMath.nextTargetID(orderedIDs: windowIDs, currentID: "win-C", backward: true) == "win-B")
        #expect(WindowTabCycleMath.nextTargetID(orderedIDs: windowIDs, currentID: "win-B", backward: true) == "win-A")
    }

    @Test func testNextTargetIDReturnsNilForEmptyOrSingleWindow() {
        let empty: [String] = []
        #expect(WindowTabCycleMath.nextTargetID(orderedIDs: empty, currentID: nil, backward: false) == nil)
        #expect(WindowTabCycleMath.nextTargetID(orderedIDs: empty, currentID: "win-1", backward: true) == nil)

        let single = ["win-1"]
        #expect(WindowTabCycleMath.nextTargetID(orderedIDs: single, currentID: "win-1", backward: false) == nil)
        #expect(WindowTabCycleMath.nextTargetID(orderedIDs: single, currentID: "win-1", backward: true) == nil)
        #expect(WindowTabCycleMath.nextTargetID(orderedIDs: single, currentID: nil, backward: false) == nil)
    }

    @Test func testNextTargetIDHandlesUnknownCurrentID() {
        let windowIDs = ["win-1", "win-2", "win-3"]

        // nil currentID
        #expect(WindowTabCycleMath.nextTargetID(orderedIDs: windowIDs, currentID: nil, backward: false) == "win-1")
        #expect(WindowTabCycleMath.nextTargetID(orderedIDs: windowIDs, currentID: nil, backward: true) == "win-3")

        // unknown currentID
        #expect(WindowTabCycleMath.nextTargetID(orderedIDs: windowIDs, currentID: "unknown", backward: false) == "win-1")
        #expect(WindowTabCycleMath.nextTargetID(orderedIDs: windowIDs, currentID: "unknown", backward: true) == "win-3")
    }

    @Test func testIsPointInMergeDropZoneChecksTopBannerBoundsInScreenCoordinates() {
        // macOS screen frame: x: 100...900, y: 200...800 (width: 800, height: 600)
        // maxY = 800. Top banner height = 68 -> drop zone y: [732, 800], x: [100, 900]
        let frame = CGRect(x: 100, y: 200, width: 800, height: 600)

        // Inside drop zone
        #expect(WindowTabCycleMath.isPointInMergeDropZone(point: CGPoint(x: 500, y: 760), targetWindowFrame: frame, topBannerHeight: 68.0) == true)
        // Edge cases on boundaries
        #expect(WindowTabCycleMath.isPointInMergeDropZone(point: CGPoint(x: 100, y: 732), targetWindowFrame: frame, topBannerHeight: 68.0) == true)
        #expect(WindowTabCycleMath.isPointInMergeDropZone(point: CGPoint(x: 900, y: 800), targetWindowFrame: frame, topBannerHeight: 68.0) == true)

        // Below drop zone (inside window body)
        #expect(WindowTabCycleMath.isPointInMergeDropZone(point: CGPoint(x: 500, y: 700), targetWindowFrame: frame, topBannerHeight: 68.0) == false)
        #expect(WindowTabCycleMath.isPointInMergeDropZone(point: CGPoint(x: 500, y: 200), targetWindowFrame: frame, topBannerHeight: 68.0) == false)

        // Above window
        #expect(WindowTabCycleMath.isPointInMergeDropZone(point: CGPoint(x: 500, y: 801), targetWindowFrame: frame, topBannerHeight: 68.0) == false)

        // Left of window
        #expect(WindowTabCycleMath.isPointInMergeDropZone(point: CGPoint(x: 99, y: 760), targetWindowFrame: frame, topBannerHeight: 68.0) == false)

        // Right of window
        #expect(WindowTabCycleMath.isPointInMergeDropZone(point: CGPoint(x: 901, y: 760), targetWindowFrame: frame, topBannerHeight: 68.0) == false)
    }
}
