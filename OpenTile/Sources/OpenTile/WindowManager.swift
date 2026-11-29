import AppKit
import TileCore

/// Keeps one scrolling row of windows per display in sync with reality, and turns
/// actions (shortcuts, gestures, menu, URLs) into window moves.
@MainActor
final class WindowManager: NSObject {
    struct Tracked {
        let window: AXWindow
        let bundleID: String
        let appName: String
        var displayID: CGDirectDisplayID
        var floating: Bool
    }

    private(set) var tracked: [WindowID: Tracked] = [:]
    private(set) var strips: [CGDirectDisplayID: Strip] = [:]
    private(set) var displays: [Display] = []
    private(set) var activeDisplayID: CGDirectDisplayID = CGMainDisplayID()
    private(set) var isPaused = false
    private(set) var isRunning = false

    private var observers: [pid_t: AppObserver] = [:]
    private let animator = Animator()
    private let focusRing = FocusRing()
    private let minimap = Minimap()
    let gesture = ScrollGesture()
    private let stateStore = StateStore()

    private var pendingResizes = Set<WindowID>()
    private var resizeTimer: Timer?
    private var gestureEndTimer: Timer?
    private var saveTimer: Timer?
    private var ringCheckTimer: Timer?
    /// The frames most recently laid out, for drawing the focus ring.
    private var lastFrames: [WindowID: Rect] = [:]
    /// Width each window had the last time it was in a row (restored if it comes back).
    private var rememberedWidths: [WindowID: Double] = [:]

    var config: Config {
        didSet { configDidChange(from: oldValue) }
    }

    /// Called whenever something the menu bar shows has changed.
    var onChange: (() -> Void)?

    init(config: Config) {
        self.config = config
        super.init()
        gesture.onScroll = { [weak self] point, delta in
            self?.gestureScrolled(at: point, delta: delta)
        }
    }

    // MARK: Lifecycle

