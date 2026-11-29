import AppKit
import SwiftUI
import TileCore

@main
enum OpenTileMain {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = ConfigStore()
    let hotkeys = HotKeyCenter()
    private(set) lazy var manager = WindowManager(config: store.config)
    private lazy var overview = OverviewController(manager: manager)
    private var statusItem: StatusItemController?
    private var settingsWindow: NSWindow?
    private var welcomeWindow: NSWindow?
    private let welcome = WelcomeModel()
    private var permissionTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = StatusItemController(app: self)

        store.onChange = { [weak self] config in
            guard let self else { return }
            self.manager.config = config
            self.hotkeys.register(config)
            self.applyAppearance(config.appearance)
            self.statusItem?.update()
        }
        manager.onChange = { [weak self] in self?.statusItem?.update() }
        manager.onOverviewRequested = { [weak self] in self?.overview.toggle() }
        hotkeys.onAction = { [weak self] action in self?.manager.perform(action) }
        hotkeys.register(store.config)
        manager.onActionPerformed = { [weak self] action in self?.welcome.record(action) }
        applyAppearance(store.config.appearance)

        if AX.isTrusted(prompt: true) {
            manager.start()
        } else {
            // Wait for the user to tick OpenTile in System Settings › Privacy › Accessibility.
            let t = Timer(timeInterval: 1.0, target: self, selector: #selector(checkPermission), userInfo: nil, repeats: true)
            RunLoop.main.add(t, forMode: .common)
            permissionTimer = t
        }
        statusItem?.update()

        // First launch: show the guided setup.
        let seenKey = "hasSeenWelcome"
        if !UserDefaults.standard.bool(forKey: seenKey) {
            UserDefaults.standard.set(true, forKey: seenKey)
            showWelcome()
        }
    }

    private func applyAppearance(_ mode: AppearanceMode) {
        switch mode {
        case .automatic: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    /// Guided setup: permission and settings checks, plus a practice list.
    func showWelcome() {
        if welcomeWindow == nil {
            let view = WelcomeView(
                model: welcome, store: store, hotkeys: hotkeys,
                openAccessibility: { Permissions.openAccessibilitySettings() },
                openSettings: { [weak self] in self?.showSettings() },
                close: { [weak self] in self?.welcomeWindow?.orderOut(nil) }
            )
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "Welcome to OpenTile"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            welcomeWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        welcomeWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func checkPermission() {
        guard AX.isTrusted(prompt: false) else { return }
        permissionTimer?.invalidate()
        permissionTimer = nil
        manager.start()
        statusItem?.update()
    }

    func applicationWillTerminate(_ notification: Notification) {
        manager.stop()
    }

    // MARK: URL scheme — opentile://focus-right, opentile://action/cycle-width, …

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { handle(url) }
    }

    private func handle(_ url: URL) {
        guard url.scheme?.lowercased() == "opentile" else { return }
        var parts = [url.host].compactMap { $0 } + url.pathComponents.filter { $0 != "/" }
        if parts.first?.lowercased() == "action" { parts.removeFirst() }
        guard let name = parts.first else { return }

        switch name.lowercased() {
        case "settings", "preferences": showSettings()
        case "welcome", "setup": showWelcome()
        case "reload", "reload-config": store.reload()
        case "pause": manager.setPaused(true)
        case "resume": manager.setPaused(false)
        case "dump", "debug-dump": writeDiagnostics()
        case "launch-at-login", "login":
            let value = parts.dropFirst().first?.lowercased() ?? "on"
            LoginItem.set(value != "off" && value != "false" && value != "0")
            statusItem?.update()
        case "sync": manager.sync()
        case "focus-column", "column":
            if let n = parts.dropFirst().first.flatMap({ Int($0) }) ?? queryInt(url, "n"),
               let action = Action(rawValue: "focusColumn\(n)") {
                manager.perform(action)
            }
        default:
            if let action = Action(loose: name) { manager.perform(action) }
        }
    }

    /// Writes `diagnostics.json` next to the config file.
    private func writeDiagnostics() {
        let url = AppPaths.supportDirectory.appendingPathComponent("diagnostics.json")
        var info = manager.diagnostics()
        info["hotkeyFailures"] = Dictionary(uniqueKeysWithValues: hotkeys.failures.map { ($0.key.rawValue, $0.value) })
        info["registeredShortcuts"] = store.config.effectiveShortcuts.count
        info["launchAtLogin"] = LoginItem.isEnabled
        info["bundlePath"] = Bundle.main.bundlePath
        guard JSONSerialization.isValidJSONObject(info),
              let data = try? JSONSerialization.data(withJSONObject: info, options: [.prettyPrinted, .sortedKeys])
        else { return }
        try? data.write(to: url, options: .atomic)
    }

    private func queryInt(_ url: URL, _ name: String) -> Int? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == name })?.value.flatMap { Int($0) }
    }

    // MARK: Settings window

    func showSettings() {
        if settingsWindow == nil {
            let controller = NSHostingController(rootView: SettingsView(store: store, hotkeys: hotkeys))
            let window = NSWindow(contentViewController: controller)
            window.title = "OpenTile Settings"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
