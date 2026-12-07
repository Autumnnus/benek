import AppKit
import ApplicationServices
import os

nonisolated private let logger = Logger(subsystem: AppIdentity.subsystem, category: "media")

/// Finds and brings forward the tab of the media playing in a browser.
///
/// - Chrome, Brave, Edge, Vivaldi, Opera, Arc, Safari: tabs are walked with AppleScript (the first time,
///   macOS asks for the "… wants to control …" permission).
/// - Zen / Firefox: AppleScript does not provide a tab list; found through the tab buttons in the accessibility tree or
///   through the title of the window whose tab is in front.
enum BrowserTabs {
    private static let chromium: Set<String> = [
        "com.google.Chrome", "com.google.Chrome.canary", "com.brave.Browser", "com.microsoft.edgemac",
        "com.vivaldi.Vivaldi", "com.operasoftware.Opera", "org.chromium.Chromium",
    ]
    private static let arc = "company.thebrowser.Browser"
    private static let safari = "com.apple.Safari"
    private static let gecko: Set<String> = ["app.zen-browser.zen", "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition",
                                             "org.mozilla.nightly", "net.waterfox.waterfox", "io.gitlab.librewolf-community"]

    static func isBrowser(_ bundle: String) -> Bool {
        chromium.contains(bundle) || gecko.contains(bundle) || bundle == arc || bundle == safari
            || MeetingMonitor.browserBundleIDs.contains(bundle)
    }

