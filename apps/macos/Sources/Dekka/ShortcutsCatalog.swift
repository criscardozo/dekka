import Foundation

/// The names of the Shortcuts on this Mac, so the keypad can dim a button whose
/// Shortcut does not exist yet instead of failing when it is tapped.
/// `shortcuts list` takes about half a second, so it runs off the main thread.
final class ShortcutsCatalog {
    /// nil until the first listing succeeds; a failed listing keeps the last one.
    private(set) var names: Set<String>?
    private var running = false

    func refresh(completion: @escaping () -> Void) {
        guard !running else { return }
        running = true
        DispatchQueue.global(qos: .utility).async {
            let listed = Self.list()
            DispatchQueue.main.async {
                self.running = false
                if let listed, listed != self.names {
                    self.names = listed
                    completion()
                }
            }
        }
    }

    private static func list() -> Set<String>? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        process.arguments = ["list"]
        let out = Pipe()
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        // Never let a hung listing pin a thread.
        DispatchQueue.global().asyncAfter(deadline: .now() + 20) {
            if process.isRunning { process.terminate() }
        }
        let data = out.fileHandleForReading.readDataToEndOfFile()  // before waiting: no pipe deadlock
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        let names = String(decoding: data, as: UTF8.self)
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return Set(names)
    }
}
