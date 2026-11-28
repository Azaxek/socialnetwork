import Foundation

/// Identifier of a window (a CGWindowID on macOS).
public typealias WindowID = UInt32

/// A column in the row. Usually holds one window; several when windows are stacked.
public struct Column: Equatable, Codable, Sendable {
    public private(set) var windows: [WindowID]
    /// Optional fixed height (fraction of the column height) per window, parallel to `windows`.
    public private(set) var heightFractions: [Double?]
    /// Column width in points.
    public var width: Double
    /// Index into `windows` of the window that has focus inside this column.
    public var focusedRow: Int

    public init(window: WindowID, width: Double, heightFraction: Double? = nil) {
        self.windows = [window]
        self.heightFractions = [heightFraction]
        self.width = width
        self.focusedRow = 0
    }

    public var focusedWindow: WindowID { windows[focusedRow] }
    public var count: Int { windows.count }

    public mutating func insert(_ window: WindowID, at index: Int, heightFraction: Double? = nil) {
        let i = min(max(index, 0), windows.count)
        windows.insert(window, at: i)
        heightFractions.insert(heightFraction, at: i)
        if i <= focusedRow && windows.count > 1 { focusedRow += 1 }
    }

    @discardableResult
    public mutating func remove(at index: Int) -> (WindowID, Double?) {
        let removed = (windows.remove(at: index), heightFractions.remove(at: index))
        if index < focusedRow || focusedRow >= windows.count {
            focusedRow = max(0, focusedRow - 1)
        }
        return removed
    }

    public mutating func swapRows(_ a: Int, _ b: Int) {
        windows.swapAt(a, b)
        heightFractions.swapAt(a, b)
    }
}

/// The scrolling row of windows on one display.
///
/// The row is wider than the screen: columns sit side by side at their own widths,
/// and the viewport (`scrollOffset`) slides along it. All mutation here is pure
/// bookkeeping — turning this into window frames is `LayoutEngine`'s job.
public struct Strip: Equatable, Codable, Sendable {
    public private(set) var columns: [Column] = []
    public private(set) var focusedColumn: Int = 0
    /// Distance in points from the start of the row to the left edge of the viewport.
    public var scrollOffset: Double = 0
    /// Window currently shown in "full view" (temporarily filling the screen).
    public private(set) var fullView: WindowID?

    public init() {}

    public var isEmpty: Bool { columns.isEmpty }
    public var windowCount: Int { columns.reduce(0) { $0 + $1.count } }
    public var allWindows: [WindowID] { columns.flatMap(\.windows) }
    public var focusedWindow: WindowID? { columns.isEmpty ? nil : columns[focusedColumn].focusedWindow }

    public func location(of id: WindowID) -> (column: Int, row: Int)? {
        for (c, column) in columns.enumerated() {
            if let r = column.windows.firstIndex(of: id) { return (c, r) }
        }
        return nil
    }

    public func contains(_ id: WindowID) -> Bool { location(of: id) != nil }

    // MARK: Insertion & removal

    /// Adds a window in a new column. By default it lands right after the focused
    /// column, and nothing else changes size.
    public mutating func insertColumn(
        window: WindowID, width: Double, heightFraction: Double? = nil,
        at index: Int? = nil, focus: Bool = true
    ) {
        guard !contains(window) else { return }
        let i = min(max(index ?? (columns.isEmpty ? 0 : focusedColumn + 1), 0), columns.count)
        columns.insert(Column(window: window, width: width, heightFraction: heightFraction), at: i)
        if focus || columns.count == 1 {
            focusedColumn = i
            fullView = nil
        } else if i <= focusedColumn {
            focusedColumn += 1
        }
    }

    /// Adds a window to the bottom of an existing column (stacking).
    public mutating func insertIntoColumn(
        _ column: Int, window: WindowID, heightFraction: Double? = nil, focus: Bool = true
    ) {
        guard columns.indices.contains(column), !contains(window) else { return }
        columns[column].insert(window, at: columns[column].count, heightFraction: heightFraction)
        if focus {
            columns[column].focusedRow = columns[column].count - 1
            focusedColumn = column
            fullView = nil
        }
    }

    /// Removes a window. Focus falls back to the window you were on before it
    /// (the column to its left), which matches how new windows are inserted.
    @discardableResult
    public mutating func remove(_ id: WindowID) -> Bool {
        guard let (c, r) = location(of: id) else { return false }
        if fullView == id { fullView = nil }
        columns[c].remove(at: r)
        if columns[c].count == 0 {
            columns.remove(at: c)
            if c < focusedColumn || (c == focusedColumn && c > 0) {
                focusedColumn -= 1
            }
        }
        focusedColumn = columns.isEmpty ? 0 : min(max(focusedColumn, 0), columns.count - 1)
        return true
    }

    // MARK: Focus

    @discardableResult
    public mutating func focus(_ id: WindowID) -> Bool {
        guard let (c, r) = location(of: id) else { return false }
        let changed = c != focusedColumn || columns[c].focusedRow != r
        focusedColumn = c
        columns[c].focusedRow = r
        if fullView != nil && fullView != id { fullView = nil }
        return changed
    }

    @discardableResult
    public mutating func focusColumn(_ index: Int) -> Bool {
        guard columns.indices.contains(index), index != focusedColumn else { return false }
        focusedColumn = index
        fullView = nil
        return true
    }

