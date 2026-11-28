import Foundation

/// How the row scrolls when focus moves to a column that is not fully visible.
public enum ScrollMode: String, Codable, CaseIterable, Sendable {
    /// Scroll just enough to bring the focused column fully on screen.
    case keepVisible
    /// Always put the focused column in the middle of the screen.
    case center
    /// Leave the row alone while the focused column is visible; center it when it is not.
    case centerWhenOffscreen

    public var title: String {
        switch self {
        case .keepVisible: return "Scroll just enough"
        case .center: return "Always center"
        case .centerWhenOffscreen: return "Center when off screen"
        }
    }
}

public struct LayoutSettings: Equatable, Sendable {
    /// Space between windows.
    public var gap: Double = 10
    /// Space between windows and the screen edges.
    public var outerGap: Double = 10
    /// How many points of an off-screen window stay visible at the screen edge.
    public var peek: Double = 12
    public var scrollMode: ScrollMode = .keepVisible

    public init(gap: Double = 10, outerGap: Double = 10, peek: Double = 12, scrollMode: ScrollMode = .keepVisible) {
        self.gap = gap
        self.outerGap = outerGap
        self.peek = peek
        self.scrollMode = scrollMode
    }
}

/// Where windows that scroll out of view can be parked on one display.
public struct ParkingContext: Equatable, Sendable {
    /// The full bounds of the display (including menu bar and Dock areas).
    public var screen: Rect
    /// Another display touches the left edge, so windows must not hang over it.
    public var leftBlocked: Bool
    /// Another display touches the right edge.
    public var rightBlocked: Bool

    public init(screen: Rect, leftBlocked: Bool = false, rightBlocked: Bool = false) {
        self.screen = screen
        self.leftBlocked = leftBlocked
        self.rightBlocked = rightBlocked
    }
}

public enum LayoutEngine {
    // MARK: Widths

    /// Width of a column that takes `fraction` of the usable screen width, such that
    /// e.g. two 1/2 columns or three 1/3 columns fit exactly with gaps between them.
    public static func width(forFraction fraction: Double, viewportWidth: Double, settings: LayoutSettings) -> Double {
        let usable = viewportWidth - 2 * settings.outerGap + settings.gap
        return clampWidth(fraction * usable - settings.gap, viewportWidth: viewportWidth, settings: settings)
    }

    public static func maxWidth(viewportWidth: Double, settings: LayoutSettings) -> Double {
        max(50, viewportWidth - 2 * settings.outerGap)
    }

    public static func clampWidth(_ width: Double, viewportWidth: Double, settings: LayoutSettings) -> Double {
        min(max(width, 120), maxWidth(viewportWidth: viewportWidth, settings: settings))
    }

    /// The next preset width when cycling (wraps around).
    public static func nextPresetWidth(
        current: Double, presets: [Double], viewportWidth: Double, settings: LayoutSettings, forward: Bool = true
    ) -> Double {
        let widths = Array(Set(presets.filter { $0 > 0 }
            .map { width(forFraction: $0, viewportWidth: viewportWidth, settings: settings).rounded() }))
            .sorted()
        guard !widths.isEmpty else { return current }
        let tolerance = 2.0
        if forward {
            return widths.first(where: { $0 > current + tolerance }) ?? widths[0]
        } else {
            return widths.last(where: { $0 < current - tolerance }) ?? widths[widths.count - 1]
        }
    }

    // MARK: Row geometry

    /// X position of each column's left edge, measured from the start of the row.
    public static func columnOrigins(_ strip: Strip, settings: LayoutSettings) -> [Double] {
        var x = settings.outerGap
        var result: [Double] = []
        result.reserveCapacity(strip.columns.count)
        for column in strip.columns {
            result.append(x)
            x += column.width + settings.gap
        }
        return result
    }

    /// Total width of the row, including the outer gaps on both ends.
    public static func contentWidth(_ strip: Strip, settings: LayoutSettings) -> Double {
        guard !strip.columns.isEmpty else { return 0 }
        let widths = strip.columns.reduce(0) { $0 + $1.width }
        return 2 * settings.outerGap + widths + settings.gap * Double(strip.columns.count - 1)
    }

    public static func clampOffset(_ offset: Double, strip: Strip, viewportWidth: Double, settings: LayoutSettings) -> Double {
        let maxOffset = max(0, contentWidth(strip, settings: settings) - viewportWidth)
        return min(max(offset, 0), maxOffset)
    }

    /// The scroll offset that brings the focused column into view according to the scroll mode.
    public static func revealOffset(_ strip: Strip, viewportWidth: Double, settings: LayoutSettings) -> Double {
        guard !strip.columns.isEmpty else { return 0 }
        let origins = columnOrigins(strip, settings: settings)
        let f = strip.focusedColumn
        let left = origins[f]
        let width = strip.columns[f].width
        let current = strip.scrollOffset

        let alignLeft = left - settings.outerGap
        let alignRight = left + width + settings.outerGap - viewportWidth
        let centered = left + width / 2 - viewportWidth / 2

        let fullyVisible = left - settings.outerGap >= current - 0.5
            && left + width + settings.outerGap <= current + viewportWidth + 0.5

        switch settings.scrollMode {
        case .center:
            return centered
        case .centerWhenOffscreen:
            if fullyVisible {
                return clampOffset(current, strip: strip, viewportWidth: viewportWidth, settings: settings)
            }
            return clampOffset(centered, strip: strip, viewportWidth: viewportWidth, settings: settings)
        case .keepVisible:
            var offset = current
            if width + 2 * settings.outerGap >= viewportWidth || left - settings.outerGap < current {
                offset = alignLeft
            } else if alignRight > current {
                offset = alignRight
            }
            return clampOffset(offset, strip: strip, viewportWidth: viewportWidth, settings: settings)
        }
    }

