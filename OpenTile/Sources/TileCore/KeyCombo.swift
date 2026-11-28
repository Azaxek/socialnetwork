import Foundation

public enum Modifier: String, Codable, CaseIterable, Hashable, Sendable, Comparable {
    case control = "ctrl"
    case option = "opt"
    case shift
    case command = "cmd"

    /// Display order used by macOS menus: ⌃ ⌥ ⇧ ⌘.
    var order: Int {
        switch self {
        case .control: return 0
        case .option: return 1
        case .shift: return 2
        case .command: return 3
        }
    }

    public static func < (a: Modifier, b: Modifier) -> Bool { a.order < b.order }

    public var symbol: String {
        switch self {
        case .control: return "⌃"
        case .option: return "⌥"
        case .shift: return "⇧"
        case .command: return "⌘"
        }
    }

    /// Carbon modifier mask (cmdKey, shiftKey, optionKey, controlKey).
    public var carbonMask: UInt32 {
        switch self {
        case .command: return 0x0100
        case .shift: return 0x0200
        case .option: return 0x0800
        case .control: return 0x1000
        }
    }

    static func parse(_ token: String) -> Modifier? {
        switch token.lowercased() {
        case "ctrl", "control", "⌃", "^": return .control
        case "opt", "option", "alt", "⌥": return .option
        case "shift", "⇧": return .shift
        case "cmd", "command", "⌘", "super": return .command
        default: return nil
        }
    }
}

/// A keyboard shortcut: a macOS virtual key code plus modifiers.
/// Stored in the config file as a readable string such as `"ctrl+opt+left"`.
public struct KeyCombo: Hashable, Sendable, Codable, CustomStringConvertible {
    public var keyCode: UInt32
    public var modifiers: Set<Modifier>

    public init(keyCode: UInt32, modifiers: Set<Modifier>) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    public init(keyCode: UInt32, carbonModifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = Set(Modifier.allCases.filter { carbonModifiers & $0.carbonMask != 0 })
    }

    public var carbonModifiers: UInt32 {
        modifiers.reduce(0) { $0 | $1.carbonMask }
    }

    /// Parses strings like `"ctrl+opt+left"`, `"⌃⌥Z"` or `"cmd+shift+="`.
    public init?(string raw: String) {
        let s = raw.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { return nil }

        var mods = Set<Modifier>()
        var keyToken: String?

        if s.contains("+") && s.count > 1 {
            // "ctrl+opt+=" or "ctrl+opt++" — the last token is the key.
            var parts = s.components(separatedBy: "+")
            if s.hasSuffix("++") {
                parts.removeLast(2)
                parts.append("+")
            }
            guard let last = parts.popLast(), !last.isEmpty else { return nil }
            for p in parts where !p.isEmpty {
                guard let m = Modifier.parse(p.trimmingCharacters(in: .whitespaces)) else { return nil }
                mods.insert(m)
            }
            keyToken = last.trimmingCharacters(in: .whitespaces)
        } else {
            // Symbol form: "⌃⌥Z"
            var rest = Substring(s)
            while let first = rest.first, let m = Modifier.parse(String(first)), rest.count > 1 {
                mods.insert(m)
                rest = rest.dropFirst()
            }
            keyToken = String(rest)
        }

        guard let token = keyToken, let code = KeyCodes.code(for: token) else { return nil }
        self.keyCode = code
        self.modifiers = mods
    }

    /// Config-file form, e.g. `ctrl+opt+left`.
    public var stringValue: String {
        let mods = modifiers.sorted().map(\.rawValue)
        return (mods + [KeyCodes.name(for: keyCode)]).joined(separator: "+")
    }

    /// Menu form, e.g. `⌃⌥←`.
    public var displayString: String {
        modifiers.sorted().map(\.symbol).joined() + KeyCodes.symbol(for: keyCode)
    }

    public var description: String { stringValue }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let s = try c.decode(String.self)
        guard let combo = KeyCombo(string: s) else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Unrecognised shortcut \"\(s)\"")
        }
        self = combo
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(stringValue)
    }
}

/// macOS virtual key codes (ANSI layout) and their names.
public enum KeyCodes {
    static let table: [(name: String, code: UInt32, symbol: String)] = [
        ("a", 0, "A"), ("s", 1, "S"), ("d", 2, "D"), ("f", 3, "F"), ("h", 4, "H"), ("g", 5, "G"),
        ("z", 6, "Z"), ("x", 7, "X"), ("c", 8, "C"), ("v", 9, "V"), ("b", 11, "B"), ("q", 12, "Q"),
        ("w", 13, "W"), ("e", 14, "E"), ("r", 15, "R"), ("y", 16, "Y"), ("t", 17, "T"),
        ("1", 18, "1"), ("2", 19, "2"), ("3", 20, "3"), ("4", 21, "4"), ("6", 22, "6"), ("5", 23, "5"),
        ("=", 24, "="), ("9", 25, "9"), ("7", 26, "7"), ("-", 27, "-"), ("8", 28, "8"), ("0", 29, "0"),
        ("]", 30, "]"), ("o", 31, "O"), ("u", 32, "U"), ("[", 33, "["), ("i", 34, "I"), ("p", 35, "P"),
        ("return", 36, "↩"), ("l", 37, "L"), ("j", 38, "J"), ("'", 39, "'"), ("k", 40, "K"),
        (";", 41, ";"), ("\\", 42, "\\"), (",", 43, ","), ("/", 44, "/"), ("n", 45, "N"), ("m", 46, "M"),
        (".", 47, "."), ("tab", 48, "⇥"), ("space", 49, "Space"), ("`", 50, "`"), ("delete", 51, "⌫"),
        ("escape", 53, "⎋"),
        ("f1", 122, "F1"), ("f2", 120, "F2"), ("f3", 99, "F3"), ("f4", 118, "F4"), ("f5", 96, "F5"),
        ("f6", 97, "F6"), ("f7", 98, "F7"), ("f8", 100, "F8"), ("f9", 101, "F9"), ("f10", 109, "F10"),
        ("f11", 103, "F11"), ("f12", 111, "F12"),
        ("home", 115, "↖"), ("pageup", 116, "⇞"), ("forwarddelete", 117, "⌦"), ("end", 119, "↘"),
        ("pagedown", 121, "⇟"), ("left", 123, "←"), ("right", 124, "→"), ("down", 125, "↓"), ("up", 126, "↑"),
    ]

    static let aliases: [String: String] = [
        "enter": "return", "esc": "escape", "backspace": "delete", "del": "forwarddelete",
        "minus": "-", "equal": "=", "equals": "=", "plus": "=", "+": "=", "comma": ",", "period": ".",
        "dot": ".", "slash": "/", "backslash": "\\", "semicolon": ";", "quote": "'", "grave": "`",
        "leftbracket": "[", "rightbracket": "]", "pgup": "pageup", "pgdn": "pagedown",
        "←": "left", "→": "right", "↑": "up", "↓": "down", "arrowleft": "left", "arrowright": "right",
        "arrowup": "up", "arrowdown": "down",
    ]

    public static func code(for token: String) -> UInt32? {
        let t = token.lowercased()
        let name = aliases[t] ?? t
        if let entry = table.first(where: { $0.name == name }) { return entry.code }
        if name.hasPrefix("key"), let raw = UInt32(name.dropFirst(3)), raw < 128 { return raw }
        return nil
    }

    public static func name(for code: UInt32) -> String {
        table.first(where: { $0.code == code })?.name ?? "key\(code)"
    }

    public static func symbol(for code: UInt32) -> String {
        table.first(where: { $0.code == code })?.symbol ?? "#\(code)"
    }
}
