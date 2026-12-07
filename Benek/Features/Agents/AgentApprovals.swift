import AppKit
import Foundation
import Network
import Observation
import OSLog
import SwiftUI

/// Coding agent asking for approval.
enum CodingAgent: String, CaseIterable, Identifiable, Sendable {
    case claude, codex, opencode
    var id: String { rawValue }

    var name: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        case .opencode: "OpenCode"
        }
    }

    /// The account whose usage Benek tracks; OpenCode has none of its own (it uses other providers' models).
    var provider: AIProvider? {
        switch self {
        case .claude: .claude
        case .codex: .codex
        case .opencode: nil
        }
    }
}

/// The coding agent's badge: the provider badge, or a monogram for agents without one.
struct AgentBadge: View {
    let agent: CodingAgent
    var size: CGFloat = 18

    var body: some View {
        if let provider = agent.provider {
            ProviderBadge(provider: provider, size: size)
        } else {
            Text(verbatim: "OC")
                .font(.system(size: size * 0.36, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(RoundedRectangle(cornerRadius: size * 0.28).fill(Color(white: 0.28).gradient))
                .overlay(RoundedRectangle(cornerRadius: size * 0.28).strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
        }
    }
}

/// The agent's permission question; the agent waits until an answer arrives.
struct ApprovalRequest: Identifiable, Equatable {
    let id = UUID()
    let agent: CodingAgent
    let tool: String
        /// Something like "wants to run a command".
    let action: String
        /// Command, file path or URL.
    let detail: String
        /// Name of the folder it runs in.
    let project: String?
    let deadline: Date
    var session = ""
        /// Process IDs of the hook script and the agent that launched it; when either exits, the question has been answered elsewhere.
    var hookProcesses: [pid_t] = []
        /// Claude Code's AskUserQuestion questions; if non-empty, the card shows the options instead of permission.
    var questions: [AgentQuestion] = []
        /// How long the card waits (for the countdown ring).
    var total: TimeInterval = AgentApprovals.waitSeconds
        /// Set when an AI tool asks through Benek's MCP server (ask_user) instead of an agent hook: its name and badge.
    var client: String?
    var provider: AIProvider?

    var isQuestion: Bool { !questions.isEmpty }
}

/// A multiple-choice question the agent asks the user (Claude Code: AskUserQuestion).
struct AgentQuestion: Equatable {
    struct Option: Equatable {
        let label: String
        let detail: String
    }
    let question: String
    let header: String
    let options: [Option]
    let multiSelect: Bool

    nonisolated static func parse(_ input: Any?) -> [AgentQuestion] {
        let list = (input as? [String: Any])?["questions"] as? [[String: Any]] ?? []
        return list.compactMap { item in
            guard let question = item["question"] as? String else { return nil }
            let options = (item["options"] as? [[String: Any]] ?? []).compactMap { option -> Option? in
                guard let label = option["label"] as? String else { return nil }
                return Option(label: label, detail: option["description"] as? String ?? "")
            }
            guard !options.isEmpty else { return nil }
            return AgentQuestion(question: question, header: item["header"] as? String ?? "",
                                 options: options, multiSelect: item["multiSelect"] as? Bool ?? false)
        }
    }
}

/// Shows Claude Code and Codex permission questions in the notch. The agents' "PermissionRequest" hook
/// runs a small script; the script sends the question to the local socket on this Mac and waits for the reply.
/// On timeout or if "In Terminal" is chosen it returns empty, and the agent shows its own question.
@Observable
final class AgentApprovals {
    static let shared = AgentApprovals()

    private(set) var queue: [ApprovalRequest] = []
    var current: ApprovalRequest? { queue.first }

    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var connections: [UUID: NWConnection] = [:]
    @ObservationIgnored private var timeouts: [UUID: Task<Void, Never>] = [:]
        /// Raw input of the requests; for questions, answers are appended to it and sent back to the agent,
        /// and it is also compared to find a request that was answered elsewhere.
    @ObservationIgnored private var inputs: [UUID: [String: Any]] = [:]
        /// Checks once a second whether the hook processes are still running.
    @ObservationIgnored private var processWatch: Timer?
        /// Questions asked through MCP (ask_user): resumed with the answers, or nil when skipped or timed out.
    @ObservationIgnored private var waiters: [UUID: CheckedContinuation<[String: String]?, Never>] = [:]

        /// Progress in the shown question: which question, answers given, items checked in multi-select.
    private(set) var questionStep = 0
    private(set) var questionAnswers: [String: String] = [:]
    private(set) var questionSelection: Set<String> = []
    private let logger = Logger(subsystem: AppIdentity.subsystem, category: "approvals")

    nonisolated static var supportDirectory: URL {
        AppIdentity.supportDirectory
    }
    nonisolated static var socketURL: URL { supportDirectory.appendingPathComponent("approvals.sock") }
    nonisolated static var scriptURL: URL { supportDirectory.appendingPathComponent("agent-approval.sh") }

        /// How long the notch waits; must be shorter than the hook's own timeout (AgentHookInstaller.hookTimeout).
    nonisolated static let waitSeconds: TimeInterval = 45
        /// Questions wait longer because they have to be read and answered.
    nonisolated static let questionWaitSeconds: TimeInterval = 120

    func start() {
        guard listener == nil else { return }
        AgentHookInstaller.updateTimeouts()
        AgentHookInstaller.addMissingEvents()
        do {
            try FileManager.default.createDirectory(at: Self.supportDirectory, withIntermediateDirectories: true)
            try Self.writeScript()
            unlink(Self.socketURL.path)
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = .unix(path: Self.socketURL.path)
            let listener = try NWListener(using: parameters)
            listener.newConnectionHandler = { connection in
                MainActor.assumeIsolated { AgentApprovals.shared.accept(connection) }
            }
            listener.stateUpdateHandler = { state in
                MainActor.assumeIsolated {
                    if case .ready = state { chmod(AgentApprovals.socketURL.path, 0o600) }
                    if case .failed(let error) = state {
                        AgentApprovals.shared.logger.error("listener failed: \(error.localizedDescription, privacy: .public)")
                        AgentApprovals.shared.stop()
                    }
                }
            }
            listener.start(queue: .main)
            self.listener = listener
            logger.notice("listening")
        } catch {
            logger.error("start failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        for request in queue { finish(request.id, decision: nil) }
        unlink(Self.socketURL.path)
    }

        /// `allow`: true allows, false denies, nil leaves it to the agent's own question.
    func decide(_ id: UUID, allow: Bool?) {
        Haptics.tap()
        finish(id, decision: allow)
    }

    var currentQuestion: AgentQuestion? {
        guard let questions = current?.questions, questions.indices.contains(questionStep) else { return nil }
        return questions[questionStep]
    }

        /// Option clicked: in single-select it is answered and moves on to the next question; in multi-select it is toggled.
    func choose(_ label: String) {
        guard let question = currentQuestion else { return }
        Haptics.tap()
        if question.multiSelect {
            if questionSelection.contains(label) { questionSelection.remove(label) } else { questionSelection.insert(label) }
        } else {
            questionAnswers[question.question] = label
            advance()
        }
    }

        /// Confirm the multi-select question.
    func confirmSelection() {
        guard let question = currentQuestion, question.multiSelect, !questionSelection.isEmpty else { return }
        Haptics.tap()
                // Claude Code expects multi-select as comma-separated labels; option order is preserved.
        questionAnswers[question.question] = question.options.map(\.label).filter(questionSelection.contains)
            .joined(separator: ", ")
        advance()
    }

    func previousQuestion() {
        guard questionStep > 0 else { return }
        Haptics.tap()
        withAnimation(.notchActivity) {
            questionStep -= 1
            restoreSelection()
        }
    }

    private func advance() {
        guard let request = current else { return }
        if questionStep + 1 < request.questions.count {
            withAnimation(.notchActivity) {
                questionStep += 1
                restoreSelection()
            }
        } else {
            finish(request.id, decision: true, answers: questionAnswers)
        }
    }

    private func restoreSelection() {
        guard let question = currentQuestion, question.multiSelect,
              let answer = questionAnswers[question.question] else { questionSelection = []; return }
        let picked = question.options.map(\.label).filter { answer.contains($0) }
        questionSelection = Set(picked)
    }

    private func resetQuestionState() {
        questionStep = 0
        questionAnswers = [:]
        questionSelection = []
    }

        // MARK: - Connection

    private func accept(_ connection: NWConnection) {
        connection.start(queue: .main)
        receive(connection, buffer: Data())
    }

        /// Simple HTTP: headers + a body of Content-Length bytes.
    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, isComplete, error in
            MainActor.assumeIsolated {
                var buffer = buffer
                if let data { buffer.append(data) }
                if let request = Self.parse(buffer) {
                    AgentApprovals.shared.handle(path: request.path, body: request.body, processes: request.processes,
                                                 connection: connection)
                } else if isComplete || error != nil || buffer.count > 1_000_000 {
                    connection.cancel()
                } else {
                    AgentApprovals.shared.receive(connection, buffer: buffer)
                }
            }
        }
    }

    private nonisolated static func parse(_ data: Data) -> (path: String, body: Data, processes: [pid_t])? {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let head = String(decoding: data[..<end.lowerBound], as: UTF8.self)
        let lines = head.components(separatedBy: "\r\n")
        let path = lines.first?.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
        let length = lines.compactMap { line -> Int? in
            let parts = line.split(separator: ":", maxSplits: 1)
            guard parts.count == 2, parts[0].lowercased() == "content-length" else { return nil }
            return Int(parts[1].trimmingCharacters(in: .whitespaces))
        }.first ?? 0
                // The "X-Hook-PID: 123 456" header sent by the script.
        let processes = lines.compactMap { line -> [pid_t]? in
            let parts = line.split(separator: ":", maxSplits: 1)
            guard parts.count == 2, parts[0].lowercased() == "x-hook-pid" else { return nil }
            return parts[1].split(separator: " ").compactMap { pid_t($0) }.filter { $0 > 1 }
        }.first ?? []
        let body = data[end.upperBound...]
        guard body.count >= length else { return nil }
        return (path, Data(body.prefix(length)), processes)
    }

    private func handle(path: String, body: Data, processes: [pid_t], connection: NWConnection) {
        let name = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let agent = CodingAgent(rawValue: name.replacingOccurrences(of: "-event", with: "")) ?? .claude
        let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
        let event = json["hook_event_name"] as? String ?? "PermissionRequest"
        let session = json["session_id"] as? String ?? ""
        let toolInput = json["tool_input"] as? [String: Any] ?? [:]
        AgentSessions.shared.record(event: event, json: json, agent: agent)
        guard event == "PermissionRequest", !name.hasSuffix("-event") else {
            respond(connection, body: Data())
                        // If the question was answered in the terminal / the app's own window, remove it from the notch.
                        // The agent adds "answers" to the input of answered questions, so it is not an exact match; instead
                        // we check whether the request's fields stayed the same.
            let stale = queue.filter { request in
                request.agent == agent && request.session == session
                    && (event != "PostToolUse" || (request.tool == json["tool_name"] as? String
                        && Self.sameInput(inputs[request.id] ?? [:], toolInput)))
            }
            for request in stale { finish(request.id, decision: nil, answeredElsewhere: true) }
            return
        }
        guard AppSettings.shared.agentApprovalsEnabled else {
            respond(connection, body: Data())
            return
        }
        let tool = json["tool_name"] as? String ?? "?"
        let (action, detail) = Self.describe(tool: tool, input: json["tool_input"])
        let project = (json["cwd"] as? String).map { URL(fileURLWithPath: $0).lastPathComponent }
        var request = ApprovalRequest(agent: agent, tool: tool, action: action, detail: detail, project: project,
                                      deadline: .now.addingTimeInterval(Self.waitSeconds))
        request.session = session
        request.hookProcesses = processes
        if agent == .claude, tool == "AskUserQuestion", let input = json["tool_input"] as? [String: Any] {
            request.questions = AgentQuestion.parse(input)
        }
        let wait = request.isQuestion ? Self.questionWaitSeconds : Self.waitSeconds
        if request.isQuestion {
            request = ApprovalRequest(agent: agent, tool: tool, action: action, detail: detail, project: project,
                                      deadline: .now.addingTimeInterval(wait), session: session, hookProcesses: processes,
                                      questions: request.questions, total: wait)
        }
        inputs[request.id] = toolInput
        connections[request.id] = connection
        withAnimation(.notchActivity) { queue.append(request) }
        logger.notice("request: \(agent.rawValue, privacy: .public) \(tool, privacy: .public)")
        if queue.count == 1 { present() }
        timeouts[request.id] = Task { [id = request.id] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            AgentApprovals.shared.finish(id, decision: nil)
        }
                // If the user answers in the terminal the agent stops the script; when the connection closes the question goes away too.
        watchClose(connection, id: request.id)
        watchProcesses()
    }

        /// When the question is answered in the agent's own window (e.g. the Claude app), it stops the hook script;
        /// the curl inside the script can stay open, so the connection does not close. Caught by checking the processes.
    private func watchProcesses() {
        guard processWatch == nil else { return }
        processWatch = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated { AgentApprovals.shared.checkProcesses() }
        }
    }

    private func checkProcesses() {
        let gone = queue.filter { request in
            request.hookProcesses.contains { pid in kill(pid, 0) != 0 && errno == ESRCH }
        }
        for request in gone { finish(request.id, decision: nil, answeredElsewhere: true) }
        if queue.isEmpty {
            processWatch?.invalidate()
            processWatch = nil
        }
    }

    private func watchClose(_ connection: NWConnection, id: UUID) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1024) { _, _, isComplete, error in
            MainActor.assumeIsolated {
                guard AgentApprovals.shared.connections[id] != nil else { return }
                if isComplete || error != nil {
                    AgentApprovals.shared.finish(id, decision: nil, answeredElsewhere: true)
                } else {
                    AgentApprovals.shared.watchClose(connection, id: id)
                }
            }
        }
    }

