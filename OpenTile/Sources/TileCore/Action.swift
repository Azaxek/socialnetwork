import Foundation

/// Everything OpenTile can do from a shortcut, the menu, the overview or a URL.
public enum Action: String, CaseIterable, Codable, Sendable {
    case focusLeft, focusRight, focusUp, focusDown, focusFirst, focusLast
    case focusColumn1, focusColumn2, focusColumn3, focusColumn4, focusColumn5
    case focusColumn6, focusColumn7, focusColumn8, focusColumn9
    case moveLeft, moveRight, moveUp, moveDown, moveToFirst, moveToLast
    case cycleWidth, cycleWidthBackward, growWidth, shrinkWidth, fillScreen, equalizeStack
    case stack, unstack
    case fullView, snapBack, center, toggleFloat
    case overview
    case focusNextDisplay, focusPreviousDisplay, moveToNextDisplay, moveToPreviousDisplay
    case togglePause

    public enum Category: String, CaseIterable, Sendable {
        case navigate = "Move around"
        case arrange = "Rearrange"
        case size = "Resize & stack"
        case view = "View"
        case displays = "Two screens"
        case app = "OpenTile"
    }

    public var category: Category {
        switch self {
        case .focusLeft, .focusRight, .focusUp, .focusDown, .focusFirst, .focusLast,
             .focusColumn1, .focusColumn2, .focusColumn3, .focusColumn4, .focusColumn5,
             .focusColumn6, .focusColumn7, .focusColumn8, .focusColumn9:
            return .navigate
        case .moveLeft, .moveRight, .moveUp, .moveDown, .moveToFirst, .moveToLast:
            return .arrange
        case .cycleWidth, .cycleWidthBackward, .growWidth, .shrinkWidth, .fillScreen, .equalizeStack, .stack, .unstack:
            return .size
        case .fullView, .snapBack, .center, .toggleFloat, .overview:
            return .view
        case .focusNextDisplay, .focusPreviousDisplay, .moveToNextDisplay, .moveToPreviousDisplay:
            return .displays
        case .togglePause:
            return .app
        }
    }

    /// 1-based column number for the `focusColumnN` actions.
    public var columnNumber: Int? {
        guard rawValue.hasPrefix("focusColumn"), let n = Int(rawValue.dropFirst("focusColumn".count)) else {
            return nil
        }
        return n
    }

    public var title: String {
        if let n = columnNumber { return "Jump to window \(n)" }
        switch self {
        case .focusLeft: return "Focus window on the left"
        case .focusRight: return "Focus window on the right"
        case .focusUp: return "Focus window above (in a stack)"
        case .focusDown: return "Focus window below (in a stack)"
        case .focusFirst: return "Jump to first window"
        case .focusLast: return "Jump to last window"
        case .moveLeft: return "Move window left"
        case .moveRight: return "Move window right"
        case .moveUp: return "Move window up (in a stack)"
        case .moveDown: return "Move window down (in a stack)"
        case .moveToFirst: return "Move window to the start of the row"
        case .moveToLast: return "Move window to the end of the row"
        case .cycleWidth: return "Cycle width (⅓ · ½ · ⅔ · full)"
        case .cycleWidthBackward: return "Cycle width backwards"
        case .growWidth: return "Make wider"
        case .shrinkWidth: return "Make narrower"
        case .fillScreen: return "Fill the screen (full width)"
        case .equalizeStack: return "Equal heights in stack"
        case .stack: return "Stack onto window on the left"
        case .unstack: return "Take window out of stack"
        case .fullView: return "Full view (toggle)"
        case .snapBack: return "Snap back into the row"
        case .center: return "Center focused window"
        case .toggleFloat: return "Float / tile window"
        case .overview: return "Overview of the row"
        case .focusNextDisplay: return "Focus next screen"
        case .focusPreviousDisplay: return "Focus previous screen"
        case .moveToNextDisplay: return "Move window to next screen"
        case .moveToPreviousDisplay: return "Move window to previous screen"
        case .togglePause: return "Pause / resume tiling"
        default: return rawValue
        }
    }

    /// Accepts `focusRight`, `focus-right`, `focus_right`, `FOCUS RIGHT`…
    public init?(loose: String) {
        let key = loose.lowercased().filter { $0.isLetter || $0.isNumber }
        guard let match = Action.allCases.first(where: { $0.rawValue.lowercased() == key }) else { return nil }
        self = match
    }

    /// Kebab-case name used by the URL scheme and CLI, e.g. `focus-right`.
    public var kebabName: String {
        var out = ""
        for ch in rawValue {
            if ch.isUppercase || (ch.isNumber && !(out.last?.isNumber ?? false)) {
                out.append("-")
            }
            out.append(contentsOf: ch.lowercased())
        }
        return out
    }

    public static let defaultShortcuts: [Action: String] = {
        var map: [Action: String] = [
            .focusLeft: "ctrl+opt+left",
            .focusRight: "ctrl+opt+right",
            .focusUp: "ctrl+opt+up",
            .focusDown: "ctrl+opt+down",
            .focusFirst: "ctrl+opt+home",
            .focusLast: "ctrl+opt+end",
            .moveLeft: "ctrl+opt+shift+left",
            .moveRight: "ctrl+opt+shift+right",
            .moveUp: "ctrl+opt+shift+up",
            .moveDown: "ctrl+opt+shift+down",
            .moveToFirst: "ctrl+opt+shift+home",
            .moveToLast: "ctrl+opt+shift+end",
            .cycleWidth: "ctrl+opt+r",
            .cycleWidthBackward: "ctrl+opt+shift+r",
            .growWidth: "ctrl+opt+=",
            .shrinkWidth: "ctrl+opt+-",
            .equalizeStack: "ctrl+opt+shift+=",
            .stack: "ctrl+opt+s",
            .unstack: "ctrl+opt+shift+s",
            .fullView: "ctrl+opt+z",
            .snapBack: "ctrl+opt+e",
            .center: "ctrl+opt+c",
            .fillScreen: "ctrl+opt+f",
            .toggleFloat: "ctrl+opt+shift+f",
            .overview: "ctrl+opt+o",
            .focusNextDisplay: "ctrl+opt+.",
            .focusPreviousDisplay: "ctrl+opt+,",
            .moveToNextDisplay: "ctrl+opt+shift+.",
            .moveToPreviousDisplay: "ctrl+opt+shift+,",
            .togglePause: "ctrl+opt+p",
        ]
        for n in 1...9 {
            if let a = Action(rawValue: "focusColumn\(n)") { map[a] = "ctrl+opt+\(n)" }
        }
        return map
    }()
}
