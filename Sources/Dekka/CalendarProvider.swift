import AppKit
import EventKit
import DekkaCore

/// Reads events through EventKit, so it sees every account added to Calendar.app
/// (iCloud, Google, Exchange…).
final class CalendarProvider {
    let store = EKEventStore()
    var onChange: (() -> Void)?

    init() {
        NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: store, queue: .main
        ) { [weak self] _ in self?.onChange?() }
    }

    var status: EKAuthorizationStatus { EKEventStore.authorizationStatus(for: .event) }
    var isAuthorized: Bool { status == .fullAccess }

    func requestAccess(completion: @escaping (Bool) -> Void) {
        store.requestFullAccessToEvents { granted, _ in
            DispatchQueue.main.async { completion(granted) }
        }
    }

    func fetch(config: CalendarConfig?) -> [CalendarEvent] {
        guard isAuthorized else { return [] }
        let excluded = Set(config?.excludedCalendars ?? [])
        let lookahead = TimeInterval(max(1, config?.lookaheadHours ?? 36)) * 3600
        let now = Date()
        let start = Calendar.current.startOfDay(for: now)
        let end = now.addingTimeInterval(lookahead)

        let calendars = store.calendars(for: .event).filter { !excluded.contains($0.title) }
        guard !calendars.isEmpty else { return [] }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: calendars)

        return store.events(matching: predicate)
            .filter { $0.endDate > now }
            .filter { event in
                // Leave out invitations you declined.
                let me = event.attendees?.first(where: { $0.isCurrentUser })
                return me?.participantStatus != .declined
            }
            .map { event in
                CalendarEvent(
                    id: (event.eventIdentifier ?? UUID().uuidString) + "@\(Int(event.startDate.timeIntervalSince1970))",
                    title: event.title?.isEmpty == false ? event.title! : "(sin título)",
                    start: Time.ms(event.startDate),
                    end: Time.ms(event.endDate),
                    allDay: event.isAllDay,
                    busy: event.availability != .free,
                    calendar: event.calendar.title,
                    color: Self.hex(event.calendar.cgColor),
                    location: event.location?.isEmpty == false ? event.location : nil,
                    videoURL: MeetingLogic.videoURL(in: [event.url?.absoluteString, event.location, event.notes])
                )
            }
            .sorted { ($0.start, $0.title) < ($1.start, $1.title) }
    }

    private static func hex(_ color: CGColor?) -> String {
        guard let color, let rgb = NSColor(cgColor: color)?.usingColorSpace(.sRGB) else { return "#8e8e93" }
        return String(format: "#%02x%02x%02x",
                      Int(rgb.redComponent * 255), Int(rgb.greenComponent * 255), Int(rgb.blueComponent * 255))
    }
}
