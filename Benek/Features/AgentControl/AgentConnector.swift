import Foundation

/// Registers / removes Benek as an MCP server for Claude Code, Codex, OpenCode and Antigravity.
/// Claude Code and Codex connect through their own `mcp add` commands; OpenCode and Antigravity by writing to their settings file.
enum AgentConnector {
    enum Tool: String, CaseIterable, Identifiable {
        case claude, codex, opencode, antigravity
        var id: String { rawValue }

        var name: String {
            switch self {
            case .claude: "Claude Code"
            case .codex: "Codex"
            case .opencode: "OpenCode"
            case .antigravity: "Antigravity"
            }
        }

        var provider: AIProvider? {
            switch self {
            case .claude: .claude
            case .codex: .codex
            case .opencode: nil
            case .antigravity: .antigravity
            }
        }
    }

    static let serverName = AgentControlMCP.serverName
    private static var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    /// Binary to launch as the MCP server (the copy in the Applications folder).
    static var executable: String { Bundle.main.executablePath ?? "/Applications/\(AppIdentity.name).app/Contents/MacOS/\(AppIdentity.name)" }

    static func isPresent(_ tool: Tool) -> Bool {
        switch tool {
        case .claude: PetCreator.Agent.claude.executable != nil
        case .codex: PetCreator.Agent.codex.executable != nil
        case .opencode: AgentHookInstaller.isAgentPresent(.opencode)
        case .antigravity: FileManager.default.fileExists(atPath: "/Applications/Antigravity.app")
            || FileManager.default.fileExists(atPath: antigravityConfigs[0].deletingLastPathComponent().path)
        }
    }

    static func isConnected(_ tool: Tool) -> Bool { isConnected(tool, as: serverName) }

    /// Renews connections registered under the pre-rename name ("dynamic-island") with the new name.
    /// Does nothing if there is no old registration.
    static func migrateLegacy() async {
        let legacy = AgentControlMCP.legacyServerName
        for tool in Tool.allCases where isConnected(tool, as: legacy) {
            switch tool {
            case .claude:
                guard let claude = PetCreator.Agent.claude.executable else { continue }
                _ = await run(claude, ["mcp", "remove", "--scope", "user", legacy])
            case .codex:
                guard let codex = PetCreator.Agent.codex.executable else { continue }
                _ = await run(codex, ["mcp", "remove", legacy])
            case .antigravity:
                removeAntigravityServer(named: legacy)
            case .opencode:
                continue
            }
            _ = await set(tool, connected: true)
        }
    }

    private static func removeAntigravityServer(named name: String) {
        for url in antigravityConfigs {
            guard let data = try? Data(contentsOf: url),
                  var json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  var servers = json["mcpServers"] as? [String: Any], servers[name] != nil else { continue }
            servers[name] = nil
            json["mcpServers"] = servers
            if let data = try? JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    private static func isConnected(_ tool: Tool, as serverName: String) -> Bool {
        switch tool {
        case .claude:
            guard let data = try? Data(contentsOf: home.appendingPathComponent(".claude.json")),
                  let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let servers = json["mcpServers"] as? [String: Any] else { return false }
            return servers[serverName] != nil
        case .codex:
            let text = (try? String(contentsOf: home.appendingPathComponent(".codex/config.toml"), encoding: .utf8)) ?? ""
            return text.contains("[mcp_servers.\(serverName)]") || text.contains("[mcp_servers.\"\(serverName)\"]")
        case .opencode:
            guard let json = readOpenCode(), let mcp = json["mcp"] as? [String: Any] else { return false }
            return (mcp["servers"] as? [String: Any])?[serverName] != nil || mcp[serverName] != nil
        case .antigravity:
            return antigravityConfigs.contains { url in
                guard let data = try? Data(contentsOf: url),
                      let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                      let servers = json["mcpServers"] as? [String: Any] else { return false }
                return servers[serverName] != nil
            }
        }
    }

    /// Connects or removes; on failure, a short reason to show the user.
    static func set(_ tool: Tool, connected: Bool) async -> String? {
        switch tool {
        case .claude:
            guard let claude = PetCreator.Agent.claude.executable else { return String(localized: "Not found on this Mac") }
            if connected {
                _ = await run(claude, ["mcp", "remove", "--scope", "user", serverName])
                return await run(claude, ["mcp", "add", "--scope", "user", serverName, "--", executable, "--mcp"])
            }
            return await run(claude, ["mcp", "remove", "--scope", "user", serverName])
        case .codex:
            guard let codex = PetCreator.Agent.codex.executable else { return String(localized: "Not found on this Mac") }
            if connected {
                _ = await run(codex, ["mcp", "remove", serverName])
                return await run(codex, ["mcp", "add", serverName, "--", executable, "--mcp"])
            }
            return await run(codex, ["mcp", "remove", serverName])
        case .opencode:
            return writeOpenCode(connected: connected)
        case .antigravity:
            return writeAntigravity(connected: connected)
        }
    }

    // MARK: - OpenCode

    /// OpenCode's own settings file: opencode.jsonc if the user has one, otherwise opencode.json.
    static var openCodeConfig: URL {
        let folder = home.appendingPathComponent(".config/opencode")
        let jsonc = folder.appendingPathComponent("opencode.jsonc")
        return FileManager.default.fileExists(atPath: jsonc.path) ? jsonc : folder.appendingPathComponent("opencode.json")
    }

    private static func readOpenCode() -> [String: Any]? {
        guard let data = try? Data(contentsOf: openCodeConfig) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data, options: [.json5Allowed])) as? [String: Any]
    }

