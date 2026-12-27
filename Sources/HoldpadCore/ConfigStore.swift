import Foundation

/// Reads and writes `HoldpadConfig` as pretty-printed JSON.
/// Default path: `~/Library/Application Support/Holdpad/config.json`.
public final class ConfigStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL = ConfigStore.defaultFileURL()) {
        self.fileURL = fileURL
    }

    public static func defaultDirectoryURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport.appendingPathComponent("Holdpad", isDirectory: true)
    }

    public static func defaultFileURL() -> URL {
        defaultDirectoryURL().appendingPathComponent("config.json", isDirectory: false)
    }

    /// Loads the saved configuration, or creates and returns `.default` if missing or unreadable.
    public func load() -> HoldpadConfig {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            let defaults = HoldpadConfig.default
            try? save(defaults)
            return defaults
        }

        do {
            let data = try Data(contentsOf: fileURL)
            let decoder = JSONDecoder()
            var config = try decoder.decode(HoldpadConfig.self, from: data)
            config.globalLayout.topButtons = Array(config.globalLayout.topButtons.prefix(PadLayout.maxTopButtons))
            return config
        } catch {
            return .default
        }
    }

    /// Atomically saves configuration JSON to disk.
    public func save(_ config: HoldpadConfig) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(config)
        try data.write(to: fileURL, options: .atomic)
    }
}