        /// Brings the tab forward if found; if not found, `fallback` is called (e.g. open the app).
    static func focus(bundle: String, title: String?, artist: String?, fallback: @escaping @MainActor () -> Void) {
        let needles = [title, artist].compactMap { $0?.trimmingCharacters(in: .whitespaces) }.filter { $0.count >= 2 }
        guard !needles.isEmpty else { fallback(); return }
        if gecko.contains(bundle) || !(chromium.contains(bundle) || bundle == arc || bundle == safari) {
            if focusWithAccessibility(bundle: bundle, needles: needles) { return }
                        // Firefox only exposes its tab strip to accessibility when an assistive app asks; ask and retry.
            guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first else { fallback(); return }
            let ax = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetAttributeValue(ax, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
            AXUIElementSetAttributeValue(ax, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                if !focusWithAccessibility(bundle: bundle, needles: needles) { fallback() }
            }
            return
        }
        guard let script = appleScript(bundle: bundle, needles: needles) else { fallback(); return }
        Task.detached(priority: .userInitiated) {
            var error: NSDictionary?
            let result = NSAppleScript(source: script)?.executeAndReturnError(&error)
            let found = result?.booleanValue ?? false
            if let error { logger.notice("tab focus script failed: \(error, privacy: .public)") }
            await MainActor.run {
                if !found { fallback() }
            }
        }
    }

        // MARK: - AppleScript

    private static func quoted(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    private static func appleScript(bundle: String, needles: [String]) -> String? {
                // The song title is searched first, then the artist if not found.
        let list = "{" + needles.map(quoted).joined(separator: ", ") + "}"
        let body: String
        if chromium.contains(bundle) {
            body = """
                repeat with w in windows
                    set i to 0
                    repeat with t in tabs of w
                        set i to i + 1
                        if (title of t) contains needle then
                            set active tab index of w to i
                            set index of w to 1
                            activate
                            return true
                        end if
                    end repeat
                end repeat
            """
        } else if bundle == arc {
            body = """
                repeat with w in windows
                    repeat with t in tabs of w
                        if (title of t) contains needle then
                            tell t to select
                            activate
                            return true
                        end if
                    end repeat
                end repeat
            """
        } else if bundle == safari {
            body = """
                repeat with w in windows
                    repeat with t in tabs of w
                        if (name of t) contains needle then
                            set current tab of w to t
                            set index of w to 1
                            activate
                            return true
                        end if
                    end repeat
                end repeat
            """
        } else {
            return nil
        }
        return """
        tell application id \(quoted(bundle))
            repeat with needle in \(list)
                set needle to needle as text
        \(body)
            end repeat
        end tell
        return false
        """
    }

        // MARK: - Accessibility (Zen / Firefox)

    private static func focusWithAccessibility(bundle: String, needles: [String]) -> Bool {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first else { return false }
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(ax, 0.5)
        let windows = (ax.ax(kAXWindowsAttribute) as? [AXUIElement]) ?? []
        let scans = windows.map { (window: $0, scan: TabScan(window: $0)) }
        for needle in needles.map(fold) {
                        // 1) Tab button (if the accessibility tree is open).
            for (window, scan) in scans {
                guard let tab = scan.tabs.first(where: { $0.label.contains(needle) }) else { continue }
                raise(window, app: app)
                if let workspace = scan.workspaceButton(for: tab) {
                                        // Zen: the tab is in another workspace; switch to that workspace first, then select the tab.
                    AXUIElementPerformAction(workspace, kAXPressAction as CFString)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                        let again = TabScan(window: window).tabs.first { $0.label.contains(needle) }?.element ?? tab.element
                        AXUIElementPerformAction(again, kAXPressAction as CFString)
                    }
                    logger.notice("tab focus: switched workspace and pressed tab")
                } else {
                    AXUIElementPerformAction(tab.element, kAXPressAction as CFString)
                    logger.notice("tab focus: pressed tab")
                }
                return true
            }
                        // 2) The window whose tab is in front (window title = title of its front tab).
            if let window = windows.first(where: { fold(($0.ax(kAXTitleAttribute) as? String) ?? "").contains(needle) }) {
                raise(window, app: app)
                logger.notice("tab focus: raised window")
                return true
            }
        }
        logger.notice("tab focus: no tab found for \(bundle, privacy: .public)")
        return false
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    private static func raise(_ window: AXUIElement, app: NSRunningApplication) {
        if (window.ax(kAXMinimizedAttribute) as? Bool) == true {
            AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        app.activate()
    }

    private static func frame(of element: AXUIElement) -> CGRect {
        var rect = CGRect.zero
        if let point = element.ax(kAXPositionAttribute) { AXValueGetValue(point as! AXValue, .cgPoint, &rect.origin) }
        if let size = element.ax(kAXSizeAttribute) { AXValueGetValue(size as! AXValue, .cgSize, &rect.size) }
        return rect
    }

        /// Tabs in a window and (in Zen) the workspace layout.
    ///
        /// Zen keeps each workspace's tabs in side-by-side columns (previous workspace on the left, next on the right);
        /// only the column inside the sidebar is visible. Each column has a "New Tab" button and the workspace name
        /// at the top; the title of the workspace buttons at the bottom is this name too.
    private struct TabScan {
        struct Tab {
            let element: AXUIElement
            let label: String
            let frame: CGRect
        }
        var tabs: [Tab] = []
        var columns: [CGFloat] = []
        var workspaceButtons: [(element: AXUIElement, title: String)] = []
        var texts: [(text: String, x: CGFloat)] = []
        var sidebar: CGRect?

        init(window: AXUIElement) {
            var budget = 5000
            walk(window, depth: 0, budget: &budget, inFooter: false)
            columns.sort()
        }

        private mutating func walk(_ element: AXUIElement, depth: Int, budget: inout Int, inFooter: Bool) {
            budget -= 1
            guard budget > 0 else { return }
            let role = element.ax(kAXRoleAttribute) as? String
                        // Do not descend into page content: the tab strip is outside the web area.
            if role == "AXWebArea" { return }
            let dom = element.ax("AXDOMIdentifier") as? String ?? ""
            var footer = inFooter
            switch role {
            case kAXRadioButtonRole, "AXTab":
                let label = [(element.ax(kAXTitleAttribute) as? String), (element.ax(kAXDescriptionAttribute) as? String)]
                    .compactMap { $0 }.joined(separator: " ")
                tabs.append(Tab(element: element, label: fold(label), frame: frame(of: element)))
            case kAXButtonRole:
                if dom == "tabs-newtab-button" { columns.append(frame(of: element).minX) }
                if inFooter && dom.isEmpty, let title = element.ax(kAXTitleAttribute) as? String, !title.isEmpty {
                    workspaceButtons.append((element, title))
                }
            case kAXStaticTextRole:
                if depth <= 9, let text = element.ax(kAXValueAttribute) as? String { texts.append((text, frame(of: element).minX)) }
            default:
                if dom == "navigator-toolbox" { sidebar = frame(of: element) }
                if dom == "zen-sidebar-foot-buttons" { footer = true }
            }
            guard depth < 14 else { return }
            for child in (element.ax(kAXChildrenAttribute) as? [AXUIElement]) ?? [] {
                walk(child, depth: depth + 1, budget: &budget, inFooter: footer)
            }
        }

                /// If the tab is in a workspace that is not visible, that workspace's button.
        func workspaceButton(for tab: Tab) -> AXUIElement? {
            guard let sidebar, columns.count > 1, !workspaceButtons.isEmpty,
                  !sidebar.insetBy(dx: -2, dy: 0).contains(CGPoint(x: tab.frame.midX, y: sidebar.midY)) else { return nil }
                        // The tab's column: the rightmost "New Tab" column whose left edge stays left of the tab.
            guard let index = columns.lastIndex(where: { $0 - 20 <= tab.frame.midX }) else { return nil }
            let left = columns[index] - 20
            let right = index + 1 < columns.count ? columns[index + 1] - 20 : .greatestFiniteMagnitude
            let names = Set(workspaceButtons.map(\.title))
            guard let name = texts.first(where: { names.contains($0.text) && $0.x >= left && $0.x < right })?.text else { return nil }
            return workspaceButtons.first { $0.title == name }?.element
        }
    }

        // MARK: - Diagnostics

        /// `--focus-tab <text>`: tries to bring the tab forward as if the playing song were playing under this name.
    static func focusTest(needle: String, bundle: String = "app.zen-browser.zen") {
        focus(bundle: bundle, title: needle, artist: nil) { print("fallback: app opened") ; exit(0) }
        RunLoop.main.run(until: .now.addingTimeInterval(3))
        exit(0)
    }

        /// `--dump-browser-tabs <file>`: windows of open browsers and the tabs visible to accessibility.
    static func debugDump(force: Bool = false) -> String {
        var out = "AX trusted: \(AXIsProcessTrusted())\n"
        for app in NSWorkspace.shared.runningApplications {
            guard let bundle = app.bundleIdentifier, isBrowser(bundle) else { continue }
            out += "\n== \(bundle)\n"
            let ax = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(ax, 0.5)
            if force {
                let r1 = AXUIElementSetAttributeValue(ax, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
                let r2 = AXUIElementSetAttributeValue(ax, "AXManualAccessibility" as CFString, kCFBooleanTrue)
                out += "  force: \(r1.rawValue) \(r2.rawValue)\n"
                RunLoop.main.run(until: .now.addingTimeInterval(2))
            }
            for window in (ax.ax(kAXWindowsAttribute) as? [AXUIElement]) ?? [] {
                out += "  window: \((window.ax(kAXTitleAttribute) as? String) ?? "-")\n"
                var count = 0
                var roles: [String: Int] = [:]
                func walk(_ element: AXUIElement, _ depth: Int) {
                    count += 1
                    guard count < 4000 else { return }
                    let role = (element.ax(kAXRoleAttribute) as? String) ?? "?"
                    roles[role, default: 0] += 1
                    if role == "AXWebArea" { return }
                    if role == kAXRadioButtonRole || role == "AXTab" {
                        let label = [(element.ax(kAXTitleAttribute) as? String), (element.ax(kAXDescriptionAttribute) as? String)]
                            .compactMap { $0 }.joined(separator: " / ")
                        let value = (element.ax(kAXValueAttribute).map { "\($0)" } ?? "-") + " frame=\(frame(of: element).integral)"
                        out += "    \(role): \(label) value=\(value)\n"
                    }
                    guard depth < 14 else { return }
                    for child in (element.ax(kAXChildrenAttribute) as? [AXUIElement]) ?? [] { walk(child, depth + 1) }
                }
                walk(window, 0)
                out += "    nodes: \(count) roles: \(roles.sorted { $0.value > $1.value }.prefix(12).map { "\($0.key)=\($0.value)" })\n"
            }
        }
        return out
    }
}
