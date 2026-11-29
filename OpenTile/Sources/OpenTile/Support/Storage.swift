import AppKit
import Combine
import TileCore

enum AppPaths {
    static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = base.appendingPathComponent("OpenTile", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var configFile: URL { supportDirectory.appendingPathComponent("config.json") }
    static var stateFile: URL { supportDirectory.appendingPathComponent("state.json") }
}

/// Remembers the order of the row(s) so it survives restarts.
struct StateStore {
    static func key(bundleID: String, title: String) -> String { "\(bundleID)|\(title)" }

    func load() -> [String] {
        guard let data = try? Data(contentsOf: AppPaths.stateFile),
              let keys = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return keys
    }

    func save(_ keys: [String]) {
        guard let data = try? JSONEncoder().encode(keys) else { return }
        try? data.write(to: AppPaths.stateFile, options: .atomic)
    }
}

/// The settings, backed by a human-editable JSON file.
@MainActor
final class ConfigStore: ObservableObject {
    @Published var config: Config {
        didSet {
            guard config != oldValue else { return }
            save()
            onChange?(config)
        }
    }

    var onChange: ((Config) -> Void)?
    private(set) var loadError: String?

    init() {
        config = Config()
        reload()
    }

    /// Re-reads the config file (e.g. after editing it by hand).
    func reload() {
        let url = AppPaths.configFile
        guard FileManager.default.fileExists(atPath: url.path) else {
            loadError = nil
            save()
            return
        }
        do {
            var loaded = try Config.decode(Data(contentsOf: url))
            let migrationKey = "migratedRingColorToAccent"
            if !UserDefaults.standard.bool(forKey: migrationKey) {
                UserDefaults.standard.set(true, forKey: migrationKey)
                if loaded.focusRing.color.uppercased() == FocusRingSettings.legacyDefaultColor {
                    loaded.focusRing.color = "accent"
                    if loaded.focusRing.width == 4 { loaded.focusRing.width = 3 }
                }
            }
            loadError = nil
            if loaded != config { config = loaded }
        } catch {
            loadError = "config.json could not be read: \(error.localizedDescription)"
            NSLog("OpenTile: %@", loadError ?? "")
        }
    }

    func save() {
        do {
            try config.encoded().write(to: AppPaths.configFile, options: .atomic)
        } catch {
            NSLog("OpenTile: could not save config: %@", error.localizedDescription)
        }
    }

    func resetToDefaults() {
        config = Config()
    }
}