    private func finish(_ id: UUID, decision: Bool?, answeredElsewhere: Bool = false, answers: [String: String]? = nil) {
        timeouts.removeValue(forKey: id)?.cancel()
        let input = inputs.removeValue(forKey: id)
        waiters.removeValue(forKey: id)?.resume(returning: decision == true ? answers : nil)
        guard let index = queue.firstIndex(where: { $0.id == id }) else { return }
        let request = queue[index]
        if let connection = connections.removeValue(forKey: id) {
            if answeredElsewhere {
                connection.cancel()
            } else {
                                // Skipping a question with "Allow" without an answer makes no sense; with no answer the agent shows its own question.
                let decision = request.isQuestion && answers == nil && decision == true ? nil : decision
                var updated = input
                if let answers { updated?["answers"] = answers }
                respond(connection, body: Self.output(for: decision, agent: request.agent,
                                                      updatedInput: answers == nil ? nil : updated))
            }
        }
        if index == 0 { resetQuestionState() }
        let decisionText = decision.map { $0 ? "allow" : "deny" } ?? (answeredElsewhere ? "elsewhere" : "pass")
        logger.notice("decision: \(decisionText, privacy: .public)")
        withAnimation(.notchActivity) { queue.remove(at: index) }
        if !queue.isEmpty { present() }
        LiveActivityCenter.shared.approvalActive = !queue.isEmpty
    }

