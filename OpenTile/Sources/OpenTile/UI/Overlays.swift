import AppKit
import TileCore

/// A transparent, click-through panel that floats above normal windows on every Space.
@MainActor
func makeOverlayPanel() -> NSPanel {
    let panel = NSPanel(
        contentRect: NSRect(x: 0, y: 0, width: 10, height: 10),
        styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered, defer: false
    )
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.ignoresMouseEvents = true
    panel.level = .floating
    panel.isReleasedWhenClosed = false
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
    return panel
}

// MARK: - Focus ring

/// The coloured outline around the focused window.
@MainActor
final class FocusRing {
    private let panel = makeOverlayPanel()
    private let view = RingView()

    init() {
        // Normal window level, ordered right above the focused window: anything you
        // open on top of that window (System Settings, a dialog…) covers the ring too.
        panel.level = .normal
        panel.contentView = view
    }

    /// The ring's own window number, for diagnostics.
    var windowNumber: Int { panel.windowNumber }

    func show(around frame: Rect, of windowID: WindowID, settings: FocusRingSettings, animated: Bool) {
        guard settings.enabled else { return hide() }
        view.color = NSColor.configured(settings.color)
        view.lineWidth = settings.width
        view.cornerRadius = settings.cornerRadius
        view.needsDisplay = true

        let outset = settings.width
        let target = Coordinates.cocoa(frame).insetBy(dx: -outset, dy: -outset)
        if panel.isVisible && animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.15
                panel.animator().setFrame(target, display: true)
            }
        } else {
            panel.setFrame(target, display: true)
        }
        panel.order(.above, relativeTo: Int(windowID))
    }

    /// Re-stack the ring above its window (after that window was raised).
    func restack(above windowID: WindowID) {
        guard panel.isVisible else { return }
        panel.order(.above, relativeTo: Int(windowID))
    }

    func hide() {
        panel.orderOut(nil)
    }
}

private final class RingView: NSView {
    var color: NSColor = .systemOrange
    var lineWidth: Double = 4
    var cornerRadius: Double = 12

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: lineWidth / 2, dy: lineWidth / 2)
        let radius = cornerRadius + lineWidth / 2
        // A soft halo under a crisp, slightly translucent line.
        let halo = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        halo.lineWidth = lineWidth + 3
        color.withAlphaComponent(0.18).setStroke()
        halo.stroke()
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        path.lineWidth = lineWidth
        color.withAlphaComponent(0.9).setStroke()
        path.stroke()
    }
}

// MARK: - Minimap

/// A small map of the row at the bottom of the screen: one pill per column, the
/// focused one highlighted, and a bracket showing which part is on screen.
@MainActor
final class Minimap: NSObject {
    private let panel = makeOverlayPanel()
    private let view = MinimapView()
    private var hideTimer: Timer?

    override init() {
        super.init()
        panel.contentView = view
    }

    func show(strip: Strip, display: Display, settings: LayoutSettings, accent: NSColor, duration: Double) {
        guard strip.columns.count > 0 else { return hide() }
        let content = LayoutEngine.contentWidth(strip, settings: settings)
        view.model = MinimapView.Model(
            columns: strip.columns.map(\.width),
            focused: strip.focusedColumn,
            origins: LayoutEngine.columnOrigins(strip, settings: settings),
            contentWidth: max(content, display.visible.width),
            viewportStart: strip.scrollOffset,
            viewportWidth: display.visible.width
        )
        view.accent = accent
        view.needsDisplay = true

        let size = NSSize(width: min(320, max(120, Double(strip.columns.count) * 34)), height: 22)
        let visible = Coordinates.cocoa(display.visible)
        let frame = NSRect(x: visible.midX - size.width / 2, y: visible.minY + 14, width: size.width, height: size.height)
        panel.setFrame(frame, display: true)
        panel.alphaValue = 1
        panel.orderFrontRegardless()

        hideTimer?.invalidate()
        let t = Timer(timeInterval: duration, target: self, selector: #selector(fadeOut), userInfo: nil, repeats: false)
        RunLoop.main.add(t, forMode: .common)
        hideTimer = t
    }

    @objc private func fadeOut() {
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.25
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                if self?.panel.alphaValue == 0 { self?.panel.orderOut(nil) }
            }
        })
    }

    func hide() {
        hideTimer?.invalidate()
        panel.orderOut(nil)
    }
}

private final class MinimapView: NSView {
    struct Model {
        var columns: [Double]
        var focused: Int
        var origins: [Double]
        var contentWidth: Double
        var viewportStart: Double
        var viewportWidth: Double
    }

    var model: Model?
    var accent: NSColor = .systemOrange

    override func draw(_ dirtyRect: NSRect) {
        let bg = NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        NSColor.black.withAlphaComponent(0.55).setFill()
        bg.fill()
        guard let m = model, m.contentWidth > 0 else { return }

        let inner = bounds.insetBy(dx: 10, dy: 6)
        let scale = inner.width / m.contentWidth
        for (i, width) in m.columns.enumerated() {
            let x = inner.minX + m.origins[i] * scale
            let w = max(3, width * scale - 1.5)
            let pill = NSBezierPath(roundedRect: NSRect(x: x, y: inner.minY + 2, width: w, height: inner.height - 4),
                                    xRadius: 2, yRadius: 2)
            (i == m.focused ? accent : NSColor.white.withAlphaComponent(0.45)).setFill()
            pill.fill()
        }
        let vx = inner.minX + max(0, m.viewportStart) * scale
        let vw = min(inner.maxX - vx, m.viewportWidth * scale)
        let bracket = NSBezierPath(roundedRect: NSRect(x: vx, y: inner.minY, width: max(4, vw), height: inner.height),
                                   xRadius: 3, yRadius: 3)
        bracket.lineWidth = 1.5
        NSColor.white.setStroke()
        bracket.stroke()
    }
}
