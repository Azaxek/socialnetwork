import AppKit
import Carbon.HIToolbox
import TileCore

/// Registers global shortcuts with the Carbon hot-key API (no Input Monitoring
/// permission needed) and reports conflicts.
@MainActor
final class HotKeyCenter {
    var onAction: ((Action) -> Void)?

    /// Shortcuts macOS or another app refused to give us, with the reason.
    private(set) var failures: [Action: String] = [:]

    private var refs: [EventHotKeyRef] = []
    private var actionsByID: [UInt32: Action] = [:]
    private var handler: EventHandlerRef?
    private var nextID: UInt32 = 1
    private static let signature: OSType = 0x4F54_494C  // 'OTIL'

    init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), hotKeyHandler, 1, &spec, refcon, &handler)
    }

    fileprivate func fire(_ id: UInt32) {
        guard let action = actionsByID[id] else { return }
        onAction?(action)
    }

    func register(_ config: Config) {
        unregisterAll()
        failures = [:]
        for action in Action.allCases {
            guard let combo = config.combo(for: action) else { continue }
            let id = nextID
            nextID += 1
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(
                combo.keyCode, combo.carbonModifiers,
                EventHotKeyID(signature: Self.signature, id: id),
                GetApplicationEventTarget(), 0, &ref
            )
            if status == noErr, let ref {
                refs.append(ref)
                actionsByID[id] = action
            } else if status == OSStatus(eventHotKeyExistsErr) {
                failures[action] = "\(combo.displayString) is already taken by another app."
            } else {
                failures[action] = "\(combo.displayString) could not be registered (error \(status))."
            }
        }
    }

    func unregisterAll() {
        for ref in refs { UnregisterEventHotKey(ref) }
        refs.removeAll()
        actionsByID.removeAll()
    }

    // MARK: Conflicts with macOS

    /// Shortcuts that macOS itself uses (Mission Control, Spotlight, screenshots, …),
    /// read from the system's symbolic hot key table.
    static func systemShortcuts() -> Set<KeyCombo> {
        var unmanaged: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&unmanaged) == noErr, let array = unmanaged?.takeRetainedValue() else { return [] }
        var result = Set<KeyCombo>()
        for item in (array as NSArray) {
            guard let dict = item as? NSDictionary,
                  (dict["kHISymbolicHotKeyEnabled"] as? NSNumber)?.boolValue == true,
                  let code = (dict["kHISymbolicHotKeyCode"] as? NSNumber)?.uint32Value,
                  let mods = (dict["kHISymbolicHotKeyModifiers"] as? NSNumber)?.uint32Value,
                  code < 0xFFFF
            else { continue }
            result.insert(KeyCombo(keyCode: code, carbonModifiers: mods))
        }
        return result
    }

    static func conflictsWithSystem(_ combo: KeyCombo) -> Bool {
        systemShortcuts().contains(combo)
    }
}

private func hotKeyHandler(_ next: EventHandlerCallRef?, _ event: EventRef?, _ refcon: UnsafeMutableRawPointer?) -> OSStatus {
    guard let event, let refcon else { return OSStatus(eventNotHandledErr) }
    var hotKey = EventHotKeyID()
    let status = GetEventParameter(
        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
        nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKey
    )
    guard status == noErr, hotKey.signature == 0x4F54_494C else { return OSStatus(eventNotHandledErr) }
    let center = Unmanaged<HotKeyCenter>.fromOpaque(refcon).takeUnretainedValue()
    let id = hotKey.id
    MainActor.assumeIsolated {
        center.fire(id)
    }
    return noErr
}
