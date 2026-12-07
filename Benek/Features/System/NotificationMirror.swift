import AppKit
import Observation
import OSLog
import SQLite3

/// Shows incoming notifications in the notch for a short time and collects them in the Notifications tab.
/// macOS exposes the notification database only to apps with Full Disk Access. Since the database also
/// contains notifications that Focus suppressed (never shown on screen), it is used as the source.
@Observable
final class NotificationMirror {
    static let shared = NotificationMirror()

    struct Item: Equatable, Identifiable {
        let id: Int64
        let bundleID: String
        let title: String
        var subtitle = ""
        let body: String
        var date = Date.now
        /// The record's uuid; the same as the AXIdentifier of the on-screen banner.
        var uuid: String?

        var appName: String {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
                return bundleID.components(separatedBy: ".").last ?? bundleID
            }
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
    }

    struct AppGroup: Identifiable {
        let bundleID: String
        let items: [Item]
        var id: String { bundleID }
    }

    private(set) var current: Item?
    /// Newest to oldest, at most `historyLimit` records.
    private(set) var history: [Item] = []
    /// Those that arrived without the Notifications tab being looked at.
    private(set) var unreadCount = 0
    private(set) var hasAccess = false
    /// Notifications whose banner shows a "Reply" action.
    private(set) var replyable: Set<Int64> = []
    /// The notification being replied to.
    var replyingTo: Int64?
    /// Short status message after a reply (e.g. "Sent").
    private(set) var replyNotice: String?
    /// The last notification whose code was automatically copied to the clipboard.
    private(set) var autoCopiedID: Int64?

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastRecordID: Int64?
    /// Without Full Disk Access the database is rejected on every poll; in that case it is tried infrequently.
    @ObservationIgnored private var retryAfter = Date.distantPast
    @ObservationIgnored private let logger = Logger(subsystem: AppIdentity.subsystem, category: "notifications")
    private let historyLimit = 60
    /// The oldest notification to move into history at launch.
    private let initialWindow: TimeInterval = 24 * 3600

