import XCTest
@testable import TileCore

final class LayoutEngineTests: XCTestCase {
    let viewport = Rect(x: 0, y: 25, width: 1000, height: 600)
    let settings = LayoutSettings(gap: 10, outerGap: 10, peek: 12, scrollMode: .keepVisible)

    private func strip(_ widths: [Double]) -> Strip {
        var s = Strip()
        for (i, w) in widths.enumerated() {
            s.insertColumn(window: WindowID(i + 1), width: w, at: i)
        }
        s.focusColumn(0)
        return s
    }

    func testFractionWidthsFitExactly() {
        let half = LayoutEngine.width(forFraction: 0.5, viewportWidth: 1000, settings: settings)
        XCTAssertEqual(half, 485, accuracy: 0.001)  // 10 + 485 + 10 + 485 + 10 = 1000
        let third = LayoutEngine.width(forFraction: 1.0 / 3.0, viewportWidth: 1000, settings: settings)
        XCTAssertEqual(3 * third + 4 * 10, 1000, accuracy: 0.001)
        let full = LayoutEngine.width(forFraction: 1, viewportWidth: 1000, settings: settings)
        XCTAssertEqual(full, 980, accuracy: 0.001)
    }

    func testCycleWidth() {
        let presets = [1.0 / 3.0, 0.5, 2.0 / 3.0, 1.0]
        var w = 485.0
        w = LayoutEngine.nextPresetWidth(current: w, presets: presets, viewportWidth: 1000, settings: settings)
        XCTAssertEqual(w, 650, accuracy: 1)
        w = LayoutEngine.nextPresetWidth(current: w, presets: presets, viewportWidth: 1000, settings: settings)
        XCTAssertEqual(w, 980, accuracy: 1)
        w = LayoutEngine.nextPresetWidth(current: w, presets: presets, viewportWidth: 1000, settings: settings)
        XCTAssertEqual(w, 320, accuracy: 1)  // wraps
        w = LayoutEngine.nextPresetWidth(current: w, presets: presets, viewportWidth: 1000, settings: settings, forward: false)
        XCTAssertEqual(w, 980, accuracy: 1)
    }

    func testFramesSideBySide() {
        let s = strip([485, 485])
        let frames = LayoutEngine.frames(for: s, viewport: viewport, settings: settings)
        XCTAssertEqual(frames[1], Rect(x: 10, y: 35, width: 485, height: 580))
        XCTAssertEqual(frames[2], Rect(x: 505, y: 35, width: 485, height: 580))
    }

    func testKeepVisibleScrollsJustEnough() {
        var s = strip([485, 485, 485])
        s.focusColumn(2)
        let offset = LayoutEngine.revealOffset(s, viewportWidth: 1000, settings: settings)
        // Third column right edge (10 + 3*485 + 2*10 = 1485) plus outer gap must hit 1000.
        XCTAssertEqual(offset, 495, accuracy: 0.001)

        s.scrollOffset = offset
        s.focusColumn(1)
        // Column 2 is fully visible at this offset: nothing moves.
        XCTAssertEqual(LayoutEngine.revealOffset(s, viewportWidth: 1000, settings: settings), 495, accuracy: 0.001)

        s.focusColumn(0)
        XCTAssertEqual(LayoutEngine.revealOffset(s, viewportWidth: 1000, settings: settings), 0, accuracy: 0.001)
    }

    func testOffsetIsClampedWhenRowFits() {
        var s = strip([300, 300])
        s.scrollOffset = 200
        XCTAssertEqual(LayoutEngine.revealOffset(s, viewportWidth: 1000, settings: settings), 0)
    }

    func testCenterMode() {
        var settings = self.settings
        settings.scrollMode = .center
        var s = strip([400, 400, 400])
        s.focusColumn(1)
        // Column 1 spans 420...820, centre 620.
        XCTAssertEqual(LayoutEngine.revealOffset(s, viewportWidth: 1000, settings: settings), 120, accuracy: 0.001)
    }

