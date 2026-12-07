import Foundation

/// `Benek --mcp`: the MCP server launched by Claude Code, Codex and Antigravity (stdio, one JSON-RPC message per line).
/// It changes nothing itself; it forwards tool calls to the running app over `control.sock`,
/// so settings apply instantly and show in the notch. If the app is closed, it is launched in the background.
nonisolated enum AgentControlMCP {
    static let serverName = "benek"
    /// Registration name before the rename; old connections are found and renewed with it.
    static let legacyServerName = "dynamic-island"
    static let protocolVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

    static var socketURL: URL {
        AppIdentity.supportDirectory.appendingPathComponent("control.sock")
    }

    /// Called before the app starts: if `--mcp` was given, runs the stdio loop and exits.
    static func runIfRequested() {
        guard CommandLine.arguments.contains("--mcp") else { return }
        setvbuf(stdout, nil, _IOLBF, 0)
        var client = "AI agent"
        while let line = readLine(strippingNewline: true) {
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty,
                  let message = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] else { continue }
            let id = message["id"]
            let method = message["method"] as? String ?? ""
            let params = message["params"] as? [String: Any] ?? [:]
            guard let id else { continue } // notification: no reply
            switch method {
            case "initialize":
                if let info = params["clientInfo"] as? [String: Any], let name = info["name"] as? String { client = name }
                let requested = params["protocolVersion"] as? String ?? protocolVersions[1]
                send(id: id, result: [
                    "protocolVersion": protocolVersions.contains(requested) ? requested : protocolVersions[1],
                    "capabilities": ["tools": ["listChanged": false]],
                    "serverInfo": ["name": serverName, "title": "Benek", "version": version],
                    "instructions": instructions,
                ])
            case "ping":
                send(id: id, result: [:])
            case "tools/list":
                send(id: id, result: ["tools": AgentControlTools.definitions])
            case "tools/call":
                let name = params["name"] as? String ?? ""
                let arguments = params["arguments"] as? [String: Any] ?? [:]
                send(id: id, result: forward(tool: name, arguments: arguments, client: client))
            default:
                send(id: id, error: ["code": -32601, "message": "Method not found: \(method)"])
            }
        }
        exit(0)
    }

    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0" }

    static let instructions = """
        Benek is a macOS app that turns the area around the MacBook notch into a live, interactive island \
        (music, notifications, timers, calendar, clipboard, shelf, AI usage) and can show an animated pet on the desktop. \
        Use these tools to read and change its settings and to manage, create and install pets for the user. \
        Changes take effect immediately and the user sees a note in the notch with an Undo button. \
        Look up settings with get_settings before changing them; keys and allowed values come from there. \
        Making or changing a pet is a collaboration: read pet_format first, then ask the user about the look, art style, \
        reference pictures and special animations they want before drawing, and let them see the preview before installing.
        """

        // MARK: - Transport

    private static func forward(tool: String, arguments: [String: Any], client: String) -> [String: Any] {
        let request: [String: Any] = ["tool": tool, "arguments": arguments, "client": client]
        guard let body = try? JSONSerialization.data(withJSONObject: request) else { return failure("Couldn’t encode the request.") }
        var reply = exchange(body)
        if reply == nil {
            launchApp()
            let deadline = Date.now.addingTimeInterval(20)
            while reply == nil && Date.now < deadline {
                Thread.sleep(forTimeInterval: 0.5)
                reply = exchange(body)
            }
        }
        guard let reply, let json = (try? JSONSerialization.jsonObject(with: reply)) as? [String: Any] else {
            return failure("Benek isn’t running and couldn’t be opened. Ask the user to open the Benek app.")
        }
        return json
    }

    static func failure(_ text: String) -> [String: Any] {
        ["content": [["type": "text", "text": text]], "isError": true]
    }

    /// Launches the app's bundle in the background (if this binary is inside the bundle).
    private static func launchApp() {
        let executable = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        let bundle = executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        guard bundle.pathExtension == "app" else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-g", bundle.path]
        try? process.run()
        process.waitUntilExit()
    }

    /// One request, one reply: JSON + "\n". nil if it cannot connect.
    private static func exchange(_ body: Data) -> Data? {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let path = socketURL.path
        guard path.utf8.count < MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: path.utf8)
            raw[path.utf8.count] = 0
        }
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else { return nil }
                // Installing the bundle can take a few seconds.
        var timeout = timeval(tv_sec: 180, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var payload = body
        payload.append(0x0A)
        let written = payload.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
        guard written == payload.count else { return nil }
        var reply = Data()
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while true {
            let count = read(fd, &buffer, buffer.count)
            if count <= 0 { break }
            reply.append(contentsOf: buffer[0..<count])
            if reply.last == 0x0A { break }
        }
        return reply.isEmpty ? nil : reply
    }

        // MARK: - Output

    private static func send(id: Any, result: [String: Any]) {
        emit(["jsonrpc": "2.0", "id": id, "result": result])
    }

    private static func send(id: Any, error: [String: Any]) {
        emit(["jsonrpc": "2.0", "id": id, "error": error])
    }

    private static func emit(_ message: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: message, options: [.withoutEscapingSlashes]),
              let text = String(data: data, encoding: .utf8) else { return }
        print(text)
        fflush(stdout)
    }
}

