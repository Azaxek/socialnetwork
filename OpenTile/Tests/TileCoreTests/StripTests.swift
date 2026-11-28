import XCTest
@testable import TileCore

final class StripTests: XCTestCase {
    private func strip(_ ids: [WindowID], width: Double = 500) -> Strip {
        var s = Strip()
        for id in ids { s.insertColumn(window: id, width: width) }
        return s
    }

    func testNewWindowLandsRightAfterFocused() {
        var s = strip([1, 2, 3])
        s.focus(1)
        s.insertColumn(window: 9, width: 300)
        XCTAssertEqual(s.allWindows, [1, 9, 2, 3])
        XCTAssertEqual(s.focusedWindow, 9)
        // Everything else keeps its size.
        XCTAssertEqual(s.columns.map(\.width), [500, 300, 500, 500])
    }

    func testInsertWithoutFocusKeepsFocusOnSameWindow() {
        var s = strip([1, 2])
        s.focus(2)
        s.insertColumn(window: 3, width: 100, at: 0, focus: false)
        XCTAssertEqual(s.allWindows, [3, 1, 2])
        XCTAssertEqual(s.focusedWindow, 2)
    }

    func testRemoveFocusedFallsBackToLeftNeighbour() {
        var s = strip([1, 2, 3])
        s.focus(2)
        XCTAssertTrue(s.remove(2))
        XCTAssertEqual(s.allWindows, [1, 3])
        XCTAssertEqual(s.focusedWindow, 1)
    }

    func testRemoveFirstFocusedGoesToNewFirst() {
        var s = strip([1, 2, 3])
        s.focus(1)
        s.remove(1)
        XCTAssertEqual(s.focusedWindow, 2)
    }

    func testRemoveUnfocusedKeepsFocus() {
        var s = strip([1, 2, 3])
        s.focus(3)
        s.remove(1)
        XCTAssertEqual(s.focusedWindow, 3)
        XCTAssertEqual(s.focusedColumn, 1)
    }

    func testRemoveLastWindowEmptiesStrip() {
        var s = strip([1])
        s.remove(1)
        XCTAssertTrue(s.isEmpty)
        XCTAssertNil(s.focusedWindow)
        XCTAssertFalse(s.remove(1))
    }

    func testFocusNavigation() {
        var s = strip([1, 2, 3])
        s.focus(1)
        XCTAssertFalse(s.focusLeft())
        XCTAssertTrue(s.focusRight())
        XCTAssertEqual(s.focusedWindow, 2)
        XCTAssertTrue(s.focusLast())
        XCTAssertFalse(s.focusRight())
        XCTAssertTrue(s.focusRight(wrap: true))
        XCTAssertEqual(s.focusedWindow, 1)
        XCTAssertTrue(s.focusLeft(wrap: true))
        XCTAssertEqual(s.focusedWindow, 3)
    }

    func testMoveSwapsColumns() {
        var s = strip([1, 2, 3])
        s.focus(1)
        XCTAssertTrue(s.moveRight())
        XCTAssertEqual(s.allWindows, [2, 1, 3])
        XCTAssertEqual(s.focusedWindow, 1)
        XCTAssertTrue(s.moveRight())
        XCTAssertFalse(s.moveRight())
        XCTAssertEqual(s.allWindows, [2, 3, 1])
        XCTAssertTrue(s.moveColumn(to: 0))
        XCTAssertEqual(s.allWindows, [1, 2, 3])
    }

    func testStackAndUnstack() {
        var s = strip([1, 2, 3])
        s.focus(2)
        XCTAssertTrue(s.stackIntoLeft())
        XCTAssertEqual(s.columns.count, 2)
        XCTAssertEqual(s.columns[0].windows, [1, 2])
        XCTAssertEqual(s.focusedWindow, 2)

        XCTAssertTrue(s.focusUp())
        XCTAssertEqual(s.focusedWindow, 1)
        XCTAssertFalse(s.focusUp())
        XCTAssertTrue(s.moveDown())
        XCTAssertEqual(s.columns[0].windows, [2, 1])
        XCTAssertEqual(s.focusedWindow, 1)

        XCTAssertTrue(s.unstack())
        XCTAssertEqual(s.columns.map(\.windows), [[2], [1], [3]])
        XCTAssertEqual(s.focusedWindow, 1)
        XCTAssertFalse(s.unstack())
    }

    func testMovingOutOfAStackCreatesColumn() {
        var s = strip([1, 2])
        s.focus(2)
        s.stackIntoLeft()
        XCTAssertTrue(s.moveLeft())
        XCTAssertEqual(s.columns.map(\.windows), [[2], [1]])
        XCTAssertEqual(s.focusedWindow, 2)
    }

    func testStackingFirstColumnIsNoop() {
        var s = strip([1, 2])
        s.focus(1)
        XCTAssertFalse(s.stackIntoLeft())
    }

    func testFullViewToggleAndExitOnFocusChange() {
        var s = strip([1, 2])
        s.focus(2)
        s.toggleFullView()
        XCTAssertEqual(s.fullView, 2)
        s.toggleFullView()
        XCTAssertNil(s.fullView)
        s.toggleFullView()
        s.focusLeft()
        XCTAssertNil(s.fullView)
    }

    func testRemovingFullViewWindowClearsIt() {
        var s = strip([1, 2])
        s.toggleFullView()
        s.remove(2)
        XCTAssertNil(s.fullView)
    }

    func testDuplicateInsertIgnored() {
        var s = strip([1, 2])
        s.insertColumn(window: 1, width: 10)
        s.insertIntoColumn(0, window: 2)
        XCTAssertEqual(s.allWindows, [1, 2])
    }

    func testCodableRoundTrip() throws {
        var s = strip([1, 2, 3])
        s.focus(2)
        s.stackIntoLeft()
        let data = try JSONEncoder().encode(s)
        XCTAssertEqual(try JSONDecoder().decode(Strip.self, from: data), s)
    }
}
