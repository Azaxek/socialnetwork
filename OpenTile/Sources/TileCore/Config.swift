import Foundation

// All config types decode leniently: any missing or malformed key falls back to its
// default, so a hand-edited config file never breaks the app and old files keep
// working when new options are added.

extension KeyedDecodingContainer {
    func value<T: Decodable>(_ key: Key, _ fallback: T) -> T {
        (try? decodeIfPresent(T.self, forKey: key)) ?? fallback
    }
}

extension LayoutSettings: Codable {
    enum CodingKeys: String, CodingKey { case gap, outerGap, peek, scrollMode }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = LayoutSettings()
        self.init(
            gap: max(0, c.value(.gap, d.gap)),
            outerGap: max(0, c.value(.outerGap, d.outerGap)),
            peek: max(1, c.value(.peek, d.peek)),
            scrollMode: c.value(.scrollMode, d.scrollMode)
        )
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(gap, forKey: .gap)
        try c.encode(outerGap, forKey: .outerGap)
        try c.encode(peek, forKey: .peek)
        try c.encode(scrollMode, forKey: .scrollMode)
    }
}

/// Space to keep free along each edge of the screen (for a widget strip, a second
/// bar…). Windows in the row stop short of it.
public struct Insets: Codable, Equatable, Sendable {
    public var top: Double
    public var left: Double
    public var bottom: Double
    public var right: Double

    public init(top: Double = 0, left: Double = 0, bottom: Double = 0, right: Double = 0) {
        self.top = top
        self.left = left
        self.bottom = bottom
        self.right = right
    }

    enum CodingKeys: String, CodingKey { case top, left, bottom, right }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func side(_ k: CodingKeys) -> Double { min(max(c.value(k, 0.0), 0), 800) }
        self.init(top: side(.top), left: side(.left), bottom: side(.bottom), right: side(.right))
    }

    public var isZero: Bool { top == 0 && left == 0 && bottom == 0 && right == 0 }
}

extension Rect {
    /// This rect with `insets` taken off its edges (never smaller than 200 × 150).
    public func inset(by insets: Insets) -> Rect {
        let w = max(200, width - insets.left - insets.right)
        let h = max(150, height - insets.top - insets.bottom)
        return Rect(x: x + min(insets.left, width - w), y: y + min(insets.top, height - h), width: w, height: h)
    }
}

/// Light, Dark or following the Mac, for OpenTile's own windows.
public enum AppearanceMode: String, Codable, CaseIterable, Sendable {
    case automatic, light, dark

    public var title: String {
        switch self {
        case .automatic: return "Automatic"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

public struct FocusRingSettings: Codable, Equatable, Sendable {
    /// The orange default used by OpenTile 0.1; migrated to `accent`.
    public static let legacyDefaultColor = "#E8774A"

    public var enabled = true
    /// "accent" follows the macOS accent colour; otherwise a hex colour like "#5E9EFF".
    public var color = "accent"
    public var width = 3.0
    public var cornerRadius = 12.0

    public init() {}

    enum CodingKeys: String, CodingKey { case enabled, color, width, cornerRadius }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = FocusRingSettings()
        enabled = c.value(.enabled, d.enabled)
        color = c.value(.color, d.color)
        width = min(max(c.value(.width, d.width), 1), 20)
        cornerRadius = max(0, c.value(.cornerRadius, d.cornerRadius))
    }
}

public struct MinimapSettings: Codable, Equatable, Sendable {
    public var enabled = true
    /// Seconds the minimap stays on screen after the row changes.
    public var duration = 1.2

    public init() {}

    enum CodingKeys: String, CodingKey { case enabled, duration }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = MinimapSettings()
        enabled = c.value(.enabled, d.enabled)
        duration = min(max(c.value(.duration, d.duration), 0.2), 10)
    }
}

public struct AnimationSettings: Codable, Equatable, Sendable {
    public var enabled = true
    public var duration = 0.18

    public init() {}

    enum CodingKeys: String, CodingKey { case enabled, duration }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AnimationSettings()
        enabled = c.value(.enabled, d.enabled)
        duration = min(max(c.value(.duration, d.duration), 0.05), 1)
    }
}

public struct GestureSettings: Codable, Equatable, Sendable {
    /// Scroll (two fingers on a trackpad, or a mouse wheel) while holding the
    /// modifiers to slide the row.
    public var enabled = true
    public var modifiers: Set<Modifier> = [.control, .option]
    public var sensitivity = 1.0
    public var invert = false

    public init() {}

    enum CodingKeys: String, CodingKey { case enabled, modifiers, sensitivity, invert }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = GestureSettings()
        enabled = c.value(.enabled, d.enabled)
        modifiers = c.value(.modifiers, d.modifiers)
        sensitivity = min(max(c.value(.sensitivity, d.sensitivity), 0.1), 5)
        invert = c.value(.invert, d.invert)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(enabled, forKey: .enabled)
        try c.encode(modifiers.sorted(), forKey: .modifiers)
        try c.encode(sensitivity, forKey: .sensitivity)
        try c.encode(invert, forKey: .invert)
    }
}

