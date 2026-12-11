import Foundation

/// `~/.config/dekka/config.json`. Every field is optional in the file;
/// the accessors below supply the defaults.
public struct HubConfig: Codable, Equatable {
    public var port: UInt16?
    public var token: String?
    public var weather: WeatherConfig?
    public var calendar: CalendarConfig?
    /// Bundle IDs whose microphone use should not count as "on a call" (dictation tools, etc.).
    public var ignoredMicApps: [String]?
    /// Apps whose notifications are left out of the count, by bundle ID or by the
    /// name the dashboard shows (case-insensitive): noisy ones like a browser.
    public var hiddenNotificationApps: [String]?
    /// Keep the Mac from idle-sleeping during these hours while a client is
    /// connected, so the dashboard does not freeze. Off when absent.
    public var keepAwake: KeepAwakeConfig?
    public var buttons: [ButtonConfig]?

    public init(
        port: UInt16? = nil, token: String? = nil, weather: WeatherConfig? = nil,
        calendar: CalendarConfig? = nil, ignoredMicApps: [String]? = nil,
        hiddenNotificationApps: [String]? = nil, keepAwake: KeepAwakeConfig? = nil,
        buttons: [ButtonConfig]? = nil
    ) {
        self.port = port
        self.token = token
        self.weather = weather
        self.calendar = calendar
        self.ignoredMicApps = ignoredMicApps
        self.hiddenNotificationApps = hiddenNotificationApps
        self.keepAwake = keepAwake
        self.buttons = buttons
    }

    public var effectivePort: UInt16 { port ?? 8787 }
    public var effectiveButtons: [ButtonConfig] { buttons ?? [] }

    public func button(id: String) -> ButtonConfig? {
        effectiveButtons.first { $0.id == id }
    }

    public static func generateToken() -> String {
        let alphabet = Array("abcdefghijkmnpqrstuvwxyz23456789")
        return String((0..<20).map { _ in alphabet.randomElement()! })
    }

    /// The config written on first launch: a fresh token and a starter keypad.
    public static func starter() -> HubConfig {
        HubConfig(
            port: 8787,
            token: generateToken(),
            weather: WeatherConfig(place: nil, latitude: nil, longitude: nil),
            calendar: CalendarConfig(excludedCalendars: [], lookaheadHours: 36),
            ignoredMicApps: [],
            hiddenNotificationApps: [],
            buttons: [
                ButtonConfig(id: "focus-work", label: "Trabajo", icon: "💼",
                             action: .init(type: .shortcut, name: "Foco Trabajo")),
                ButtonConfig(id: "focus-dnd", label: "No molestar", icon: "🌙",
                             action: .init(type: .shortcut, name: "Foco No molestar")),
                ButtonConfig(id: "focus-off", label: "Sin foco", icon: "☀️",
                             action: .init(type: .shortcut, name: "Foco apagado")),
                ButtonConfig(id: "mic-toggle", label: "Mic on/off", icon: "🎙️",
                             action: .init(type: .applescript, script: """
                             set current to input volume of (get volume settings)
                             if current > 0 then
                                 do shell script "echo " & current & " > \\"$(getconf DARWIN_USER_TEMP_DIR)dekka-mic\\""
                                 set volume input volume 0
                                 return "muted"
                             else
                                 try
                                     set previous to (do shell script "cat \\"$(getconf DARWIN_USER_TEMP_DIR)dekka-mic\\"") as integer
                                 on error
                                     set previous to 75
                                 end try
                                 set volume input volume previous
                                 return "unmuted"
                             end if
                             """)),
                ButtonConfig(id: "play-pause", label: "Play/Pausa", icon: "⏯️",
                             action: .init(type: .applescript, script: "tell application \"Music\" to playpause")),
                ButtonConfig(id: "screen-off", label: "Apagar pantalla", icon: "🖥️",
                             action: .init(type: .shell, command: "pmset displaysleepnow")),
                ButtonConfig(id: "open-calendar", label: "Calendario", icon: "📅",
                             action: .init(type: .open, target: "/System/Applications/Calendar.app")),
                ButtonConfig(id: "open-claude", label: "Claude", icon: "✳️",
                             action: .init(type: .open, target: "https://claude.ai")),
            ]
        )
    }
}

