import AppKit
import TileCore

/// One physical display, with frames converted to the top-left-origin global
/// coordinate space used by the Accessibility API.
struct Display: Equatable {
    let id: CGDirectDisplayID
    /// Full bounds of the display.
    let frame: Rect
    /// Area not covered by the menu bar or the Dock.
    let visible: Rect

    static func == (a: Display, b: Display) -> Bool {
        a.id == b.id && a.frame == b.frame && a.visible == b.visible
    }

    /// All displays, left to right.
    @MainActor
    static func all() -> [Display] {
        NSScreen.screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                return nil
            }
            return Display(
                id: number.uint32Value,
                frame: Coordinates.topLeft(screen.frame),
                visible: Coordinates.topLeft(screen.visibleFrame)
            )
        }
        .sorted { ($0.frame.minX, $0.frame.minY) < ($1.frame.minX, $1.frame.minY) }
    }

    /// Where off-screen windows may wait without showing up on a neighbouring display.
    func parking(among displays: [Display]) -> ParkingContext {
        func verticallyOverlaps(_ other: Display) -> Bool {
            other.frame.minY < frame.maxY && frame.minY < other.frame.maxY
        }
        let others = displays.filter { $0.id != id }
        let left = others.contains { abs($0.frame.maxX - frame.minX) < 2 && verticallyOverlaps($0) }
        let right = others.contains { abs($0.frame.minX - frame.maxX) < 2 && verticallyOverlaps($0) }
        return ParkingContext(screen: frame, leftBlocked: left, rightBlocked: right)
    }
}

enum Coordinates {
    /// Height of the primary display, the pivot between Cocoa (bottom-left) and
    /// Quartz/AX (top-left) coordinates.
    @MainActor
    static var primaryHeight: Double {
        Double(NSScreen.screens.first?.frame.height ?? 0)
    }

    @MainActor
    static func topLeft(_ r: NSRect) -> Rect {
        Rect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }

    @MainActor
    static func cocoa(_ r: Rect) -> NSRect {
        NSRect(x: r.x, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }
}

extension Rect {
    init(_ r: CGRect) {
        self.init(x: Double(r.origin.x), y: Double(r.origin.y), width: Double(r.size.width), height: Double(r.size.height))
    }

    /// Whole points — what macOS stores for window frames anyway.
    var rounded: Rect {
        Rect(x: x.rounded(), y: y.rounded(), width: width.rounded(), height: height.rounded())
    }

    var cgRect: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }
}

extension NSColor {
    /// A colour from the config: "accent" (the macOS accent colour) or a hex string.
    static func configured(_ value: String) -> NSColor {
        if value.lowercased() == "accent" { return .controlAccentColor }
        return NSColor(hex: value) ?? .controlAccentColor
    }

    convenience init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6 || s.count == 8, let value = UInt64(s, radix: 16) else { return nil }
        let hasAlpha = s.count == 8
        let r = Double((value >> (hasAlpha ? 24 : 16)) & 0xFF) / 255
        let g = Double((value >> (hasAlpha ? 16 : 8)) & 0xFF) / 255
        let b = Double((value >> (hasAlpha ? 8 : 0)) & 0xFF) / 255
        let a = hasAlpha ? Double(value & 0xFF) / 255 : 1
        self.init(srgbRed: r, green: g, blue: b, alpha: a)
    }

    var hexString: String {
        guard let c = usingColorSpace(.sRGB) else { return "#0A84FF" }
        let r = Int((c.redComponent * 255).rounded())
        let g = Int((c.greenComponent * 255).rounded())
        let b = Int((c.blueComponent * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}

/// Runs `block` on the main actor after `seconds`.
func after(_ seconds: Double, _ block: @escaping @MainActor () -> Void) {
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
        MainActor.assumeIsolated { block() }
    }
}
