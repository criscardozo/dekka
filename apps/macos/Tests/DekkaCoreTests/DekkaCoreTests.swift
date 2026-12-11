import Foundation
import Testing
@testable import DekkaCore

private let minute: Int64 = 60_000

private func event(
    _ title: String, start: Int64, end: Int64, allDay: Bool = false, busy: Bool = true
) -> CalendarEvent {
    CalendarEvent(id: title, title: title, start: start, end: end, allDay: allDay, busy: busy, calendar: "Work", color: "#000000")
}

@Suite struct MeetingLogicTests {
    let now: Int64 = 1_000 * minute

    @Test func freeWithNothingHappening() {
        let info = MeetingLogic.status(events: [], now: now, micActive: false, cameraActive: false)
        #expect(info.status == .free)
        #expect(info.next == nil)
    }

    @Test func currentBusyEventIsMeeting() {
        let info = MeetingLogic.status(
            events: [event("Standup", start: now - 5 * minute, end: now + 10 * minute)],
            now: now, micActive: false, cameraActive: false
        )
        #expect(info.status == .meeting)
        #expect(info.title == "Standup")
        #expect(info.until == now + 10 * minute)
    }

    @Test func microphoneMeansCallEvenWithoutEvent() {
        let info = MeetingLogic.status(events: [], now: now, micActive: true, cameraActive: false, micApps: ["us.zoom.xos"])
        #expect(info.status == .call)
        #expect(info.micApps == ["us.zoom.xos"])
    }

    @Test func freeAndAllDayEventsDoNotCount() {
        let info = MeetingLogic.status(
            events: [
                event("Feriado", start: now - 60 * minute, end: now + 600 * minute, allDay: true),
                event("Bloque libre", start: now - 5 * minute, end: now + 5 * minute, busy: false),
            ],
            now: now, micActive: false, cameraActive: false
        )
        #expect(info.status == .free)
    }

    @Test func nextIsTheSoonestFutureEvent() {
        let info = MeetingLogic.status(
            events: [
                event("Later", start: now + 90 * minute, end: now + 120 * minute),
                event("Sooner", start: now + 30 * minute, end: now + 60 * minute),
            ],
            now: now, micActive: false, cameraActive: false
        )
        #expect(info.next?.title == "Sooner")
    }

    @Test func videoURLFoundInNotes() {
        let url = MeetingLogic.videoURL(in: [nil, "Oficina 3", "Unite: https://meet.google.com/abc-defg-hij."])
        #expect(url == "https://meet.google.com/abc-defg-hij")
    }

    @Test func noVideoURLInPlainText() {
        #expect(MeetingLogic.videoURL(in: ["https://example.com/agenda"]) == nil)
    }
}

@Suite struct ClaudeTrackerTests {
    @Test func notificationMarksNeedsInputAndPromptClearsIt() {
        var tracker = ClaudeTracker()
        tracker.apply(.init(sessionID: "a", cwd: "/Users/x/dev/dashboard", hookEventName: "UserPromptSubmit"), now: 1)
        #expect(tracker.sessions["a"]?.state == .working)
        #expect(tracker.sessions["a"]?.project == "dashboard")

        tracker.apply(.init(sessionID: "a", cwd: nil, hookEventName: "Notification",
                            message: "Claude needs your permission to use Bash"), now: 2)
        #expect(tracker.sessions["a"]?.state == .needsInput)
        #expect(tracker.sessions["a"]?.message == "Claude needs your permission to use Bash")
        #expect(tracker.sessions["a"]?.project == "dashboard", "cwd is remembered when an event omits it")

        tracker.apply(.init(sessionID: "a", cwd: nil, hookEventName: "PostToolUse"), now: 3)
        #expect(tracker.sessions["a"]?.state == .working)
    }

