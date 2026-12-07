import Foundation

/// The app's identity: bundle ID, log name and data folders. Everything identity-related is read from here;
/// it is not written by hand in other files.
nonisolated enum AppIdentity {
    /// File, folder and process name.
    static let name = "Benek"
    /// Must match PRODUCT_BUNDLE_IDENTIFIER in `project.yml`.
    static let bundleID = "io.github.autumnnus.benek"
    /// Log (OSLog) subsystem.
    static let subsystem = bundleID

    private static var library: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library", isDirectory: true)
    }

    /// `~/Library/Application Support/Benek`
    static var supportDirectory: URL {
        library.appendingPathComponent("Application Support/\(name)", isDirectory: true)
    }

    /// `~/Library/Logs/Benek`
    static var logsDirectory: URL {
        library.appendingPathComponent("Logs/\(name)", isDirectory: true)
    }

    /// `~/Library/Caches/<bundle ID>`
    static var cachesDirectory: URL {
        library.appendingPathComponent("Caches/\(bundleID)", isDirectory: true)
    }
}