    func start() {
        guard !isRunning else { return }
        isRunning = true
        displays = Display.all()

        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(appLaunched(_:)), name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        ws.addObserver(self, selector: #selector(appTerminated(_:)), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        ws.addObserver(self, selector: #selector(appActivated(_:)), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        ws.addObserver(self, selector: #selector(spaceChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        ws.addObserver(self, selector: #selector(wokeUp), name: NSWorkspace.didWakeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)

        applyGestureSettings()
        adoptExistingWindows()
    }

    func stop() {
        saveState()
        releaseWindows()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
        gesture.stop()
        for o in observers.values { o.invalidate() }
        observers.removeAll()
        focusRing.hide()
        minimap.hide()
        isRunning = false
    }

    func setPaused(_ paused: Bool) {
        guard paused != isPaused else { return }
        isPaused = paused
        if paused {
            releaseWindows()
            focusRing.hide()
            minimap.hide()
        } else {
            sync()
        }
        onChange?()
    }

    private func configDidChange(from old: Config) {
        applyGestureSettings()
        guard isRunning else { return }
        if old.reservedSpace != config.reservedSpace {
            for (id, _) in tracked { animator.invalidate(id) }
        }
        if old.appRules != config.appRules {
            // Re-evaluate float/tile for every window.
            for (id, t) in tracked {
                let shouldFloat = config.rule(bundleID: t.bundleID, title: t.window.title)?.behavior == .float
                if shouldFloat != t.floating { setFloating(id, shouldFloat) }
            }
        }
        relayoutAll(animated: true)
    }

    private func applyGestureSettings() {
        gesture.enabled = config.gesture.enabled
        gesture.modifiers = config.gesture.modifiers
        if config.gesture.enabled && isRunning && !gesture.isRunning {
            gesture.start()
        }
    }

    // MARK: Discovering windows

    private func observer(for app: NSRunningApplication) -> AppObserver? {
        let pid = app.processIdentifier
        if let o = observers[pid] {
            if !o.isRegistered { o.registerAppNotifications() }
            return o
        }
        guard let o = AppObserver(app: app, onEvent: { [weak self] obs, name, element in
            self?.handle(obs, name, element)
        }) else { return nil }
        observers[pid] = o
        return o
    }

    private var regularApps: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != getpid() && !$0.isTerminated
        }
    }

    /// Window IDs that are on screen on the current Space.
    private func onScreenWindowIDs() -> Set<WindowID> {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let info = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }
        var ids = Set<WindowID>()
        for entry in info {
            if let n = entry[kCGWindowNumber as String] as? NSNumber { ids.insert(n.uint32Value) }
        }
        return ids
    }

    private struct Candidate {
        let window: AXWindow
        let app: AppObserver
        let frame: Rect
    }

    /// All tileable windows of visible apps on the current Space.
    private func candidates() -> [Candidate] {
        let onScreen = onScreenWindowIDs()
        var result: [Candidate] = []
        for app in regularApps where !app.isHidden {
            guard let obs = observer(for: app) else { continue }
            for element in obs.windows {
                guard let w = AXWindow(element: element, pid: obs.pid),
                      onScreen.contains(w.id) || tracked[w.id] != nil,
                      w.isTileable,
                      let frame = w.frame
                else { continue }
                result.append(Candidate(window: tracked[w.id]?.window ?? w, app: obs, frame: frame))
            }
        }
        return result
    }

    /// First run: put every open window into a row, keeping the order from last time
    /// (or else their left-to-right order on screen).
    private func adoptExistingWindows() {
        let saved = config.rememberOrder ? stateStore.load() : []
        let ordered = OrderRestorer.order(
            candidates(),
            key: { StateStore.key(bundleID: $0.app.bundleID, title: $0.window.title) },
            fallback: { $0.frame.x },
            saved: saved
        )
        for c in ordered {
            adopt(c.window, app: c.app, frame: c.frame, focus: false, at: Int.max)
        }
        // Focus whatever the user is working in.
        if let front = NSWorkspace.shared.frontmostApplication, let obs = observers[front.processIdentifier],
           let el = obs.focusedWindow, let id = AX.windowID(of: el), let t = tracked[id],
           var strip = strips[t.displayID] {
            strip.focus(id)
            strips[t.displayID] = strip
            activeDisplayID = t.displayID
        }
        relayoutAll(animated: false)
    }

    /// Reconciles the rows with the windows that actually exist right now.
    func sync() {
        guard isRunning, !isPaused else { return }
        displays = Display.all()
        var seen = Set<WindowID>()
        // New windows found in one scan go after the focused window, in screen order.
        var nextIndex: [CGDirectDisplayID: Int] = [:]
        for c in candidates().sorted(by: { $0.frame.x < $1.frame.x }) {
            seen.insert(c.window.id)
            guard tracked[c.window.id] == nil else { continue }
            let displayID = (activeDisplay ?? display(for: c.frame))?.id ?? activeDisplayID
            let strip = strips[displayID] ?? Strip()
            let index = nextIndex[displayID] ?? (strip.isEmpty ? 0 : strip.focusedColumn + 1)
            let before = strip.columns.count
            adopt(c.window, app: c.app, frame: c.frame, focus: false, at: index)
            if (strips[displayID]?.columns.count ?? 0) > before {
                nextIndex[displayID] = index + 1
            }
        }
        for id in Array(tracked.keys) where !seen.contains(id) {
            forget(id)
        }
        // Follow the window the user is actually in.
        if let id = frontmostWindowID, let t = tracked[id], !t.floating, var strip = strips[t.displayID] {
            strip.focus(id)
            strips[t.displayID] = strip
            activeDisplayID = t.displayID
        }
        relayoutAll(animated: true)
    }

    /// Starts tracking a window. `index` is where its column goes (nil: after the
    /// focused column; past the end: at the end).
    private func adopt(_ window: AXWindow, app: AppObserver, frame: Rect, focus: Bool, at index: Int?) {
        guard tracked[window.id] == nil else { return }
        let rule = config.rule(bundleID: app.bundleID, title: window.title)
        let display = index == Int.max ? (self.display(for: frame) ?? activeDisplay)
                                       : (activeDisplay ?? self.display(for: frame))
        guard let display else { return }

        tracked[window.id] = Tracked(window: window, bundleID: app.bundleID, appName: app.appName,
                                     displayID: display.id, floating: rule?.behavior == .float)
        app.watch(window: window.element)
        if rule?.behavior != .float {
            insert(window.id, into: display, naturalWidth: frame.width, rule: rule, focus: focus, at: index)
        }
    }

    private func insert(_ id: WindowID, into display: Display, naturalWidth: Double, rule: AppRule?,
                        focus: Bool, at index: Int? = nil, atEnd: Bool = false) {
        var strip = strips[display.id] ?? Strip()
        let viewportWidth = area(display).width
        let width: Double
        if let fraction = rule?.width ?? config.newWindowWidth {
            width = LayoutEngine.width(forFraction: fraction, viewportWidth: viewportWidth, settings: config.layout)
        } else {
            width = LayoutEngine.clampWidth(rememberedWidths[id] ?? naturalWidth,
                                            viewportWidth: viewportWidth, settings: config.layout)
        }

        let bundle = tracked[id]?.bundleID
        if rule?.behavior == .stack,
           let column = strip.columns.firstIndex(where: { col in
               col.windows.contains { $0 != id && tracked[$0]?.bundleID == bundle }
           }) {
            strip.insertIntoColumn(column, window: id, heightFraction: rule?.stackHeight, focus: focus)
        } else {
            let position = atEnd ? strip.columns.count : index.map { min($0, strip.columns.count) }
            strip.insertColumn(window: id, width: width, at: position, focus: focus)
        }
        strips[display.id] = strip
        tracked[id]?.displayID = display.id
    }

    private func forget(_ id: WindowID) {
        guard let t = tracked.removeValue(forKey: id) else { return }
        removeFromStrip(id, displayID: t.displayID)
        animator.forget(id)
        pendingResizes.remove(id)
        lastFrames[id] = nil
    }

    private func removeFromStrip(_ id: WindowID, displayID: CGDirectDisplayID) {
        guard var strip = strips[displayID], let loc = strip.location(of: id) else { return }
        rememberedWidths[id] = strip.columns[loc.column].width
        strip.remove(id)
        strips[displayID] = strip
    }

    // MARK: Accessibility events

    private func handle(_ app: AppObserver, _ name: String, _ element: AXUIElement) {
        guard !isPaused else { return }
        switch name {
        case kAXWindowCreatedNotification, kAXWindowDeminiaturizedNotification:
            // Give the app a moment to finish setting the window up.
            after(0.08) { [weak self] in self?.windowAppeared(element, app: app) }
        case kAXUIElementDestroyedNotification, kAXWindowMiniaturizedNotification:
            windowDisappeared(element, pid: app.pid)
        case kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification:
            if let id = AX.windowID(of: element) { focusChanged(to: id) }
        case kAXApplicationHiddenNotification:
            for (id, t) in tracked where t.window.pid == app.pid { forget(id) }
            relayoutAll(animated: true)
        case kAXApplicationShownNotification:
            after(0.1) { [weak self] in self?.sync() }
        case kAXWindowResizedNotification, kAXWindowMovedNotification:
            windowMovedOrResized(element)
        default:
            break
        }
    }

    private func windowAppeared(_ element: AXUIElement, app: AppObserver) {
        guard let w = AXWindow(element: element, pid: app.pid), tracked[w.id] == nil,
              w.isTileable, let frame = w.frame else { return }
        // New windows open on the screen you're working on, right after your window.
        let display = activeDisplay ?? self.display(for: frame)
        guard let display else { return }
        let rule = config.rule(bundleID: app.bundleID, title: w.title)
        tracked[w.id] = Tracked(window: w, bundleID: app.bundleID, appName: app.appName,
                                displayID: display.id, floating: rule?.behavior == .float)
        app.watch(window: element)
        guard rule?.behavior != .float else { return }
        insert(w.id, into: display, naturalWidth: frame.width, rule: rule, focus: true)
        relayout(display.id, animated: true)
    }

    private func windowDisappeared(_ element: AXUIElement, pid: pid_t) {
        let id = AX.windowID(of: element)
            ?? tracked.first(where: { $0.value.window.pid == pid && $0.value.window.isSame(as: element) })?.key
        guard let id, let t = tracked[id] else { return }
        forget(id)
        relayout(t.displayID, animated: true)
        // Hand focus to the neighbour that is now focused in the row.
        if t.displayID == activeDisplayID, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid {
            focusStripWindow(on: t.displayID)
        }
    }

    private func focusChanged(to id: WindowID) {
        guard let t = tracked[id] else {
            // Possibly a window we haven't seen yet.
            after(0.15) { [weak self] in self?.sync() }
            return
        }
        activeDisplayID = t.displayID
        if t.floating {
            focusRing.hide()
            onChange?()
            return
        }
        guard var strip = strips[t.displayID] else { return }
        let changed = strip.focus(id)
        strips[t.displayID] = strip
        relayout(t.displayID, animated: true, showMinimap: changed)
        restackRing(above: id)
    }

    private func windowMovedOrResized(_ element: AXUIElement) {
        guard config.adoptManualResize, let id = AX.windowID(of: element), let t = tracked[id], !t.floating,
              !animator.isOurOwnChange(id) else { return }
        pendingResizes.insert(id)
        restartTimer(&resizeTimer, 0.3, #selector(commitManualResizes))
    }

    /// After the user finishes dragging a window edge, the row adopts the new width.
    @objc private func commitManualResizes() {
        if NSEvent.pressedMouseButtons & 1 != 0 {
            restartTimer(&resizeTimer, 0.3, #selector(commitManualResizes))
            return
        }
        var touched = Set<CGDirectDisplayID>()
        for id in pendingResizes {
            guard let t = tracked[id], let frame = t.window.frame, var strip = strips[t.displayID],
                  let loc = strip.location(of: id), let display = display(id: t.displayID) else { continue }
            let current = strip.columns[loc.column].width
            if abs(frame.width - current) > 2 {
                strip.setWidth(column: loc.column,
                               width: LayoutEngine.clampWidth(frame.width, viewportWidth: area(display).width,
                                                              settings: config.layout))
                strips[t.displayID] = strip
                animator.invalidate(id)
                touched.insert(t.displayID)
            }
        }
        pendingResizes.removeAll()
        for d in touched { relayout(d, animated: true) }
    }

    // MARK: Workspace events

    @objc private func appLaunched(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.activationPolicy == .regular else { return }
        _ = observer(for: app)
        // Apps create their first window a little after launching.
        after(0.5) { [weak self] in self?.sync() }
        after(1.5) { [weak self] in self?.sync() }
        after(4.0) { [weak self] in self?.sync() }
    }

    @objc private func appTerminated(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        let pid = app.processIdentifier
        observers.removeValue(forKey: pid)?.invalidate()
        let gone = tracked.filter { $0.value.window.pid == pid }
        for id in gone.keys { forget(id) }
        if !gone.isEmpty { relayoutAll(animated: true) }
    }

    @objc private func appActivated(_ note: Notification) {
        guard !isPaused else { return }
        // Some apps hide their windows instead of closing them when they lose focus
        // (no notification for that), so look again shortly.
        after(0.3) { [weak self] in self?.sync() }
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              let obs = observers[app.processIdentifier] ?? observer(for: app),
              let el = obs.focusedWindow, let id = AX.windowID(of: el) else {
            updateRing(animated: false)
            return
        }
        focusChanged(to: id)
    }

    @objc private func spaceChanged() { after(0.25) { [weak self] in self?.sync() } }
    @objc private func wokeUp() { after(1.0) { [weak self] in self?.screensChanged() } }

    @objc private func screensChanged() {
        let old = strips
        displays = Display.all()
        let ids = Set(displays.map(\.id))
        // Windows from a display that went away join the main display's row.
        if let target = displays.first(where: { $0.id == CGMainDisplayID() }) ?? displays.first {
            for (displayID, strip) in old where !ids.contains(displayID) {
                strips[displayID] = nil
                for id in strip.allWindows {
                    guard tracked[id] != nil else { continue }
                    insert(id, into: target, naturalWidth: 600, rule: nil, focus: false, atEnd: true)
                }
            }
        }
        if !ids.contains(activeDisplayID) { activeDisplayID = displays.first?.id ?? CGMainDisplayID() }
        sync()
    }

    // MARK: Layout

    var activeDisplay: Display? { display(id: activeDisplayID) ?? displays.first }

    /// The part of a display the row may use: its visible area minus reserved space.
    func area(_ display: Display) -> Rect {
        display.visible.inset(by: config.reservedSpace)
    }

    func display(id: CGDirectDisplayID) -> Display? { displays.first { $0.id == id } }

    private func display(for frame: Rect) -> Display? {
        let best = displays.max { $0.frame.overlapArea(with: frame) < $1.frame.overlapArea(with: frame) }
        if let best, best.frame.overlapArea(with: frame) > 0 { return best }
        return nil
    }

    private func display(at point: CGPoint) -> Display? {
        displays.first { $0.frame.contains(x: point.x, y: point.y) }
    }

    func relayoutAll(animated: Bool) {
        for d in displays { relayout(d.id, animated: animated, showMinimap: false) }
    }

    /// Puts every window of one display's row where it belongs.
    func relayout(_ displayID: CGDirectDisplayID, animated: Bool, reveal: Bool = true, showMinimap: Bool = true) {
        guard !isPaused, let display = display(id: displayID), var strip = strips[displayID] else { return }
        if reveal {
            strip.scrollOffset = LayoutEngine.revealOffset(strip, viewportWidth: area(display).width,
                                                           settings: config.layout)
        }
        strips[displayID] = strip

        let frames = LayoutEngine.frames(for: strip, viewport: area(display), settings: config.layout,
                                         parking: display.parking(among: displays)).mapValues(\.rounded)
        let targets: [(AXWindow, Rect)] = frames.compactMap { id, frame in
            tracked[id].map { ($0.window, frame) }
        }
        animator.apply(targets, animated: animated && config.animation.enabled,
                       duration: config.animation.duration, visibleAreas: displays.map(\.frame))

        lastFrames.merge(frames) { $1 }
        if displayID == activeDisplayID {
            if let focused = strip.focusedWindow, strip.fullView == focused { tracked[focused]?.window.raise() }
            updateRing(animated: animated && config.animation.enabled)
        }
        if showMinimap && config.minimap.enabled && strip.columns.count > 1 {
            minimap.show(strip: strip, display: display, settings: config.layout,
                         accent: NSColor.configured(config.focusRing.color),
                         duration: config.minimap.duration)
        }
        scheduleSave()
        onChange?()
    }

    /// Gives keyboard focus to the focused window of a display's row.
    private func focusStripWindow(on displayID: CGDirectDisplayID) {
        guard let id = strips[displayID]?.focusedWindow, let t = tracked[id] else { return }
        t.window.focus()
        restackRing(above: id)
    }

    /// The focused window comes to the front a moment after we ask; put the ring back on top of it.
    private func restackRing(above id: WindowID) {
        focusRing.restack(above: id)
        after(0.15) { [weak self] in
            self?.focusRing.restack(above: id)
            self?.updateRing(animated: true)
        }
    }

    /// The ring only outlines a window of the row while that window really has
    /// keyboard focus — not after you click the desktop or another app.
    private func updateRing(animated: Bool) {
        guard !isPaused, let id = strips[activeDisplayID]?.focusedWindow, let frame = lastFrames[id] else {
            focusRing.hide()
            return
        }
        if id == frontmostWindowID {
            ringCheckTimer?.invalidate()
            focusRing.show(around: frame, of: id, settings: config.focusRing, animated: animated)
        } else {
            // Focus may still be on its way to this window; decide shortly.
            restartTimer(&ringCheckTimer, 0.25, #selector(ringCheck))
        }
    }

    @objc private func ringCheck() {
        guard !isPaused, let id = strips[activeDisplayID]?.focusedWindow, id == frontmostWindowID,
              let frame = lastFrames[id] else {
            focusRing.hide()
            return
        }
        focusRing.show(around: frame, of: id, settings: config.focusRing, animated: false)
    }

    func focus(window id: WindowID) {
        guard let t = tracked[id] else { return }
        activeDisplayID = t.displayID
        if var strip = strips[t.displayID] {
            strip.focus(id)
            strips[t.displayID] = strip
        }
        relayout(t.displayID, animated: true)
        t.window.focus()
        restackRing(above: id)
    }

    // MARK: Gestures

    private func gestureScrolled(at point: CGPoint, delta: Double) {
        guard !isPaused, let display = display(at: point) ?? activeDisplay,
              var strip = strips[display.id], !strip.isEmpty else { return }
        let sign = config.gesture.invert ? 1.0 : -1.0
        strip.scrollOffset += sign * delta * config.gesture.sensitivity
        // Allow a little rubber-band past either end.
        let maxOffset = max(0, LayoutEngine.contentWidth(strip, settings: config.layout) - area(display).width)
        strip.scrollOffset = min(max(strip.scrollOffset, -120), maxOffset + 120)
        strips[display.id] = strip
        activeDisplayID = display.id
        relayout(display.id, animated: false, reveal: false)
        restartTimer(&gestureEndTimer, 0.18, #selector(gestureEnded))
    }

    /// When the swipe ends, the window nearest the middle takes focus and the row settles.
    @objc private func gestureEnded() {
        guard let display = activeDisplay, var strip = strips[display.id],
              let nearest = LayoutEngine.columnNearestCenter(strip, viewportWidth: area(display).width,
                                                             settings: config.layout) else { return }
        strip.focusColumn(nearest)
        strips[display.id] = strip
        relayout(display.id, animated: true)
        focusStripWindow(on: display.id)
    }

    // MARK: Floating

    private func setFloating(_ id: WindowID, _ floating: Bool) {
        guard var t = tracked[id], t.floating != floating else { return }
        t.floating = floating
        tracked[id] = t
        if floating {
            removeFromStrip(id, displayID: t.displayID)
            animator.forget(id)
            if let display = display(id: t.displayID) {
                // Bring it forward as a centred, comfortably sized window.
                let v = display.visible
                let size = (w: v.width * 0.6, h: v.height * 0.7)
                t.window.setFrame(Rect(x: v.midX - size.w / 2, y: v.midY - size.h / 2, width: size.w, height: size.h))
                t.window.raise()
            }
            focusRing.hide()
        } else if let display = display(id: t.displayID) ?? activeDisplay {
            let rule = config.rule(bundleID: t.bundleID, title: t.window.title)
            insert(id, into: display, naturalWidth: t.window.frame?.width ?? 600,
                   rule: rule?.behavior == .float ? nil : rule, focus: true, atEnd: false)
        }
        relayout(t.displayID, animated: true)
    }

    private var frontmostWindowID: WindowID? {
        guard let app = NSWorkspace.shared.frontmostApplication, let obs = observers[app.processIdentifier],
              let el = obs.focusedWindow else { return nil }
        return AX.windowID(of: el)
    }

    // MARK: Actions

    func perform(_ action: Action) {
        switch action {
        case .togglePause:
            setPaused(!isPaused)
            return
        case .overview:
            onOverviewRequested?()
            return
        default:
            break
        }
        guard isRunning, !isPaused else { return }

        if action == .toggleFloat {
            if let id = frontmostWindowID, let t = tracked[id] { setFloating(id, !t.floating) }
            return
        }
        if let displayAction = displayAction(action) {
            displayAction()
            return
        }

        guard let display = activeDisplay, var strip = strips[display.id], !strip.isEmpty else { return }
        let vw = area(display).width
        let settings = config.layout
        var reveal = true
        var refocus = true

        switch action {
        case .focusLeft: strip.focusLeft(wrap: config.wrapFocus)
        case .focusRight: strip.focusRight(wrap: config.wrapFocus)
        case .focusUp: strip.focusUp()
        case .focusDown: strip.focusDown()
        case .focusFirst: strip.focusFirst()
        case .focusLast: strip.focusLast()
        case .moveLeft: strip.moveLeft()
        case .moveRight: strip.moveRight()
        case .moveUp: strip.moveUp()
        case .moveDown: strip.moveDown()
        case .moveToFirst: strip.moveColumn(to: 0)
        case .moveToLast: strip.moveColumn(to: strip.columns.count - 1)
        case .cycleWidth, .cycleWidthBackward:
            let current = strip.columns[strip.focusedColumn].width
            strip.setFocusedWidth(LayoutEngine.nextPresetWidth(
                current: current, presets: config.widthPresets, viewportWidth: vw,
                settings: settings, forward: action == .cycleWidth))
        case .growWidth, .shrinkWidth:
            let step = config.widthStep * vw * (action == .growWidth ? 1 : -1)
            let current = strip.columns[strip.focusedColumn].width
            strip.setFocusedWidth(LayoutEngine.clampWidth(current + step, viewportWidth: vw, settings: settings))
        case .fillScreen:
            strip.exitFullView()
            strip.setFocusedWidth(LayoutEngine.width(forFraction: 1, viewportWidth: vw, settings: settings))
        case .equalizeStack: strip.equalizeFocusedColumn()
        case .stack: strip.stackIntoLeft()
        case .unstack: strip.unstack()
        case .fullView: strip.toggleFullView()
        case .snapBack:
            strip.exitFullView()
            for id in strip.allWindows { animator.invalidate(id) }
        case .center:
            strip.scrollOffset = LayoutEngine.centerOffset(strip, viewportWidth: vw, settings: settings)
            reveal = false
            refocus = false
        default:
            if let n = action.columnNumber { strip.focusColumn(n - 1) }
        }

        strips[display.id] = strip
        relayout(display.id, animated: true, reveal: reveal)
        if refocus { focusStripWindow(on: display.id) }
        onActionPerformed?(action)
    }

    /// Told about every action that ran (the Welcome window's practice list listens).
    var onActionPerformed: ((Action) -> Void)?

    /// Brings every window fully back on screen, so pausing or quitting OpenTile
    /// never leaves windows parked off the edge.
    func releaseWindows() {
        for (id, t) in tracked where !t.floating {
            guard let frame = t.window.frame, let d = display(id: t.displayID) else { continue }
            let v = d.visible
            var f = frame
            f.width = min(f.width, v.width)
            f.height = min(f.height, v.height)
            f.x = min(max(f.x, v.minX), v.maxX - f.width)
            f.y = min(max(f.y, v.minY), v.maxY - f.height)
            if !f.isApproximatelyEqual(to: frame) { t.window.setFrame(f) }
            animator.invalidate(id)
        }
    }

    var onOverviewRequested: (() -> Void)?

    /// Actions that involve more than one display.
    private func displayAction(_ action: Action) -> (() -> Void)? {
        let step: Int
        switch action {
        case .focusNextDisplay, .moveToNextDisplay: step = 1
        case .focusPreviousDisplay, .moveToPreviousDisplay: step = -1
        default: return nil
        }
        let move = action == .moveToNextDisplay || action == .moveToPreviousDisplay
        return { [weak self] in
            guard let self, self.displays.count > 1,
                  let index = self.displays.firstIndex(where: { $0.id == self.activeDisplayID }) else { return }
            let target = self.displays[(index + step + self.displays.count) % self.displays.count]
            if move, let id = self.strips[self.activeDisplayID]?.focusedWindow {
                let source = self.activeDisplayID
                let width = self.strips[source]?.columns.first(where: { $0.windows.contains(id) })?.width ?? 600
                self.removeFromStrip(id, displayID: source)
                self.insert(id, into: target, naturalWidth: width, rule: nil, focus: true, atEnd: false)
                self.animator.invalidate(id)
                self.activeDisplayID = target.id
                self.relayout(source, animated: true, showMinimap: false)
                self.relayout(target.id, animated: true)
                self.tracked[id]?.window.focus()
            } else {
                self.activeDisplayID = target.id
                self.relayout(target.id, animated: true)
                self.focusStripWindow(on: target.id)
            }
        }
    }

    // MARK: Overview data

    struct OverviewItem: Identifiable {
        let id: WindowID
        let appName: String
        let title: String
        let pid: pid_t
    }

    /// Columns of the active display's row, for the overview.
    func overviewColumns() -> (columns: [[OverviewItem]], focused: WindowID?) {
        guard let display = activeDisplay, let strip = strips[display.id] else { return ([], nil) }
        let columns = strip.columns.map { col in
            col.windows.compactMap { id -> OverviewItem? in
                guard let t = tracked[id] else { return nil }
                return OverviewItem(id: id, appName: t.appName, title: t.window.title, pid: t.window.pid)
            }
        }
        return (columns, strip.focusedWindow)
    }

    var focusedColumnNumber: Int? {
        guard let strip = strips[activeDisplayID], !strip.isEmpty else { return nil }
        return strip.focusedColumn + 1
    }

    // MARK: Diagnostics

    /// Everything OpenTile believes, next to what macOS reports — for bug reports
    /// and automated testing (`opentile://dump`).
    func diagnostics() -> [String: Any] {
        func rect(_ r: Rect?) -> Any {
            guard let r else { return NSNull() }
            return [r.x, r.y, r.width, r.height].map { ($0 * 10).rounded() / 10 }
        }
        var displayInfo: [[String: Any]] = []
        for d in displays {
            let strip = strips[d.id] ?? Strip()
            let planned = LayoutEngine.frames(for: strip, viewport: area(d), settings: config.layout,
                                              parking: d.parking(among: displays)).mapValues(\.rounded)
            let columns: [[String: Any]] = strip.columns.map { col in
                [
                    "width": col.width,
                    "focusedRow": col.focusedRow,
                    "windows": col.windows.map { id -> [String: Any] in
                        let t = tracked[id]
                        return [
                            "id": id,
                            "app": t?.appName ?? "?",
                            "title": t?.window.title ?? "?",
                            "planned": rect(planned[id]),
                            "actual": rect(t?.window.frame),
                        ]
                    },
                ]
            }
            displayInfo.append([
                "id": d.id,
                "frame": rect(d.frame),
                "visible": rect(d.visible),
                "active": d.id == activeDisplayID,
                "focusedColumn": strip.focusedColumn,
                "focusedWindow": strip.focusedWindow.map { $0 as Any } ?? NSNull(),
                "scrollOffset": strip.scrollOffset,
                "fullView": strip.fullView.map { $0 as Any } ?? NSNull(),
                "columns": columns,
            ])
        }
        let floating: [[String: Any]] = tracked.values.filter(\.floating).map {
            ["id": $0.window.id, "app": $0.appName, "title": $0.window.title, "actual": rect($0.window.frame)]
        }
        let onScreen = onScreenWindowIDs()
        var everything: [[String: Any]] = []
        for app in regularApps {
            guard let obs = observers[app.processIdentifier] else { continue }
            for element in obs.windows {
                let w = AXWindow(element: element, pid: obs.pid)
                everything.append([
                    "app": obs.appName,
                    "id": w.map { $0.id as Any } ?? NSNull(),
                    "title": AX.string(element, kAXTitleAttribute) ?? "",
                    "role": AX.string(element, kAXRoleAttribute) ?? "",
                    "subrole": AX.string(element, kAXSubroleAttribute) ?? "",
                    "tileable": w?.isTileable ?? false,
                    "onScreen": w.map { onScreen.contains($0.id) } ?? false,
                    "tracked": w.map { tracked[$0.id] != nil } ?? false,
                    "hidden": app.isHidden,
                ])
            }
        }
        var zOrder: [[String: Any]] = []
        if let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] {
            for entry in list where (entry[kCGWindowLayer as String] as? Int) == 0 {
                zOrder.append([
                    "id": entry[kCGWindowNumber as String] as? Int ?? 0,
                    "owner": entry[kCGWindowOwnerName as String] as? String ?? "",
                ])
            }
        }
        return [
            "ringWindow": focusRing.windowNumber,
            "zOrder": Array(zOrder.prefix(12)),
            "allWindows": everything,
            "running": isRunning,
            "paused": isPaused,
            "trusted": AX.isTrusted(prompt: false),
            "frontmostWindow": frontmostWindowID.map { $0 as Any } ?? NSNull(),
            "displays": displayInfo,
            "floating": floating,
        ]
    }

    // MARK: Persistence

    private func scheduleSave() {
        guard config.rememberOrder else { return }
        restartTimer(&saveTimer, 2.0, #selector(saveState))
    }

    @objc private func saveState() {
        guard config.rememberOrder else { return }
        var keys: [String] = []
        for d in displays {
            for id in strips[d.id]?.allWindows ?? [] {
                if let t = tracked[id] { keys.append(StateStore.key(bundleID: t.bundleID, title: t.window.title)) }
            }
        }
        stateStore.save(keys)
    }

    // MARK: Helpers

    private func restartTimer(_ timer: inout Timer?, _ interval: Double, _ selector: Selector) {
        timer?.invalidate()
        let t = Timer(timeInterval: interval, target: self, selector: selector, userInfo: nil, repeats: false)
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
}
