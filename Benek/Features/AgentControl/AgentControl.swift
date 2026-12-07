import AppKit
import Network
import Observation
import os

/// Handles MCP tool calls in the running app (arrive via the `AgentControlMCP` bridge over `control.sock`).
/// Can be changed while the switch in Settings › AI Agents is on; every change appears in the notch with an undoable note.
@Observable
final class AgentControl {
    static let shared = AgentControl()

    /// Note in the notch: who did what; undo button.
    struct Notice {
        let client: String
        let provider: AIProvider?
        let title: String
        let summary: String
        let undo: (() -> Void)?
        /// show_progress: 0…1, or -1 while the length of the work is unknown; nil for other notes.
        var progress: Double?
        /// show_message: SF Symbol and color chosen by the style.
        var symbol: String?
        var tint: NoticeTint = .plain
    }

    enum NoticeTint: String { case plain, success, warning, error }

    private(set) var notice: Notice?
    /// Ongoing work an AI tool reports with show_progress; stays in the notch until it is done or goes quiet.
    var progress: Notice?
    /// What the notch shows: a fresh note first, otherwise the ongoing progress.
    var shown: Notice? { notice ?? progress }

    @ObservationIgnored var noticeClear: Task<Void, Never>?
    @ObservationIgnored var progressExpiry: Task<Void, Never>?

    @ObservationIgnored private var listener: NWListener?
    /// Open permission dialog: requests arriving at the same time wait for the same answer.
    @ObservationIgnored private var pendingPermission: Task<Bool, Never>?
    @ObservationIgnored private var lastDenied: Date = .distantPast
    private let logger = Logger(subsystem: AppIdentity.subsystem, category: "agentControl")

    // MARK: - Listener