    func testCenterWhenOffscreen() {
        var settings = self.settings
        settings.scrollMode = .centerWhenOffscreen
        var s = strip([400, 400, 400, 400])
        s.focusColumn(1)
        XCTAssertEqual(LayoutEngine.revealOffset(s, viewportWidth: 1000, settings: settings), 0)
        s.focusColumn(3)  // spans 1240...1640 → off screen → centred, then clamped to the row's end
        XCTAssertEqual(LayoutEngine.revealOffset(s, viewportWidth: 1000, settings: settings), 650, accuracy: 0.001)
    }

    func testOffscreenWindowsAreParkedWithAPeek() {
        var s = strip([800, 800, 800])
        s.scrollOffset = 0
        let frames = LayoutEngine.frames(for: s, viewport: viewport, settings: settings,
                                         parking: ParkingContext(screen: Rect(x: 0, y: 0, width: 1000, height: 650)))
        // Column 2 is partially visible: untouched. Column 3 (x=1630) is parked at 1000-12.
        XCTAssertEqual(frames[2]!.x, 820, accuracy: 0.001)
        XCTAssertEqual(frames[3]!.x, 988, accuracy: 0.001)

        s.focusColumn(2)
        s.scrollOffset = LayoutEngine.revealOffset(s, viewportWidth: 1000, settings: settings)
        let f2 = LayoutEngine.frames(for: s, viewport: viewport, settings: settings,
                                     parking: ParkingContext(screen: Rect(x: 0, y: 0, width: 1000, height: 650)))
        XCTAssertEqual(f2[1]!.maxX, 12, accuracy: 0.001)
    }

    func testBlockedEdgeParksBelowInsteadOfOnOtherDisplay() {
        let s = strip([800, 800])
        let parking = ParkingContext(screen: Rect(x: 0, y: 0, width: 1000, height: 650), rightBlocked: true)
        let frames = LayoutEngine.frames(for: s, viewport: viewport, settings: settings, parking: parking)
        let parked = frames[2]!
        XCTAssertLessThanOrEqual(parked.maxX, 1000.001)
        XCTAssertEqual(parked.y, 650 - 12, accuracy: 0.001)
    }

    func testStackedHeights() {
        var s = Strip()
        s.insertColumn(window: 1, width: 500)
        s.insertIntoColumn(0, window: 2)
        s.insertIntoColumn(0, window: 3)
        let frames = LayoutEngine.frames(for: s, viewport: viewport, settings: settings)
        // 580 available, two gaps → 560 / 3
        XCTAssertEqual(frames[1]!.height, 560.0 / 3, accuracy: 0.001)
        XCTAssertEqual(frames[2]!.y, frames[1]!.maxY + 10, accuracy: 0.001)
        XCTAssertEqual(frames[3]!.maxY, 615, accuracy: 0.001)
    }

    func testStackHeightFractions() {
        var column = Column(window: 1, width: 100, heightFraction: nil)
        column.insert(2, at: 1, heightFraction: 0.25)
        let heights = LayoutEngine.rowHeights(column, available: 410, gap: 10)
        XCTAssertEqual(heights[0], 300, accuracy: 0.001)
        XCTAssertEqual(heights[1], 100, accuracy: 0.001)
    }

    func testFullViewFillsViewport() {
        var s = strip([400, 400])
        s.focusColumn(1)
        s.toggleFullView()
        let frames = LayoutEngine.frames(for: s, viewport: viewport, settings: settings)
        XCTAssertEqual(frames[2], Rect(x: 10, y: 35, width: 980, height: 580))
    }

    func testNearestCenter() {
        var s = strip([400, 400, 400])
        s.scrollOffset = 100
        XCTAssertEqual(LayoutEngine.columnNearestCenter(s, viewportWidth: 1000, settings: settings), 1)
        s.scrollOffset = 900
        XCTAssertEqual(LayoutEngine.columnNearestCenter(s, viewportWidth: 1000, settings: settings), 2)
    }

    func testWideColumnIsClampedToScreen() {
        let s = strip([5000])
        let frames = LayoutEngine.frames(for: s, viewport: viewport, settings: settings)
        XCTAssertEqual(frames[1]!.width, 980)
    }
}
