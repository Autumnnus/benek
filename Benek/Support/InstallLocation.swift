import AppKit

/// If the app is opened from outside the Applications folder, suggests moving it. Permissions and "Launch at login" only
/// work reliably at a fixed location; in a copy run from Downloads or a disk image both break.
enum InstallLocation {
    enum Place: Equatable { case applications, developerBuild, elsewhere }

    nonisolated static func place(of path: String, home: String = NSHomeDirectory()) -> Place {
        if path.hasPrefix("/Applications/") || path.hasPrefix(home + "/Applications/") { return .applications }
        if path.contains("/Build/Products/") || path.contains("/DerivedData/") { return .developerBuild }
        return .elsewhere
    }

    private static let dismissedKey = "installLocationDismissed"

    static func checkAtLaunch() {
        let bundle = Bundle.main.bundleURL
                // If opened with debug flags (preview, experiments), do not ask.
        guard place(of: bundle.path) == .elsewhere,
              !UserDefaults.standard.bool(forKey: dismissedKey),
              !CommandLine.arguments.dropFirst().contains(where: { $0.hasPrefix("--") }) else { return }

        let destination = URL(fileURLWithPath: "/Applications").appendingPathComponent(bundle.lastPathComponent)
        let replacing = FileManager.default.fileExists(atPath: destination.path)
        let alert = NSAlert()
        alert.messageText = String(localized: "Move Benek to the Applications folder?")
        alert.informativeText = replacing
            ? String(localized: "Benek is running from outside the Applications folder. Permissions and Open at Login only work reliably from there. The copy that’s already in Applications will be moved to the Trash.")
            : String(localized: "Benek is running from outside the Applications folder. Permissions and Open at Login only work reliably from there.")
        alert.addButton(withTitle: String(localized: "Move to Applications"))
        alert.addButton(withTitle: String(localized: "Not Now"))
        alert.showsSuppressionButton = true
        NSApp.activate()
        let response = alert.runModal()
        if alert.suppressionButton?.state == .on { UserDefaults.standard.set(true, forKey: dismissedKey) }
        guard response == .alertFirstButtonReturn else { return }

        do {
            if replacing { try FileManager.default.trashItem(at: destination, resultingItemURL: nil) }
            try FileManager.default.copyItem(at: bundle, to: destination)
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.createsNewApplicationInstance = true
            NSWorkspace.shared.openApplication(at: destination, configuration: configuration) { _, _ in
                DispatchQueue.main.async { NSApp.terminate(nil) }
            }
        } catch {
            let failure = NSAlert()
            failure.alertStyle = .warning
            failure.messageText = String(localized: "Couldn’t move Benek")
            failure.informativeText = String(localized: "Drag Benek into the Applications folder yourself, then open it from there.")
            failure.addButton(withTitle: String(localized: "OK"))
            failure.runModal()
        }
    }
}