    @Test func stopIsFinishedAndSessionEndRemoves() {
        var tracker = ClaudeTracker()
        tracker.apply(.init(sessionID: "a", cwd: "/p", hookEventName: "Stop"), now: 1)
        #expect(tracker.sessions["a"]?.state == .finished)
        tracker.apply(.init(sessionID: "a", cwd: "/p", hookEventName: "SessionEnd"), now: 2)
        #expect(tracker.sessions["a"] == nil)
    }

    @Test func sessionStartAloneShowsNothing() {
        var tracker = ClaudeTracker()
        tracker.apply(.init(sessionID: "a", cwd: "/p", hookEventName: "SessionStart"), now: 1)
        #expect(tracker.sessions.isEmpty)
    }

    @Test func orderedPutsBlockedSessionsFirst() {
        var tracker = ClaudeTracker()
        tracker.apply(.init(sessionID: "busy", cwd: "/a", hookEventName: "UserPromptSubmit"), now: 10)
        tracker.apply(.init(sessionID: "done", cwd: "/b", hookEventName: "Stop"), now: 20)
        tracker.apply(.init(sessionID: "blocked", cwd: "/c", hookEventName: "Notification"), now: 5)
        #expect(tracker.ordered.map(\.id) == ["blocked", "done", "busy"])
    }

    @Test func pruneDropsStaleSessions() {
        var tracker = ClaudeTracker()
        tracker.apply(.init(sessionID: "old", cwd: "/a", hookEventName: "Stop"), now: 0)
        tracker.apply(.init(sessionID: "new", cwd: "/b", hookEventName: "Stop"), now: 900)
        tracker.prune(now: 1_000, maxAgeMs: 500)
        #expect(Array(tracker.sessions.keys) == ["new"])
    }

    @Test func decodesRealHookPayload() throws {
        let json = #"{"session_id":"abc","transcript_path":"/t.jsonl","cwd":"/Users/x/p","hook_event_name":"Notification","message":"Claude is waiting for your input"}"#
        let event = try JSONDecoder().decode(ClaudeHookEvent.self, from: Data(json.utf8))
        #expect(event == ClaudeHookEvent(sessionID: "abc", cwd: "/Users/x/p", hookEventName: "Notification",
                                         message: "Claude is waiting for your input"))
    }
}

@Suite struct NotificationParserTests {
    private func plist(_ dict: [String: Any]) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0)
    }

    @Test func parsesTitleBodyAndDate() throws {
        let data = try plist([
            "app": "net.whatsapp.WhatsApp",
            "date": 700_000_000.0,
            "req": ["titl": "Mamá", "subt": "", "body": "¿Venís a comer?"],
        ])
        let item = try #require(NotificationParser.parse(recordID: 7, bundleID: "ignored", data: data, deliveredDate: nil))
        #expect(item.id == 7)
        #expect(item.bundleID == "net.whatsapp.WhatsApp")
        #expect(item.appName == "WhatsApp")
        #expect(item.title == "Mamá")
        #expect(item.body == "¿Venís a comer?")
        #expect(item.date == Int64((700_000_000.0 + Time.appleEpochOffset) * 1000))
    }

    @Test func fallsBackToRowBundleIDAndDeliveredDate() throws {
        let data = try plist(["req": ["body": "Hola"]])
        let item = try #require(NotificationParser.parse(recordID: 1, bundleID: "com.example.coolapp", data: data, deliveredDate: 10))
        #expect(item.bundleID == "com.example.coolapp")
        #expect(item.appName == "Coolapp")
        #expect(item.date == Time.ms(appleAbsolute: 10))
    }

    @Test func skipsEmptyNotifications() throws {
        let data = try plist(["req": ["titl": "  "]])
        #expect(NotificationParser.parse(recordID: 1, bundleID: "x", data: data, deliveredDate: nil) == nil)
    }

    @Test func skipsGarbage() {
        #expect(NotificationParser.parse(recordID: 1, bundleID: "x", data: Data("nope".utf8), deliveredDate: nil) == nil)
    }
}