    /// OpenCode 2 keeps MCP servers under mcp.servers (what its own `opencode mcp add` writes); an entry under the old
    /// place (directly under mcp) is removed too. Comments in a .jsonc file are not kept, so a backup is made first.
    private static func writeOpenCode(connected: Bool) -> String? {
        let fileManager = FileManager.default
        let url = openCodeConfig
        var json: [String: Any] = ["$schema": "https://opencode.ai/config.json"]
        if fileManager.fileExists(atPath: url.path) {
            guard let data = try? Data(contentsOf: url) else { return String(localized: "Couldn’t read the settings file; nothing was changed") }
            if !data.isEmpty {
                guard let parsed = (try? JSONSerialization.jsonObject(with: data, options: [.json5Allowed])) as? [String: Any] else {
                    return String(localized: "Couldn’t read the settings file; nothing was changed")
                }
                json = parsed
            }
            try? fileManager.removeItem(at: url.appendingPathExtension("benek.backup"))
            try? fileManager.copyItem(at: url, to: url.appendingPathExtension("benek.backup"))
        } else if !connected {
            return nil
        }
        var mcp = json["mcp"] as? [String: Any] ?? [:]
        var servers = mcp["servers"] as? [String: Any] ?? [:]
        mcp[serverName] = nil
        // A long timeout, since ask_user waits for the user's answer.
        servers[serverName] = connected ? ["type": "local", "command": [executable, "--mcp"], "timeout": 150_000] : nil
        mcp["servers"] = servers.isEmpty ? nil : servers
        json["mcp"] = mcp.isEmpty ? nil : mcp
        do {
            try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            try data.write(to: url, options: .atomic)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Files Antigravity reads: the app's own and (if present) the shared one.
    static var antigravityConfigs: [URL] {
        [home.appendingPathComponent(".gemini/antigravity/mcp_config.json"),
         home.appendingPathComponent(".gemini/config/mcp_config.json")]
    }

    private static func writeAntigravity(connected: Bool) -> String? {
        let fileManager = FileManager.default
        var touched = false
        for (index, url) in antigravityConfigs.enumerated() {
            let exists = fileManager.fileExists(atPath: url.path)
            // The shared file is only updated if it already exists; the app's own is created if needed.
            guard exists || (index == 0 && connected) else { continue }
            var json: [String: Any] = [:]
            if exists {
                guard let data = try? Data(contentsOf: url) else { return String(localized: "Couldn’t read the settings file; nothing was changed") }
                if !data.isEmpty {
                    guard let parsed = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                        return String(localized: "Couldn’t read the settings file; nothing was changed")
                    }
                    json = parsed
                }
                try? fileManager.removeItem(at: url.appendingPathExtension("benek.backup"))
                try? fileManager.copyItem(at: url, to: url.appendingPathExtension("benek.backup"))
            }
            var servers = json["mcpServers"] as? [String: Any] ?? [:]
            servers[serverName] = connected ? ["command": executable, "args": ["--mcp"]] : nil
            json["mcpServers"] = servers
            do {
                try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                let data = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
                try data.write(to: url, options: .atomic)
                touched = true
            } catch {
                return error.localizedDescription
            }
        }
        return touched || !connected ? nil : String(localized: "Not found on this Mac")
    }

    /// Runs the command; on failure, the last line of its output.
    private static func run(_ executable: URL, _ arguments: [String]) async -> String? {
        await Task.detached {
            let process = Process()
            process.executableURL = executable
            process.arguments = arguments
            process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
            var environment = ProcessInfo.processInfo.environment
            environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:\(FileManager.default.homeDirectoryForCurrentUser.path)/.local/bin:"
                + (environment["PATH"] ?? "/usr/bin:/bin")
            process.environment = environment
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            process.standardInput = FileHandle.nullDevice
            do { try process.run() } catch { return error.localizedDescription }
            let output = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus != 0 else { return nil }
            let text = String(decoding: output, as: UTF8.self)
            return text.split(whereSeparator: \.isNewline).last.map(String.init) ?? "exit \(process.terminationStatus)"
        }.value
    }
}
