import AppKit
import SQLite3
import DekkaCore

/// Reads the Notification Center database. Needs Full Disk Access for this app.
/// Rows disappear when you clear a notification, so the table is exactly "pending".
final class NotificationProvider {
    static let databaseURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Group Containers/group.com.apple.usernoted/db2/db")

    private var lastSignature: String?
    private var cached = NotificationsInfo(available: false, error: "Todavía no se leyó")
    private var nameCache: [String: String] = [:]

    /// Re-reads only when the database or its WAL changed since last time.
    func read(limit: Int) -> NotificationsInfo {
        let signature = fileSignature()
        if signature != nil, signature == lastSignature { return cached }
        lastSignature = signature
        cached = query(limit: limit)
        return cached
    }

    var hasAccess: Bool {
        FileManager.default.isReadableFile(atPath: Self.databaseURL.path)
            && (try? FileHandle(forReadingFrom: Self.databaseURL))?.readData(ofLength: 1) != nil
    }

    private func fileSignature() -> String? {
        let fm = FileManager.default
        let paths = [Self.databaseURL.path, Self.databaseURL.path + "-wal"]
        let parts = paths.compactMap { path -> String? in
            guard let attrs = try? fm.attributesOfItem(atPath: path) else { return nil }
            let date = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            let size = (attrs[.size] as? NSNumber)?.intValue ?? 0
            return "\(date)-\(size)"
        }
        return parts.isEmpty ? nil : parts.joined(separator: "|")
    }

    private func query(limit: Int) -> NotificationsInfo {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(Self.databaseURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            return NotificationsInfo(available: false, error: "Sin acceso: dale Acceso total al disco a Dekka")
        }
        sqlite3_busy_timeout(db, 500)

        let sql = """
        SELECT r.rec_id, a.identifier, r.data, r.delivered_date
        FROM record r JOIN app a ON a.app_id = r.app_id
        ORDER BY r.delivered_date DESC
        """
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            let message = String(cString: sqlite3_errmsg(db))
            if message.contains("authorization") || message.contains("not authorized") || message.contains("unable to open") {
                return NotificationsInfo(available: false, error: "Sin acceso: dale Acceso total al disco a Dekka")
            }
            return NotificationsInfo(available: false, error: "Formato de base desconocido: \(message)")
        }

        var items: [NotificationItem] = []
        var total = 0
        while sqlite3_step(stmt) == SQLITE_ROW {
            let recID = sqlite3_column_int64(stmt, 0)
            let bundleID = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
            let delivered = sqlite3_column_type(stmt, 3) == SQLITE_NULL ? nil : sqlite3_column_double(stmt, 3)
            guard let blob = sqlite3_column_blob(stmt, 2) else { continue }
            let data = Data(bytes: blob, count: Int(sqlite3_column_bytes(stmt, 2)))
            guard var item = NotificationParser.parse(recordID: recID, bundleID: bundleID, data: data, deliveredDate: delivered)
            else { continue }
            total += 1
            if items.count < limit {
                item.appName = appName(for: item.bundleID, fallback: item.appName)
                items.append(item)
            }
        }
        return NotificationsInfo(available: true, items: items, total: total)
    }

    /// Raw keys of the newest records, for adapting to schema changes.
    func debugDump(limit: Int = 10) -> [[String: String]] {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(Self.databaseURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            return [["error": "cannot open database"]]
        }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        let sql = "SELECT a.identifier, r.data FROM record r JOIN app a ON a.app_id = r.app_id ORDER BY r.delivered_date DESC LIMIT \(limit)"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            return [["error": String(cString: sqlite3_errmsg(db))]]
        }
        var out: [[String: String]] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let bundleID = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? ""
            guard let blob = sqlite3_column_blob(stmt, 1) else { continue }
            var row = NotificationParser.describe(data: Data(bytes: blob, count: Int(sqlite3_column_bytes(stmt, 1))))
            row["_app"] = bundleID
            out.append(row)
        }
        return out
    }

    private func appName(for bundleID: String, fallback: String) -> String {
        if let cached = nameCache[bundleID] { return cached }
        var name = fallback
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
           let bundle = Bundle(url: url) {
            name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
                ?? url.deletingPathExtension().lastPathComponent
        }
        nameCache[bundleID] = name
        return name
    }
}
