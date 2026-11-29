import XCTest
@testable import TileCore

final class ConfigTests: XCTestCase {
    func testKeyComboParsing() {
        XCTAssertEqual(KeyCombo(string: "ctrl+opt+left"), KeyCombo(keyCode: 123, modifiers: [.control, .option]))
        XCTAssertEqual(KeyCombo(string: "Control+Option+Z"), KeyCombo(keyCode: 6, modifiers: [.control, .option]))
        XCTAssertEqual(KeyCombo(string: "⌃⌥Z"), KeyCombo(keyCode: 6, modifiers: [.control, .option]))
        XCTAssertEqual(KeyCombo(string: "cmd+shift+="), KeyCombo(keyCode: 24, modifiers: [.command, .shift]))
        XCTAssertEqual(KeyCombo(string: "ctrl+opt++"), KeyCombo(keyCode: 24, modifiers: [.control, .option]))
        XCTAssertEqual(KeyCombo(string: "alt+key99"), KeyCombo(keyCode: 99, modifiers: [.option]))
        XCTAssertNil(KeyCombo(string: ""))
        XCTAssertNil(KeyCombo(string: "hyper+left"))
        XCTAssertNil(KeyCombo(string: "ctrl+notakey"))
    }

    func testKeyComboFormatting() {
        let combo = KeyCombo(keyCode: 123, modifiers: [.option, .shift, .control])
        XCTAssertEqual(combo.stringValue, "ctrl+opt+shift+left")
        XCTAssertEqual(combo.displayString, "⌃⌥⇧←")
        XCTAssertEqual(KeyCombo(string: combo.stringValue), combo)
    }

    func testCarbonModifiers() {
        let combo = KeyCombo(keyCode: 0, modifiers: [.control, .option])
        XCTAssertEqual(combo.carbonModifiers, 0x1800)
        XCTAssertEqual(KeyCombo(keyCode: 0, carbonModifiers: 0x1800 | 0x0100), KeyCombo(keyCode: 0, modifiers: [.control, .option, .command]))
    }

    func testAllDefaultShortcutsParseAndAreUnique() {
        let config = Config()
        for action in Action.allCases {
            XCTAssertNotNil(config.combo(for: action), "\(action) has no default shortcut")
        }
        XCTAssertTrue(config.duplicateShortcuts.isEmpty, "\(config.duplicateShortcuts)")
    }

    func testShortcutPrefixes() {
        for prefix in Config.prefixChoices {
            var config = Config()
            config.shortcutPrefix = prefix
            XCTAssertTrue(config.duplicateShortcuts.isEmpty, "\(prefix): \(config.duplicateShortcuts)")
            XCTAssertEqual(config.combo(for: .focusLeft)?.modifiers, prefix)
            XCTAssertEqual(config.combo(for: .moveLeft)?.modifiers, prefix.union([.shift]))
        }
        var config = Config()
        config.shortcutPrefix = [.command, .option]
        XCTAssertEqual(config.combo(for: .fillScreen)?.stringValue, "opt+cmd+f")
        // A user's own keys are left alone.
        config.setCombo(KeyCombo(string: "ctrl+h"), for: .focusLeft)
        XCTAssertEqual(config.combo(for: .focusLeft)?.stringValue, "ctrl+h")
    }

