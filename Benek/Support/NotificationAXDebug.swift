import AppKit
import ApplicationServices
import SQLite3

/// `--dump-notification-ax <file>`: writes Notification Center's accessibility tree as text.
/// To update the reader when macOS versions change the banner structure.
enum NotificationAXDebug {
    static func dump(appFilter: String? = nil) -> String {
        var out = "trusted: \(AXIsProcessTrusted())\n"
        let container = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Group Containers/group.com.apple.usernoted")
        if let files = FileManager.default.enumerator(atPath: container.path) {
            for case let file as String in files { out += "file: \(file)\n" }
        } else {
            out += "could not read the usernoted folder\n"
        }
        out += databaseSummary(container.appendingPathComponent("db2/db").path, appFilter: appFilter)
        if appFilter != nil { return out }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first else {
            return out + "Notification Center is not running\n"
        }
        dump(AXUIElementCreateApplication(app.processIdentifier), depth: 0, into: &out)
        return out
    }

    /// Schema and the plist keys of the last few records.
    private static func databaseSummary(_ path: String, appFilter: String?) -> String {
        var db: OpaquePointer?
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            sqlite3_close(db)
            return "could not open the db\n"
        }
        defer { sqlite3_close(db) }
        var out = ""
        func rows(_ sql: String, _ body: (OpaquePointer) -> Void) {
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
                out += "sql hata: \(String(cString: sqlite3_errmsg(db)))\n"
                return
            }
            defer { sqlite3_finalize(statement) }
            while sqlite3_step(statement) == SQLITE_ROW { body(statement) }
        }
        rows("SELECT sql FROM sqlite_master WHERE type='table'") { out += "schema: \(String(cString: sqlite3_column_text($0, 0)))\n" }
        rows("SELECT a.identifier, COUNT(*) FROM record r JOIN app a ON a.app_id = r.app_id GROUP BY a.identifier") {
            out += "app: \(String(cString: sqlite3_column_text($0, 0))) \(sqlite3_column_int($0, 1))\n"
        }
        // With the filter: only the structure instead of message contents (texts are hidden, shown by length).
        let filter = appFilter.map { "WHERE a.identifier LIKE '%\($0.replacingOccurrences(of: "'", with: ""))%'" } ?? ""
        rows("SELECT r.rec_id, a.identifier, r.data, r.delivered_date, r.presented FROM record r JOIN app a ON a.app_id = r.app_id \(filter) ORDER BY r.rec_id DESC LIMIT \(appFilter == nil ? 4 : 8)") { s in
            let data = Data(bytes: sqlite3_column_blob(s, 2), count: Int(sqlite3_column_bytes(s, 2)))
            var plist = (try? PropertyListSerialization.propertyList(from: data, format: nil)) ?? "?"
            if appFilter != nil { plist = redact(plist, key: "") }
            out += "rec \(sqlite3_column_int64(s, 0)) \(String(cString: sqlite3_column_text(s, 1))) delivered=\(sqlite3_column_double(s, 3)) presented=\(sqlite3_column_int(s, 4))\n\(String(describing: plist).prefix(4000))\n"
        }
        return out
    }

    /// Hides texts except short fields such as identifier/category.
    private static func redact(_ value: Any, key: String) -> Any {
        switch value {
        case let dict as [String: Any]:
            return dict.reduce(into: [String: Any]()) { $0[$1.key] = redact($1.value, key: $1.key) }
        case let array as [Any]:
            return array.map { redact($0, key: key) }
        case let string as String:
            let visible = ["app", "id", "iden", "cate", "thre", "scat", "type", "sid", "srce", "tid"]
            if visible.contains(key) { return string }
            // For links only the scheme and host (not the chat ID).
            if let url = URL(string: string), let scheme = url.scheme, string.contains("://") {
                return "<url \(scheme)://\(url.host ?? "")/… \(string.count)>"
            }
            // Identifier format: digits are hidden, the domain stays visible (e.g. <digits 12>@s.whatsapp.net).
            if let at = string.firstIndex(of: "@"), string[..<at].allSatisfy(\.isNumber) {
                return "<digits \(string.distance(from: string.startIndex, to: at))>\(string[at...])"
            }
            if string.hasPrefix("+"), string.dropFirst().allSatisfy(\.isNumber) { return "<telefon \(string.count)>" }
            return "<metin \(string.count)>"
        case let data as Data:
            if let nested = try? PropertyListSerialization.propertyList(from: data, format: nil) {
                return ["<plist>": redact(nested, key: key)]
            }
            return "<veri \(data.count)>"
        default:
            return value
        }
    }

    private static func dump(_ element: AXUIElement, depth: Int, into out: inout String) {
        guard depth < 16 else { return }
        var fields: [String] = []
        for name in ["AXRole", "AXSubrole", "AXIdentifier", "AXTitle", "AXDescription", "AXValue", "AXRoleDescription"] {
            if let value = element.ax(name) { fields.append("\(name.dropFirst(2))=\(String(describing: value).prefix(120))") }
        }
        var actions: CFArray?
        AXUIElementCopyActionNames(element, &actions)
        if let actions = actions as? [String], !actions.isEmpty {
            fields.append("actions=\(actions.map { $0.replacingOccurrences(of: "\n", with: " | ") })")
        }
        out += String(repeating: "  ", count: depth) + fields.joined(separator: " ") + "\n"
        for child in (element.ax("AXChildren") as? [AXUIElement]) ?? [] {
            dump(child, depth: depth + 1, into: &out)
        }
    }
}