@Suite struct HTTPTests {
    @Test func parsesRequestWithQueryAndBody() {
        let raw = "POST /api/action/focus-work?token=abc%20d HTTP/1.1\r\nHost: x\r\nContent-Length: 4\r\nAuthorization: Bearer tok\r\n\r\nbody"
        guard case .complete(let req) = HTTPParser.parse(Data(raw.utf8)) else {
            Issue.record("expected a complete request")
            return
        }
        #expect(req.method == "POST")
        #expect(req.path == "/api/action/focus-work")
        #expect(req.query["token"] == "abc d")
        #expect(req.bearerToken == "tok")
        #expect(req.body == Data("body".utf8))
    }

    @Test func waitsForTheRestOfTheBody() {
        let raw = "POST /claude HTTP/1.1\r\nContent-Length: 10\r\n\r\nabc"
        #expect(HTTPParser.parse(Data(raw.utf8)) == .incomplete)
        #expect(HTTPParser.parse(Data("GET / HTTP/1.1\r\nHost".utf8)) == .incomplete)
    }

    @Test func rejectsGarbageRequestLine() {
        #expect(HTTPParser.parse(Data("NONSENSE\r\n\r\n".utf8)) == .invalid)
    }

    @Test func staticFilesStayInsideRoot() {
        let root = URL(fileURLWithPath: "/srv/web")
        #expect(StaticFiles.resolve(path: "/", root: root)?.path == "/srv/web/index.html")
        #expect(StaticFiles.resolve(path: "/status", root: root)?.path == "/srv/web/status.html")
        #expect(StaticFiles.resolve(path: "/dashboard.js", root: root)?.path == "/srv/web/dashboard.js")
        #expect(StaticFiles.resolve(path: "/../etc/passwd", root: root) == nil)
        #expect(StaticFiles.resolve(path: "/.git/config", root: root) == nil)
    }

    @Test func responseHasLengthAndStatusLine() {
        let data = HTTPResponse.text("hola", status: 404).serialized()
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.hasPrefix("HTTP/1.1 404 Not Found\r\n"))
        #expect(text.contains("Content-Length: 4\r\n"))
        #expect(text.hasSuffix("\r\n\r\nhola"))
    }
}

@Suite struct ConfigTests {
    @Test func starterConfigRoundTrips() throws {
        let config = HubConfig.starter()
        let decoded = try JSONDecoder().decode(HubConfig.self, from: JSONEncoder().encode(config))
        #expect(decoded == config)
        #expect(config.token?.count == 20)
        #expect(!config.effectiveButtons.isEmpty)
    }

    @Test func emptyFileGetsDefaults() throws {
        let config = try JSONDecoder().decode(HubConfig.self, from: Data("{}".utf8))
        #expect(config.effectivePort == 8787)
        #expect(config.effectiveButtons.isEmpty)
    }

    @Test func actionInvocations() throws {
        #expect(try ActionConfig(type: .shortcut, name: "Foco Trabajo").invocation().get() == ("/usr/bin/shortcuts", ["run", "Foco Trabajo"]))
        #expect(try ActionConfig(type: .shell, command: "say hola").invocation().get() == ("/bin/zsh", ["-lc", "say hola"]))
        #expect(ActionConfig(type: .open).invocation().map { $0.0 } == .failure(.missingField("target")))
    }
}

@Suite struct ParsingTests {
    @Test func parsesOpenMeteoForecast() throws {
        let json = #"{"current":{"temperature_2m":21.4,"apparent_temperature":20.1,"weather_code":2,"is_day":1},"daily":{"temperature_2m_max":[25.0],"temperature_2m_min":[14.2]}}"#
        let info = try OpenMeteo.parseForecast(Data(json.utf8), place: "Somewhere", now: 5)
        #expect(info.temperature == 21.4)
        #expect(info.high == 25.0)
        #expect(info.low == 14.2)
        #expect(info.description == "Parcialmente nublado")
    }

