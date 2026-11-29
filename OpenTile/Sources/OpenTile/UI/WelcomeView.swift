import AppKit
import SwiftUI
import TileCore

/// Tracks which of the starter shortcuts the user has tried, for the practice list.
@MainActor
final class WelcomeModel: ObservableObject {
    @Published var practiced: Set<Action> = []

    struct Starter: Hashable {
        let action: Action
        let alternate: Action?
        let what: String
    }

    static let starters: [Starter] = [
        Starter(action: .focusRight, alternate: .focusLeft, what: "Move between windows"),
        Starter(action: .moveRight, alternate: .moveLeft, what: "Move a window along the row"),
        Starter(action: .cycleWidth, alternate: nil, what: "Change the width"),
        Starter(action: .fillScreen, alternate: nil, what: "Fill the screen"),
        Starter(action: .center, alternate: nil, what: "Bring it to the centre"),
    ]

    func record(_ action: Action) {
        for starter in Self.starters where starter.action == action || starter.alternate == action {
            practiced.insert(starter.action)
        }
    }
}

/// Things on this Mac that stop tiling from working well, checked live.
struct SetupCheck: Identifiable {
    let id: String
    let ok: Bool
    let title: String
    let detail: String
    let fixTitle: String?
    let fix: (() -> Void)?

    @MainActor
    static func current(hotkeyFailures: Int, openAccessibility: @escaping () -> Void,
                        openSettings: @escaping () -> Void) -> [SetupCheck] {
        var checks: [SetupCheck] = []
        let trusted = AX.isTrusted(prompt: false)
        checks.append(SetupCheck(
            id: "ax", ok: trusted,
            title: trusted ? "OpenTile can arrange your windows" : "OpenTile needs one permission",
            detail: trusted ? "Accessibility access is on."
                : "Switch OpenTile on in System Settings › Privacy & Security › Accessibility.",
            fixTitle: trusted ? nil : "Open System Settings", fix: trusted ? nil : openAccessibility))

        checks.append(SetupCheck(
            id: "keys", ok: hotkeyFailures == 0,
            title: hotkeyFailures == 0 ? "All shortcuts are ready" : "\(hotkeyFailures) shortcut(s) are taken by another app",
            detail: hotkeyFailures == 0 ? "Every shortcut registered without a clash."
                : "Pick different keys for them in Settings › Shortcuts.",
            fixTitle: hotkeyFailures == 0 ? nil : "Open Settings", fix: hotkeyFailures == 0 ? nil : openSettings))

        let stageManager = UserDefaults(suiteName: "com.apple.WindowManager")?.bool(forKey: "GloballyEnabled") ?? false
        checks.append(SetupCheck(
            id: "stage", ok: !stageManager,
            title: stageManager ? "Stage Manager is on" : "Stage Manager is off",
            detail: stageManager ? "Stage Manager rearranges windows too and fights with the row. Turn it off in Control Centre."
                : "Nothing else is rearranging your windows.",
            fixTitle: nil, fix: nil))

        if NSScreen.screens.count > 1 {
            let spans = UserDefaults(suiteName: "com.apple.spaces")?.bool(forKey: "spans-displays") ?? false
            checks.append(SetupCheck(
                id: "spaces", ok: !spans,
                title: spans ? "Your screens share one Space" : "Each screen has its own Space",
                detail: spans ? "Turn on “Displays have separate Spaces” in System Settings › Desktop & Dock, then log out and back in."
                    : "Each screen gets its own row.",
                fixTitle: nil, fix: nil))
        }

        checks.append(SetupCheck(
            id: "login", ok: LoginItem.isEnabled,
            title: LoginItem.isEnabled ? "Starts when you log in" : "Doesn't start by itself yet",
            detail: LoginItem.isEnabled ? "OpenTile opens automatically after a restart."
                : "Turn on Launch at Login so your row is ready after every restart.",
            fixTitle: LoginItem.isEnabled ? nil : "Turn On", fix: LoginItem.isEnabled ? nil : { LoginItem.set(true) }))
        return checks
    }
}

struct WelcomeView: View {
    @ObservedObject var model: WelcomeModel
    @ObservedObject var store: ConfigStore
    let hotkeys: HotKeyCenter
    let openAccessibility: () -> Void
    let openSettings: () -> Void
    let close: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                section("Three things to know") {
                    VStack(alignment: .leading, spacing: 8) {
                        bullet("1", "Open anything. Each new window gets a spot in your row.")
                        bullet("2", "It lands right after the window you're using. Nothing else changes size.")
                        bullet("3", "Glide along: hold \(prefix) and tap ← or →, or scroll sideways while holding \(gesturePrefix).")
                    }
                }
                section("Your Mac") {
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(SetupCheck.current(hotkeyFailures: hotkeys.failures.count,
                                                       openAccessibility: openAccessibility,
                                                       openSettings: openSettings)) { check in
                                checkRow(check)
                            }
                        }
                    }
                }
                section("Practise the five you need") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Try them now on your real windows. Each one ticks off when you use it.")
                            .font(.callout).foregroundStyle(.secondary)
                        ForEach(WelcomeModel.starters, id: \.action) { starter in
                            practiceRow(starter.action, starter.what)
                        }
                    }
                }
                HStack {
                    Button("All Shortcuts…", action: openSettings)
                    Spacer()
                    Button("Done", action: close).keyboardShortcut(.defaultAction)
                }
            }
            .padding(28)
        }
        .frame(width: 560, height: 680)
    }

    private var prefix: String {
        store.config.shortcutPrefix.sorted().map(\.symbol).joined()
    }

    private var gesturePrefix: String {
        store.config.gesture.modifiers.sorted().map(\.symbol).joined()
    }

    private var header: some View {
        HStack(spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72)
            VStack(alignment: .leading, spacing: 4) {
                Text("Welcome to OpenTile").font(.title.weight(.semibold))
                Text("Your windows side by side in one calm row. Free and open source.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
    }

    private func bullet(_ number: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(number).font(.callout.monospacedDigit().weight(.semibold)).foregroundStyle(.tint)
            Text(text)
        }
    }

    private func checkRow(_ check: SetupCheck) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: check.ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(check.ok ? Color.green : Color.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(check.title)
                Text(check.detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let title = check.fixTitle, let fix = check.fix {
                Button(title, action: fix)
            }
        }
    }

    private func practiceRow(_ action: Action, _ what: String) -> some View {
        let done = model.practiced.contains(action)
        return HStack {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(done ? Color.green : Color.secondary)
            Text(what)
            Spacer()
            Text(store.config.combo(for: action)?.displayString ?? "Off")
                .font(.body.monospaced())
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
        }
    }
}