/// Per-app behaviour ("App Rules").
public struct AppRule: Codable, Equatable, Identifiable, Sendable {
    public enum Behavior: String, Codable, CaseIterable, Sendable {
        /// A normal column in the row.
        case tile
        /// New windows of the app open under each other in one column.
        case stack
        /// Left alone: never tiled.
        case float

        public var title: String {
            switch self {
            case .tile: return "Tile"
            case .stack: return "One column for all its windows"
            case .float: return "Float (don't tile)"
            }
        }
    }

    public var id: UUID
    public var bundleID: String
    public var appName: String
    public var behavior: Behavior
    /// Only apply to windows whose title contains this text (optional).
    public var titleContains: String?
    /// Width for new windows, as a fraction of the screen (optional).
    public var width: Double?
    /// Height of each new window in a `.stack` column, as a fraction (optional).
    public var stackHeight: Double?

    public init(
        id: UUID = UUID(), bundleID: String, appName: String, behavior: Behavior,
        titleContains: String? = nil, width: Double? = nil, stackHeight: Double? = nil
    ) {
        self.id = id
        self.bundleID = bundleID
        self.appName = appName
        self.behavior = behavior
        self.titleContains = titleContains
        self.width = width
        self.stackHeight = stackHeight
    }

    enum CodingKeys: String, CodingKey { case id, bundleID, appName, behavior, titleContains, width, stackHeight }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, UUID())
        bundleID = try c.decode(String.self, forKey: .bundleID)
        appName = c.value(.appName, bundleID)
        behavior = c.value(.behavior, .tile)
        titleContains = try? c.decodeIfPresent(String.self, forKey: .titleContains)
        width = try? c.decodeIfPresent(Double.self, forKey: .width)
        stackHeight = try? c.decodeIfPresent(Double.self, forKey: .stackHeight)
    }

    public func matches(bundleID other: String, title: String) -> Bool {
        guard bundleID.caseInsensitiveCompare(other) == .orderedSame else { return false }
        if let needle = titleContains, !needle.isEmpty {
            return title.localizedCaseInsensitiveContains(needle)
        }
        return true
    }

    public static let defaults: [AppRule] = [
        AppRule(bundleID: "com.apple.systempreferences", appName: "System Settings", behavior: .float),
        AppRule(bundleID: "com.apple.calculator", appName: "Calculator", behavior: .float),
        AppRule(bundleID: "com.apple.archiveutility", appName: "Archive Utility", behavior: .float),
        AppRule(bundleID: "com.apple.MobileSMS", appName: "Messages", behavior: .stack, stackHeight: 0.5),
    ]
}

public struct Config: Codable, Equatable, Sendable {
    public var layout = LayoutSettings()
    /// Widths that "Cycle width" steps through, as fractions of the screen.
    public var widthPresets: [Double] = [1.0 / 3.0, 0.5, 2.0 / 3.0, 1.0]
    /// How much "Make wider/narrower" changes the width, as a fraction of the screen.
    public var widthStep = 0.1
    /// Width of newly opened windows as a fraction of the screen; nil keeps the app's own width.
    public var newWindowWidth: Double?
    /// Focus left from the first window wraps to the last one (and back).
    public var wrapFocus = false
    /// When you resize a window by dragging its edge, the row adopts the new width.
    public var adoptManualResize = true
    /// Remember the order of the row across restarts.
    public var rememberOrder = true
    public var focusRing = FocusRingSettings()
    public var minimap = MinimapSettings()
    public var animation = AnimationSettings()
    public var gesture = GestureSettings()
    /// Space kept free along the screen edges.
    public var reservedSpace = Insets()
    /// The modifiers every default shortcut starts with (⌃⌥, ⌥ or ⌘⌥).
    public var shortcutPrefix: Set<Modifier> = [.control, .option]
    /// Light, Dark or Automatic for OpenTile's own windows.
    public var appearance: AppearanceMode = .automatic
    public var appRules: [AppRule] = AppRule.defaults
    /// Action raw value → shortcut string. Missing means "use the default";
    /// an empty string means "switched off".
    public var shortcuts: [String: String] = [:]

    public init() {}

    enum CodingKeys: String, CodingKey {
        case layout, widthPresets, widthStep, newWindowWidth, wrapFocus, adoptManualResize, rememberOrder
        case focusRing, minimap, animation, gesture, appRules, shortcuts
        case reservedSpace, shortcutPrefix, appearance
    }