    private var databaseURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Group Containers/group.com.apple.usernoted/db2/db")
    }

    /// Grouped by app; the app that received the latest notification is on top.
    var groups: [AppGroup] {
        var order: [String] = []
        var buckets: [String: [Item]] = [:]
        for item in history {
            if buckets[item.bundleID] == nil { order.append(item.bundleID) }
            buckets[item.bundleID, default: []].append(item)
        }
        return order.map { AppGroup(bundleID: $0, items: buckets[$0] ?? []) }
    }

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        poll()
    }

    // MARK: - User actions

    func markRead() {
        if unreadCount != 0 { unreadCount = 0 }
    }

    func dismiss(_ item: Item) {
        history.removeAll { $0.id == item.id }
        if current?.id == item.id { current = nil }
        var dismissed = UserDefaults.standard.array(forKey: "dismissedNotifications") as? [Int64] ?? []
        dismissed.append(item.id)
        UserDefaults.standard.set(Array(dismissed.suffix(300)), forKey: "dismissedNotifications")
    }

    func dismissApp(_ bundleID: String) {
        for item in history where item.bundleID == bundleID { dismiss(item) }
    }

    func clearAll() {
        history.removeAll()
        unreadCount = 0
        UserDefaults.standard.set(Date.now.timeIntervalSinceReferenceDate, forKey: "notificationsClearedAt")
    }

    /// Stop showing the app's notifications (also removes them from history).
    func mute(_ bundleID: String) {
        let settings = AppSettings.shared
        if !isMuted(bundleID) { settings.mutedNotificationApps.append(bundleID) }
        history.removeAll { $0.bundleID.caseInsensitiveCompare(bundleID) == .orderedSame }
    }

    func isMuted(_ bundleID: String) -> Bool {
        AppSettings.shared.mutedNotificationApps.contains { $0.caseInsensitiveCompare(bundleID) == .orderedSame }
    }

    func open(_ item: Item) {
        // Click the banner if it is still on screen: the app opens with the relevant chat/item.
        if let uuid = item.uuid, NotificationBanners.press(uuid: uuid) { return }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: - Quick reply

    /// The banner can appear shortly before or after it lands in the record database; look a few times.
    private func detectReply(_ item: Item) {
        guard let uuid = item.uuid, NotificationBanners.isAvailable else { return }
        Task { [weak self] in
            for delay in [0.1, 0.5, 1.2] {
                try? await Task.sleep(for: .seconds(delay))
                guard let self, !self.replyable.contains(item.id) else { return }
                if NotificationBanners.canReply(uuid: uuid) {
                    self.replyable.insert(item.id)
                    return
                }
            }
        }
    }

    /// Start writing a reply: put the banner into reply mode (so it stays on screen).
    func beginReply(_ item: Item) {
        replyNotice = nil
        replyingTo = item.id
        if let uuid = item.uuid { _ = NotificationBanners.beginReply(uuid: uuid) }
    }

    func cancelReply() {
        guard let id = replyingTo else { return }
        replyingTo = nil
        if let uuid = history.first(where: { $0.id == id })?.uuid { NotificationBanners.cancelReply(uuid: uuid) }
    }

    /// Sends through the banner; if the banner is gone, copies the draft to the clipboard and opens the app.
    func sendReply(_ text: String, to item: Item) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        replyingTo = nil
        Task {
            if let uuid = item.uuid, await NotificationBanners.send(text, uuid: uuid) {
                logger.notice("reply sent to \(item.bundleID, privacy: .public)")
                showNotice(String(localized: "Sent"))
                dismiss(item)
            } else {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                open(item)
                showNotice(String(localized: "Notification closed — reply copied to clipboard, paste it in the app"))
            }
        }
    }

    private func showNotice(_ text: String) {
        replyNotice = text
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            if self?.replyNotice == text { self?.replyNotice = nil }
        }
    }

    // MARK: - Database

    private func poll() {
        guard AppSettings.shared.mirrorNotifications else { return }
        guard hasAccess || Date.now >= retryAfter else { return }
        var db: OpaquePointer?
        guard sqlite3_open_v2(databaseURL.path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK else {
            if hasAccess { hasAccess = false }
            retryAfter = .now + FocusMonitor.deniedRetryInterval
            sqlite3_close(db)
            return
        }
        defer { sqlite3_close(db) }
        if !hasAccess { hasAccess = true }

        guard let lastRecordID else {
            loadInitialHistory(db)
            return
        }
        let fresh = records(db, after: lastRecordID, limit: 20)
        guard let newestID = fresh.last?.id else { return }
        self.lastRecordID = newestID
        var newest: Item?
        for item in fresh where !isMuted(item.bundleID) {
            insert(item)
            newest = item
            detectReply(item)
        }
        guard let newest else { return }
        unreadCount += 1
        let focusAllows = FocusMonitor.shared.active == nil || AppSettings.shared.notificationsDuringFocus
        let hiddenForSharing = MeetingMonitor.shared.hidesNotifications
        logger.notice("new notification from \(newest.bundleID, privacy: .public), popup: \(focusAllows && !hiddenForSharing)")
        // While the screen is being shared, notification content should not be visible to the other side; it still accumulates in the tab.
        guard focusAllows, !hiddenForSharing else { return }
        current = newest
        var duration = AppSettings.shared.notificationDuration
        if let code = CodeDetector.code(for: newest) {
            // Leave time to read and type the code.
            duration = max(duration, 12)
            if AppSettings.shared.autoCopyCodes {
                SecureCopy.copy(code, concealed: true)
                autoCopiedID = newest.id
            }
        }
        LiveActivityCenter.shared.show(.notification, for: duration)
    }

    /// On first launch the last 24 hours of notifications are moved into history without showing them in the notch.
    private func loadInitialHistory(_ db: OpaquePointer?) {
        lastRecordID = scalar(db, "SELECT IFNULL(MAX(rec_id), 0) FROM record") ?? 0
        let defaults = UserDefaults.standard
        let clearedAt = Date(timeIntervalSinceReferenceDate: defaults.double(forKey: "notificationsClearedAt"))
        let since = max(clearedAt, Date.now.addingTimeInterval(-initialWindow))
        let dismissed = Set(defaults.array(forKey: "dismissedNotifications") as? [Int64] ?? [])
        history = records(db, since: since, limit: historyLimit)
            .filter { !dismissed.contains($0.id) && !isMuted($0.bundleID) }
            .reversed()
    }

    private func insert(_ item: Item) {
        history.removeAll { $0.id == item.id }
        history.insert(item, at: 0)
        if history.count > historyLimit { history.removeLast(history.count - historyLimit) }
    }

    /// In `rec_id` order (oldest to newest).
    private func records(_ db: OpaquePointer?, after recordID: Int64 = 0, since: Date? = nil, limit: Int) -> [Item] {
        let sql: String
        if since != nil {
            sql = """
                SELECT * FROM (SELECT r.rec_id, a.identifier, r.data, r.delivered_date FROM record r
                JOIN app a ON a.app_id = r.app_id WHERE r.delivered_date > ? ORDER BY r.rec_id DESC LIMIT ?)
                ORDER BY rec_id ASC
                """
        } else {
            sql = """
                SELECT r.rec_id, a.identifier, r.data, r.delivered_date FROM record r
                JOIN app a ON a.app_id = r.app_id WHERE r.rec_id > ? ORDER BY r.rec_id ASC LIMIT ?
                """
        }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            logger.error("prepare failed: \(String(cString: sqlite3_errmsg(db)), privacy: .public)")
            return []
        }
        defer { sqlite3_finalize(statement) }
        if let since {
            sqlite3_bind_double(statement, 1, since.timeIntervalSinceReferenceDate)
        } else {
            sqlite3_bind_int64(statement, 1, recordID)
        }
        sqlite3_bind_int(statement, 2, Int32(limit))

        var items: [Item] = []
        let ownBundle = Bundle.main.bundleIdentifier?.lowercased()
        while sqlite3_step(statement) == SQLITE_ROW {
            let id = sqlite3_column_int64(statement, 0)
            guard let text = sqlite3_column_text(statement, 1),
                  let blob = sqlite3_column_blob(statement, 2) else { continue }
            let identifier = String(cString: text)
            guard identifier.lowercased() != ownBundle else { continue }
            let data = Data(bytes: blob, count: Int(sqlite3_column_bytes(statement, 2)))
            let delivered = sqlite3_column_double(statement, 3)
            if var item = Self.parse(data, id: id, bundle: identifier) {
                if delivered > 0 { item.date = Date(timeIntervalSinceReferenceDate: delivered) }
                items.append(item)
            }
        }
        return items
    }

    func loadPreview(code: Bool = false, actions: Bool = false) {
        var items = [
            Item(id: -1, bundleID: "com.apple.MobileSMS", title: PreviewSample.text("Emma", tr: "Ayşe"), body: PreviewSample.text("Are you coming to dinner tonight? 🍝", tr: "Akşam yemeğe geliyor musun? 🍝")),
            Item(id: -2, bundleID: "com.apple.MobileSMS", title: PreviewSample.text("Leo", tr: "Mehmet"), body: PreviewSample.text("The meeting moved to 3 PM", tr: "Toplantı 15:00'e kaydı"),
                 date: .now.addingTimeInterval(-600)),
            Item(id: -3, bundleID: "com.apple.mail", title: PreviewSample.text("Your bill is ready", tr: "Fatura hazır"), subtitle: PreviewSample.text("Fiber Internet", tr: "Fiber İnternet"),
                 body: PreviewSample.text("Your October bill is $49.90", tr: "Ekim ayı faturanız 349,90 TL"), date: .now.addingTimeInterval(-3600)),
        ]
        if code {
            items.insert(Item(id: -4, bundleID: "com.apple.MobileSMS", title: PreviewSample.text("Bank", tr: "Banka"),
                              body: PreviewSample.text("Your verification code for the $1,250.00 payment is 482913. Do not share it with anyone.", tr: "1.250,00 TL tutarındaki işleminiz için doğrulama kodunuz 482913. Kimseyle paylaşmayınız.")), at: 0)
            autoCopiedID = nil
        }
        if actions {
            items.insert(Item(id: -5, bundleID: "com.apple.mail", title: PreviewSample.text("Your package is on its way", tr: "Kargonuz yola çıktı"),
                              body: PreviewSample.text("Tracking number: 1Z999AA10123456784. Track your shipment online.",
                                                       tr: "Takip numarası: 1Z999AA10123456784. Gönderinizi online takip edebilirsiniz.")), at: 0)
            items.insert(Item(id: -6, bundleID: "com.apple.MobileSMS", title: PreviewSample.text("Design review", tr: "Tasarım toplantısı"),
                              body: "https://zoom.us/j/93210554871", date: .now.addingTimeInterval(-120)), at: 1)
        }
        history = items
        current = items[0]
        hasAccess = true
        replyable = [-1, -2]
    }

    private func scalar(_ db: OpaquePointer?, _ sql: String) -> Int64? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(statement) }
        return sqlite3_step(statement) == SQLITE_ROW ? sqlite3_column_int64(statement, 0) : nil
    }

    /// Record data is a binary plist: {"app": …, "req": {"titl": …, "subt": …, "body": …}}.
    /// The id in the `app` table is lowercase; the original spelling in the plist is more reliable for icon lookup.
    private static func parse(_ data: Data, id: Int64, bundle: String) -> Item? {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let request = plist["req"] as? [String: Any] else { return nil }
        var title = (request["titl"] as? String) ?? ""
        var subtitle = (request["subt"] as? String) ?? ""
        let body = (request["body"] as? String) ?? ""
        if title.isEmpty { title = subtitle; subtitle = "" }
        guard !title.isEmpty || !body.isEmpty else { return nil }
        let uuid = (plist["uuid"] as? Data).flatMap { data -> String? in
            guard data.count == 16 else { return nil }
            return data.withUnsafeBytes { NSUUID(uuidBytes: $0.bindMemory(to: UInt8.self).baseAddress).uuidString }
        }
        return Item(id: id, bundleID: (plist["app"] as? String) ?? bundle,
                    title: title, subtitle: subtitle, body: body, uuid: uuid)
    }
}
