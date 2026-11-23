import Foundation

/// Decodes rows from macOS's Notification Center database
/// (`~/Library/Group Containers/group.com.apple.usernoted/db2/db`, table `record`).
/// Each row's `data` column is a binary plist; the visible text lives under `req`.
/// With iPhone Mirroring on, the iPhone's notifications land in the same table.
public enum NotificationParser {
    public static func parse(recordID: Int64, bundleID: String, data: Data, deliveredDate: Double?) -> NotificationItem? {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let root = plist as? [String: Any]
        else { return nil }

        let request = root["req"] as? [String: Any] ?? [:]
        let title = text(request["titl"])
        let subtitle = text(request["subt"])
        let body = text(request["body"])
        guard !(title.isEmpty && subtitle.isEmpty && body.isEmpty) else { return nil }

        let app = (root["app"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? bundleID
        let seconds = (root["date"] as? Double) ?? (root["date"] as? Date)?.timeIntervalSinceReferenceDate ?? deliveredDate ?? 0

        return NotificationItem(
            id: recordID,
            bundleID: app,
            appName: AppNames.displayName(for: app),
            title: title,
            subtitle: subtitle,
            body: body,
            date: Time.ms(appleAbsolute: seconds)
        )
    }

    /// Top-level and `req` keys of a record, for the debug endpoint: lets us adapt
    /// to format changes between macOS releases without guessing.
    public static func describe(data: Data) -> [String: String] {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let root = plist as? [String: Any]
        else { return ["error": "not a plist"] }
        var out: [String: String] = [:]
        for (key, value) in root where key != "req" {
            out[key] = String(String(describing: value).prefix(120))
        }
        for (key, value) in root["req"] as? [String: Any] ?? [:] {
            out["req.\(key)"] = String(String(describing: value).prefix(120))
        }
        return out
    }

    private static func text(_ value: Any?) -> String {
        (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
}

/// Friendly names for bundle IDs, including iPhone-only apps that have no Mac
/// counterpart for NSWorkspace to look up.
public enum AppNames {
    static let known: [String: String] = [
        "com.apple.MobileSMS": "Mensajes",
        "com.apple.iChat": "Mensajes",
        "com.apple.mobilephone": "Teléfono",
        "com.apple.facetime": "FaceTime",
        "com.apple.FaceTime": "FaceTime",
        "com.apple.mobilecal": "Calendario",
        "com.apple.iCal": "Calendario",
        "com.apple.mobilemail": "Mail",
        "com.apple.mail": "Mail",
        "com.apple.reminders": "Recordatorios",
        "com.apple.Health": "Salud",
        "com.apple.findmy": "Encontrar",
        "com.apple.Passbook": "Wallet",
        "net.whatsapp.WhatsApp": "WhatsApp",
        "net.whatsapp.WhatsAppSMB": "WhatsApp Business",
        "ph.telegra.Telegraph": "Telegram",
        "com.burbn.instagram": "Instagram",
        "com.facebook.Messenger": "Messenger",
        "com.google.Gmail": "Gmail",
        "com.google.calendar": "Google Calendar",
        "com.tinyspeck.chatlyio": "Slack",
        "com.tinyspeck.slackmacgap": "Slack",
        "com.atebits.Tweetie2": "X",
        "com.linear": "Linear",
        "com.spotify.client": "Spotify",
        "com.mercadopago.wallet": "Mercado Pago",
        "com.mercadolibre": "Mercado Libre",
        "com.anthropic.claude": "Claude",
        "com.anthropic.claudefordesktop": "Claude",
    ]

    /// Mac apps get resolved by the caller via NSWorkspace first; this is the fallback.
    public static func displayName(for bundleID: String) -> String {
        if let name = known[bundleID] { return name }
        guard let last = bundleID.split(separator: ".").last, !last.isEmpty else { return bundleID }
        return last.prefix(1).uppercased() + last.dropFirst()
    }
}
