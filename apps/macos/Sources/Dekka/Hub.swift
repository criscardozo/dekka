import Foundation
import OSLog
import DekkaCore

/// Owns the state: polls the providers, builds `DashboardState`, pushes it to every
/// connected client when it changes, and routes HTTP requests.
final class Hub {
    private(set) var config: HubConfig
    let configStore: ConfigStore

    let calendar = CalendarProvider()
    let notifications = NotificationProvider()
    private let media = MediaActivityMonitor()
    private let focus = FocusProvider()
    let weather = WeatherProvider()
    private let actions = ActionRunner()
    private let shortcuts = ShortcutsCatalog()
    private let sleepGuard = SleepGuard()
    private var claude = ClaudeTracker()
    /// Persisted, so a restart with no live session still knows the hooks work.
    private var claudeHooksSeen: Bool {
        get { UserDefaults.standard.bool(forKey: "claudeHookSeen") }
        set { UserDefaults.standard.set(newValue, forKey: "claudeHookSeen") }
    }

    private var events: [CalendarEvent] = []
    private var notificationReading = NotificationProvider.Reading(error: "Todavía no se leyó")
    private var mediaSnapshot = MediaActivityMonitor.Snapshot(micActive: false, micApps: [], cameraActive: false)
    private var focusInfo = FocusInfo(available: false)

    private var server: HTTPServer?
    private var subscribers: [ObjectIdentifier: ClientConnection] = [:]
    private var lastPayload: Data?
    private var timers: [Timer] = []
    private let webRoot: URL

    /// Called after every state change, for the menu bar icon.
    var onStateChange: ((DashboardState) -> Void)?
    private(set) var serverError: String?

    init(configStore: ConfigStore) throws {
        self.configStore = configStore
        self.config = try configStore.load()
        self.webRoot = Self.locateWebRoot()
    }

    var port: UInt16 { config.effectivePort }
    var token: String { config.token ?? "" }
    var subscriberCount: Int { subscribers.count }

    // MARK: Lifecycle

