import AppKit
import Observation

/// Reads the active Focus mode (Do Not Disturb, Sleep, Work…). macOS exposes this only to apps
/// with Full Disk Access; without the permission it silently disables itself.
@Observable
final class FocusMonitor {
    static let shared = FocusMonitor()

    struct Focus: Equatable {
        let name: String
        let symbol: String
        var isGaming = false
    }

    private(set) var active: Focus?
    private(set) var hasAccess = false

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastModified: Date?
    @ObservationIgnored private var initialized = false
    /// Without Full Disk Access the file is rejected on every poll; in that case it is tried rarely.
    @ObservationIgnored private var retryAfter = Date.distantPast
    static let deniedRetryInterval: TimeInterval = 20
    private let directory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/DoNotDisturb/DB", isDirectory: true)

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        poll()
    }

    func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    private func poll() {
        guard hasAccess || Date.now >= retryAfter else { return }
        let assertions = directory.appendingPathComponent("Assertions.json")
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: assertions.path),
              let data = try? Data(contentsOf: assertions) else {
            if hasAccess { hasAccess = false }
            retryAfter = .now + Self.deniedRetryInterval
            return
        }
        if !hasAccess { hasAccess = true }
        let modified = attributes[.modificationDate] as? Date
        guard modified != lastModified else { return }
        lastModified = modified

        let focus = activeModeIdentifier(in: data).map { identifier in
            var focus = resolve(identifier)
            focus.isGaming = identifier.contains("gaming")
            return focus
        }
        let changed = focus != active
        active = focus
        defer { initialized = true }
        guard changed, initialized, AppSettings.shared.focusActivity else { return }
        if let focus {
            LiveActivityCenter.shared.show(.focus(name: focus.name, symbol: focus.symbol, on: true), for: 2.6)
        } else {
            LiveActivityCenter.shared.show(.focus(name: String(localized: "Focus"), symbol: "moon.fill", on: false), for: 2)
        }
    }

    private func activeModeIdentifier(in data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entries = json["data"] as? [[String: Any]] else { return nil }
        for entry in entries {
            for record in entry["storeAssertionRecords"] as? [[String: Any]] ?? [] {
                if let details = record["assertionDetails"] as? [String: Any],
                   let identifier = details["assertionDetailsModeIdentifier"] as? String {
                    return identifier
                }
            }
        }
        return nil
    }

    private func resolve(_ identifier: String) -> Focus {
        let configurations = directory.appendingPathComponent("ModeConfigurations.json")
        if let data = try? Data(contentsOf: configurations),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let entries = json["data"] as? [[String: Any]] {
            for entry in entries {
                let modes = entry["modeConfigurations"] as? [String: Any] ?? [:]
                if let config = modes[identifier] as? [String: Any], let mode = config["mode"] as? [String: Any] {
                    let name = mode["name"] as? String ?? String(localized: "Focus")
                    let symbol = mode["symbolImageName"] as? String ?? "moon.fill"
                    return Focus(name: Self.localized(name), symbol: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil ? symbol : "moon.fill")
                }
            }
        }
        if identifier.contains("sleep") { return Focus(name: String(localized: "focus.sleep", defaultValue: "Sleep"), symbol: "bed.double.fill") }
        if identifier.contains("work") { return Focus(name: String(localized: "focus.work", defaultValue: "Work"), symbol: "briefcase.fill") }
        if identifier.contains("personal") { return Focus(name: String(localized: "focus.personal", defaultValue: "Personal"), symbol: "person.fill") }
        return Focus(name: String(localized: "Do Not Disturb"), symbol: "moon.fill")
    }

    private static func localized(_ name: String) -> String {
        switch name {
        case "Do Not Disturb": String(localized: "Do Not Disturb")
        case "Sleep": String(localized: "focus.sleep", defaultValue: "Sleep")
        case "Work": String(localized: "focus.work", defaultValue: "Work")
        case "Personal": String(localized: "focus.personal", defaultValue: "Personal")
        case "Driving": String(localized: "focus.driving", defaultValue: "Driving")
        case "Fitness": String(localized: "focus.fitness", defaultValue: "Fitness")
        case "Reading": String(localized: "focus.reading", defaultValue: "Reading")
        case "Mindfulness": String(localized: "focus.mindfulness", defaultValue: "Mindfulness")
        case "Gaming": String(localized: "focus.gaming", defaultValue: "Gaming")
        default: name
        }
    }
}
