import Foundation
import OSLog

/// Adds / removes the "PermissionRequest" hook in the agents' settings files. Other settings in the file
/// and other apps' hooks are left untouched; a backup is made before the first change.
nonisolated enum AgentHookInstaller {
        /// How long the agent waits for the hook (s); the notch waits less than this.
    static let hookTimeout: TimeInterval = 150
    private static let marker = "\(AppIdentity.name)/agent-approval.sh"
        /// Marker of hooks installed before the rename.
    private static let legacyMarker = "DynamicIsland/agent-approval.sh"
    private static let logger = Logger(subsystem: AppIdentity.subsystem, category: "approvals")

    static func settingsURL(_ agent: CodingAgent) -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return switch agent {
        case .claude: home.appendingPathComponent(".claude/settings.json")
        case .codex: home.appendingPathComponent(".codex/hooks.json")
        }
    }

        /// Whether the agent is installed on this Mac (whether its settings folder exists).
    static func isAgentPresent(_ agent: CodingAgent) -> Bool {
        FileManager.default.fileExists(atPath: settingsURL(agent).deletingLastPathComponent().path)
    }

    static func isInstalled(_ agent: CodingAgent) -> Bool {
        guard let root = read(agent) else { return false }
        return entries(in: root, event: "PermissionRequest").contains { isOurs($0) }
    }

    @discardableResult
    static func install(_ agent: CodingAgent) -> Bool {
        var root = read(agent) ?? [:]
        var hooks = root["hooks"] as? [String: Any] ?? [:]
        for (event, wait) in events {
            guard !entries(in: root, event: event).contains(where: isOurs) else { continue }
            var list = hooks[event] as? [[String: Any]] ?? []
                        // A permission question waits for an answer; the others are only a "question answered elsewhere" notice.
            let argument = wait ? agent.rawValue : "\(agent.rawValue)-event"
            let command = "\"\(AgentApprovals.scriptURL.path)\" \(argument)"
            var entry: [String: Any] = ["hooks": [["type": "command", "command": command,
                                                   "timeout": wait ? Int(hookTimeout) : 5]]]
            if event != "Stop" && event != "UserPromptSubmit" { entry["matcher"] = "*" }
            list.append(entry)
            hooks[event] = list
        }
        root["hooks"] = hooks
        return write(root, agent: agent)
    }

        /// Brings the timeout of previously installed hooks up to the current value (questions wait longer).
    static func updateTimeouts() {
        for agent in CodingAgent.allCases {
            guard var root = read(agent), var hooks = root["hooks"] as? [String: Any],
                  var list = hooks["PermissionRequest"] as? [[String: Any]] else { continue }
            var changed = false
            for index in list.indices {
                var entries = list[index]["hooks"] as? [[String: Any]] ?? []
                for hook in entries.indices where isOurs(entries[hook]) && (entries[hook]["timeout"] as? Int) != Int(hookTimeout) {
                    entries[hook]["timeout"] = Int(hookTimeout)
                    changed = true
                }
                list[index]["hooks"] = entries
            }
            guard changed else { continue }
            hooks["PermissionRequest"] = list
            root["hooks"] = hooks
            _ = write(root, agent: agent)
        }
    }

    @discardableResult
    static func uninstall(_ agent: CodingAgent) -> Bool {
        guard var root = read(agent), var hooks = root["hooks"] as? [String: Any] else { return true }
        for (event, _) in events {
            guard var list = hooks[event] as? [[String: Any]] else { continue }
            for index in list.indices {
                list[index]["hooks"] = (list[index]["hooks"] as? [[String: Any]] ?? []).filter { !isOurs($0) }
            }
            list.removeAll { ($0["hooks"] as? [[String: Any]])?.isEmpty ?? true }
            if list.isEmpty { hooks.removeValue(forKey: event) } else { hooks[event] = list }
        }
        if hooks.isEmpty { root.removeValue(forKey: "hooks") } else { root["hooks"] = hooks }
        return write(root, agent: agent)
    }

        /// Replaces hooks installed before the rename (DynamicIsland) with the new ones.
        /// If there is no old hook, the file is left untouched.
    static func migrateLegacy() {
        for agent in CodingAgent.allCases {
            guard var root = read(agent), var hooks = root["hooks"] as? [String: Any] else { continue }
            var found = false
            for (event, _) in events {
                guard var list = hooks[event] as? [[String: Any]] else { continue }
                var changed = false
                for index in list.indices {
                    let entries = list[index]["hooks"] as? [[String: Any]] ?? []
                    let kept = entries.filter { !isLegacy($0) }
                    guard kept.count != entries.count else { continue }
                    list[index]["hooks"] = kept
                    changed = true
                }
                guard changed else { continue }
                found = true
                list.removeAll { ($0["hooks"] as? [[String: Any]])?.isEmpty ?? true }
                if list.isEmpty { hooks.removeValue(forKey: event) } else { hooks[event] = list }
            }
            guard found else { continue }
            if hooks.isEmpty { root.removeValue(forKey: "hooks") } else { root["hooks"] = hooks }
            guard write(root, agent: agent) else { continue }
            install(agent)
            logger.notice("legacy hooks replaced: \(agent.rawValue, privacy: .public)")
        }
    }

        /// Event, and whether it waits for an answer.
    private static let events: [(String, Bool)] = [("PermissionRequest", true), ("PostToolUse", false),
                                                   ("UserPromptSubmit", false), ("Stop", false)]

    private static func entries(in root: [String: Any], event: String) -> [[String: Any]] {
        let list = (root["hooks"] as? [String: Any])?[event] as? [[String: Any]] ?? []
        return list.flatMap { $0["hooks"] as? [[String: Any]] ?? [] }
    }

    private static func isOurs(_ hook: [String: Any]) -> Bool {
        (hook["command"] as? String)?.contains(marker) == true
    }

    private static func isLegacy(_ hook: [String: Any]) -> Bool {
        (hook["command"] as? String)?.contains(legacyMarker) == true
    }

    private static func read(_ agent: CodingAgent) -> [String: Any]? {
        guard let data = try? Data(contentsOf: settingsURL(agent)) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    private static func write(_ root: [String: Any], agent: CodingAgent) -> Bool {
        let url = settingsURL(agent)
        let files = FileManager.default
                // Do not overwrite a file that cannot be read (corrupt).
        if files.fileExists(atPath: url.path), read(agent) == nil { return false }
        let backup = url.appendingPathExtension("benek-backup")
        if files.fileExists(atPath: url.path), !files.fileExists(atPath: backup.path) {
            try? files.copyItem(at: url, to: backup)
        }
        do {
            try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONSerialization.data(withJSONObject: root,
                                                  options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            try data.write(to: url, options: .atomic)
            logger.notice("hook file updated: \(agent.rawValue, privacy: .public)")
            return true
        } catch {
            logger.error("hook write failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }
}