    private func present() {
        LiveActivityCenter.shared.approvalActive = true
        if AppSettings.shared.soundEffects { NSSound(named: "Funk")?.play() }
                // The open notch should not cover the question.
        NotchManager.shared.closeForAttention()
    }

    private func respond(_ connection: NWConnection, body: Data) {
        var response = Data("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n".utf8)
        response.append(body)
        connection.send(content: response, completion: .contentProcessed { _ in connection.cancel() })
    }

        /// Hook output; empty output means the agent shows its own question.
    private nonisolated static func output(for decision: Bool?, agent: CodingAgent, updatedInput: [String: Any]? = nil) -> Data {
        guard let decision else { return Data() }
        var result: [String: Any] = ["behavior": decision ? "allow" : "deny"]
        if !decision { result["message"] = "The user denied this request in Benek." }
        if decision, let updatedInput { result["updatedInput"] = updatedInput }
        let output: [String: Any] = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": result]]
        return (try? JSONSerialization.data(withJSONObject: output)) ?? Data()
    }

        /// A question from an AI tool over MCP (ask_user), shown with the same card as Claude Code's questions.
        /// Returns the answers keyed by question, or nil if the user skipped it or didn't answer in time.
    func ask(_ questions: [AgentQuestion], client: String, provider: AIProvider?,
             wait: TimeInterval = AgentApprovals.questionWaitSeconds) async -> [String: String]? {
        let agent: CodingAgent = switch provider {
        case .codex: .codex
        default: client.lowercased().contains("opencode") ? .opencode : .claude
        }
        let request = ApprovalRequest(agent: agent, tool: "AskUserQuestion", action: "", detail: "", project: nil,
                                      deadline: .now.addingTimeInterval(wait), questions: questions,
                                      total: wait, client: client, provider: provider)
        return await withCheckedContinuation { continuation in
            waiters[request.id] = continuation
            withAnimation(.notchActivity) { queue.append(request) }
            if queue.count == 1 { present() }
            timeouts[request.id] = Task { [id = request.id] in
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled else { return }
                AgentApprovals.shared.finish(id, decision: nil)
            }
        }
    }