    func start() {
        guard listener == nil else { return }
        let url = AgentControlMCP.socketURL
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            unlink(url.path)
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = .unix(path: url.path)
            let listener = try NWListener(using: parameters)
            listener.newConnectionHandler = { connection in
                MainActor.assumeIsolated { AgentControl.shared.accept(connection) }
            }
            listener.stateUpdateHandler = { state in
                MainActor.assumeIsolated {
                    if case .ready = state { chmod(url.path, 0o600) }
                    if case .failed(let error) = state {
                        AgentControl.shared.logger.error("listener failed: \(error.localizedDescription, privacy: .public)")
                        AgentControl.shared.listener?.cancel()
                        AgentControl.shared.listener = nil
                    }
                }
            }
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            logger.error("start failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: .main)
        receive(connection, buffer: Data())
    }

    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, isComplete, error in
            MainActor.assumeIsolated {
                var buffer = buffer
                if let data { buffer.append(data) }
                if let end = buffer.firstIndex(of: 0x0A) {
                    let line = buffer[..<end]
                    let request = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] ?? [:]
                    Task { @MainActor in
                        let reply = await AgentControl.shared.handle(request)
                        var data = (try? JSONSerialization.data(withJSONObject: reply, options: [.withoutEscapingSlashes])) ?? Data()
                        data.append(0x0A)
                        connection.send(content: data, completion: .contentProcessed { _ in connection.cancel() })
                    }
                } else if isComplete || error != nil || buffer.count > 2_000_000 {
                    connection.cancel()
                } else {
                    AgentControl.shared.receive(connection, buffer: buffer)
                }
            }
        }
    }

    // MARK: - Tools

    /// Tools that change nothing (the test flag can run them while permission is off).
    static let readOnlyTools: Set<String> = ["get_settings", "list_pets", "pet_format", "preview_pet", "export_pet", "get_status"]
    /// Tools that read the user's personal data; they need a second, separate permission.
    static let personalTools: Set<String> = ["get_calendar", "get_clipboard", "get_notifications"]

    func handle(_ request: [String: Any], readOnlyTest: Bool = false) async -> [String: Any] {
        let tool = request["tool"] as? String ?? ""
        let arguments = request["arguments"] as? [String: Any] ?? [:]
        let client = Self.clientName(request["client"] as? String ?? "")
        if readOnlyTest && !Self.readOnlyTools.contains(tool) { return AgentControlMCP.failure("Test mode runs read-only tools only.") }
        if !AppSettings.shared.agentControlEnabled && !readOnlyTest {
            guard await requestPermission(client: client) else {
                return AgentControlMCP.failure("""
                    The user didn’t allow AI tools to control Benek. Don’t try again unless they ask; \
                    they can turn it on in Benek’s Settings › AI Agents.
                    """)
            }
        }
        do {
            switch tool {
            case "get_settings": return text(try json(settings(matching: arguments["query"] as? String ?? "")))
            case "change_settings": return text(try changeSettings(arguments["changes"], client: client))
            case "list_pets": return text(try json(pets()))
            case "select_pet": return text(try selectPet(arguments["id"] as? String, client: client))
            case "pet_format": return text(petFormat)
            case "preview_pet": return try await previewPet(path(arguments["folder"]))
            case "install_pet": return text(try await installPet(path(arguments["folder"]), replace: arguments["replace"] as? String, client: client))
            case "export_pet": return text(try exportPet(arguments["id"] as? String, to: path(arguments["folder"])))
            default:
                if Self.personalTools.contains(tool), !AppSettings.shared.agentPersonalData, !readOnlyTest {
                    guard await requestPersonalData(client: client) else {
                        return AgentControlMCP.failure("""
                            The user didn’t allow AI tools to read their calendar, clipboard history and notifications. \
                            Don’t try again unless they ask; they can turn it on in Benek’s Settings › AI Agents.
                            """)
                    }
                }
                if let result = try await handleNotchTool(tool, arguments, client: client) { return result }
                return AgentControlMCP.failure("Unknown tool: \(tool)")
            }
        } catch {
            return AgentControlMCP.failure(error.localizedDescription)
        }
    }

    struct ToolError: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }

    func text(_ value: String) -> [String: Any] {
        ["content": [["type": "text", "text": value]], "isError": false]
    }

    func json(_ value: Any) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }

    func path(_ value: Any?) throws -> URL {
        guard let text = value as? String, !text.isEmpty else { throw ToolError("Pass the folder as an absolute path.") }
        let url = URL(fileURLWithPath: (text as NSString).expandingTildeInPath, isDirectory: true).standardizedFileURL
        guard url.path.hasPrefix("/") else { throw ToolError("Pass the folder as an absolute path.") }
        return url
    }

    // MARK: Settings

    private func settings(matching query: String) -> [[String: Any]] {
        let words = query.lowercased().split(whereSeparator: { $0.isWhitespace || $0 == "," }).map(String.init)
        return AgentControlSettings.all.filter { setting in
            guard !words.isEmpty else { return true }
            let entry = SettingsIndex.entry(setting.key)
            let haystack = ([setting.key, entry?.title ?? "", entry?.breadcrumb ?? "", entry?.detail ?? ""] + (entry?.keywords ?? []))
                .joined(separator: " ").lowercased()
            return words.allSatisfy { haystack.contains($0) }
        }.map(\.json)
    }

    private func changeSettings(_ value: Any?, client: String) throws -> String {
        guard let changes = value as? [String: Any], !changes.isEmpty else {
            throw ToolError("Pass changes as an object of setting keys and values, for example {\"lyricsEnabled\": true}.")
        }
        let unknown = changes.keys.filter { AgentControlSettings.setting($0) == nil }.sorted()
        guard unknown.isEmpty else {
            throw ToolError("Unknown or protected setting(s): \(unknown.joined(separator: ", ")). Use get_settings to find the right keys.")
        }
        var previous: [(AgentSetting, Any)] = []
        for (key, newValue) in changes.sorted(by: { $0.key < $1.key }) {
            let setting = AgentControlSettings.setting(key)!
            let old = setting.get()
            do {
                try setting.set(newValue)
                previous.append((setting, old))
            } catch {
                for (applied, oldValue) in previous.reversed() { try? applied.set(oldValue) }
                throw ToolError("Nothing was changed. \(error.localizedDescription)")
            }
        }
        let keys = Set(changes.keys)
        AgentControlSettings.applyEffects(of: keys)
        let titles = previous.map { SettingsIndex.entry($0.0.key)?.title ?? $0.0.key }
        show(client: client, title: String(localized: "Settings changed"), summary: titles.joined(separator: ", ")) {
            for (setting, oldValue) in previous.reversed() { try? setting.set(oldValue) }
            AgentControlSettings.applyEffects(of: keys)
        }
        let result = Dictionary(uniqueKeysWithValues: previous.map { ($0.0.key, $0.0.get()) })
        return "Changed. New values: " + ((try? json(result)) ?? "")
    }

    // MARK: Pet

    private func pets() -> [String: Any] {
        let settings = AppSettings.shared
        return [
            "shown": settings.petEnabled,
            "selected": settings.petID,
            "pets": allPets().map { definition -> [String: Any] in
                var item: [String: Any] = [
                    "id": definition.id, "name": definition.name,
                    "added": definition.id.hasPrefix("pack."),
                    "animations": PetAction.allCases.filter(definition.has).map(\.rawValue),
                ]
                item["body"] = definition.kind.rawValue
                return item
            },
        ]
    }

    private func selectPet(_ id: String?, client: String) throws -> String {
        guard let id, let definition = allPets().first(where: { $0.id == id }) else {
            throw ToolError("No pet with that id. Use list_pets.")
        }
        let settings = AppSettings.shared
        let oldID = settings.petID, wasShown = settings.petEnabled
        choose(id)
        show(client: client, title: String(localized: "Pet changed"), summary: definition.name) {
            settings.petID = oldID
            DesktopPet.shared.reload()
            if !wasShown { settings.petEnabled = false; DesktopPet.shared.setEnabled(false) }
        }
        return "\(definition.name) is now on the desktop."
    }

    /// While the pet is off, DesktopPet may not have loaded packs; they are read from the folder every time.
    private func allPets() -> [PetDefinition] {
        BuiltinPets.all + PetLibrary.loadPacks()
    }

    private func choose(_ id: String) {
        let settings = AppSettings.shared
        settings.petID = id
        DesktopPet.shared.reload()
        if !settings.petEnabled {
            settings.petEnabled = true
            DesktopPet.shared.setEnabled(true)
        }
    }

    private var petFormat: String {
        """
        Design the pet together with the user before you draw anything; it’s their pet. Unless they already told you these \
        things or asked you to surprise them, ask in one short message, in their language, and wait for the answer:
        - What creature or character it is, and anything it should be based on. They can share a picture, a character they \
        like, or a description.
        - The art style, for example pixel art, cute cartoon, chibi, hand-drawn, painterly, 3D-looking, or the style of their picture.
        - Its personality and name, and any special animations or moves they want (a signature move, what it does when \
        clicked, things it should never do).
        To make answering easy, offer two or three short ideas of your own they can pick from or mix. Be creative within what they chose.
        When the preview is ready, show it to the user and ask whether they want changes before you call install_pet. \
        When they ask to change an existing pet, ask what to change unless it’s already clear.

        \(PetCreator.about)

        Draw the pictures with any tool you have (an image generator, or code for pixel art) and save them in a folder of your choice.

        \(PetCreator.format(folder: "the folder"))

        Then call preview_pet with the folder, look at the image and fix what looks wrong, show it to the user, and once they’re \
        happy call install_pet. \
        To change an existing pet, export it with export_pet, edit or add pictures, and install with replace.
        """
    }

    private func processed(_ folder: URL) async throws -> PetAgentPack.Processed {
        guard FileManager.default.fileExists(atPath: folder.path) else { throw ToolError("Folder not found: \(folder.path)") }
        return try await Task.detached { try PetAgentPack.process(folder: folder) }.value
    }

    private func previewPet(_ folder: URL) async throws -> [String: Any] {
        let processed = try await processed(folder)
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("BenekPetPreview/\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: work.deletingLastPathComponent()) }
        let saved = try PetAgentPack.save(processed, fallbackName: folder.lastPathComponent, to: work)
        let definition = try PetLibrary.loadPack(folder: saved.folder)
        var content: [[String: Any]] = [["type": "text", "text": PetAgentPack.summary(definition, warnings: processed.warnings)]]
        if let sheet = PetAgentPack.contactSheet(definition), let png = PetAgentPack.pngData(sheet) {
            content.append(["type": "image", "data": png.base64EncodedString(), "mimeType": "image/png"])
        }
        return ["content": content, "isError": false]
    }

    private func installPet(_ folder: URL, replace: String?, client: String) async throws -> String {
        let processed = try await processed(folder)
        let fileManager = FileManager.default
        let settings = AppSettings.shared
        let oldID = settings.petID, wasShown = settings.petEnabled
        var backup: URL?
        let saved: (id: String, folder: URL)
        if let replace {
            guard replace.hasPrefix("pack."), let existing = allPets().first(where: { $0.id == replace }),
                  let target = PetLibrary.folder(of: existing) else {
                throw ToolError("Only pets the user added (ids starting with “pack.”) can be replaced. Use list_pets.")
            }
            // Install into a temporary folder first; if that succeeds, back up the old one and put the new one in place.
            let staging = fileManager.temporaryDirectory.appendingPathComponent("BenekPetInstall/\(UUID().uuidString)", isDirectory: true)
            let built = try PetAgentPack.save(processed, fallbackName: existing.name, to: staging)
            let keep = fileManager.temporaryDirectory.appendingPathComponent("BenekPetBackup/\(UUID().uuidString)", isDirectory: true)
            try fileManager.createDirectory(at: keep.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fileManager.moveItem(at: target, to: keep)
            try fileManager.moveItem(at: built.folder, to: target)
            backup = keep
            saved = (replace, target)
        } else {
            saved = try PetAgentPack.save(processed, fallbackName: folder.lastPathComponent)
        }
        choose(saved.id)
        let definition = try PetLibrary.loadPack(folder: saved.folder)
        let backupFolder = backup
        let title = replace == nil ? String(localized: "New pet") : String(localized: "Pet updated")
        show(client: client, title: title, summary: definition.name) {
            if let backupFolder {
                try? fileManager.removeItem(at: saved.folder)
                try? fileManager.moveItem(at: backupFolder, to: saved.folder)
            } else {
                try? fileManager.removeItem(at: saved.folder)
            }
            settings.petID = oldID
            DesktopPet.shared.reload()
            if !wasShown { settings.petEnabled = false; DesktopPet.shared.setEnabled(false) }
        }
        return "Installed “\(definition.name)” (id \(saved.id)) and put it on the desktop.\n"
            + PetAgentPack.summary(definition, warnings: processed.warnings)
    }

    private func exportPet(_ id: String?, to folder: URL) throws -> String {
        guard let id, let definition = allPets().first(where: { $0.id == id }) else {
            throw ToolError("No pet with that id. Use list_pets.")
        }
        let written = try PetAgentPack.export(definition, to: folder)
        return "Wrote \(written.joined(separator: ", ")) and about.json to \(folder.path)."
    }

    // MARK: - Notch note

    func show(client: String, title: String, summary: String, undo: @escaping () -> Void) {
        show(Notice(client: client, provider: Self.provider(for: client), title: title, summary: summary, undo: undo), for: 7)
    }

    /// Shows a note for a while; afterwards the notch goes back to the ongoing progress, if there is one.
    func show(_ note: Notice, for seconds: TimeInterval) {
        notice = note
        LiveActivityCenter.shared.show(.agentControl, for: seconds)
        noticeClear?.cancel()
        noticeClear = Task {
            try? await Task.sleep(for: .seconds(seconds + 0.6))
            guard !Task.isCancelled else { return }
            AgentControl.shared.notice = nil
        }
    }

    /// While the feature is off, asks in the middle of the screen on the first request and waits for the answer; if permitted, the request continues immediately.
    /// Second question, only for tools that read personal data (calendar, clipboard history, notifications).
    private func requestPersonalData(client: String) async -> Bool {
        guard Date.now.timeIntervalSince(lastDenied) > 60 else { return false }
        let alert = NSAlert()
        alert.messageText = String(localized: "Allow \(client) to read your calendar, clipboard history, and notifications?")
        alert.informativeText = String(localized: "It asked for personal information that Benek shows in the notch. Only allow this if you trust it with that information. You can turn this off anytime in Settings › AI Agents.")
        alert.addButton(withTitle: String(localized: "Allow"))
        alert.addButton(withTitle: String(localized: "Don’t Allow"))
        NSApp.activate()
        alert.window.level = .floating
        let allowed = alert.runModal() == .alertFirstButtonReturn
        if allowed { AppSettings.shared.agentPersonalData = true } else { lastDenied = .now }
        return allowed
    }

    private func requestPermission(client: String) async -> Bool {
        if let pendingPermission { return await pendingPermission.value }
        // If it was just denied, the agent's retries should not bother the user.
        guard Date.now.timeIntervalSince(lastDenied) > 60 else { return false }
        let task = Task { @MainActor in
            let alert = NSAlert()
            alert.messageText = String(localized: "Allow \(client) to control Benek?")
            alert.informativeText = String(localized: "It will be able to show messages and questions in the notch, start timers, control music, and change settings and pets. Every change shows up in the notch with an Undo button. You can turn this off anytime in Settings › AI Agents.")
            alert.addButton(withTitle: String(localized: "Allow"))
            alert.addButton(withTitle: String(localized: "Don’t Allow"))
            NSApp.activate()
            alert.window.level = .floating
            return alert.runModal() == .alertFirstButtonReturn
        }
        pendingPermission = task
        let allowed = await task.value
        pendingPermission = nil
        if allowed { AppSettings.shared.agentControlEnabled = true } else { lastDenied = .now }
        return allowed
    }

    /// Sample note for preview rendering (`--render-previews`): settings changed, progress, or a message.
    enum PreviewKind { case changed, progress, message }

    func loadPreview(_ kind: PreviewKind = .changed) {
        switch kind {
        case .changed:
            let titles = ["lyricsEnabled", "compactLyrics", "petSize"].compactMap { SettingsIndex.entry($0)?.title }
            notice = Notice(client: "Claude Code", provider: .claude, title: String(localized: "Settings changed"),
                            summary: titles.joined(separator: ", "), undo: {})
        case .progress:
            notice = nil
            progress = Notice(client: "Claude Code", provider: .claude,
                              title: PreviewSample.text("Running tests", tr: "Testler çalışıyor"), summary: "31/48", undo: nil, progress: 0.64)
        case .message:
            notice = Notice(client: "Codex", provider: .codex, title: PreviewSample.text("Deploy failed", tr: "Yayın başarısız"),
                            summary: PreviewSample.text("STRIPE_KEY is missing on staging", tr: "Staging'de STRIPE_KEY eksik"),
                            undo: nil, symbol: "xmark.octagon.fill", tint: .error)
        }
    }

    /// Undo button in the note.
    func performNoticeAction() {
        guard let notice else { return }
        notice.undo?()
        self.notice = nil
        noticeClear?.cancel()
        LiveActivityCenter.shared.dismissTransient()
    }

    static func clientName(_ raw: String) -> String {
        switch provider(for: raw) {
        case .claude: "Claude Code"
        case .codex: "Codex"
        case .antigravity: "Antigravity"
        default: raw.lowercased().contains("opencode") ? "OpenCode" : raw.isEmpty ? String(localized: "An AI tool") : raw
        }
    }

    static func provider(for client: String) -> AIProvider? {
        let name = client.lowercased()
        if name.contains("claude") { return .claude }
        if name.contains("codex") { return .codex }
        if name.contains("antigravity") || name.contains("gemini") || name.contains("jetski") { return .antigravity }
        return nil
    }
}
