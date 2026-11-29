import AppKit
import ApplicationServices

/// Listens to Accessibility notifications from one running app.
@MainActor
final class AppObserver {
    let pid: pid_t
    let bundleID: String
    let appName: String
    let appElement: AXUIElement
    private var observer: AXObserver?
    private let onEvent: (AppObserver, String, AXUIElement) -> Void

    static let appNotifications: [String] = [
        kAXWindowCreatedNotification,
        kAXFocusedWindowChangedNotification,
        kAXMainWindowChangedNotification,
        kAXApplicationHiddenNotification,
        kAXApplicationShownNotification,
    ]

    static let windowNotifications: [String] = [
        kAXUIElementDestroyedNotification,
        kAXWindowMiniaturizedNotification,
        kAXWindowDeminiaturizedNotification,
        kAXWindowMovedNotification,
        kAXWindowResizedNotification,
    ]

    init?(app: NSRunningApplication, onEvent: @escaping (AppObserver, String, AXUIElement) -> Void) {
        let pid = app.processIdentifier
        let bundleID = app.bundleIdentifier ?? "pid.\(pid)"
        let appElement = AXUIElementCreateApplication(pid)
        self.pid = pid
        self.bundleID = bundleID
        self.appName = app.localizedName ?? bundleID
        self.appElement = appElement
        self.onEvent = onEvent

        AXUIElementSetMessagingTimeout(appElement, 1.0)
        var created: AXObserver?
        guard AXObserverCreate(pid, appObserverCallback, &created) == .success, let created else { return nil }
        observer = created
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .defaultMode)
        registerAppNotifications()
    }

    /// Whether the app accepted our notification requests. Apps that are still
    /// launching refuse them, so `WindowManager` retries until this is true.
    private(set) var isRegistered = false

    @discardableResult
    func registerAppNotifications() -> Bool {
        guard let observer, !isRegistered else { return isRegistered }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        var ok = true
        for name in Self.appNotifications {
            let result = AXObserverAddNotification(observer, appElement, name as CFString, refcon)
            if result != .success && result != .notificationAlreadyRegistered { ok = false }
        }
        isRegistered = ok
        return ok
    }

    fileprivate func dispatch(_ name: String, _ element: AXUIElement) {
        onEvent(self, name, element)
    }

    /// Subscribe to per-window notifications (closing, minimising, moving, resizing).
    func watch(window: AXUIElement) {
        guard let observer else { return }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        for name in Self.windowNotifications {
            AXObserverAddNotification(observer, window, name as CFString, refcon)
        }
    }

    var windows: [AXUIElement] { AX.elements(appElement, kAXWindowsAttribute) }
    var focusedWindow: AXUIElement? { AX.element(appElement, kAXFocusedWindowAttribute) }

    /// Must be called before the observer is dropped.
    func invalidate() {
        guard let observer else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        self.observer = nil
    }
}

/// C callback for AXObserver; hops into the observer object on the main thread
/// (the run loop source is on the main run loop).
private func appObserverCallback(
    _ observer: AXObserver, _ element: AXUIElement, _ notification: CFString, _ refcon: UnsafeMutableRawPointer?
) {
    guard let refcon else { return }
    let me = Unmanaged<AppObserver>.fromOpaque(refcon).takeUnretainedValue()
    let name = notification as String
    MainActor.assumeIsolated {
        me.dispatch(name, element)
    }
}