    @discardableResult
    public mutating func focusLeft(wrap: Bool = false) -> Bool {
        if focusedColumn > 0 { return focusColumn(focusedColumn - 1) }
        return wrap ? focusColumn(columns.count - 1) : false
    }

    @discardableResult
    public mutating func focusRight(wrap: Bool = false) -> Bool {
        if focusedColumn < columns.count - 1 { return focusColumn(focusedColumn + 1) }
        return wrap ? focusColumn(0) : false
    }

    @discardableResult public mutating func focusFirst() -> Bool { focusColumn(0) }
    @discardableResult public mutating func focusLast() -> Bool { focusColumn(columns.count - 1) }

    @discardableResult
    public mutating func focusUp() -> Bool {
        guard !columns.isEmpty, columns[focusedColumn].focusedRow > 0 else { return false }
        columns[focusedColumn].focusedRow -= 1
        fullView = nil
        return true
    }

    @discardableResult
    public mutating func focusDown() -> Bool {
        guard !columns.isEmpty, columns[focusedColumn].focusedRow < columns[focusedColumn].count - 1 else {
            return false
        }
        columns[focusedColumn].focusedRow += 1
        fullView = nil
        return true
    }

    // MARK: Rearranging

    /// Moves the focused window one step left. A lone window swaps places with its
    /// neighbour; a window in a stack steps out into its own column on the left.
    @discardableResult
    public mutating func moveLeft() -> Bool { move(by: -1) }

    @discardableResult
    public mutating func moveRight() -> Bool { move(by: 1) }

    private mutating func move(by delta: Int) -> Bool {
        guard !columns.isEmpty else { return false }
        let c = focusedColumn
        if columns[c].count > 1 {
            let width = columns[c].width
            let (id, _) = columns[c].remove(at: columns[c].focusedRow)
            let target = delta < 0 ? c : c + 1
            columns.insert(Column(window: id, width: width), at: target)
            focusedColumn = target
            return true
        }
        let target = c + delta
        guard columns.indices.contains(target) else { return false }
        columns.swapAt(c, target)
        focusedColumn = target
        return true
    }

    /// Moves the focused column to a specific index (0-based).
    @discardableResult
    public mutating func moveColumn(to index: Int) -> Bool {
        guard !columns.isEmpty else { return false }
        let target = min(max(index, 0), columns.count - 1)
        guard target != focusedColumn else { return false }
        let col = columns.remove(at: focusedColumn)
        columns.insert(col, at: target)
        focusedColumn = target
        return true
    }

    @discardableResult
    public mutating func moveUp() -> Bool {
        guard !columns.isEmpty else { return false }
        let r = columns[focusedColumn].focusedRow
        guard r > 0 else { return false }
        columns[focusedColumn].swapRows(r, r - 1)
        columns[focusedColumn].focusedRow = r - 1
        return true
    }

    @discardableResult
    public mutating func moveDown() -> Bool {
        guard !columns.isEmpty else { return false }
        let r = columns[focusedColumn].focusedRow
        guard r < columns[focusedColumn].count - 1 else { return false }
        columns[focusedColumn].swapRows(r, r + 1)
        columns[focusedColumn].focusedRow = r + 1
        return true
    }

    /// Stacks the focused window at the bottom of the column on its left.
    @discardableResult
    public mutating func stackIntoLeft() -> Bool {
        guard focusedColumn > 0 else { return false }
        let c = focusedColumn
        let (id, fraction) = columns[c].remove(at: columns[c].focusedRow)
        var target = c - 1
        if columns[c].count == 0 {
            columns.remove(at: c)
        }
        columns[target].insert(id, at: columns[target].count, heightFraction: fraction)
        columns[target].focusedRow = columns[target].count - 1
        target = min(target, columns.count - 1)
        focusedColumn = target
        fullView = nil
        return true
    }

    /// Takes the focused window out of its stack into its own column on the right.
    @discardableResult
    public mutating func unstack() -> Bool {
        guard !columns.isEmpty, columns[focusedColumn].count > 1 else { return false }
        let c = focusedColumn
        let width = columns[c].width
        let (id, _) = columns[c].remove(at: columns[c].focusedRow)
        columns.insert(Column(window: id, width: width), at: c + 1)
        focusedColumn = c + 1
        fullView = nil
        return true
    }

    // MARK: Size

    public mutating func setWidth(column: Int, width: Double) {
        guard columns.indices.contains(column) else { return }
        columns[column].width = max(1, width)
    }

    public mutating func setFocusedWidth(_ width: Double) {
        setWidth(column: focusedColumn, width: width)
    }

    /// Makes every window in the focused column share the height equally again.
    public mutating func equalizeFocusedColumn() {
        guard !columns.isEmpty else { return }
        let ids = columns[focusedColumn].windows
        let focused = columns[focusedColumn].focusedRow
        var col = Column(window: ids[0], width: columns[focusedColumn].width)
        for id in ids.dropFirst() { col.insert(id, at: col.count) }
        col.focusedRow = focused
        columns[focusedColumn] = col
    }

    /// Full view: the focused window grows to the whole screen; toggling again
    /// slides it back into its spot.
    public mutating func toggleFullView() {
        guard let id = focusedWindow else { return }
        fullView = (fullView == id) ? nil : id
    }

    public mutating func exitFullView() { fullView = nil }
}
