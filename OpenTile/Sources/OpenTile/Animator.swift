import AppKit
import QuartzCore
import TileCore

/// Moves windows to their target frames, gliding the ones you can see.
@MainActor
final class Animator: NSObject {
    private struct Flight {
        let window: AXWindow
        let from: Rect
        let to: Rect
        let start: CFTimeInterval
        let duration: Double
    }

    /// Last frame we applied to each window (avoids slow AX reads).
    private(set) var applied: [WindowID: Rect] = [:]
    private var flights: [WindowID: Flight] = [:]
    private var lastWrite: [WindowID: CFTimeInterval] = [:]
    private var timer: Timer?

    /// Moves `targets` into place. Only windows that are on screen at the start or the
    /// end of the move are animated; the rest jump straight there.
    func apply(_ targets: [(AXWindow, Rect)], animated: Bool, duration: Double, visibleAreas: [Rect]) {
        let now = CACurrentMediaTime()
        for (window, target) in targets {
            let id = window.id
            let from = currentFrame(of: id, now: now) ?? window.frame ?? target
            if flights[id] == nil, let last = applied[id], last.isApproximatelyEqual(to: target) {
                continue
            }
            let onScreen = visibleAreas.contains { $0.intersects(from) || $0.intersects(target) }
            if animated && onScreen && !from.isApproximatelyEqual(to: target, tolerance: 1) {
                flights[id] = Flight(window: window, from: from, to: target, start: now, duration: duration)
            } else {
                flights[id] = nil
                write(window, target, now: now)
            }
        }
        if !flights.isEmpty && timer == nil {
            let t = Timer(timeInterval: 1.0 / 60.0, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
    }

    /// Forget a window that closed.
    func forget(_ id: WindowID) {
        applied[id] = nil
        flights[id] = nil
        lastWrite[id] = nil
    }

    /// Lets later code know the window moved because of us, not the user.
    func isOurOwnChange(_ id: WindowID) -> Bool {
        if flights[id] != nil { return true }
        guard let t = lastWrite[id] else { return false }
        return CACurrentMediaTime() - t < 0.5
    }

    /// Re-read real positions next time (e.g. after the user dragged a window around).
    func invalidate(_ id: WindowID) {
        applied[id] = nil
    }

    private func currentFrame(of id: WindowID, now: CFTimeInterval) -> Rect? {
        if let f = flights[id] {
            let t = min(1, (now - f.start) / f.duration)
            return Rect.lerp(f.from, f.to, Easing.easeOutCubic(t))
        }
        return applied[id]
    }

    private func write(_ window: AXWindow, _ frame: Rect, now: CFTimeInterval) {
        let previous = applied[window.id]
        if let previous, abs(previous.width - frame.width) < 0.5, abs(previous.height - frame.height) < 0.5 {
            window.setPosition(frame.x, frame.y)
        } else {
            window.setFrame(frame)
        }
        applied[window.id] = frame
        lastWrite[window.id] = now
    }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        for (id, f) in flights {
            let t = min(1, (now - f.start) / f.duration)
            if t >= 1 {
                // Final placement: always a full frame write so sizes are exact.
                applied[id] = nil
                write(f.window, f.to, now: now)
                flights[id] = nil
            } else {
                write(f.window, Rect.lerp(f.from, f.to, Easing.easeOutCubic(t)), now: now)
            }
        }
        if flights.isEmpty {
            timer?.invalidate()
            timer = nil
        }
    }
}
