import Foundation

/// Turns the raw pending notifications into what the dashboard shows: a total
/// and a count per app, after leaving out the apps the user hid.
public enum NotificationSummary {
    /// macOS's own housekeeping notices, never something to act on from the desk:
    /// "Background item added" (login items) and the like.
    public static let systemNoise: [String] = ["com.apple.btmnotificationagent"]

    public static func summarize(_ items: [NotificationItem], hidden: [String] = []) -> NotificationsInfo {
        let visible = items.filter { !isHidden($0, hidden: systemNoise + hidden) }
        var apps: [String: NotificationApp] = [:]
        for item in visible {
            var app = apps[item.bundleID] ?? NotificationApp(bundleID: item.bundleID, name: item.appName, count: 0, latest: 0)
            app.count += 1
            app.latest = max(app.latest, item.date)
            apps[item.bundleID] = app
        }
        let ordered = apps.values.sorted {
            $0.latest != $1.latest ? $0.latest > $1.latest : $0.name < $1.name
        }
        return NotificationsInfo(available: true, total: visible.count, apps: ordered)
    }

    /// Matches a bundle ID or a display name, ignoring case.
    public static func isHidden(_ item: NotificationItem, hidden: [String]) -> Bool {
        hidden.contains { entry in
            let e = entry.trimmingCharacters(in: .whitespaces)
            return !e.isEmpty && (e.caseInsensitiveCompare(item.bundleID) == .orderedSame
                || e.caseInsensitiveCompare(item.appName) == .orderedSame)
        }
    }
}
