import AppKit
import Observation

/// Has the user's installed coding agent (Codex, Claude Code) draw a new pet.
/// The agent is only told what is wanted and the output format; how the design and motions look is left to it.
/// The job runs in the background in the `PetJobs/<id>` folder; when done, the images are turned into a package and the pet is selected.
@Observable
final class PetCreator {
    static let shared = PetCreator()

    enum Agent: String, CaseIterable, Identifiable {
        case codex, claude
        var id: String { rawValue }

        var name: String {
            switch self {
            case .codex: "Codex"
            case .claude: "Claude Code"
            }
        }

        var provider: AIProvider { self == .codex ? .codex : .claude }

        /// Sign-in command (shown in the error message).
        var loginCommand: String { self == .codex ? "codex login" : "claude auth login" }

        /// Can it generate images (Codex's built-in image tool); if not, it draws with code.
        var makesImages: Bool { self == .codex }

        var executable: URL? {
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            let candidates: [String] = switch self {
            case .codex: ["/opt/homebrew/bin/codex", "/usr/local/bin/codex", "\(home)/.local/bin/codex",
                          "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex",
                          "/Applications/Codex.app/Contents/Resources/codex"]
            case .claude: ["\(home)/.local/bin/claude", "\(home)/.claude/local/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
            }
            return candidates.lazy.map { URL(fileURLWithPath: $0) }
                .first { FileManager.default.isExecutableFile(atPath: $0.path) }
        }
    }

    enum Phase: Equatable {
        case idle
        case working
        case done(name: String)
        case failed(String)
    }

    private(set) var phase: Phase = .idle
    private(set) var installed: [Agent] = []
    var agent: Agent = .codex
    /// The description the user wrote (field in the notch).
    var text = ""
    private(set) var request = ""
    private(set) var runningAgent: Agent = .codex
    private(set) var startedAt: Date?
    private(set) var pictureCount = 0
    private(set) var thumbnail: CGImage?
    /// Short status the agent wrote to status.txt.
    private(set) var status: String?
    /// The pet selected when finished (for the edit button).
    private(set) var createdID: String?

    var isWorking: Bool { phase == .working }

    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var job: URL?
    @ObservationIgnored private var poll: Timer?
    @ObservationIgnored private var lastPictureDate: Date?
    @ObservationIgnored private var cancelled = false
    @ObservationIgnored private var failedJob: URL?

    static let timeLimit: TimeInterval = 30 * 60

    private init() {
        refreshAgents()
    }

    func refreshAgents() {
        installed = Agent.allCases.filter { $0.executable != nil }
        if !installed.contains(agent), let first = installed.first { agent = first }
    }

    static var jobsDirectory: URL {
        PetLibrary.directory.deletingLastPathComponent().appendingPathComponent("PetJobs", isDirectory: true)
    }

    // MARK: - Start / stop

    func start() {
        let description = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !description.isEmpty, phase != .working, let executable = agent.executable else { return }
        cleanOldJobs()
        let job = Self.jobsDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let pack = job.appendingPathComponent("pack", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: pack, withIntermediateDirectories: true)
        } catch {
            phase = .failed(error.localizedDescription)
            return
        }
        let log = job.appendingPathComponent("agent.log")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        let prompt = Self.prompt(for: description, agent: agent)
        try? prompt.write(to: job.appendingPathComponent("prompt.txt"), atomically: true, encoding: .utf8)

