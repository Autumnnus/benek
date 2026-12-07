import AppKit
import ApplicationServices

/// Uses Accessibility to find the horizontal lines in the frontmost app's window where the pet can perch:
/// the toolbar's bottom edge, horizontal separators, the top edge of the web page and of large content areas.
/// Querying another app is slow, so it runs in the background and infrequently.
nonisolated enum PetLedgeScanner {
    struct Result: Sendable {
        let pid: pid_t
        /// Scanned window and lines; screen coordinates, bottom-left origin (AppKit).
        let window: CGRect
        let lines: [Line]
    }

    struct Line: Sendable {
        let minX: CGFloat
        let maxX: CGFloat
        let y: CGFloat
        let role: String
    }

    /// Roles that are not descended into: row-by-row content (list, table, text) gives no lines and lengthens the scan.
    private static let leafRoles: Set<String> = [
        "AXWebArea", "AXTable", "AXOutline", "AXList", "AXTextArea", "AXTextField", "AXBrowser", "AXRow",
        "AXMenuBar", "AXMenu", "AXButton", "AXStaticText", "AXImage", "AXCheckBox", "AXRadioButton",
        "AXPopUpButton", "AXMenuButton", "AXSlider", "AXLink", "AXCell", "AXColumn",
    ]

    private static let maxNodes = 350
    private static let maxDepth = 9

    /// `primaryHeight`: height of the main screen (Accessibility has a top-left origin; for conversion).
    static func scan(pid: pid_t, primaryHeight: CGFloat) -> Result? {
        let app = AXUIElementCreateApplication(pid)
        // An unresponsive app must not keep the pet waiting.
        AXUIElementSetMessagingTimeout(app, 0.25)
        guard let window = (element(app, kAXFocusedWindowAttribute) ?? element(app, kAXMainWindowAttribute)),
              let windowFrame = frame(of: window), windowFrame.width >= 200, windowFrame.height >= 150 else { return nil }

        var found: [Line] = []
        var queue: [(AXUIElement, Int)] = [(window, 0)]
        var head = 0
        while head < queue.count, head < maxNodes {
            let (node, depth) = queue[head]
            head += 1
            let values = attributes(node, [kAXRoleAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXChildrenAttribute])
            let role = values[0] as? String ?? ""
            if depth > 0, let rect = rect(position: values[1], size: values[2]) {
                found.append(contentsOf: lines(role: role, rect: rect, window: windowFrame))
            }
            if depth < maxDepth, !leafRoles.contains(role), let children = values[3] as? [AXUIElement] {
                for child in children.prefix(60) { queue.append((child, depth + 1)) }
            }
        }

        // Top-left origin → bottom-left; merge overlapping ones at the same height.
        let flipped = found.map { Line(minX: $0.minX, maxX: $0.maxX, y: primaryHeight - $0.y, role: $0.role) }
        let bounds = CGRect(x: windowFrame.minX, y: primaryHeight - windowFrame.maxY,
                            width: windowFrame.width, height: windowFrame.height)
        return Result(pid: pid, window: bounds, lines: merge(flipped))
    }

    /// Lines given by one element (in Accessibility coordinates: y increases downward).
    private static func lines(role: String, rect: CGRect, window: CGRect) -> [Line] {
        // A line at the window's top edge already exists; one very close below it is useless too.
        func line(_ y: CGFloat) -> [Line] {
            let minX = max(rect.minX, window.minX), maxX = min(rect.maxX, window.maxX)
            guard maxX - minX >= 140, y > window.minY + 24, y < window.maxY - 70 else { return [] }
            return [Line(minX: minX, maxX: maxX, y: y, role: role)]
        }
        switch role {
        case "AXToolbar":
            return line(rect.maxY)
        case "AXSplitter":
            // Horizontal separator; vertical ones (sidebar line) can't be a floor.
            return rect.width > rect.height * 4 ? line(rect.midY) : []
        case "AXWebArea":
            return rect.height >= 120 ? line(rect.minY) : []
        case "AXScrollArea", "AXSplitGroup", "AXTabGroup":
            // Only content areas covering a significant part of the window; small boxes would float in the air.
            return rect.width >= window.width * 0.35 && rect.height >= 140 ? line(rect.minY) : []
        default:
            return []
        }
    }

    private static func merge(_ lines: [Line]) -> [Line] {
        var result: [Line] = []
        for line in lines.sorted(by: { ($0.y, $0.minX) < ($1.y, $1.minX) }) {
            // Two lines a few points apart are the same edge (e.g. Chrome's nested toolbars): keep the lower one.
            if let index = result.firstIndex(where: { abs($0.y - line.y) < 10 && $0.minX <= line.maxX + 8 && line.minX <= $0.maxX + 8 }) {
                let old = result[index]
                result[index] = Line(minX: min(old.minX, line.minX), maxX: max(old.maxX, line.maxX), y: min(old.y, line.y), role: old.role)
            } else {
                result.append(line)
            }
        }
        return result
    }

    // MARK: - Accessibility helpers

    private static func element(_ node: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(node, attribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    /// Several values at once: each separate value would be a cross-process call.
    private static func attributes(_ node: AXUIElement, _ names: [String]) -> [AnyObject?] {
        var values: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(node, names as CFArray, [], &values) == .success,
              let array = values as? [AnyObject], array.count == names.count else {
            return Array(repeating: nil, count: names.count)
        }
        // Unreadable values come back as an AXValue error object.
        return array.map { value in
            if CFGetTypeID(value) == AXValueGetTypeID(), AXValueGetType(value as! AXValue) == .axError { return nil }
            return value
        }
    }

    private static func frame(of node: AXUIElement) -> CGRect? {
        let values = attributes(node, [kAXPositionAttribute, kAXSizeAttribute])
        return rect(position: values[0], size: values[1])
    }

    private static func rect(position: AnyObject?, size: AnyObject?) -> CGRect? {
        guard let position, let size,
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero, extent = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &point),
              AXValueGetValue(size as! AXValue, .cgSize, &extent), extent.width > 0, extent.height > 0 else { return nil }
        return CGRect(origin: point, size: extent)
    }

    // MARK: - Debugging

    /// `--dump-pet-ledges <file>`: the lines found in all apps that have windows.
    /// `tree`: also writes the first levels of the window of the app with this name.
    static func dump(tree: String? = nil) -> String {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        var out = "trusted: \(AXIsProcessTrusted())\n"
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            if let tree, app.localizedName?.localizedCaseInsensitiveContains(tree) == true,
               let window = element(AXUIElementCreateApplication(app.processIdentifier), kAXFocusedWindowAttribute) {
                out += "--- \(app.localizedName ?? "?") tree\n"
                outline(window, depth: 0, into: &out)
            }
            let start = Date.now
            guard let result = scan(pid: app.processIdentifier, primaryHeight: primaryHeight) else {
                out += "\(app.localizedName ?? "?"): no window\n"
                continue
            }
            let ms = Int(Date.now.timeIntervalSince(start) * 1000)
            out += "\(app.localizedName ?? "?") (\(ms) ms) window \(result.window):\n"
            for line in result.lines {
                out += "   \(line.role) y=\(Int(line.y)) x=\(Int(line.minX))…\(Int(line.maxX)) (from window top \(Int(result.window.maxY - line.y)))\n"
            }
        }
        return out
    }

    private static func outline(_ node: AXUIElement, depth: Int, into out: inout String) {
        let values = attributes(node, [kAXRoleAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXChildrenAttribute])
        let role = values[0] as? String ?? "?"
        let rect = rect(position: values[1], size: values[2]).map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))x\(Int($0.height))" } ?? "-"
        out += String(repeating: "  ", count: depth) + "\(role) \(rect)\n"
        guard depth < 6, let children = values[3] as? [AXUIElement] else { return }
        for child in children.prefix(25) { outline(child, depth: depth + 1, into: &out) }
    }
}