    func testReservedSpaceAndAppearanceRoundTrip() throws {
        var config = Config()
        config.reservedSpace = Insets(top: 0, left: 0, bottom: 40, right: 120)
        config.appearance = .dark
        config.shortcutPrefix = [.option]
        XCTAssertEqual(try Config.decode(config.encoded()), config)
        let broken = try Config.decode(Data(#"{"shortcutPrefix": ["shift"], "reservedSpace": {"left": -5, "top": 30}}"#.utf8))
        XCTAssertEqual(broken.shortcutPrefix, [.control, .option])
        XCTAssertEqual(broken.reservedSpace, Insets(top: 30))
    }

    func testRectInset() {
        let r = Rect(x: 0, y: 25, width: 1440, height: 850)
        XCTAssertEqual(r.inset(by: Insets(top: 10, left: 0, bottom: 40, right: 100)),
                       Rect(x: 0, y: 35, width: 1340, height: 800))
        // Never collapses.
        XCTAssertEqual(r.inset(by: Insets(left: 5000)).width, 200)
    }

    func testOverridesAndSwitchingOff() {
        var config = Config()
        let combo = KeyCombo(string: "cmd+opt+l")!
        config.setCombo(combo, for: .focusLeft)
        XCTAssertEqual(config.combo(for: .focusLeft), combo)
        config.setCombo(nil, for: .fullView)
        XCTAssertNil(config.combo(for: .fullView))
        XCTAssertEqual(config.actions(using: combo), [.focusLeft])
        XCTAssertEqual(config.actions(using: combo, except: .focusLeft), [])
        config.resetShortcuts()
        XCTAssertNotNil(config.combo(for: .fullView))
    }

    func testConfigRoundTrip() throws {
        var config = Config()
        config.layout.gap = 4
        config.layout.scrollMode = .center
        config.newWindowWidth = 0.5
        config.gesture.modifiers = [.command]
        config.setCombo(KeyCombo(string: "ctrl+h"), for: .focusLeft)
        let decoded = try Config.decode(config.encoded())
        XCTAssertEqual(decoded, config)
    }

    func testPartialAndBrokenConfigFallsBackToDefaults() throws {
        let json = """
        {
          "layout": { "gap": 20, "scrollMode": "nonsense" },
          "widthPresets": "oops",
          "appRules": [
            { "bundleID": "com.example.app", "behavior": "float" },
            { "behavior": "float" },
            { "bundleID": "org.telegram", "behavior": "stack", "stackHeight": 0.33 }
          ],
          "unknownKey": true
        }
        """
        let config = try Config.decode(Data(json.utf8))
        XCTAssertEqual(config.layout.gap, 20)
        XCTAssertEqual(config.layout.outerGap, LayoutSettings().outerGap)
        XCTAssertEqual(config.layout.scrollMode, .keepVisible)
        XCTAssertEqual(config.widthPresets, Config().widthPresets)
        XCTAssertEqual(config.appRules.map(\.bundleID), ["com.example.app", "org.telegram"])
        XCTAssertEqual(config.appRules[0].appName, "com.example.app")
        XCTAssertEqual(config.appRules[1].stackHeight, 0.33)
    }

    func testEmptyObjectIsDefaultConfig() throws {
        XCTAssertEqual(try Config.decode(Data("{}".utf8)), Config())
    }

    func testRuleMatching() {
        var config = Config()
        config.appRules = [
            AppRule(bundleID: "com.example.app", appName: "Example", behavior: .stack),
            AppRule(bundleID: "com.example.app", appName: "Example", behavior: .float, titleContains: "prefs"),
        ]
        XCTAssertEqual(config.rule(bundleID: "COM.example.app", title: "Main")?.behavior, .stack)
        XCTAssertEqual(config.rule(bundleID: "com.example.app", title: "App Prefs")?.behavior, .float)
        XCTAssertNil(config.rule(bundleID: "com.other", title: ""))
    }

    func testLooseActionNames() {
        XCTAssertEqual(Action(loose: "focus-right"), .focusRight)
        XCTAssertEqual(Action(loose: "FOCUS_COLUMN_3"), .focusColumn3)
        XCTAssertEqual(Action(loose: "fullview"), .fullView)
        XCTAssertNil(Action(loose: "explode"))
        XCTAssertEqual(Action.focusColumn3.kebabName, "focus-column-3")
        XCTAssertEqual(Action.moveToNextDisplay.kebabName, "move-to-next-display")
        for action in Action.allCases {
            XCTAssertEqual(Action(loose: action.kebabName), action)
        }
    }

    func testOrderRestorer() {
        struct W { let key: String; let x: Double }
        let items = [W(key: "b", x: 0), W(key: "new", x: 50), W(key: "a", x: 100), W(key: "a", x: 10)]
        let ordered = OrderRestorer.order(items, key: \.key, fallback: \.x, saved: ["a", "b", "a"])
        XCTAssertEqual(ordered.map(\.key), ["a", "b", "a", "new"])
        // Two windows with the same key keep their left-to-right order.
        XCTAssertEqual(ordered.map(\.x), [10, 0, 100, 50])
    }

    func testRectHelpers() {
        let a = Rect(x: 0, y: 0, width: 100, height: 100)
        let b = Rect(x: 50, y: 50, width: 100, height: 100)
        XCTAssertTrue(a.intersects(b))
        XCTAssertEqual(a.overlapArea(with: b), 2500)
        XCTAssertEqual(Rect.lerp(a, b, 0.5), Rect(x: 25, y: 25, width: 100, height: 100))
        XCTAssertEqual(Easing.easeOutCubic(1), 1, accuracy: 1e-9)
        XCTAssertEqual(Easing.easeOutCubic(0), 0, accuracy: 1e-9)
    }
}
