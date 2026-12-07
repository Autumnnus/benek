import AppKit
import ApplicationServices

/// Reaches macOS's on-screen notification banners via Accessibility. The banner's `AXIdentifier` is the same
/// as the `uuid` of the record in the notification database; that's how it links to the notification banner in the notch.
/// A banner can only be found while it is on screen (a few seconds; never in Focus mode).
enum NotificationBanners {
    /// Common names apps give their "Reply" action.
    private static let replyNames = ["yanıtla", "yanıt", "cevapla", "reply", "antworten", "répondre", "responder", "rispondi"]

    static var isAvailable: Bool { AXIsProcessTrusted() }

    static func banner(uuid: String) -> AXUIElement? {
        guard isAvailable,
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first else {
            return nil
        }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        for window in (root.ax("AXWindows") as? [AXUIElement]) ?? [] {
            if let found = find(in: window, where: { ($0.ax("AXIdentifier") as? String) == uuid }) { return found }
        }
        return nil
    }

    static func canReply(uuid: String) -> Bool {
        banner(uuid: uuid).flatMap(replyAction(of:)) != nil
    }

    /// Like clicking the banner: opens the app in the notification's context (e.g. the relevant chat).
    @discardableResult
    static func press(uuid: String) -> Bool {
        guard let banner = banner(uuid: uuid) else { return false }
        return AXUIElementPerformAction(banner, kAXPressAction as CFString) == .success
    }

    /// Puts the banner into reply mode; a banner in reply mode stays on screen. Keyboard focus moves to Notification
    /// Center, the caller must take focus back.
    static func beginReply(uuid: String) -> Bool {
        guard let banner = banner(uuid: uuid) else { return false }
        if textArea(in: banner) != nil { return true }
        guard let action = replyAction(of: banner) else { return false }
        // Even if the action returns a failure code the banner enters reply mode; verify the result with the text field.
        AXUIElementPerformAction(banner, action as CFString)
        return true
    }

    /// Types the text into the banner's reply field and sends it.
    static func send(_ text: String, uuid: String) async -> Bool {
        guard beginReply(uuid: uuid) else { return false }
        var field: AXUIElement?
        for _ in 0..<10 {
            if let banner = banner(uuid: uuid), let found = textArea(in: banner) { field = found; break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard let field, let banner = banner(uuid: uuid),
              AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, text as CFString) == .success,
              let button = sendButton(in: banner) else { return false }
        try? await Task.sleep(for: .milliseconds(80))
        return AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
    }

    /// On cancel, turn reply mode off; the banner disappears after its normal duration.
    static func cancelReply(uuid: String) {
        guard let banner = banner(uuid: uuid),
              let collapse = find(in: banner, where: { ($0.ax("AXIdentifier") as? String) == "chevron.forward" }) else { return }
        AXUIElementPerformAction(collapse, kAXPressAction as CFString)
    }

    // MARK: - Helpers

    private static func replyAction(of banner: AXUIElement) -> String? {
        var names: CFArray?
        AXUIElementCopyActionNames(banner, &names)
        return ((names as? [String]) ?? []).first { action in
            // Custom actions are in the form "Name:Yanıtla\nTarget:…\nSelector:…".
            let name = action.components(separatedBy: "\n").first?.replacingOccurrences(of: "Name:", with: "").lowercased() ?? ""
            return replyNames.contains(name)
        }
    }

    private static func textArea(in banner: AXUIElement) -> AXUIElement? {
        find(in: banner) { ["AXTextArea", "AXTextField"].contains(($0.ax("AXRole") as? String) ?? "") }
    }

    /// The send button next to the reply field: the last button other than the expand/collapse and menu buttons.
    private static func sendButton(in banner: AXUIElement) -> AXUIElement? {
        var buttons: [AXUIElement] = []
        collect(in: banner, into: &buttons) {
            ($0.ax("AXRole") as? String) == "AXButton" && ($0.ax("AXIdentifier") as? String) != "chevron.forward"
        }
        return buttons.last
    }

    private static func find(in element: AXUIElement, depth: Int = 0, where match: (AXUIElement) -> Bool) -> AXUIElement? {
        if match(element) { return element }
        guard depth < 12 else { return nil }
        for child in (element.ax("AXChildren") as? [AXUIElement]) ?? [] {
            if let found = find(in: child, depth: depth + 1, where: match) { return found }
        }
        return nil
    }

    private static func collect(in element: AXUIElement, depth: Int = 0, into result: inout [AXUIElement],
                                where match: (AXUIElement) -> Bool) {
        if match(element) { result.append(element) }
        guard depth < 12 else { return }
        for child in (element.ax("AXChildren") as? [AXUIElement]) ?? [] {
            collect(in: child, depth: depth + 1, into: &result, where: match)
        }
    }
}

extension AXUIElement {
    func ax(_ attribute: String) -> AnyObject? {
        var value: AnyObject?
        return AXUIElementCopyAttributeValue(self, attribute as CFString, &value) == .success ? value : nil
    }
}
