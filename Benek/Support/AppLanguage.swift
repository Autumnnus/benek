import AppKit

/// Benek's own display language. It is stored the way macOS stores a per-app language (AppleLanguages in Benek's own
/// preferences), so it matches System Settings › General › Language & Region › Applications. It applies after a restart.
enum AppLanguage {
    /// Languages Benek is translated into, each named in its own language (these names are never translated).
    static let supported: [(code: String, name: String)] = [
        ("en", "English"), ("tr", "Türkçe"), ("de", "Deutsch"), ("fr", "Français"),
        ("es", "Español"), ("ja", "日本語"), ("zh-Hans", "简体中文"),
    ]

    private static let key = "AppleLanguages"

    /// The chosen language code, or "" to follow the system. Only Benek's own preferences count, not the global list.
    static var chosen: String {
        get {
            guard let domain = Bundle.main.bundleIdentifier,
                  let list = UserDefaults.standard.persistentDomain(forName: domain)?[key] as? [String],
                  let first = list.first else { return "" }
            // Match a stored "tr-TR" or "zh-Hans-CN" to the supported entry.
            return supported.map(\.code).first { first == $0 || first.hasPrefix($0 + "-") } ?? first
        }
        set {
            if newValue.isEmpty {
                UserDefaults.standard.removeObject(forKey: key)
            } else {
                UserDefaults.standard.set([newValue], forKey: key)
            }
        }
    }

    /// The choice in effect for this run; a different `chosen` needs a restart.
    static let atLaunch = chosen

    static var needsRestart: Bool { chosen != atLaunch }

    /// Quits and opens Benek again once this process is gone.
    static func relaunch() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "while kill -0 \"$0\" 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$1\"",
                          String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath]
        do {
            try task.run()
        } catch {
            NSLog("Benek: could not schedule relaunch: \(error.localizedDescription)")
            return
        }
        NSApp.terminate(nil)
    }
}
