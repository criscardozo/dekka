import Foundation

/// Who may call a route.
public enum RouteAccess {
    /// The token, or a local tool on this Mac (the Claude Code hook, curl).
    case tokenOrLocalTool
    /// Only a local tool on this Mac; the token is not enough.
    case localToolOnly
}

/// Decides whether a request may go through.
///
/// A loopback socket alone does not prove the caller is a local tool: any web page
/// open on this Mac can send requests to localhost (CSRF), and a page whose domain
/// re-resolves to 127.0.0.1 can even read the answers (DNS rebinding). Browsers
/// always reveal themselves in one of two ways, so a local tool must also:
/// - name this machine in `Host` (a rebinding page sends its own domain), and
/// - send no `Origin` (browsers add it to every cross-origin POST, including the
///   "simple" ones a page can fire without CORS).
public enum RequestAuth {
    public static func allows(
        _ request: HTTPRequest, isLoopback: Bool, token: String, access: RouteAccess
    ) -> Bool {
        let local = isLocalTool(request, isLoopback: isLoopback)
        switch access {
        case .localToolOnly: return local
        case .tokenOrLocalTool: return local || carriesToken(request, token: token)
        }
    }

    public static func isLocalTool(_ request: HTTPRequest, isLoopback: Bool) -> Bool {
        guard isLoopback, request.headers["origin"] == nil,
              let host = request.headers["host"]
        else { return false }
        return ["localhost", "127.0.0.1", "::1"].contains(hostName(host))
    }

    public static func carriesToken(_ request: HTTPRequest, token: String) -> Bool {
        guard !token.isEmpty else { return false }
        return [request.query["token"], request.bearerToken].contains { candidate in
            candidate.map { constantTimeEqual($0, token) } ?? false
        }
    }

    /// `localhost:8787` → `localhost`, `[::1]:8787` → `::1`, lowercased.
    static func hostName(_ header: String) -> String {
        let value = header.trimmingCharacters(in: .whitespaces).lowercased()
        if value.hasPrefix("[") {
            guard let close = value.firstIndex(of: "]") else { return value }
            return String(value[value.index(after: value.startIndex)..<close])
        }
        let name = value.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? value
        return name.hasSuffix(".") ? String(name.dropLast()) : name
    }

    static func constantTimeEqual(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        guard x.count == y.count else { return false }
        return zip(x, y).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }
}
