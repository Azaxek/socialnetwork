import AppKit
import ApplicationServices
import TileCore

/// Private but long-standing API (used by every macOS window manager) that maps an
/// AX window element to its CGWindowID.
@_silgen_name("_AXUIElementGetWindow")
@discardableResult
func _AXUIElementGetWindow(_ element: AXUIElement, _ identifier: UnsafeMutablePointer<CGWindowID>) -> AXError

enum AX {
    static func raw(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value
    }

    static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        raw(element, attribute) as? String
    }

    static func bool(_ element: AXUIElement, _ attribute: String) -> Bool? {
        (raw(element, attribute) as? NSNumber)?.boolValue
    }

    static func element(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        guard let v = raw(element, attribute), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return unsafeBitCast(v, to: AXUIElement.self)
    }

    static func elements(_ element: AXUIElement, _ attribute: String) -> [AXUIElement] {
        guard let v = raw(element, attribute), CFGetTypeID(v) == CFArrayGetTypeID() else { return [] }
        let array = unsafeBitCast(v, to: CFArray.self)
        var result: [AXUIElement] = []
        for i in 0..<CFArrayGetCount(array) {
            guard let ptr = CFArrayGetValueAtIndex(array, i) else { continue }
            let item = Unmanaged<CFTypeRef>.fromOpaque(ptr).takeUnretainedValue()
            if CFGetTypeID(item) == AXUIElementGetTypeID() {
                result.append(unsafeBitCast(item, to: AXUIElement.self))
            }
        }
        return result
    }

    static func point(_ element: AXUIElement, _ attribute: String) -> CGPoint? {
        guard let v = raw(element, attribute), CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var p = CGPoint.zero
        return AXValueGetValue(unsafeBitCast(v, to: AXValue.self), .cgPoint, &p) ? p : nil
    }

    static func size(_ element: AXUIElement, _ attribute: String) -> CGSize? {
        guard let v = raw(element, attribute), CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var s = CGSize.zero
        return AXValueGetValue(unsafeBitCast(v, to: AXValue.self), .cgSize, &s) ? s : nil
    }

    @discardableResult
    static func set(_ element: AXUIElement, _ attribute: String, _ value: CFTypeRef) -> Bool {
        AXUIElementSetAttributeValue(element, attribute as CFString, value) == .success
    }

    @discardableResult
    static func setPoint(_ element: AXUIElement, _ attribute: String, _ point: CGPoint) -> Bool {
        var p = point
        guard let v = AXValueCreate(.cgPoint, &p) else { return false }
        return set(element, attribute, v)
    }

    @discardableResult
    static func setSize(_ element: AXUIElement, _ attribute: String, _ size: CGSize) -> Bool {
        var s = size
        guard let v = AXValueCreate(.cgSize, &s) else { return false }
        return set(element, attribute, v)
    }

    static func isSettable(_ element: AXUIElement, _ attribute: String) -> Bool {
        var settable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(element, attribute as CFString, &settable) == .success
            && settable.boolValue
    }

    static func windowID(of element: AXUIElement) -> CGWindowID? {
        var id: CGWindowID = 0
        guard _AXUIElementGetWindow(element, &id) == .success, id != 0 else { return nil }
        return id
    }

    static func isTrusted(prompt: Bool) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: prompt] as CFDictionary)
    }
}

/// A top-level window of some app, driven through the Accessibility API.
final class AXWindow {
    let element: AXUIElement
    let id: WindowID
    let pid: pid_t

    init?(element: AXUIElement, pid: pid_t) {
        guard let id = AX.windowID(of: element) else { return nil }
        self.element = element
        self.id = id
        self.pid = pid
    }

    var title: String { AX.string(element, kAXTitleAttribute) ?? "" }
    var role: String? { AX.string(element, kAXRoleAttribute) }
    var subrole: String? { AX.string(element, kAXSubroleAttribute) }
    var isMinimized: Bool { AX.bool(element, kAXMinimizedAttribute) ?? false }
    var isFullScreen: Bool { AX.bool(element, "AXFullScreen") ?? false }

    var frame: Rect? {
        guard let p = AX.point(element, kAXPositionAttribute), let s = AX.size(element, kAXSizeAttribute) else {
            return nil
        }
        return Rect(x: p.x, y: p.y, width: s.width, height: s.height)
    }

    /// Whether this window belongs in the row: a normal, movable, resizable window.
    var isTileable: Bool {
        guard role == kAXWindowRole, subrole == kAXStandardWindowSubrole else { return false }
        guard !isMinimized, !isFullScreen else { return false }
        guard AX.isSettable(element, kAXPositionAttribute), AX.isSettable(element, kAXSizeAttribute) else {
            return false
        }
        if let f = frame, f.width < 80 || f.height < 50 { return false }
        return true
    }

    func setFrame(_ r: Rect) {
        // Size → position → size: the second resize handles windows that were
        // clamped while still partly on another display.
        AX.setSize(element, kAXSizeAttribute, CGSize(width: r.width, height: r.height))
        AX.setPoint(element, kAXPositionAttribute, CGPoint(x: r.x, y: r.y))
        AX.setSize(element, kAXSizeAttribute, CGSize(width: r.width, height: r.height))
    }

    func setPosition(_ x: Double, _ y: Double) {
        AX.setPoint(element, kAXPositionAttribute, CGPoint(x: x, y: y))
    }

    func raise() {
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
    }

    /// Gives this window keyboard focus and brings its app to the front.
    func focus() {
        let app = AXUIElementCreateApplication(pid)
        AX.set(app, kAXFrontmostAttribute, kCFBooleanTrue)
        AX.set(element, kAXMainAttribute, kCFBooleanTrue)
        AX.set(element, kAXFocusedAttribute, kCFBooleanTrue)
        raise()
        if let running = NSRunningApplication(processIdentifier: pid), !running.isActive {
            running.activate(options: [])
        }
    }

    func isSame(as element: AXUIElement) -> Bool {
        CFEqual(self.element, element)
    }
}
