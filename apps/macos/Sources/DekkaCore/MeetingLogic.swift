import Foundation

public enum MeetingLogic {
    /// Combines the calendar with live microphone and camera use. Live signals win:
    /// an unscheduled call is still a call, and a scheduled meeting you skipped
    /// still shows as "meeting" (the calendar is all we know).
    public static func status(
        events: [CalendarEvent], now: Int64, micActive: Bool, cameraActive: Bool, micApps: [String] = []
    ) -> MeetingInfo {
        let timed = events.filter { !$0.allDay && $0.busy }
        let current = timed
            .filter { $0.start <= now && now < $0.end }
            .sorted { $0.start > $1.start }
            .first
        let next = timed
            .filter { $0.start > now }
            .sorted { $0.start < $1.start }
            .first
            .map { EventRef(title: $0.title, start: $0.start, end: $0.end) }

        let status: MeetingStatus
        if micActive || cameraActive {
            status = .call
        } else if current != nil {
            status = .meeting
        } else {
            status = .free
        }
        return MeetingInfo(
            status: status,
            title: current?.title,
            until: current?.end,
            micActive: micActive,
            cameraActive: cameraActive,
            micApps: micApps,
            next: next
        )
    }

    static let videoPattern = try! NSRegularExpression(
        pattern: #"https?://[^\s<>"']*(meet\.google\.com|zoom\.us|teams\.microsoft\.com|teams\.live\.com|whereby\.com|webex\.com|facetime\.apple\.com|around\.co)[^\s<>"']*"#,
        options: [.caseInsensitive]
    )

    /// First video-call link found in an event's URL, location or notes.
    public static func videoURL(in texts: [String?]) -> String? {
        for text in texts.compactMap({ $0 }) {
            let range = NSRange(text.startIndex..., in: text)
            if let match = videoPattern.firstMatch(in: text, range: range),
               let r = Range(match.range, in: text) {
                return String(text[r]).trimmingCharacters(in: CharacterSet(charactersIn: ".,;)>]"))
            }
        }
        return nil
    }
}