        // MARK: - Summary

        /// What the tool wants to do, with a short detail.
    nonisolated static func describe(tool: String, input: Any?) -> (String, String) {
        let input = input as? [String: Any] ?? [:]
        func text(_ key: String) -> String? {
            if let string = input[key] as? String { return string }
            if let parts = input[key] as? [String] { return parts.joined(separator: " ") }
            return nil
        }
        let file = (text("file_path") ?? text("notebook_path") ?? text("path")).map { path in
            path.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~")
        }
        switch tool {
        case "Bash", "shell", "exec_command", "local_shell", "unified_exec":
            var command = text("command") ?? text("cmd") ?? ""
                        // Codex commands often arrive as ["bash", "-lc", "…"].
            if let range = command.range(of: #"^(/bin/)?(ba|z)?sh -l?c "#, options: .regularExpression) {
                command.removeSubrange(range)
            }
            return (String(localized: "Wants to run a command"), command)
        case "Edit", "MultiEdit", "apply_patch": return (String(localized: "Wants to edit a file"), file ?? patchFile(text("input") ?? text("patch")) ?? "")
        case "Write": return (String(localized: "Wants to write a file"), file ?? "")
        case "NotebookEdit": return (String(localized: "Wants to edit a notebook"), file ?? "")
        case "Read": return (String(localized: "Wants to read a file"), file ?? "")
        case "WebFetch": return (String(localized: "Wants to open a web page"), text("url") ?? "")
        case "WebSearch", "web_search": return (String(localized: "Wants to search the web"), text("query") ?? "")
        case "AskUserQuestion":
            let first = AgentQuestion.parse(input).first
            return (String(localized: "Asking a question"), first?.question ?? "")
        case "ExitPlanMode": return (String(localized: "Wants you to approve its plan"), "")
        default:
            if tool.hasPrefix("mcp__") {
                let parts = tool.split(separator: "_", omittingEmptySubsequences: true)
                let server = parts.count > 1 ? String(parts[1]) : tool
                let name = parts.dropFirst(2).joined(separator: "_")
                return (String(localized: "Wants to use a tool from \(server)"), name)
            }
            let summary = file ?? text("command") ?? text("url") ?? compact(input)
            return (String(localized: "Wants to use \(tool)"), summary)
        }
    }