        let process = Process()
        process.executableURL = executable
        process.arguments = Self.arguments(for: agent, prompt: prompt, job: job)
        process.currentDirectoryURL = job
        process.environment = Self.environment()
        process.standardInput = FileHandle.nullDevice
        if let handle = try? FileHandle(forWritingTo: log) {
            process.standardOutput = handle
            process.standardError = handle
        }
        process.terminationHandler = { [weak self] finished in
            let status = finished.terminationStatus
            Task { @MainActor in self?.agentExited(status: status) }
        }
        do {
            try process.run()
        } catch {
            phase = .failed(String(localized: "Couldn’t start \(agent.name)."))
            return
        }
        self.process = process
        self.job = job
        request = description
        runningAgent = agent
        startedAt = .now
        pictureCount = 0
        thumbnail = nil
        status = nil
        createdID = nil
        lastPictureDate = nil
        cancelled = false
        failedJob = nil
        phase = .working
        LiveActivityCenter.shared.petCreatingActive = true
        poll = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshProgress() }
        }
    }

    func cancel() {
        guard phase == .working else { return }
        cancelled = true
        process?.terminate()
    }

    /// Return to idle after the result is shown (or when the user dismisses it).
    func reset() {
        guard phase != .working else { return }
        phase = .idle
        thumbnail = nil
    }

    /// Log and images of the failed job.
    func revealFailedJob() {
        guard let failedJob else { return }
        let log = failedJob.appendingPathComponent("agent.log")
        NSWorkspace.shared.activateFileViewerSelecting([FileManager.default.fileExists(atPath: log.path) ? log : failedJob])
    }

    func editCreated() {
        guard let createdID, let definition = DesktopPet.shared.available.first(where: { $0.id == createdID }),
              let folder = PetLibrary.folder(of: definition),
              let draft = try? PetDraft(manifestFolder: folder, editing: true) else { return }
        PetImporterWindow.shared.open(draft)
    }

    /// Fake state for preview rendering (`--render-previews`).
    func loadPreview(_ phase: Phase) {
        request = String(localized: "Describe your pet, e.g. a tiny red dragon that breathes fire")
        runningAgent = .codex
        startedAt = .now.addingTimeInterval(-252)
        pictureCount = 3
        status = nil
        thumbnail = BuiltinPets.cat.thumbnail
        installed = [.codex, .claude]
        agent = .codex
        self.phase = phase
        LiveActivityCenter.shared.petCreatingActive = phase == .working
    }

    // MARK: - Progress

    private func refreshProgress() {
        guard phase == .working, let job else { return }
        if let startedAt, Date.now.timeIntervalSince(startedAt) > Self.timeLimit {
            process?.terminate()
        }
        let pack = job.appendingPathComponent("pack")
        let files = ((try? FileManager.default.contentsOfDirectory(at: pack, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
            .filter { PetAgentPack.imageExtensions.contains($0.pathExtension.lowercased()) }
        if files.count != pictureCount { pictureCount = files.count }
        let newest = files.compactMap { url in
            (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate).map { (url, $0) }
        }.max { $0.1 < $1.1 }
        if let newest, newest.1 != lastPictureDate {
            lastPictureDate = newest.1
            if let image = Self.thumbnail(of: newest.0) { thumbnail = image }
        }
        if let text = try? String(contentsOf: job.appendingPathComponent("status.txt"), encoding: .utf8) {
            let line = text.split(whereSeparator: \.isNewline).last.map { String($0).trimmingCharacters(in: .whitespaces) } ?? ""
            let short = line.count > 60 ? String(line.prefix(59)) + "…" : line
            if short != status { status = short.isEmpty ? nil : short }
        }
    }

    /// Small preview near the first frame of the strip (before background cleanup).
    private static func thumbnail(of url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                         kCGImageSourceThumbnailMaxPixelSize: 512] as CFDictionary)
        else { return nil }
        // Since frames are laid out one after another, as many frames as remain on the left (width equal to height) are enough.
        let side = min(image.width, image.height)
        return image.cropping(to: CGRect(x: 0, y: 0, width: side, height: side)) ?? image
    }

    // MARK: - Finish

    private func agentExited(status exitStatus: Int32) {
        poll?.invalidate()
        poll = nil
        process = nil
        refreshProgress()
        guard let job else { return }
        if cancelled {
            try? FileManager.default.removeItem(at: job)
            finish(.idle)
            return
        }
        let pack = job.appendingPathComponent("pack")
        let fallbackName = Self.fallbackName(request)
        Task {
            let result = await Task.detached { () -> Result<PetAgentPack.Processed, Error> in
                Result { try PetAgentPack.process(folder: pack) }
            }.value
            do {
                let processed = try result.get()
                let saved = try PetAgentPack.save(processed, fallbackName: fallbackName)
                AppSettings.shared.petID = saved.id
                DesktopPet.shared.reload()
                if !AppSettings.shared.petEnabled {
                    AppSettings.shared.petEnabled = true
                    DesktopPet.shared.setEnabled(true)
                }
                createdID = saved.id
                let name = (try? PetLibrary.manifest(in: saved.folder).name) ?? fallbackName
                // The last successful job's log is useful when troubleshooting; the rest of the folder is deleted.
                let lastLog = Self.jobsDirectory.appendingPathComponent("last.log")
                try? FileManager.default.removeItem(at: lastLog)
                try? FileManager.default.moveItem(at: job.appendingPathComponent("agent.log"), to: lastLog)
                try? FileManager.default.removeItem(at: job)
                finish(.done(name: name))
            } catch {
                failedJob = job
                let reason = exitStatus != 0 && pictureCount == 0
                    ? Self.agentError(in: job.appendingPathComponent("agent.log"), agent: runningAgent)
                    : error.localizedDescription
                finish(.failed(reason))
            }
        }
    }

    private func finish(_ phase: Phase) {
        self.phase = phase
        LiveActivityCenter.shared.petCreatingActive = false
        if phase != .idle {
            LiveActivityCenter.shared.show(.petCreated, for: 8)
        }
    }

    /// If the agent exited without making any image, the last meaningful line in the log (not signed in, usage limit reached…).
    private static func agentError(in log: URL, agent: Agent) -> String {
        let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
        // If the session is closed the agent exits within seconds; have it say what to do in its own language.
        let signedOut = ["failed to authenticate", "not logged in", "auth login", "codex login", "please log in", "please sign in",
                         "unauthorized", "401"]
        if signedOut.contains(where: { text.localizedCaseInsensitiveContains($0) }) {
            return String(localized: "\(agent.name) isn’t signed in. Open Terminal, run “\(agent.loginCommand)”, then try again.")
        }
        let line = text.split(whereSeparator: \.isNewline).reversed()
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty && ($0.localizedCaseInsensitiveContains("error") || $0.localizedCaseInsensitiveContains("login")
                                     || $0.localizedCaseInsensitiveContains("log in") || $0.localizedCaseInsensitiveContains("limit")) }
        guard let line else { return String(localized: "\(agent.name) stopped without making a pet.") }
        return line.count > 140 ? String(line.prefix(139)) + "…" : line
    }

    private static func fallbackName(_ description: String) -> String {
        let words = description.split(whereSeparator: \.isWhitespace).prefix(3).joined(separator: " ")
        let name = words.count > 24 ? String(words.prefix(24)) : words
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    /// Incomplete or failed old jobs are deleted after a day.
    private func cleanOldJobs() {
        let fileManager = FileManager.default
        let jobs = (try? fileManager.contentsOfDirectory(at: Self.jobsDirectory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for job in jobs where job.hasDirectoryPath || job.pathExtension != "log" {
            let date = (try? job.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if Date.now.timeIntervalSince(date) > 24 * 3600 { try? fileManager.removeItem(at: job) }
        }
    }

    // MARK: - Agent invocation

    private static func arguments(for agent: Agent, prompt: String, job: URL) -> [String] {
        switch agent {
        case .codex:
            // Sandbox: can only write to the job folder. Hooks off: so the app's own agent cards do not appear for this job.
            ["exec", "--skip-git-repo-check", "--sandbox", "workspace-write", "--disable", "hooks", "--color", "never",
             "-C", job.path, prompt]
        case .claude:
            // Bash runs in the sandbox without asking; file edits are limited to the job folder.
            [prompt, "-p", "--permission-mode", "acceptEdits",
             "--settings", #"{"disableAllHooks":true,"sandbox":{"enabled":true,"autoAllowBashIfSandboxed":true}}"#,
             "--allowedTools", "Read,Write,Edit,Glob,Grep,Bash"]
        }
    }

    private static func environment() -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let path = environment["PATH"] ?? "/usr/bin:/bin"
        environment["PATH"] = ["/opt/homebrew/bin", "/usr/local/bin", "\(home)/.local/bin", path].joined(separator: ":")
        // So that if the app was launched from an agent session, it is not mistaken for a nested session.
        for key in environment.keys where key.hasPrefix("CLAUDECODE") || key.hasPrefix("CLAUDE_CODE_") || key.hasPrefix("CODEX_") {
            environment[key] = nil
        }
        return environment
    }

    /// Short prompt: what is wanted, when the motions play, and the file format. The rest is left to the agent's creativity.
    static func prompt(for description: String, agent: Agent) -> String {
        let language = Locale(identifier: "en").localizedString(forLanguageCode: Bundle.main.preferredLocalizations.first ?? "en") ?? "English"
        let binary = Bundle.main.executablePath ?? AppIdentity.name
        let drawing = agent.makesImages
            ? "Use your image generation tool to draw the pictures, then save them into ./pack."
            : "You can’t generate images, so draw the frames with code (for example pixel art written by a script) and save them as PNG files in ./pack."
        return """
        Make an animated desktop pet: \(description)

        \(about)

        \(drawing)

        \(format(folder: "./pack"))

        When you’re done, run: "\(binary)" --pet-preview ./pack
        It builds the pet exactly as the app will, prints what it found and saves ./preview.png. Look at the preview and fix anything that looks wrong.

        Work only inside this folder. Keep a short status (under 40 characters, in \(language)) in ./status.txt, updated at each step; the user sees it.
        """
    }

    /// What the pet does on the desktop (in the prompt and in the MCP guide).
    nonisolated static let about = """
        The pet lives on the user’s Mac desktop like a real pet. It has needs (rest, curiosity, attention, play) and decides \
        what to do: it wanders, explores on top of windows, comes over to sit near the user, asks to be petted, naps when \
        it’s tired (sometimes tucked inside the notch), dances to music, plays fetch and chases a laser dot, and reacts when \
        it’s clicked or dragged. Be creative: give it personality, and make every action look like something this particular \
        creature would do (a dragon’s signature move might be breathing fire).
        """

    /// Format of the images and the list of motions.
    nonisolated static func format(folder: String) -> String {
        let actions = PetAction.allCases.map { "- \($0.rawValue): \($0.agentHint)" }.joined(separator: "\n")
        return """
        Format (pictures go in \(folder)):
        - Each picture holds one action, named <action>.png, with its frames side by side in one row and empty space between frames.
        - A picture may hold several actions, one row each from top to bottom, named with the actions joined by “+”, like idle+walk+run.png.
        - Transparent or one flat background color. No text, labels, grid lines, ground or shadows.
        - The pet faces right and is the same character at the same size in every picture. Movement happens in place: keep the \
        body in the same spot in every frame so it doesn’t wobble.
        - It’s shown small, about 50 points tall. Use bold shapes, a clear silhouette, a strong outline and few colors; fine detail turns to mush.
        - Make one reference picture of the character first and make every action from it, so the character stays identical. \
        If one action comes out wrong, redo only that action.
        - Frames per action: idle 4–6. Walk and run 6–8 with the legs clearly alternating (contact, passing, contact, passing); \
        if the feet barely move, the pet looks like it’s sliding. Jump 4–6 in order (crouch, take off, top of the jump, coming \
        down, landing); the app plays them once across the jump. Everything else 4 or more.

        \(folder)/about.json: {"name": "…", "body": "quadruped", "personality": {"energy": 0.5, "curiosity": 0.5, "affection": 0.5, \
        "playfulness": 0.5, "courage": 0.5}, "pixelArt": false, "fps": {"walk": 8}}
        - "body" is how it moves; pick the one that fits the creature:
          quadruped: four legs. Walks, jumps, climbs the sides of windows (the app turns it sideways) and walks under the menu bar.
          biped: two legs, like people and robots. Walks upright and jumps; climbs only if you draw “climb” (upright, see below).
          hopper: bunnies and frogs. Moves in hops and never climbs.
          flier: birds and dragons. Hops on the ground and flies up to windows; needs “fly”.
          floater: ghosts, fish, drones. Hovers in the air and drifts anywhere; moves with “fly” if you draw it, never walks on the ground.
          crawler: spiders and bugs. Roams anywhere on the screen; draw it from above with the head to the right.
        - "personality" is optional, each value 0–1: energy (lazy to restless), curiosity (homebody to explorer), affection \
        (independent to clingy), playfulness, courage (skittish to fearless). It changes how often the pet naps, explores, \
        comes to the user and plays.

        Actions (idle is required; a missing one falls back to a similar one, but the pet only feels alive with most of them, so aim for at least 12):
        \(actions)
        """
    }
}

extension PetAction {
    /// When the motion plays, in the prompt (the agent decides for itself what to draw).
    nonisolated var agentHint: String {
        switch self {
        case .idle: "standing around, also while watching a ball or laser dot (loops)"
        case .walk: "walking (loops; fliers hop along the ground, hoppers do one hop per loop)"
        case .run: "running: zoomies, fetching a ball, chasing a laser dot (loops)"
        case .sit: "sitting and resting"
        case .lie: "lying down before sleeping"
        case .sleep: "asleep while the user is away (loops)"
        case .groom: "cleaning itself now and then"
        case .stretch: "waking up, plays once"
        case .jump: "jumping up onto a window or pouncing; played once across the jump, not looped"
        case .fall: "falling through the air"
        case .land: "touching down, plays once"
        case .dragged: "dangling while the user drags it with the pointer"
        case .love: "being petted by the pointer, and waiting happily for the ball to be thrown"
        case .scared: "startled by a notification"
        case .dance: "dancing while music plays"
        case .fly: "flying (fliers) or drifting through the air (floaters) (loops)"
        case .peck: "eating something off the ground, such as a treat"
        case .climb: "climbing a window edge. Quadruped: draw it moving right, the app turns it sideways. Biped: draw it upright, climbing a wall that is on its right. Other bodies don’t climb"
        case .hang: "hanging from a window corner (only bodies that climb)"
        case .trick: "its signature move, now and then and sometimes when clicked"
        }
    }
}