/// Tool names, descriptions and input schemas (what the agent sees; in English).
nonisolated enum AgentControlTools {
    static var definitions: [[String: Any]] { [
        tool("get_settings",
             "List Benek’s settings with their current values, titles (in the user’s language), where they are in Settings, and allowed values. Pass a query to filter by words (for example “lyrics”, “battery”, “pet”).",
             properties: ["query": ["type": "string", "description": "Optional words to filter by."]], readOnly: true),
        tool("change_settings",
             "Change one or more settings at once. Use keys and allowed values from get_settings. All changes are applied together or none are if one is invalid. The user sees what changed in the notch and can undo it.",
             properties: ["changes": ["type": "object", "description": "Setting keys mapped to new values, for example {\"lyricsEnabled\": true, \"petSize\": 1.2}.",
                                      "additionalProperties": true]],
             required: ["changes"]),
        tool("list_pets",
             "List the desktop pets the user has (built-in and added), which one is selected, whether the pet is shown, and which animations each has.",
             readOnly: true),
        tool("select_pet",
             "Choose which pet walks on the desktop and show it. Use an id from list_pets.",
             properties: ["id": ["type": "string"]], required: ["id"]),
        tool("pet_format",
             "Read this first when the user wants a new pet or to change one: what to ask the user before drawing, what the pet does on the desktop, the picture format the app expects, and the list of animations with when each one plays.",
             readOnly: true),
        tool("preview_pet",
             "Build a pet from a folder of pictures exactly as install_pet would, without installing it. Returns what was found, warnings, and a preview image (one row per animation, the line is the ground). Use it to check and fix your pictures.",
             properties: ["folder": ["type": "string", "description": "Absolute path of the folder with the pictures."]],
             required: ["folder"], readOnly: true),
        tool("install_pet",
             "Install a pet from a folder of pictures (see pet_format) and show it on the desktop, after the user has seen the preview and is happy with it. Pass replace with a pet id to update a pet the user added instead of adding a new one.",
             properties: ["folder": ["type": "string", "description": "Absolute path of the folder with the pictures."],
                          "replace": ["type": "string", "description": "Optional id of an added pet (starts with “pack.”) to update."]],
             required: ["folder"]),
        tool("export_pet",
             "Write a pet’s animations into a folder in the pet_format layout (one <action>.png strip per animation, plus about.json), so you can edit some of them and install the result with install_pet and replace.",
             properties: ["id": ["type": "string"],
                          "folder": ["type": "string", "description": "Absolute path of an empty or new folder."]],
             required: ["id", "folder"]),
    ] }

    private static func tool(_ name: String, _ description: String, properties: [String: Any] = [:], required: [String] = [],
                             readOnly: Bool = false) -> [String: Any] {
        var schema: [String: Any] = ["type": "object", "properties": properties]
        if !required.isEmpty { schema["required"] = required }
        return ["name": name, "description": description, "inputSchema": schema,
                "annotations": ["readOnlyHint": readOnly, "destructiveHint": false]]
    }
}
