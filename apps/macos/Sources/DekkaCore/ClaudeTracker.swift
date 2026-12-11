import Foundation

/// The JSON Claude Code pipes to a hook command on stdin. Only the fields we use;
/// everything else is ignored.
public struct ClaudeHookEvent: Decodable, Equatable {
    public var sessionID: String
    public var cwd: String?
    public var hookEventName: String
    public var message: String?

    enum CodingKeys: String, CodingKey {
        case sessionID = "session_id"
        case cwd
        case hookEventName = "hook_event_name"
        case message
    }

    public init(sessionID: String, cwd: String?, hookEventName: String, message: String? = nil) {
        self.sessionID = sessionID
        self.cwd = cwd
        self.hookEventName = hookEventName
        self.message = message
    }
}

/// Turns the stream of hook events into "which sessions are waiting on me".
public struct ClaudeTracker: Equatable {
    public private(set) var sessions: [String: ClaudeSession] = [:]

    public init() {}

    public mutating func apply(_ event: ClaudeHookEvent, now: Int64) {
        let id = event.sessionID
        if event.hookEventName == "SessionEnd" {
            sessions[id] = nil
            return
        }

        let state: ClaudeState
        var message: String?
        switch event.hookEventName {
        case "Notification":
            state = .needsInput
            message = event.message
        case "Stop":
            state = .finished
        case "UserPromptSubmit", "PreToolUse", "PostToolUse", "SubagentStop", "PreCompact":
            state = .working
        default:
            // SessionStart and anything unknown: a fresh session sits idle until
            // the first prompt, so there is nothing to show yet.
            return
        }

        let cwd = event.cwd ?? sessions[id]?.cwd ?? ""
        let project = cwd.isEmpty ? "Claude" : URL(fileURLWithPath: cwd).lastPathComponent
        sessions[id] = ClaudeSession(
            id: id, project: project, cwd: cwd, state: state, message: message, updatedAt: now
        )
    }

    /// Drops sessions nobody has touched in a while (closed terminals never send SessionEnd).
    public mutating func prune(now: Int64, maxAgeMs: Int64 = 8 * 3600 * 1000) {
        sessions = sessions.filter { now - $0.value.updatedAt < maxAgeMs }
    }

    /// Most urgent first: blocked on you, then your turn, then busy; newest first within each.
    public var ordered: [ClaudeSession] {
        func rank(_ s: ClaudeState) -> Int {
            switch s {
            case .needsInput: return 0
            case .finished: return 1
            case .working: return 2
            }
        }
        return sessions.values.sorted {
            rank($0.state) != rank($1.state) ? rank($0.state) < rank($1.state) : $0.updatedAt > $1.updatedAt
        }
    }
}