public struct WeatherConfig: Codable, Equatable {
    /// Display name, and the search term when no coordinates are given.
    public var place: String?
    public var latitude: Double?
    public var longitude: Double?

    public init(place: String?, latitude: Double?, longitude: Double?) {
        self.place = place
        self.latitude = latitude
        self.longitude = longitude
    }
}

public struct KeepAwakeConfig: Codable, Equatable {
    /// Local hours, 0–23. `from` 8 and `to` 20 means 08:00 to 19:59. A window
    /// that wraps midnight (22 → 6) works; `from == to` means all day.
    public var from: Int
    public var to: Int

    public init(from: Int, to: Int) {
        self.from = from
        self.to = to
    }

    public func covers(hour: Int) -> Bool {
        let f = ((from % 24) + 24) % 24, t = ((to % 24) + 24) % 24
        if f == t { return true }
        return f < t ? (f <= hour && hour < t) : (hour >= f || hour < t)
    }
}

public struct CalendarConfig: Codable, Equatable {
    /// Calendar titles to leave out (holidays, birthdays, a partner's calendar…).
    public var excludedCalendars: [String]?
    public var lookaheadHours: Int?

    public init(excludedCalendars: [String]?, lookaheadHours: Int?) {
        self.excludedCalendars = excludedCalendars
        self.lookaheadHours = lookaheadHours
    }
}

public struct ButtonConfig: Codable, Equatable {
    public var id: String
    public var label: String
    public var icon: String?
    public var action: ActionConfig

    public init(id: String, label: String, icon: String?, action: ActionConfig) {
        self.id = id
        self.label = label
        self.icon = icon
        self.action = action
    }

    public var info: ButtonInfo { ButtonInfo(id: id, label: label, icon: icon ?? "") }

    /// The keypad entry, dimmed with a reason when the button cannot work yet.
    /// `shortcuts` is every Shortcut name on the Mac, or nil when unknown (the
    /// listing failed), in which case nothing is marked.
    public func info(knownShortcuts shortcuts: Set<String>?) -> ButtonInfo {
        var info = self.info
        if action.type == .shortcut, let name = action.name, let shortcuts,
           !shortcuts.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
            info.unavailable = "Falta el atajo «\(name)» en la app Atajos"
        }
        return info
    }
}

public enum ActionType: String, Codable, Equatable {
    /// Runs a Shortcut by name. The only reliable way to change Focus.
    case shortcut
    /// `open <target>`: an app path, a file, a folder or a URL.
    case open
    /// A command run through `zsh -lc`.
    case shell
    /// An AppleScript source string run through `osascript`.
    case applescript
}

public struct ActionConfig: Codable, Equatable {
    public var type: ActionType
    public var name: String?
    public var target: String?
    public var command: String?
    public var script: String?

    public init(type: ActionType, name: String? = nil, target: String? = nil, command: String? = nil, script: String? = nil) {
        self.type = type
        self.name = name
        self.target = target
        self.command = command
        self.script = script
    }

    /// The executable and arguments this action runs, or a reason it cannot run.
    public func invocation() -> Result<(String, [String]), ActionError> {
        func required(_ value: String?, _ field: String) -> Result<String, ActionError> {
            guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return .failure(.missingField(field))
            }
            return .success(value)
        }
        switch type {
        case .shortcut:
            return required(name, "name").map { ("/usr/bin/shortcuts", ["run", $0]) }
        case .open:
            return required(target, "target").map { ("/usr/bin/open", [$0]) }
        case .shell:
            return required(command, "command").map { ("/bin/zsh", ["-lc", $0]) }
        case .applescript:
            return required(script, "script").map { ("/usr/bin/osascript", ["-e", $0]) }
        }
    }
}

public enum ActionError: Error, Equatable, CustomStringConvertible {
    case missingField(String)
    case unknownButton(String)
    case failed(String)

    public var description: String {
        switch self {
        case .missingField(let f): return "La acción no tiene el campo \"\(f)\""
        case .unknownButton(let id): return "No existe el botón \"\(id)\""
        case .failed(let msg): return msg
        }
    }
}
