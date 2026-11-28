import AppKit
import SwiftUI
import TileCore

/// A bird's-eye view of the whole row: every window as a card. Arrow keys or a click
/// to pick one, Return to go there, Escape to close.
@MainActor
final class OverviewController {
    private let manager: WindowManager
    private let model = OverviewModel()
    private var panel: OverviewPanel?

    init(manager: WindowManager) {
        self.manager = manager
    }

    var isVisible: Bool { panel?.isVisible ?? false }

    func toggle() {
        isVisible ? close() : show()
    }

    func show() {
        let data = manager.overviewColumns()
        guard !data.columns.isEmpty, let display = manager.activeDisplay else { return }
        model.columns = data.columns
        model.selected = data.focused
        model.accent = Color(nsColor: NSColor(hex: manager.config.focusRing.color) ?? .systemOrange)
        model.onPick = { [weak self] id in self?.pick(id) }

        let panel = self.panel ?? makePanel()
        self.panel = panel
        let visible = Coordinates.cocoa(display.visible)
        let width = min(visible.width - 80, max(420, Double(data.columns.count) * 190 + 40))
        panel.setFrame(NSRect(x: visible.midX - width / 2, y: visible.midY - 140, width: width, height: 280), display: true)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func close() {
        panel?.orderOut(nil)
    }

    private func pick(_ id: WindowID) {
        close()
        manager.focus(window: id)
    }

    private func makePanel() -> OverviewPanel {
        let panel = OverviewPanel(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 280),
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .modalPanel
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: OverviewView(model: model))
        panel.onKey = { [weak self] key in self?.handleKey(key) ?? false }
        panel.onResignKey = { [weak self] in self?.close() }
        return panel
    }

    private func handleKey(_ key: OverviewPanel.Key) -> Bool {
        let flat = model.columns.flatMap { $0 }
        guard !flat.isEmpty else { return false }
        let colIndex = model.columns.firstIndex { col in col.contains { $0.id == model.selected } } ?? 0
        let rowIndex = model.columns[colIndex].firstIndex { $0.id == model.selected } ?? 0
        switch key {
        case .left:
            let c = max(0, colIndex - 1)
            model.selected = model.columns[c][min(rowIndex, model.columns[c].count - 1)].id
        case .right:
            let c = min(model.columns.count - 1, colIndex + 1)
            model.selected = model.columns[c][min(rowIndex, model.columns[c].count - 1)].id
        case .up:
            model.selected = model.columns[colIndex][max(0, rowIndex - 1)].id
        case .down:
            model.selected = model.columns[colIndex][min(model.columns[colIndex].count - 1, rowIndex + 1)].id
        case .confirm:
            if let id = model.selected { pick(id) }
        case .cancel:
            close()
        }
        return true
    }
}

final class OverviewPanel: NSPanel {
    enum Key { case left, right, up, down, confirm, cancel }

    var onKey: ((Key) -> Bool)?
    var onResignKey: (() -> Void)?

    override var canBecomeKey: Bool { true }

    override func keyDown(with event: NSEvent) {
        let key: Key?
        switch event.keyCode {
        case 123: key = .left
        case 124: key = .right
        case 126: key = .up
        case 125: key = .down
        case 36, 76, 49: key = .confirm
        case 53: key = .cancel
        default: key = nil
        }
        if let key, onKey?(key) == true { return }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        _ = onKey?(.cancel)
    }

    override func resignKey() {
        super.resignKey()
        onResignKey?()
    }
}

@MainActor
final class OverviewModel: ObservableObject {
    @Published var columns: [[WindowManager.OverviewItem]] = []
    @Published var selected: WindowID?
    @Published var accent: Color = .orange
    var onPick: ((WindowID) -> Void)?
}

struct OverviewView: View {
    @ObservedObject var model: OverviewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Your row").font(.headline)
                Spacer()
                Text("← → ↑ ↓ to choose · ↩ to go · esc to close")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(Array(model.columns.enumerated()), id: \.offset) { index, column in
                            VStack(spacing: 8) {
                                ForEach(column) { item in
                                    card(item, number: index + 1).id(item.id)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .onChange(of: model.selected) { id in
                    if let id { withAnimation { proxy.scrollTo(id, anchor: .center) } }
                }
                .onAppear {
                    if let id = model.selected { proxy.scrollTo(id, anchor: .center) }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    private func card(_ item: WindowManager.OverviewItem, number: Int) -> some View {
        let isSelected = item.id == model.selected
        return VStack(spacing: 6) {
            HStack {
                Text("\(number)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Spacer()
            }
            if let icon = NSRunningApplication(processIdentifier: item.pid)?.icon {
                Image(nsImage: icon).resizable().frame(width: 44, height: 44)
            }
            Text(item.appName).font(.callout.weight(.semibold)).lineLimit(1)
            Text(item.title.isEmpty ? " " : item.title)
                .font(.caption).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.center)
        }
        .padding(10)
        .frame(width: 170)
        .frame(minHeight: 80, maxHeight: .infinity)
        .background(Color.primary.opacity(isSelected ? 0.10 : 0.04), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(isSelected ? model.accent : .clear, lineWidth: 3))
        .contentShape(Rectangle())
        .onTapGesture { model.onPick?(item.id) }
        .onHover { inside in if inside { model.selected = item.id } }
    }
}
