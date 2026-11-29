import AppKit
import SwiftUI
import TileCore

struct SettingsView: View {
    @ObservedObject var store: ConfigStore
    let hotkeys: HotKeyCenter

    var body: some View {
        TabView {
            GeneralSettings(store: store)
                .tabItem { Label("General", systemImage: "slider.horizontal.3") }
            LookSettings(store: store)
                .tabItem { Label("Look", systemImage: "paintbrush") }
            ShortcutSettings(store: store, hotkeys: hotkeys)
                .tabItem { Label("Shortcuts", systemImage: "command") }
            AppRuleSettings(store: store)
                .tabItem { Label("App Rules", systemImage: "app.badge") }
            AboutSettings(store: store)
                .tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 620, height: 560)
    }
}

// MARK: - General

private struct GeneralSettings: View {
    @ObservedObject var store: ConfigStore
    @State private var launchAtLogin = LoginItem.isEnabled

    var body: some View {
        Form {
            Section("Row") {
                Picker("When focus moves off screen", selection: $store.config.layout.scrollMode) {
                    ForEach(ScrollMode.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Picker("New windows open", selection: $store.config.newWindowWidth) {
                    Text("At the app's own width").tag(Double?.none)
                    Text("⅓ of the screen").tag(Double?.some(1.0 / 3.0))
                    Text("½ of the screen").tag(Double?.some(0.5))
                    Text("⅔ of the screen").tag(Double?.some(2.0 / 3.0))
                    Text("Full width").tag(Double?.some(1.0))
                }
                Toggle("Wrap around at the ends of the row", isOn: $store.config.wrapFocus)
                Toggle("Dragging a window's edge sets its column width", isOn: $store.config.adoptManualResize)
                Toggle("Remember the order of the row across restarts", isOn: $store.config.rememberOrder)
            }
            Section("Resize") {
                LabeledSlider(title: "Wider / narrower step", value: $store.config.widthStep, range: 0.02...0.25,
                              format: { "\(Int(($0 * 100).rounded())) %" })
                Text("Cycle width steps through: " + store.config.widthPresets
                    .map { "\(Int(($0 * 100).rounded())) %" }.joined(separator: " · ")
                    + "  (edit `widthPresets` in the config file to change)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Keep space free along the edges") {
                Text("For a widget strip, a second bar or anything else that should stay visible. Windows in the row stop short of it.")
                    .font(.caption).foregroundStyle(.secondary)
                LabeledSlider(title: "Top", value: $store.config.reservedSpace.top, range: 0...300,
                              format: { "\(Int($0)) pt" })
                LabeledSlider(title: "Bottom", value: $store.config.reservedSpace.bottom, range: 0...300,
                              format: { "\(Int($0)) pt" })
                LabeledSlider(title: "Left", value: $store.config.reservedSpace.left, range: 0...600,
                              format: { "\(Int($0)) pt" })
                LabeledSlider(title: "Right", value: $store.config.reservedSpace.right, range: 0...600,
                              format: { "\(Int($0)) pt" })
            }
            Section("Slide the row") {
                Toggle("Scroll with a modifier held to slide the row", isOn: $store.config.gesture.enabled)
                ModifierPicker(modifiers: $store.config.gesture.modifiers)
                    .disabled(!store.config.gesture.enabled)
                LabeledSlider(title: "Speed", value: $store.config.gesture.sensitivity, range: 0.3...3,
                              format: { String(format: "%.1f×", $0) })
                    .disabled(!store.config.gesture.enabled)
                Toggle("Reverse direction", isOn: $store.config.gesture.invert)
                    .disabled(!store.config.gesture.enabled)
            }
            Section {
                Toggle("Launch OpenTile at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { LoginItem.set($0) }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Look

private struct LookSettings: View {
    @ObservedObject var store: ConfigStore

    var body: some View {
        Form {
            Section("OpenTile's windows") {
                Picker("Appearance", selection: $store.config.appearance) {
                    ForEach(AppearanceMode.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Section("Spacing") {
                LabeledSlider(title: "Between windows", value: $store.config.layout.gap, range: 0...40,
                              format: { "\(Int($0)) pt" })
                LabeledSlider(title: "Around the edges", value: $store.config.layout.outerGap, range: 0...40,
                              format: { "\(Int($0)) pt" })
                LabeledSlider(title: "Off-screen windows peek in by", value: $store.config.layout.peek, range: 1...60,
                              format: { "\(Int($0)) pt" })
            }
            Section("Focus ring") {
                Toggle("Outline the focused window", isOn: $store.config.focusRing.enabled)
                Toggle("Match the macOS accent colour", isOn: Binding(
                    get: { store.config.focusRing.color.lowercased() == "accent" },
                    set: { store.config.focusRing.color = $0 ? "accent" : NSColor.controlAccentColor.hexString }
                ))
                if store.config.focusRing.color.lowercased() != "accent" {
                    ColorPicker("Colour", selection: Binding(
                        get: { Color(nsColor: NSColor.configured(store.config.focusRing.color)) },
                        set: { store.config.focusRing.color = NSColor($0).hexString }
                    ), supportsOpacity: false)
                }
                LabeledSlider(title: "Thickness", value: $store.config.focusRing.width, range: 1...10,
                              format: { "\(Int($0)) pt" })
                LabeledSlider(title: "Corner radius", value: $store.config.focusRing.cornerRadius, range: 0...24,
                              format: { "\(Int($0)) pt" })
            }
            Section("Minimap") {
                Toggle("Show where you are in the row", isOn: $store.config.minimap.enabled)
                LabeledSlider(title: "Stays visible for", value: $store.config.minimap.duration, range: 0.4...4,
                              format: { String(format: "%.1f s", $0) })
            }
            Section("Animation") {
                Toggle("Glide windows into place", isOn: Binding(
                    get: { store.config.animation.enabled },
                    set: { store.config.animation.enabled = $0 }
                ))
                LabeledSlider(title: "Duration", value: Binding(
                    get: { store.config.animation.duration },
                    set: { store.config.animation.duration = $0 }
                ), range: 0.08...0.5,
                              format: { "\(Int(($0 * 1000).rounded())) ms" })
                    .disabled(!store.config.animation.enabled)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Shortcuts

private struct ShortcutSettings: View {
    @ObservedObject var store: ConfigStore
    let hotkeys: HotKeyCenter

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    Picker("Shortcuts start with", selection: $store.config.shortcutPrefix) {
                        ForEach(Config.prefixChoices, id: \.self) { prefix in
                            Text(prefix.sorted().map(\.symbol).joined() + "  " + prefixName(prefix)).tag(prefix)
                        }
                    }
                    Text(store.config.shortcutPrefix == [.option]
                         ? "Heads-up: in text fields ⌥ + arrows also jump by word, so OpenTile will take those keys."
                         : "Control + Option is a combo almost no app uses, so OpenTile stays out of the way.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(Action.Category.allCases, id: \.self) { category in
                    Section(category.rawValue) {
                        ForEach(Action.allCases.filter { $0.category == category }, id: \.self) { action in
                            ShortcutRow(action: action, store: store, hotkeys: hotkeys)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            HStack {
                Text("Click a shortcut and press new keys. ⌫ switches it off, esc cancels.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Restore Defaults") { store.config.resetShortcuts() }
            }
            .padding(12)
        }
    }
}

private struct ShortcutRow: View {
    let action: Action
    @ObservedObject var store: ConfigStore
    let hotkeys: HotKeyCenter
    @StateObject private var recorder = ShortcutRecorderModel()
    @State private var pending: KeyCombo?
    @State private var conflict: String?

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(action.title)
                if let failure = hotkeys.failures[action] {
                    Text(failure).font(.caption).foregroundStyle(.red)
                }
            }
            Spacer()
            Button {
                recorder.start(hotkeys: hotkeys) { result in handle(result) }
            } label: {
                Text(recorder.isRecording ? "Press keys…" : (store.config.combo(for: action)?.displayString ?? "Off"))
                    .frame(minWidth: 90)
                    .foregroundStyle(store.config.combo(for: action) == nil && !recorder.isRecording ? .secondary : .primary)
            }
            .buttonStyle(.bordered)
            .tint(recorder.isRecording ? .accentColor : nil)
        }
        .alert("Shortcut already in use", isPresented: Binding(
            get: { conflict != nil },
            set: { if !$0 { conflict = nil } }
        )) {
            Button("Use It Anyway") { commit(pending, force: true) }
            Button("Cancel", role: .cancel) { pending = nil }
        } message: {
            Text(conflict ?? "")
        }
    }

    private func handle(_ result: ShortcutRecorderModel.Result) {
        switch result {
        case .cancelled: break
        case .cleared: store.config.setCombo(nil, for: action)
        case .recorded(let combo): commit(combo, force: false)
        }
    }

    /// Checks for clashes *before* anything is saved, and says who owns the keys.
    private func commit(_ combo: KeyCombo?, force: Bool) {
        guard let combo else { return }
        if !force {
            let others = store.config.actions(using: combo, except: action)
            if !others.isEmpty {
                pending = combo
                conflict = "\(combo.displayString) is already used by OpenTile for “\(others.map(\.title).joined(separator: "”, “"))”. "
                    + "Using it here switches that one off."
                return
            }
            if HotKeyCenter.conflictsWithSystem(combo) {
                pending = combo
                conflict = "\(combo.displayString) is a macOS shortcut (see System Settings › Keyboard › Keyboard Shortcuts). "
                    + "OpenTile may not receive it, or macOS may stop responding to it."
                return
            }
        }
        for other in store.config.actions(using: combo, except: action) {
            store.config.setCombo(nil, for: other)
        }
        store.config.setCombo(combo, for: action)
        pending = nil
    }
}

/// Captures the next key press while recording a shortcut.
@MainActor
final class ShortcutRecorderModel: ObservableObject {
    enum Result { case recorded(KeyCombo), cleared, cancelled }

    @Published private(set) var isRecording = false
    private var monitor: Any?
    private var completion: ((Result) -> Void)?
    private weak var hotkeys: HotKeyCenter?

    func start(hotkeys: HotKeyCenter, completion: @escaping (Result) -> Void) {
        stop(.cancelled)
        self.hotkeys = hotkeys
        self.completion = completion
        isRecording = true
        // Our own global shortcuts would swallow the keys otherwise.
        hotkeys.unregisterAll()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            MainActor.assumeIsolated {
                self?.received(event)
            }
            return nil
        }
    }

    private func received(_ event: NSEvent) {
        switch event.keyCode {
        case 53: stop(.cancelled)
        case 51, 117: stop(.cleared)
        default:
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            var mods = Set<Modifier>()
            if flags.contains(.control) { mods.insert(.control) }
            if flags.contains(.option) { mods.insert(.option) }
            if flags.contains(.shift) { mods.insert(.shift) }
            if flags.contains(.command) { mods.insert(.command) }
            let isFunctionKey = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111].contains(Int(event.keyCode))
            // Plain letters without modifiers would make typing impossible.
            guard !mods.isEmpty || isFunctionKey else {
                NSSound.beep()
                return
            }
            stop(.recorded(KeyCombo(keyCode: UInt32(event.keyCode), modifiers: mods)))
        }
    }

    private func stop(_ result: Result) {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        let wasRecording = isRecording
        isRecording = false
        let done = completion
        completion = nil
        if wasRecording { done?(result) }
        // Re-register global shortcuts (also picks up the newly recorded one).
        if wasRecording, let delegate = NSApp.delegate as? AppDelegate {
            delegate.hotkeys.register(delegate.store.config)
        }
    }
}

private func prefixName(_ prefix: Set<Modifier>) -> String {
    prefix.sorted().map { m -> String in
        switch m {
        case .control: return "Control"
        case .option: return "Option"
        case .shift: return "Shift"
        case .command: return "Command"
        }
    }.joined(separator: " + ")
}

// MARK: - App rules

private struct AppRuleSettings: View {
    @ObservedObject var store: ConfigStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Choose how particular apps behave. “One column” makes every window of the app open under the previous one, at the height you pick.")
                .font(.callout).foregroundStyle(.secondary)
                .padding([.horizontal, .top], 16)
            Form {
                ForEach($store.config.appRules) { $rule in
                    RuleRow(rule: $rule) {
                        store.config.appRules.removeAll { $0.id == rule.id }
                    }
                }
            }
            .formStyle(.grouped)
            HStack {
                Menu("Add Rule for a Running App") {
                    ForEach(runningApps, id: \.bundleID) { app in
                        Button(app.name) {
                            store.config.appRules.append(AppRule(bundleID: app.bundleID, appName: app.name, behavior: .float))
                        }
                    }
                }
                .frame(maxWidth: 260)
                Spacer()
            }
            .padding(12)
        }
    }

    private struct RunningApp { let name: String; let bundleID: String }

    private var runningApps: [RunningApp] {
        let existing = Set(store.config.appRules.map { $0.bundleID.lowercased() })
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app -> RunningApp? in
                guard let id = app.bundleIdentifier, !existing.contains(id.lowercased()) else { return nil }
                return RunningApp(name: app.localizedName ?? id, bundleID: id)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

private struct RuleRow: View {
    @Binding var rule: AppRule
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(rule.appName).font(.headline)
                Text(rule.bundleID).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(role: .destructive, action: onDelete) { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
            }
            Picker("Behaviour", selection: $rule.behavior) {
                ForEach(AppRule.Behavior.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            if rule.behavior == .stack {
                Picker("Height of each window", selection: $rule.stackHeight) {
                    Text("Share equally").tag(Double?.none)
                    Text("¼ of the screen").tag(Double?.some(0.25))
                    Text("⅓ of the screen").tag(Double?.some(1.0 / 3.0))
                    Text("½ of the screen").tag(Double?.some(0.5))
                }
            }
            if rule.behavior != .float {
                Picker("Width", selection: $rule.width) {
                    Text("Default").tag(Double?.none)
                    Text("⅓").tag(Double?.some(1.0 / 3.0))
                    Text("½").tag(Double?.some(0.5))
                    Text("⅔").tag(Double?.some(2.0 / 3.0))
                    Text("Full").tag(Double?.some(1.0))
                }
            }
            TextField("Only windows whose title contains (optional)", text: Binding(
                get: { rule.titleContains ?? "" },
                set: { rule.titleContains = $0.isEmpty ? nil : $0 }
            ))
        }
        .padding(.vertical, 4)
    }
}

// MARK: - About

private struct AboutSettings: View {
    @ObservedObject var store: ConfigStore

    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
            Text("OpenTile").font(.largeTitle.weight(.semibold))
            Text("A free, open-source scrolling window manager for macOS.")
                .foregroundStyle(.secondary)
            Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev")
                .font(.caption).foregroundStyle(.secondary)
            Divider().padding(.horizontal, 60)
            Text("Everything is also in a plain JSON file you can edit, back up or share:")
                .font(.callout)
            Text(AppPaths.configFile.path).font(.caption.monospaced()).textSelection(.enabled)
            HStack {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([AppPaths.configFile]) }
                Button("Reload") { store.reload() }
                Button("Reset Everything") { store.resetToDefaults() }
            }
            if let error = store.loadError {
                Text(error).font(.caption).foregroundStyle(.red)
            }
            Spacer()
        }
        .padding(30)
    }
}

// MARK: - Controls

private struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let format: (Double) -> String

    var body: some View {
        HStack {
            Text(title)
            Slider(value: $value, in: range)
            Text(format(value)).monospacedDigit().frame(width: 64, alignment: .trailing)
        }
    }
}

private struct ModifierPicker: View {
    @Binding var modifiers: Set<Modifier>

    var body: some View {
        HStack {
            Text("While holding")
            Spacer()
            ForEach(Modifier.allCases, id: \.self) { m in
                Toggle(m.symbol, isOn: Binding(
                    get: { modifiers.contains(m) },
                    set: { on in
                        if on { modifiers.insert(m) } else if modifiers.count > 1 { modifiers.remove(m) }
                    }
                ))
                .toggleStyle(.button)
            }
        }
    }
}
