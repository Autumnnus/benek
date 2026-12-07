import AppKit
import UserNotifications

/// `--reply-banner-test <file>`: sends a notification with a "Reply" action and replies to it through the
/// `NotificationBanners` bridge the notch uses (focus is handed back to a panel similar to the notch).
/// Notification permission is required; the result and the received reply are written to the file.
final class ReplyBannerTest: NSObject, UNUserNotificationCenterDelegate {
    private var log = ""
    private var receivedReply: String?

    static func run(to path: String) {
        let test = ReplyBannerTest()
        test.perform()
        try? test.log.write(toFile: path, atomically: true, encoding: .utf8)
    }

    private func wait(_ seconds: TimeInterval) {
        RunLoop.main.run(until: .now.addingTimeInterval(seconds))
    }

    private func perform() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        var granted: Bool?
        center.requestAuthorization(options: [.alert, .sound]) { ok, _ in granted = ok }
        let deadline = Date.now.addingTimeInterval(30)
        while granted == nil && Date.now < deadline { wait(0.2) }
        log += "permission: \(String(describing: granted))\n"
        guard granted == true else { return }

        let reply = UNTextInputNotificationAction(identifier: "reply", title: "Reply", options: [],
                                                  textInputButtonTitle: "Send", textInputPlaceholder: "Message")
        center.setNotificationCategories([UNNotificationCategory(identifier: "msg", actions: [reply], intentIdentifiers: [])])
        let content = UNMutableNotificationContent()
        content.title = "Reply Test"
        content.body = "This notification will be answered from the notch"
        content.categoryIdentifier = "msg"
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        wait(1.2)

        guard let uuid = bannerUUID() else { log += "banner not found\n"; return }
        log += "banner: \(uuid), can reply: \(NotificationBanners.canReply(uuid: uuid))\n"
        log += "reply mode: \(NotificationBanners.beginReply(uuid: uuid))\n"

        // As in the notch: hand focus back to a nonactivating panel, wait as if the user were typing.
        wait(0.3)
        let panel = KeyPanel(contentRect: NSRect(x: 600, y: 600, width: 240, height: 40),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        let field = NSTextField(frame: NSRect(x: 8, y: 8, width: 224, height: 24))
        panel.contentView?.addSubview(field)
        panel.level = .statusBar
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
        wait(6)
        log += "panel key after 6 s: \(panel.isKeyWindow), banner: \(NotificationBanners.banner(uuid: uuid) != nil)\n"

        var sent: Bool?
        Task { sent = await NotificationBanners.send("test from the notch", uuid: uuid) }
        while sent == nil { wait(0.1) }
        log += "sent: \(sent!)\n"
        wait(1.5)
        log += "received reply: \(receivedReply ?? "-")\n"
        panel.close()
    }

    /// The ID of the test notification's banner (the uuid of the notification record).
    private func bannerUUID() -> String? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first else { return nil }
        var stack: [AXUIElement] = [AXUIElementCreateApplication(app.processIdentifier)]
        while let element = stack.popLast() {
            if (element.ax("AXSubrole") as? String) == "AXNotificationCenterBanner",
               ((element.ax("AXDescription") as? String) ?? "").contains("Reply Test") {
                return element.ax("AXIdentifier") as? String
            }
            stack += (element.ax("AXChildren") as? [AXUIElement]) ?? []
            stack += (element.ax("AXWindows") as? [AXUIElement]) ?? []
        }
        return nil
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let text = (response as? UNTextInputNotificationResponse)?.userText ?? "(action: \(response.actionIdentifier))"
        await MainActor.run { receivedReply = text }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner]
    }
}

private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}
