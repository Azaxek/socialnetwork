import AppKit
import ServiceManagement
import TileCore

/// The menu bar icon: shows which window of the row you're on, plus the app menu.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private unowned let app: AppDelegate

    init(app: AppDelegate) {
        self.app = app
        super.init()
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        update()
    }

    func update() {
        guard let button = statusItem.button else { return }
        let paused = app.manager.isPaused || !app.manager.isRunning
        let symbol = paused ? "rectangle.slash" : "rectangle.split.3x1"
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "OpenTile")
        image?.isTemplate = true
        button.image = image
        button.imagePosition = .imageLeading
        if let n = app.manager.focusedColumnNumber, !paused {
            button.title = " \(n)"
        } else {
            button.title = ""
        }
        button.toolTip = paused ? "OpenTile (paused)" : "OpenTile"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let manager = app.manager
        let config = app.store.config

        if !AX.isTrusted(prompt: false) {
            menu.addItem(item("Grant Accessibility Permission…", #selector(openAccessibility)))
            menu.addItem(.separator())
        }
        if let error = app.store.loadError {
            let warn = NSMenuItem(title: "⚠︎ " + error, action: nil, keyEquivalent: "")
            warn.isEnabled = false
            menu.addItem(warn)
        }
        if !app.hotkeys.failures.isEmpty {
            let warn = NSMenuItem(title: "⚠︎ \(app.hotkeys.failures.count) shortcut(s) are taken — see Settings",
                                  action: #selector(openSettings), keyEquivalent: "")
            warn.target = self
            menu.addItem(warn)
        }

        let pause = item(manager.isPaused ? "Resume Tiling" : "Pause Tiling", #selector(togglePause))
        pause.attach(config.combo(for: .togglePause))
        menu.addItem(pause)
        menu.addItem(.separator())

        for action in [Action.overview, .fullView, .fillScreen, .snapBack, .center, .cycleWidth, .stack, .unstack, .toggleFloat] {
            let mi = NSMenuItem(title: action.title, action: #selector(runAction(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = action.rawValue
            mi.attach(config.combo(for: action))
            mi.isEnabled = manager.isRunning && !manager.isPaused
            menu.addItem(mi)
        }

        menu.addItem(.separator())
        menu.addItem(item("Settings…", #selector(openSettings), key: ","))
        menu.addItem(item("Welcome & Setup…", #selector(openWelcome)))
        menu.addItem(item("Open Config File", #selector(openConfig)))
        menu.addItem(item("Reload Config", #selector(reloadConfig)))
        let login = item("Launch at Login", #selector(toggleLogin))
        login.state = LoginItem.isEnabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(item("About OpenTile", #selector(about)))
        menu.addItem(item("Quit OpenTile", #selector(quit), key: "q"))
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let mi = NSMenuItem(title: title, action: action, keyEquivalent: key)
        mi.target = self
        return mi
    }

    @objc private func runAction(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let action = Action(rawValue: raw) else { return }
        // Let the menu close and focus return to the previous app first.
        after(0.15) { [weak self] in self?.app.manager.perform(action) }
    }

    @objc private func togglePause() { app.manager.perform(.togglePause) }
    @objc private func openSettings() { app.showSettings() }
    @objc private func openWelcome() { app.showWelcome() }
    @objc private func openConfig() { NSWorkspace.shared.open(AppPaths.configFile) }
    @objc private func reloadConfig() { app.store.reload() }
    @objc private func openAccessibility() { Permissions.openAccessibilitySettings() }
    @objc private func toggleLogin() { LoginItem.set(!LoginItem.isEnabled) }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func about() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "OpenTile",
            .credits: NSAttributedString(string: "A free, open-source scrolling window manager for macOS.\nMIT licensed."),
        ])
    }
}

extension NSMenuItem {
    /// Shows a global shortcut next to the item (display only — the hot key does the work).
    func attach(_ combo: KeyCombo?) {
        guard let combo else { return }
        let symbol = KeyCodes.symbol(for: combo.keyCode)
        switch combo.keyCode {
        case 123: keyEquivalent = String(UnicodeScalar(NSLeftArrowFunctionKey)!)
        case 124: keyEquivalent = String(UnicodeScalar(NSRightArrowFunctionKey)!)
        case 125: keyEquivalent = String(UnicodeScalar(NSDownArrowFunctionKey)!)
        case 126: keyEquivalent = String(UnicodeScalar(NSUpArrowFunctionKey)!)
        default:
            guard symbol.count == 1 else { return }
            keyEquivalent = symbol.lowercased()
        }
        var mask: NSEvent.ModifierFlags = []
        if combo.modifiers.contains(.control) { mask.insert(.control) }
        if combo.modifiers.contains(.option) { mask.insert(.option) }
        if combo.modifiers.contains(.shift) { mask.insert(.shift) }
        if combo.modifiers.contains(.command) { mask.insert(.command) }
        keyEquivalentModifierMask = mask
    }
}

enum Permissions {
    static func openAccessibilitySettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(url)
    }
}

enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("OpenTile: launch at login failed: %@", error.localizedDescription)
        }
    }
}
