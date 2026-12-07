import Foundation
import OSLog

/// The app used to run under the name "DynamicIsland" with the `com.kadir.DynamicIsland` identifier. On first launch it moves
/// the settings and data left over from that version to their new locations. Does nothing on a fresh install.
///
/// It must run before any other code reads settings or data; that is why it is called from `main`.
/// macOS permissions (Accessibility, Calendar…) are tied to the identifier and cannot be moved: the user is asked again.
nonisolated enum LegacyMigration {
    static let oldBundleID = "com.kadir.DynamicIsland"
    static let oldName = "DynamicIsland"
    private static let doneKey = "legacyDynamicIslandMigrated"
    private static let logger = Logger(subsystem: AppIdentity.subsystem, category: "migration")

    static func runIfNeeded() {
        // No migration in helper modes (--mcp, --render-previews…); the main app does it.
        guard !CommandLine.arguments.dropFirst().contains(where: { $0.hasPrefix("--") }),
              Bundle.main.bundleIdentifier == AppIdentity.bundleID else { return }
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: doneKey) else { return }
        let library = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library", isDirectory: true)
        let copied = copyDefaults(from: defaults.persistentDomain(forName: oldBundleID) ?? [:], into: defaults)
        var moved = 0
        moved += merge(library.appendingPathComponent("Application Support/\(oldName)"), into: AppIdentity.supportDirectory)
        moved += merge(library.appendingPathComponent("Logs/\(oldName)"), into: AppIdentity.logsDirectory)
        moved += merge(library.appendingPathComponent("Caches/\(oldBundleID)"), into: AppIdentity.cachesDirectory)
        defaults.set(true, forKey: doneKey)
        if copied > 0 || moved > 0 {
            logger.notice("migrated from \(oldName, privacy: .public): \(copied) settings, \(moved) items")
        }
    }

    /// Copies the old settings; does not touch ones already set in the new version. Returns the number of settings copied.
    @discardableResult
    static func copyDefaults(from old: [String: Any], into defaults: UserDefaults) -> Int {
        let current = defaults.persistentDomain(forName: AppIdentity.bundleID) ?? [:]
        var copied = 0
        for (key, value) in old where current[key] == nil {
            defaults.set(value, forKey: key)
            copied += 1
        }
        return copied
    }

    /// Moves the contents of the `old` folder into the `new` folder. If `new` does not exist the folder is moved as is; if it does, only
    /// items not already there are moved (nothing the new version wrote is overwritten). Returns the number of items moved.
    @discardableResult
    static func merge(_ old: URL, into new: URL) -> Int {
        let files = FileManager.default
        var isDirectory: ObjCBool = false
        guard files.fileExists(atPath: old.path, isDirectory: &isDirectory), isDirectory.boolValue else { return 0 }
        // If the old folder is a link to the new folder (or both are the same place) there is nothing to move.
        guard old.resolvingSymlinksInPath().path != new.resolvingSymlinksInPath().path else { return 0 }
        if !files.fileExists(atPath: new.path) {
            do {
                try files.createDirectory(at: new.deletingLastPathComponent(), withIntermediateDirectories: true)
                try files.moveItem(at: old, to: new)
                return 1
            } catch {
                logger.error("move failed: \(error.localizedDescription, privacy: .public)")
                return 0
            }
        }
        var moved = 0
        for name in (try? files.contentsOfDirectory(atPath: old.path)) ?? [] {
            let target = new.appendingPathComponent(name)
            guard !files.fileExists(atPath: target.path) else { continue }
            if (try? files.moveItem(at: old.appendingPathComponent(name), to: target)) != nil { moved += 1 }
        }
        // If it is empty, remove the old folder; if anything is left in it, leave it alone.
        if ((try? files.contentsOfDirectory(atPath: old.path)) ?? []).filter({ $0 != ".DS_Store" }).isEmpty {
            try? files.removeItem(at: old)
        }
        return moved
    }
}
