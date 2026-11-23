import Foundation
import DekkaCore

/// Loads and persists `~/.config/dekka/config.json`, creating it on first run.
final class ConfigStore {
    let url: URL

    init() {
        url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/dekka/config.json")
    }

    func load() throws -> HubConfig {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            try save(.starter())
        }
        var config = try JSONDecoder().decode(HubConfig.self, from: Data(contentsOf: url))
        if config.token?.isEmpty ?? true {
            config.token = HubConfig.generateToken()
            try save(config)
        }
        return config
    }

    func save(_ config: HubConfig) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(config).write(to: url, options: .atomic)
    }
}