    /// The scroll offset that puts the focused column in the middle of the screen.
    public static func centerOffset(_ strip: Strip, viewportWidth: Double, settings: LayoutSettings) -> Double {
        guard !strip.columns.isEmpty else { return 0 }
        let origins = columnOrigins(strip, settings: settings)
        let f = strip.focusedColumn
        return origins[f] + strip.columns[f].width / 2 - viewportWidth / 2
    }

    /// Index of the column whose centre is closest to the centre of the viewport.
    public static func columnNearestCenter(_ strip: Strip, viewportWidth: Double, settings: LayoutSettings) -> Int? {
        guard !strip.columns.isEmpty else { return nil }
        let origins = columnOrigins(strip, settings: settings)
        let center = strip.scrollOffset + viewportWidth / 2
        var best = 0
        var bestDistance = Double.infinity
        for (i, column) in strip.columns.enumerated() {
            let d = abs(origins[i] + column.width / 2 - center)
            if d < bestDistance {
                bestDistance = d
                best = i
            }
        }
        return best
    }

    /// Heights of the windows in a column, honouring per-window fractions.
    public static func rowHeights(_ column: Column, available: Double, gap: Double) -> [Double] {
        let n = column.count
        guard n > 0 else { return [] }
        let usable = max(0, available - gap * Double(n - 1))
        let explicit = column.heightFractions.compactMap { $0 }.map { min(max($0, 0.05), 1) }
        let unsetCount = n - explicit.count
        let remaining = 1 - explicit.reduce(0, +)
        let share = unsetCount > 0 ? max(remaining, 0.15 * Double(unsetCount)) / Double(unsetCount) : 0
        let weights = column.heightFractions.map { f -> Double in
            if let f { return min(max(f, 0.05), 1) }
            return share
        }
        let total = weights.reduce(0, +)
        return weights.map { usable * $0 / total }
    }

    // MARK: Frames

    /// Computes a frame for every window in the row.
    ///
    /// - Parameters:
    ///   - viewport: the usable area of the display (menu bar and Dock excluded).
    ///   - parking: where off-screen windows may be parked; nil means anywhere.
    public static func frames(
        for strip: Strip, viewport: Rect, settings: LayoutSettings, parking: ParkingContext? = nil
    ) -> [WindowID: Rect] {
        var result: [WindowID: Rect] = [:]
        guard !strip.columns.isEmpty else { return result }

        let origins = columnOrigins(strip, settings: settings)
        let top = viewport.minY + settings.outerGap
        let available = max(50, viewport.height - 2 * settings.outerGap)
        let maxW = maxWidth(viewportWidth: viewport.width, settings: settings)

        for (i, column) in strip.columns.enumerated() {
            let x = viewport.minX + origins[i] - strip.scrollOffset
            let width = min(column.width, maxW)
            let heights = rowHeights(column, available: available, gap: settings.gap)
            var y = top
            for (r, id) in column.windows.enumerated() {
                let frame = Rect(x: x, y: y, width: width, height: heights[r])
                result[id] = park(frame, viewport: viewport, settings: settings, parking: parking)
                y += heights[r] + settings.gap
            }
        }

        if let full = strip.fullView, result[full] != nil {
            result[full] = viewport.insetBy(dx: settings.outerGap, dy: settings.outerGap)
        }
        return result
    }

    /// Keeps windows that scrolled out of view from wandering off into nowhere (or onto
    /// a neighbouring display): they wait at the screen edge with a sliver showing.
    static func park(_ frame: Rect, viewport: Rect, settings: LayoutSettings, parking: ParkingContext?) -> Rect {
        let screen = parking?.screen ?? viewport
        let peek = max(1, settings.peek)
        var f = frame

        let crossesLeft = f.minX < screen.minX
        let crossesRight = f.maxX > screen.maxX

        if crossesLeft {
            if parking?.leftBlocked == true {
                return parkBelow(f, screen: screen, x: screen.minX, peek: peek)
            }
            f.x = max(f.x, screen.minX + peek - f.width)
        }
        if crossesRight {
            if parking?.rightBlocked == true {
                return parkBelow(f, screen: screen, x: screen.maxX - f.width, peek: peek)
            }
            f.x = min(f.x, screen.maxX - peek)
        }
        return f
    }

    private static func parkBelow(_ frame: Rect, screen: Rect, x: Double, peek: Double) -> Rect {
        var f = frame
        f.x = min(max(x, screen.minX), screen.maxX - min(f.width, screen.width))
        f.y = screen.maxY - peek
        return f
    }
}