    /// The prefixes offered in Settings.
    public static let prefixChoices: [Set<Modifier>] = [[.control, .option], [.option], [.command, .option]]

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Config()
        layout = c.value(.layout, d.layout)
        let presets = c.value(.widthPresets, d.widthPresets).filter { $0 > 0 && $0 <= 1 }
        widthPresets = presets.isEmpty ? d.widthPresets : presets
        widthStep = min(max(c.value(.widthStep, d.widthStep), 0.01), 0.5)
        let rawWidth: Double? = (try? c.decodeIfPresent(Double.self, forKey: .newWindowWidth)) ?? nil
        newWindowWidth = rawWidth.map { min(max($0, 0.1), 1) }
        wrapFocus = c.value(.wrapFocus, d.wrapFocus)
        adoptManualResize = c.value(.adoptManualResize, d.adoptManualResize)
        rememberOrder = c.value(.rememberOrder, d.rememberOrder)
        focusRing = c.value(.focusRing, d.focusRing)
        minimap = c.value(.minimap, d.minimap)
        animation = c.value(.animation, d.animation)
        gesture = c.value(.gesture, d.gesture)
        reservedSpace = c.value(.reservedSpace, d.reservedSpace)
        let prefix = c.value(.shortcutPrefix, d.shortcutPrefix)
        shortcutPrefix = prefix.subtracting([.shift]).isEmpty ? d.shortcutPrefix : prefix.subtracting([.shift])
        appearance = c.value(.appearance, d.appearance)
        appRules = Config.decodeRules(c) ?? d.appRules
        shortcuts = c.value(.shortcuts, d.shortcuts)
    }

    /// Decodes rules one by one so a single bad entry doesn't drop the others.
    private static func decodeRules(_ c: KeyedDecodingContainer<CodingKeys>) -> [AppRule]? {
        guard var list = try? c.nestedUnkeyedContainer(forKey: .appRules) else { return nil }
        var rules: [AppRule] = []
        while !list.isAtEnd {
            if let rule = try? list.decode(AppRule.self) {
                rules.append(rule)
            } else {
                _ = try? list.decode(DiscardedValue.self)
            }
        }
        return rules
    }

    private struct DiscardedValue: Decodable {
        init(from decoder: Decoder) throws {}
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(layout, forKey: .layout)
        try c.encode(widthPresets, forKey: .widthPresets)
        try c.encode(widthStep, forKey: .widthStep)
        try c.encode(newWindowWidth, forKey: .newWindowWidth)
        try c.encode(wrapFocus, forKey: .wrapFocus)
        try c.encode(adoptManualResize, forKey: .adoptManualResize)
        try c.encode(rememberOrder, forKey: .rememberOrder)
        try c.encode(focusRing, forKey: .focusRing)
        try c.encode(minimap, forKey: .minimap)
        try c.encode(animation, forKey: .animation)
        try c.encode(gesture, forKey: .gesture)
        try c.encode(reservedSpace, forKey: .reservedSpace)
        try c.encode(shortcutPrefix.sorted(), forKey: .shortcutPrefix)
        try c.encode(appearance, forKey: .appearance)
        try c.encode(appRules, forKey: .appRules)
        try c.encode(shortcuts, forKey: .shortcuts)
    }

    // MARK: Shortcuts

    /// The effective shortcut for an action (user override, else default), nil when off.
    public func combo(for action: Action) -> KeyCombo? {
        if let raw = shortcuts[action.rawValue] { return KeyCombo(string: raw) }
        return defaultCombo(for: action)
    }

    /// The built-in shortcut, starting with the chosen prefix instead of ⌃⌥.
    public func defaultCombo(for action: Action) -> KeyCombo? {
        guard let raw = Action.defaultShortcuts[action], var combo = KeyCombo(string: raw) else { return nil }
        combo.modifiers.subtract([.control, .option])
        combo.modifiers.formUnion(shortcutPrefix.isEmpty ? [.control, .option] : shortcutPrefix)
        return combo
    }

    /// Sets (or with nil, switches off) the shortcut of an action.
    public mutating func setCombo(_ combo: KeyCombo?, for action: Action) {
        shortcuts[action.rawValue] = combo?.stringValue ?? ""
    }

    public mutating func resetShortcuts() { shortcuts = [:] }

    /// All effective shortcuts.
    public var effectiveShortcuts: [Action: KeyCombo] {
        var map: [Action: KeyCombo] = [:]
        for action in Action.allCases {
            if let combo = combo(for: action) { map[action] = combo }
        }
        return map
    }

    /// Other actions that already use `combo`.
    public func actions(using combo: KeyCombo, except: Action? = nil) -> [Action] {
        Action.allCases.filter { $0 != except && self.combo(for: $0) == combo }
    }

    /// Shortcuts bound to more than one action.
    public var duplicateShortcuts: [KeyCombo: [Action]] {
        var byCombo: [KeyCombo: [Action]] = [:]
        for (action, combo) in effectiveShortcuts { byCombo[combo, default: []].append(action) }
        return byCombo.filter { $0.value.count > 1 }
    }

    // MARK: Rules

    public func rule(bundleID: String, title: String) -> AppRule? {
        // Rules with a title filter are more specific, so they win.
        appRules.first { $0.titleContains?.isEmpty == false && $0.matches(bundleID: bundleID, title: title) }
            ?? appRules.first { $0.matches(bundleID: bundleID, title: title) }
    }

    // MARK: Serialisation

    public static func decode(_ data: Data) throws -> Config {
        try JSONDecoder().decode(Config.self, from: data)
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}