    @Test func parsesFocusFiles() {
        let assertions = #"{"data":[{"storeAssertionRecords":[{"assertionDetails":{"assertionDetailsModeIdentifier":"com.apple.focus.work"}}]}]}"#
        let configs = #"{"data":[{"modeConfigurations":{"com.apple.focus.work":{"mode":{"name":"Trabajo"}}}}]}"#
        let id = FocusParser.activeModeIdentifier(assertions: Data(assertions.utf8))
        #expect(id == "com.apple.focus.work")
        #expect(FocusParser.modeName(identifier: id!, configurations: Data(configs.utf8)) == "Trabajo")
        #expect(FocusParser.activeModeIdentifier(assertions: Data(#"{"data":[{"storeAssertionRecords":[]}]}"#.utf8)) == nil)
    }
}

@Suite struct RequestAuthTests {
    let token = "secret-token"

    func request(host: String? = "localhost:8787", origin: String? = nil, query: [String: String] = [:], bearer: String? = nil) -> HTTPRequest {
        var headers: [String: String] = [:]
        if let host { headers["host"] = host }
        if let origin { headers["origin"] = origin }
        if let bearer { headers["authorization"] = "Bearer \(bearer)" }
        return HTTPRequest(method: "POST", path: "/claude", query: query, headers: headers)
    }

    func allows(_ r: HTTPRequest, loopback: Bool = true, _ access: RouteAccess) -> Bool {
        RequestAuth.allows(r, isLoopback: loopback, token: token, access: access)
    }

    @Test func localToolSkipsTheTokenOnlyForTheHook() {
        for host in ["localhost:8787", "127.0.0.1:8787", "[::1]:8787", "LOCALHOST", "localhost.:8787"] {
            #expect(allows(request(host: host), .tokenOrLocalTool), "\(host)")
            // State, events, actions and debug reveal data: a local process
            // without Full Disk Access must not read notifications through us.
            #expect(!allows(request(host: host), .token), "\(host)")
            #expect(!allows(request(host: host), .tokenAndLocalTool), "\(host)")
            #expect(allows(request(host: host, query: ["token": token]), .tokenAndLocalTool), "\(host)")
        }
    }

    @Test func browserPageOnThisMacIsNotALocalTool() {
        // CSRF: a page posting to localhost always sends Origin.
        #expect(!allows(request(origin: "https://evil.example"), .tokenOrLocalTool))
        #expect(!allows(request(origin: "null"), .tokenOrLocalTool))
        // DNS rebinding: loopback socket, but the page's own domain in Host.
        #expect(!allows(request(host: "evil.example:8787"), .tokenOrLocalTool))
        #expect(!allows(request(host: "evil.example:8787", query: ["token": token]), .tokenAndLocalTool))
        #expect(!allows(request(host: nil), .tokenOrLocalTool))
    }

    @Test func ourOwnPagesOnThisMacPassWithTheToken() {
        #expect(allows(request(origin: "http://localhost:8787", query: ["token": token]), .token))
    }

    @Test func lanNeedsTheRightToken() {
        let lan = { (r: HTTPRequest) in self.allows(r, loopback: false, .token) }
        #expect(!lan(request(host: "192.168.0.9:8787")))
        #expect(!lan(request(host: "192.168.0.9:8787", query: ["token": "secret-tokeX"])))
        #expect(!lan(request(host: "192.168.0.9:8787", query: ["token": "secret"])))
        #expect(lan(request(host: "192.168.0.9:8787", query: ["token": token])))
        #expect(lan(request(host: "192.168.0.9:8787", bearer: token)))
        // A spoofed Host does not make a LAN request local.
        #expect(!allows(request(host: "localhost:8787"), loopback: false, .tokenOrLocalTool))
    }

    @Test func tokenIsNotEnoughForLocalOnlyRoutes() {
        #expect(!allows(request(host: "192.168.0.9:8787", query: ["token": token]), loopback: false, .tokenAndLocalTool))
    }

    @Test func emptyConfiguredTokenLetsNobodyIn() {
        let r = request(host: "192.168.0.9:8787", query: ["token": ""])
        #expect(!RequestAuth.allows(r, isLoopback: false, token: "", access: .token))
    }
}