    private nonisolated static func key(_ value: Any?) -> String {
        guard let value, JSONSerialization.isValidJSONObject([value]),
              let data = try? JSONSerialization.data(withJSONObject: [value], options: [.sortedKeys]) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

        /// Whether every field of the request is also the same in the later input (except the "answers" the agent added).
    nonisolated static func sameInput(_ pending: [String: Any], _ posted: [String: Any]) -> Bool {
        pending.allSatisfy { name, value in name == "answers" || key(value) == key(posted[name]) }
    }

    private nonisolated static func patchFile(_ patch: String?) -> String? {
        guard let patch, let line = patch.split(separator: "\n").first(where: { $0.hasPrefix("*** ") && $0.contains("File:") }) else { return nil }
        return line.components(separatedBy: "File:").last?.trimmingCharacters(in: .whitespaces)
    }

    private nonisolated static func compact(_ input: [String: Any]) -> String {
        guard !input.isEmpty, let data = try? JSONSerialization.data(withJSONObject: input, options: [.sortedKeys]) else { return "" }
        return String(decoding: data.prefix(300), as: UTF8.self)
    }

        // MARK: - Script

        /// Script the agent runs. If the app is closed it exits silently; the agent shows its own question.
    private nonisolated static func writeScript() throws {
        let script = """
        #!/bin/sh
        # Benek: shows Claude Code / Codex permission questions in the notch.
        # If the app is closed it writes nothing; the agent shows its own question.
        /usr/bin/curl -s --max-time \(Int(AgentHookInstaller.hookTimeout - 5)) \\
          --unix-socket "$HOME/Library/Application Support/\(AppIdentity.name)/approvals.sock" \\
          -H 'Content-Type: application/json' -H "X-Hook-PID: $$ $PPID" \\
          --data-binary @- "http://localhost/${1:-claude}" 2>/dev/null
        exit 0

        """
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        chmod(scriptURL.path, 0o755)
    }

        // MARK: - Preview

    func loadPreview(question: Bool = false, openCode: Bool = false) {
        resetQuestionState()
        if openCode {
            queue = [ApprovalRequest(agent: .opencode, tool: "Bash", action: String(localized: "Wants to run a command"),
                                     detail: "bun test --watch=false", project: "web", deadline: .now.addingTimeInterval(38))]
            LiveActivityCenter.shared.approvalActive = true
            return
        }
        if question {
            let questions = [
                AgentQuestion(question: PreviewSample.text("How should I ship the changes?", tr: "Değişiklikleri nasıl göndereyim?"), header: "PR", options: [
                    .init(label: PreviewSample.text("Open a PR to dev", tr: "dev'e PR aç"), detail: PreviewSample.text("Apply the plan as is and open a PR to dev", tr: "Planı olduğu gibi uygula, dev'e PR açılsın")),
                    .init(label: PreviewSample.text("Straight to main", tr: "Doğrudan main'e"), detail: PreviewSample.text("Push to main without a PR", tr: "PR açmadan main'e gönder")),
                    .init(label: PreviewSample.text("Not yet", tr: "Şimdilik gönderme"), detail: PreviewSample.text("Keep it local, I'll take a look", tr: "Yerelde bırak, ben bakacağım")),
                ], multiSelect: false),
                AgentQuestion(question: PreviewSample.text("Which tests should run?", tr: "Hangi testler çalışsın?"), header: "Test", options: [
                    .init(label: PreviewSample.text("Unit", tr: "Birim"), detail: ""), .init(label: PreviewSample.text("End-to-end", tr: "Uçtan uca"), detail: ""),
                ], multiSelect: true),
            ]
            queue = [ApprovalRequest(agent: .claude, tool: "AskUserQuestion", action: String(localized: "Asking a question"),
                                     detail: questions[0].question, project: "dev",
                                     deadline: .now.addingTimeInterval(96), questions: questions,
                                     total: Self.questionWaitSeconds)]
            LiveActivityCenter.shared.approvalActive = true
            return
        }
        queue = [
            ApprovalRequest(agent: .claude, tool: "Bash", action: String(localized: "Wants to run a command"),
                            detail: "git push origin main --force-with-lease && rm -rf build/dd && ./scripts/run.sh", project: "benek",
                            deadline: .now.addingTimeInterval(32)),
            ApprovalRequest(agent: .codex, tool: "apply_patch", action: String(localized: "Wants to edit a file"),
                            detail: "src/app.ts", project: "web", deadline: .now.addingTimeInterval(45)),
        ]
        LiveActivityCenter.shared.approvalActive = true
    }
}
