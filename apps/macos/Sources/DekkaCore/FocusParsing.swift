import Foundation

/// Reads the active Focus from `~/Library/DoNotDisturb/DB/`. Undocumented and
/// best-effort: Focus modes turned on manually or from Shortcuts appear in
/// Assertions.json; purely schedule-driven ones may not.
public enum FocusParser {
    public static func activeModeIdentifier(assertions: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: assertions) as? [String: Any],
              let data = root["data"] as? [[String: Any]]
        else { return nil }
        for entry in data {
            let records = entry["storeAssertionRecords"] as? [[String: Any]] ?? []
            for record in records {
                if let details = record["assertionDetails"] as? [String: Any],
                   let id = details["assertionDetailsModeIdentifier"] as? String {
                    return id
                }
            }
        }
        return nil
    }

    public static func modeName(identifier: String, configurations: Data?) -> String {
        if let configurations,
           let root = try? JSONSerialization.jsonObject(with: configurations) as? [String: Any],
           let data = root["data"] as? [[String: Any]] {
            for entry in data {
                if let modes = entry["modeConfigurations"] as? [String: Any],
                   let mode = (modes[identifier] as? [String: Any])?["mode"] as? [String: Any],
                   let name = mode["name"] as? String {
                    return name
                }
            }
        }
        if identifier == "com.apple.donotdisturb.mode.default" { return "No molestar" }
        return identifier.split(separator: ".").last.map(String.init) ?? identifier
    }
}