    func start() {
        startServer()
        calendar.onChange = { [weak self] in self?.refreshCalendar() }

        refreshCalendar()
        refreshFast()
        refreshWeather()
        refreshShortcuts()

        timers = [
            Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.refreshFast() },
            Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.refreshCalendar() },
            // Picks up Shortcuts created after launch, so their buttons light up.
            Timer.scheduledTimer(withTimeInterval: 120, repeats: true) { [weak self] _ in self?.refreshShortcuts() },
            Timer.scheduledTimer(withTimeInterval: 15 * 60, repeats: true) { [weak self] _ in self?.refreshWeather() },
            Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in self?.keepAlive() },
        ]
    }

    private func startServer() {
        server?.stop()
        let port = config.effectivePort
        let server = HTTPServer(port: port) { [weak self] request, client in
            self?.handle(request, client)
        }
        server.onStatus = { [weak self] error in
            self?.serverError = error.map { "No pude abrir el puerto \(port): \($0)" }
        }
        // Counts as failing until the listener reports ready, so a bind error that
        // arrives late never leaves the menu claiming the server is up.
        serverError = "Abriendo el puerto \(port)…"
        do {
            try server.start()
        } catch {
            serverError = "No pude abrir el puerto \(port): \(error.localizedDescription)"
            NSLog("Dekka: \(serverError!)")
        }
        self.server = server
    }

    func reloadConfig() throws {
        let previousPort = config.effectivePort
        config = try configStore.load()
        if config.effectivePort != previousPort || serverError != nil { startServer() }
        refreshCalendar()
        refreshWeather()
        refreshShortcuts()
        publish(force: true)
    }

    // MARK: Refresh

    private func refreshFast() {
        mediaSnapshot = media.snapshot(ignoring: Set(config.ignoredMicApps ?? []))
        notificationReading = notifications.read()
        focusInfo = focus.read()
        claude.prune(now: Time.ms(Date()))
        updateSleepGuard()
        publish()
    }

    /// No idle sleep while a client is watching, within the configured hours.
    private func updateSleepGuard() {
        let hour = Calendar.current.component(.hour, from: Date())
        let wanted = !subscribers.isEmpty && (config.keepAwake?.covers(hour: hour) ?? false)
        sleepGuard.hold(wanted)
    }

    var isKeepingAwake: Bool { sleepGuard.isHeld }

    private func refreshShortcuts() {
        shortcuts.refresh { [weak self] in self?.publish() }
    }

    func refreshCalendar() {
        events = calendar.fetch(config: config.calendar)
        publish()
    }

    private func refreshWeather() {
        weather.refresh(config: config.weather) { [weak self] in self?.publish() }
    }

    func currentState() -> DashboardState {
        let now = Time.ms(Date())
        let upcoming = events.filter { $0.end > now }
        let calendarStatus: SourceStatus = calendar.isAuthorized
            ? SourceStatus(available: true)
            : SourceStatus(available: false, error: "Falta permiso de Calendario (menú de Dekka)")
        let notificationInfo = notificationReading.error.map { NotificationsInfo(available: false, error: $0) }
            ?? NotificationSummary.summarize(notificationReading.items, hidden: config.hiddenNotificationApps ?? [])
        return DashboardState(
            now: now,
            meeting: MeetingLogic.status(
                events: upcoming, now: now,
                micActive: mediaSnapshot.micActive, cameraActive: mediaSnapshot.cameraActive,
                micApps: mediaSnapshot.micApps
            ),
            calendar: calendarStatus,
            events: upcoming,
            notifications: notificationInfo,
            weather: weather.latest,
            weatherError: weather.latest == nil ? weather.lastError : nil,
            claude: claude.ordered,
            claudeHooks: claudeHooksSeen,
            focus: focusInfo,
            buttons: config.effectiveButtons.map { $0.info(knownShortcuts: shortcuts.names) }
        )
    }

    /// Pushes the state to clients if anything other than the timestamp changed.
    private func publish(force: Bool = false) {
        var state = currentState()
        let stamp = state.now
        state.now = 0
        guard let comparable = try? JSONEncoder().encode(state) else { return }
        guard force || comparable != lastPayload else { return }
        lastPayload = comparable
        state.now = stamp
        guard let payload = try? JSONEncoder().encode(state) else { return }
        for client in subscribers.values { client.sendEvent(payload) }
        onStateChange?(state)
    }

    private func keepAlive() {
        // The port may have been busy at launch (e.g. the previous copy still quitting).
        if serverError != nil { startServer() }
        subscribers = subscribers.filter { !$0.value.isClosed }
        subscribers.values.forEach { $0.sendKeepAlive() }
    }

    // MARK: HTTP

    private func authorized(_ request: HTTPRequest, _ client: ClientConnection, _ access: RouteAccess = .token) -> Bool {
        RequestAuth.allows(request, isLoopback: client.isLoopback, token: token, access: access)
    }

    /// One line per request, without the query string (it carries the token).
    /// Watch it with: log stream --predicate 'subsystem == "dev.cardozo.dekka"' --level info
    private static let requestLog = Logger(subsystem: "dev.cardozo.dekka", category: "http")

    private func handle(_ request: HTTPRequest, _ client: ClientConnection) {
        let path = request.path
        let agent = request.headers["user-agent"].map { String($0.prefix(140)) } ?? "-"
        Self.requestLog.info("\(request.method, privacy: .public) \(path, privacy: .public) from \(client.remoteAddress, privacy: .public) · \(agent, privacy: .public)")

        switch (request.method, path) {
        case ("GET", "/events"):
            guard authorized(request, client) else { return client.respond(.text("Token inválido", status: 401)) }
            client.startEventStream()
            let key = ObjectIdentifier(client)
            subscribers[key] = client
            let previous = client.onClose
            client.onClose = { [weak self] in
                previous?()
                self?.subscribers[key] = nil
            }
            if let payload = try? JSONEncoder().encode(currentState()) { client.sendEvent(payload) }

        case ("GET", "/api/state"):
            guard authorized(request, client) else { return client.respond(.text("Token inválido", status: 401)) }
            client.respond(.json(currentState()))

        case ("POST", _) where path.hasPrefix("/api/action/"):
            guard authorized(request, client) else { return client.respond(.text("Token inválido", status: 401)) }
            let id = String(path.dropFirst("/api/action/".count))
            guard let button = config.button(id: id) else {
                return client.respond(.json(ActionRunner.Outcome(ok: false, output: nil, error: ActionError.unknownButton(id).description), status: 404))
            }
            actions.run(button.action) { [weak self] outcome in
                if !outcome.ok {
                    NSLog("Dekka: action \(id) failed: \(outcome.error ?? "")")
                    // A Shortcut may have been renamed or deleted since the last listing.
                    if button.action.type == .shortcut { self?.refreshShortcuts() }
                }
                client.respond(.json(outcome))
            }

        case ("POST", "/claude"):
            guard authorized(request, client, .tokenOrLocalTool) else { return client.respond(.text("Token inválido", status: 401)) }
            guard let event = try? JSONDecoder().decode(ClaudeHookEvent.self, from: request.body) else {
                return client.respond(.text("JSON inválido", status: 400))
            }
            claude.apply(event, now: Time.ms(Date()))
            if !claudeHooksSeen { claudeHooksSeen = true }
            publish()
            client.respond(HTTPResponse(status: 204))

        case ("GET", "/api/debug/notifications"):
            guard authorized(request, client, .tokenAndLocalTool) else { return client.respond(.text("Solo desde esta Mac", status: 403)) }
            client.respond(.json(notifications.debugDump()))

        case ("GET", _):
            serveStatic(path, client)

        default:
            client.respond(.text("Método no permitido", status: 405))
        }
    }

    private func serveStatic(_ path: String, _ client: ClientConnection) {
        guard let file = StaticFiles.resolve(path: path, root: webRoot),
              let data = try? Data(contentsOf: file)
        else { return client.respond(.text("No encontrado", status: 404)) }
        client.respond(HTTPResponse(
            status: 200,
            headers: ["Content-Type": HTTPResponse.contentType(forExtension: file.pathExtension)],
            body: data
        ))
    }

    /// The bundled `Resources/web` in the .app; while developing, `DEKKA_WEB_DIR`, or
    /// `apps/web` found from `swift run` in apps/macos or from the repo root.
    private static func locateWebRoot() -> URL {
        if let override = ProcessInfo.processInfo.environment["DEKKA_WEB_DIR"] {
            return URL(fileURLWithPath: override)
        }
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("web"),
           FileManager.default.fileExists(atPath: bundled.appendingPathComponent("index.html").path) {
            return bundled
        }
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let candidates = ["../web", "apps/web"].map { cwd.appendingPathComponent($0).standardizedFileURL }
        return candidates.first {
            FileManager.default.fileExists(atPath: $0.appendingPathComponent("index.html").path)
        } ?? candidates[0]
    }
}
