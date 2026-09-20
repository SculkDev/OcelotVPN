import Foundation
import OcelotKit

/// Profiles on disk, as plain JSON in Application Support.
struct ProfileStore {
    private static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support")
        return base.appendingPathComponent("Ocelot", isDirectory: true)
    }

    private static var file: URL { directory.appendingPathComponent("profiles.json") }

    static func load() -> [Profile] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([Profile].self, from: data)) ?? []
    }

    static func save(_ profiles: [Profile]) {
        do {
            try FileManager.default.createDirectory(at: directory,
                                                    withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(profiles).write(to: file, options: .atomic)
        } catch {
            NSLog("Ocelot: could not save profiles: %@", error.localizedDescription)
        }
    }
}

/// User preferences. Small enough that `UserDefaults` is the right answer.
final class Preferences: ObservableObject {
    @Published var verboseLogging: Bool {
        didSet { defaults.set(verboseLogging, forKey: Keys.verboseLogging) }
    }
    @Published var notifyOnStateChange: Bool {
        didSet { defaults.set(notifyOnStateChange, forKey: Keys.notify) }
    }
    @Published var autoConnectProfileID: String? {
        didSet { defaults.set(autoConnectProfileID, forKey: Keys.autoConnect) }
    }
    @Published var showInDock: Bool {
        didSet { defaults.set(showInDock, forKey: Keys.showInDock) }
    }
    @Published var checkForUpdates: Bool {
        didSet { defaults.set(checkForUpdates, forKey: Keys.checkForUpdates) }
    }

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let verboseLogging = "verboseLogging"
        static let notify = "notifyOnStateChange"
        static let autoConnect = "autoConnectProfileID"
        static let showInDock = "showInDock"
        static let checkForUpdates = "checkForUpdates"
    }

    init() {
        defaults.register(defaults: [Keys.notify: true, Keys.checkForUpdates: true])
        verboseLogging = defaults.bool(forKey: Keys.verboseLogging)
        notifyOnStateChange = defaults.bool(forKey: Keys.notify)
        autoConnectProfileID = defaults.string(forKey: Keys.autoConnect)
        showInDock = defaults.bool(forKey: Keys.showInDock)
        checkForUpdates = defaults.bool(forKey: Keys.checkForUpdates)
    }
}
