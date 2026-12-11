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
        restrictPermissions()
        var config = try JSONDecoder().decode(HubConfig.self, from: Data(contentsOf: url))
        if config.token?.isEmpty ?? true {
            config.token = HubConfig.generateToken()
            try save(config)
        }
        return config
    }

    /// The file holds the token, which unlocks notifications and the buttons, so it
    /// is owner-only: 0700 for the directory, 0600 for the file. The file is
    /// created with those permissions from the start (no window at the umask
    /// default) and then swapped in atomically.
    func save(_ config: HubConfig) throws {
        let fm = FileManager.default
        let dir = url.deletingLastPathComponent()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(config)

        let tmp = dir.appendingPathComponent(".config.json.\(UUID().uuidString).tmp")
        guard fm.createFile(atPath: tmp.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: tmp.path])
        }
        if fm.fileExists(atPath: url.path) {
            _ = try fm.replaceItemAt(url, withItemAt: tmp)
        } else {
            try fm.moveItem(at: tmp, to: url)
        }
        restrictPermissions()
    }

    /// Tightens a config written by an older version (0644) or edited by hand
    /// with an editor that reset the mode.
    private func restrictPermissions() {
        let fm = FileManager.default
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.deletingLastPathComponent().path)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
