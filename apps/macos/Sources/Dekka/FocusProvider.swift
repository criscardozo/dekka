import Foundation
import DekkaCore

/// Active Focus mode, from the DoNotDisturb database (also behind Full Disk Access).
final class FocusProvider {
    private let directory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/DoNotDisturb/DB")

    func read() -> FocusInfo {
        guard let assertions = try? Data(contentsOf: directory.appendingPathComponent("Assertions.json")) else {
            return FocusInfo(available: false)
        }
        guard let id = FocusParser.activeModeIdentifier(assertions: assertions) else {
            return FocusInfo(available: true, name: nil)
        }
        let configurations = try? Data(contentsOf: directory.appendingPathComponent("ModeConfigurations.json"))
        return FocusInfo(available: true, name: FocusParser.modeName(identifier: id, configurations: configurations))
    }
}
