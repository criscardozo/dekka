import Foundation

/// Everything the clients render. Dates are epoch milliseconds: old Safari parses
/// ISO 8601 strings inconsistently, numbers are safe everywhere.
public struct DashboardState: Codable, Equatable {
    public var now: Int64
    public var meeting: MeetingInfo
    public var calendar: SourceStatus
    public var events: [CalendarEvent]
    public var notifications: NotificationsInfo
    public var weather: WeatherInfo?
    /// Why there is no weather (not configured, place not found, network), for the card.
    public var weatherError: String?
    public var claude: [ClaudeSession]
    /// Whether a Claude Code hook has ever reached this hub. Lets the card tell
    /// "nothing pending" apart from "the hooks are not installed".
    public var claudeHooks: Bool
    public var focus: FocusInfo
    public var buttons: [ButtonInfo]

    public init(
        now: Int64,
        meeting: MeetingInfo,
        calendar: SourceStatus,
        events: [CalendarEvent],
        notifications: NotificationsInfo,
        weather: WeatherInfo?,
        weatherError: String? = nil,
        claude: [ClaudeSession],
        claudeHooks: Bool = false,
        focus: FocusInfo,
        buttons: [ButtonInfo]
    ) {
        self.now = now
        self.meeting = meeting
        self.calendar = calendar
        self.events = events
        self.notifications = notifications
        self.weather = weather
        self.weatherError = weatherError
        self.claude = claude
        self.claudeHooks = claudeHooks
        self.focus = focus
        self.buttons = buttons
    }
}

public struct SourceStatus: Codable, Equatable {
    public var available: Bool
    public var error: String?

    public init(available: Bool, error: String? = nil) {
        self.available = available
        self.error = error
    }
}

public struct CalendarEvent: Codable, Equatable {
    public var id: String
    public var title: String
    public var start: Int64
    public var end: Int64
    public var allDay: Bool
    /// False when the event is marked "free" in the calendar: it does not count as a meeting.
    public var busy: Bool
    public var calendar: String
    public var color: String
    public var location: String?
    public var videoURL: String?

    public init(
        id: String, title: String, start: Int64, end: Int64, allDay: Bool, busy: Bool,
        calendar: String, color: String, location: String? = nil, videoURL: String? = nil
    ) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.allDay = allDay
        self.busy = busy
        self.calendar = calendar
        self.color = color
        self.location = location
        self.videoURL = videoURL
    }
}

public enum MeetingStatus: String, Codable, Equatable {
    /// Microphone or camera in use: on a call right now, whatever the calendar says.
    case call
    /// A busy calendar event is happening now, but no call detected.
    case meeting
    case free
}

public struct EventRef: Codable, Equatable {
    public var title: String
    public var start: Int64
    public var end: Int64

    public init(title: String, start: Int64, end: Int64) {
        self.title = title
        self.start = start
        self.end = end
    }
}

public struct MeetingInfo: Codable, Equatable {
    public var status: MeetingStatus
    public var title: String?
    public var until: Int64?
    public var micActive: Bool
    public var cameraActive: Bool
    public var micApps: [String]
    public var next: EventRef?

    public init(
        status: MeetingStatus, title: String? = nil, until: Int64? = nil,
        micActive: Bool = false, cameraActive: Bool = false, micApps: [String] = [], next: EventRef? = nil
    ) {
        self.status = status
        self.title = title
        self.until = until
        self.micActive = micActive
        self.cameraActive = cameraActive
        self.micApps = micApps
        self.next = next
    }
}

public struct NotificationItem: Codable, Equatable {
    public var id: Int64
    public var bundleID: String
    public var appName: String
    public var title: String
    public var subtitle: String
    public var body: String
    public var date: Int64

    public init(
        id: Int64, bundleID: String, appName: String, title: String, subtitle: String, body: String, date: Int64
    ) {
        self.id = id
        self.bundleID = bundleID
        self.appName = appName
        self.title = title
        self.subtitle = subtitle
        self.body = body
        self.date = date
    }
}

/// Pending notifications from one app.
public struct NotificationApp: Codable, Equatable {
    public var bundleID: String
    public var name: String
    public var count: Int
    /// Delivery time of the newest one.
    public var latest: Int64

    public init(bundleID: String, name: String, count: Int, latest: Int64) {
        self.bundleID = bundleID
        self.name = name
        self.count = count
        self.latest = latest
    }
}

/// What the clients get about notifications: how many, and from which apps.
/// Deliberately no titles or bodies: the dashboard shows counts only, and the
/// text of other people's messages has no reason to cross the LAN in clear.
public struct NotificationsInfo: Codable, Equatable {
    public var available: Bool
    public var error: String?
    /// Every pending notification, not just the apps listed.
    public var total: Int
    /// Newest app first. `apps.map(\.count)` adds up to `total`.
    public var apps: [NotificationApp]

    public init(available: Bool, error: String? = nil, total: Int = 0, apps: [NotificationApp] = []) {
        self.available = available
        self.error = error
        self.total = total
        self.apps = apps
    }
}

public struct WeatherInfo: Codable, Equatable {
    public var place: String
    public var temperature: Double
    public var apparent: Double
    public var high: Double?
    public var low: Double?
    public var code: Int
    public var isDay: Bool
    public var description: String
    public var icon: String
    public var updatedAt: Int64

    public init(
        place: String, temperature: Double, apparent: Double, high: Double?, low: Double?,
        code: Int, isDay: Bool, description: String, icon: String, updatedAt: Int64
    ) {
        self.place = place
        self.temperature = temperature
        self.apparent = apparent
        self.high = high
        self.low = low
        self.code = code
        self.isDay = isDay
        self.description = description
        self.icon = icon
        self.updatedAt = updatedAt
    }
}

public enum ClaudeState: String, Codable, Equatable {
    /// Claude is blocked on you: a permission prompt or an explicit question.
    case needsInput = "needs_input"
    /// The turn ended; your move.
    case finished
    case working
}

public struct ClaudeSession: Codable, Equatable {
    public var id: String
    public var project: String
    public var cwd: String
    public var state: ClaudeState
    public var message: String?
    public var updatedAt: Int64

    public init(id: String, project: String, cwd: String, state: ClaudeState, message: String?, updatedAt: Int64) {
        self.id = id
        self.project = project
        self.cwd = cwd
        self.state = state
        self.message = message
        self.updatedAt = updatedAt
    }
}

public struct FocusInfo: Codable, Equatable {
    public var available: Bool
    public var name: String?

    public init(available: Bool, name: String? = nil) {
        self.available = available
        self.name = name
    }
}

public struct ButtonInfo: Codable, Equatable {
    public var id: String
    public var label: String
    public var icon: String
    /// Set when the button cannot work yet (e.g. its Shortcut does not exist):
    /// the keypad dims it and shows this instead of failing on tap.
    public var unavailable: String?

    public init(id: String, label: String, icon: String, unavailable: String? = nil) {
        self.id = id
        self.label = label
        self.icon = icon
        self.unavailable = unavailable
    }
}

public enum Time {
    /// Seconds between 1970-01-01 and 2001-01-01 (Apple's reference date).
    public static let appleEpochOffset: Double = 978_307_200

    public static func ms(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1000).rounded())
    }

    public static func ms(appleAbsolute seconds: Double) -> Int64 {
        Int64(((seconds + appleEpochOffset) * 1000).rounded())
    }
}
