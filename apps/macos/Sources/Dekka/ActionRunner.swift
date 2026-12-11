import Foundation
import DekkaCore

/// Runs a button's action as a child process, off the main thread.
final class ActionRunner {
    struct Outcome: Encodable {
        let ok: Bool
        let output: String?
        let error: String?
    }

    private let queue = DispatchQueue(label: "dekka.actions", attributes: .concurrent)
    private let timeout: TimeInterval = 30

    func run(_ action: ActionConfig, completion: @escaping (Outcome) -> Void) {
        let invocation: (String, [String])
        switch action.invocation() {
        case .success(let value): invocation = value
        case .failure(let error):
            completion(Outcome(ok: false, output: nil, error: error.description))
            return
        }

        queue.async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: invocation.0)
            process.arguments = invocation.1
            let stdout = PipeReader()
            let stderr = PipeReader()
            process.standardOutput = stdout.pipe
            process.standardError = stderr.pipe

            let done = DispatchSemaphore(value: 0)
            process.terminationHandler = { _ in done.signal() }

            let outcome: Outcome
            do {
                try process.run()
                // Drain both pipes while the process runs: a child that writes more
                // than the pipe buffer (~64 KB) would otherwise block forever.
                stdout.start()
                stderr.start()
                if done.wait(timeout: .now() + self.timeout) == .timedOut {
                    process.terminate()
                    outcome = Outcome(ok: false, output: nil, error: "La acción tardó más de \(Int(self.timeout)) s")
                } else {
                    // A background grandchild can keep a pipe open past the exit;
                    // don't let that hold the response.
                    let deadline = DispatchTime.now() + 1
                    let out = stdout.text(waitingUntil: deadline)
                    let err = stderr.text(waitingUntil: deadline)
                    if process.terminationStatus == 0 {
                        outcome = Outcome(ok: true, output: out, error: nil)
                    } else {
                        outcome = Outcome(ok: false, output: nil, error: err ?? out ?? "Código de salida \(process.terminationStatus)")
                    }
                }
            } catch {
                outcome = Outcome(ok: false, output: nil, error: error.localizedDescription)
            }
            DispatchQueue.main.async { completion(outcome) }
        }
    }
}

/// Collects a pipe's output as it arrives and hands back trimmed, size-capped text.
private final class PipeReader {
    let pipe = Pipe()
    private let lock = NSLock()
    private var data = Data()
    private let finished = DispatchSemaphore(value: 0)
    /// Enough for an error message on the iPad; the rest is dropped.
    private static let maxChars = 4000
    private static let maxBytes = maxChars * 4

    func start() {
        pipe.fileHandleForReading.readabilityHandler = { [self] handle in
            let chunk = handle.availableData
            if chunk.isEmpty {  // EOF
                handle.readabilityHandler = nil
                finished.signal()
                return
            }
            lock.lock()
            if data.count < Self.maxBytes { data.append(chunk.prefix(Self.maxBytes - data.count)) }
            lock.unlock()
        }
    }

    /// Whatever arrived by EOF or the deadline; nil when there was no output.
    func text(waitingUntil deadline: DispatchTime) -> String? {
        _ = finished.wait(timeout: deadline)
        lock.lock()
        let bytes = data
        lock.unlock()
        let text = String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        return text.count > Self.maxChars ? String(text.prefix(Self.maxChars)) + "…" : text
    }
}
