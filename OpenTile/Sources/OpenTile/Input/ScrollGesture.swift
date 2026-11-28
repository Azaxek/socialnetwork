import AppKit
import TileCore

/// Slide the row by scrolling (two fingers on the trackpad, or a mouse wheel) while
/// holding a modifier combination (⌃⌥ by default). Those scroll events are swallowed
/// so the app under the pointer doesn't scroll too.
@MainActor
final class ScrollGesture {
    var enabled = true
    var modifiers: Set<Modifier> = [.control, .option]
    /// Called with the pointer location (top-left global coordinates) and the
    /// horizontal delta in points.
    var onScroll: ((CGPoint, Double) -> Void)?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    var isRunning: Bool { tap != nil }

    /// Starts listening. Needs the Accessibility permission; returns false without it.
    @discardableResult
    func start() -> Bool {
        guard tap == nil else { return true }
        let mask = CGEventMask(1 << CGEventType.scrollWheel.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: scrollTapCallback, userInfo: refcon
        ) else { return false }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        return true
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
    }

    fileprivate func reenable() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    /// Returns true when the event was used (and should be swallowed).
    fileprivate func handle(_ event: CGEvent) -> Bool {
        guard enabled, !modifiers.isEmpty else { return false }
        let relevant: CGEventFlags = [.maskControl, .maskAlternate, .maskShift, .maskCommand]
        let flags = event.flags.intersection(relevant)
        var wanted: CGEventFlags = []
        if modifiers.contains(.control) { wanted.insert(.maskControl) }
        if modifiers.contains(.option) { wanted.insert(.maskAlternate) }
        if modifiers.contains(.shift) { wanted.insert(.maskShift) }
        if modifiers.contains(.command) { wanted.insert(.maskCommand) }
        guard flags == wanted else { return false }

        let dx = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2)
        let dy = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
        // Trackpads scroll sideways; a plain mouse wheel only scrolls vertically.
        let delta = abs(dx) >= abs(dy) ? dx : dy
        if delta != 0 { onScroll?(event.location, delta) }
        return true
    }
}

private func scrollTapCallback(
    _ proxy: CGEventTapProxy, _ type: CGEventType, _ event: CGEvent, _ refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let gesture = Unmanaged<ScrollGesture>.fromOpaque(refcon).takeUnretainedValue()
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        MainActor.assumeIsolated { gesture.reenable() }
        return Unmanaged.passUnretained(event)
    }
    guard type == .scrollWheel else { return Unmanaged.passUnretained(event) }
    let used = MainActor.assumeIsolated { gesture.handle(event) }
    return used ? nil : Unmanaged.passUnretained(event)
}
