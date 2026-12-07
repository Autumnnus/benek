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
        case .opencode: home.appendingPathComponent(".config/opencode/plugins/benek.js")
        }
    }

        /// Whether the agent is installed on this Mac (whether its settings folder exists).
    static func isAgentPresent(_ agent: CodingAgent) -> Bool {
        if agent == .opencode {
            let config = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/opencode")
            return FileManager.default.fileExists(atPath: config.path)
                || FileManager.default.fileExists(atPath: "/Applications/OpenCode.app")
        }
        return FileManager.default.fileExists(atPath: settingsURL(agent).deletingLastPathComponent().path)
    }

    static func isInstalled(_ agent: CodingAgent) -> Bool {
        if agent == .opencode {
            guard let text = try? String(contentsOf: settingsURL(agent), encoding: .utf8) else { return false }
            return text.contains(openCodeMarker)
        }
        guard let root = read(agent) else { return false }
        return entries(in: root, event: "PermissionRequest").contains { isOurs($0) }
    }

    @discardableResult
    static func install(_ agent: CodingAgent) -> Bool {
        if agent == .opencode { return installOpenCodePlugin() }
        var root = read(agent) ?? [:]
        var hooks = root["hooks"] as? [String: Any] ?? [:]
        for (event, wait) in events(for: agent) {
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

        /// Adds events that newer versions listen to (e.g. SubagentStop) to hooks installed by an older version,
        /// and replaces an OpenCode plugin written by an older version.
    static func addMissingEvents() {
        if isInstalled(.opencode),
           (try? String(contentsOf: settingsURL(.opencode), encoding: .utf8)) != openCodePlugin {
            installOpenCodePlugin()
        }
        for agent in CodingAgent.allCases where agent != .opencode && isInstalled(agent) {
            guard let root = read(agent) else { continue }
            let missing = events(for: agent).contains { event, _ in !entries(in: root, event: event).contains(where: isOurs) }
            if missing, install(agent) { logger.notice("hook events added: \(agent.rawValue, privacy: .public)") }
        }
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
        if agent == .opencode {
            let url = settingsURL(agent)
            guard isInstalled(agent) else { return true }
            do {
                try FileManager.default.removeItem(at: url)
                logger.notice("opencode plugin removed")
                return true
            } catch {
                logger.error("opencode plugin remove failed: \(error.localizedDescription, privacy: .public)")
                return false
            }
        }
        guard var root = read(agent), var hooks = root["hooks"] as? [String: Any] else { return true }
        for (event, _) in allEvents {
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
            for (event, _) in allEvents {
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
    private static let commonEvents: [(String, Bool)] = [("PermissionRequest", true), ("PostToolUse", false),
                                                         ("UserPromptSubmit", false), ("Stop", false)]
        /// Every event any agent may have, for removal.
    private static let allEvents = commonEvents + [("SubagentStop", false)]

        /// Claude Code also reports when a subagent finishes, so a background agent does not end the job early.
        /// Codex has no such event; an unknown event name could make its hooks file invalid.
    private static func events(for agent: CodingAgent) -> [(String, Bool)] {
        agent == .claude ? allEvents : commonEvents
    }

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

        // MARK: - OpenCode

        /// OpenCode has no hook settings; it loads plugins from its plugins folder. Benek writes one small file there.
    private static let openCodeMarker = "// Benek: shows OpenCode permission questions"

    static var openCodePlugin: String? {
        guard let url = Bundle.main.url(forResource: "benek-opencode", withExtension: "js") else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    @discardableResult
    private static func installOpenCodePlugin() -> Bool {
        let url = settingsURL(.opencode)
        let files = FileManager.default
        guard let plugin = openCodePlugin else {
            logger.error("opencode plugin missing from the app bundle")
            return false
        }
                // Never replace someone else's file that happens to have the same name.
        if files.fileExists(atPath: url.path), !isInstalled(.opencode) { return false }
        do {
            try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try plugin.write(to: url, atomically: true, encoding: .utf8)
            logger.notice("opencode plugin written")
            return true
        } catch {
            logger.error("opencode plugin write failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    private static func read(_ agent: CodingAgent) -> [String: Any]? {
        guard agent != .opencode else { return nil }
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
