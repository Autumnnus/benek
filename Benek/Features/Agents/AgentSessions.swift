import AppKit
import Observation
import OSLog
import SwiftUI

/// Working state of Claude Code and Codex. The event hooks installed together with the permission hook
/// (UserPromptSubmit, PostToolUse, Stop) report here: "working" when a request arrives, "done" when it finishes.
@Observable
final class AgentSessions {
    static let shared = AgentSessions()

    struct Session: Identifiable, Equatable {
        let id: String
        let agent: CodingAgent
        var project: String?
        var started: Date
        var lastEvent: Date
        var steps = 0
        /// The latest thing it did, like "Running a command".
        var action = String(localized: "Thinking")
        /// Background work (e.g. background subagents) the main conversation is waiting for after its turn ended.
        var waitingOn = 0
    }

    struct Finished: Equatable, Identifiable {
        var id = UUID()
        let agent: CodingAgent
        let project: String?
        let duration: TimeInterval
        let steps: Int
        var ended = Date.now
    }

    private(set) var working: [Session] = []
    private(set) var finished: Finished?
    /// Recently finished jobs shown on the home page (newest first).
    private(set) var recent: [Finished] = []
    /// A finished job stays on the home page for this long.
    static let recentFor: TimeInterval = 30 * 60

    /// Jobs shorter than this are not reported as "done" (so quick Q&A does not add noise).
    static let minimumDuration: TimeInterval = 20
    /// Interrupted (esc) jobs do not send Stop; if there is no sound for this long, it no longer counts as working.
    static let staleAfter: TimeInterval = 10 * 60
    /// A job waiting for background agents can be quiet for longer.
    static let staleWaitingAfter: TimeInterval = 60 * 60

    /// Background subagents a Claude Code session launched and that have not finished yet (session → agent IDs).
    /// Only used when the agent's Stop event does not list its background tasks itself.
    @ObservationIgnored private var launched: [String: Set<String>] = [:]

    @ObservationIgnored private var sweep: Timer?
    private let logger = Logger(subsystem: AppIdentity.subsystem, category: "approvals")

    var current: Session? { working.first }

    func record(event: String, json: [String: Any], agent: CodingAgent) {
        let id = json["session_id"] as? String ?? "\(agent.rawValue)-default"
        let project = (json["cwd"] as? String).map { URL(fileURLWithPath: $0).lastPathComponent }
        let now = Date.now
        switch event {
        case "UserPromptSubmit":
            var session = Session(id: id, agent: agent, project: project, started: now, lastEvent: now)
            if let index = working.firstIndex(where: { $0.id == id }) {
                session.started = working[index].started
                session.steps = working[index].steps
                working[index] = session
            } else {
                working.append(session)
            }
        case "SubagentStop":
            if let agentID = json["agent_id"] as? String { launched[id]?.remove(agentID) }
            if let index = working.firstIndex(where: { $0.id == id }) { working[index].lastEvent = now }
        case "PostToolUse", "PermissionRequest":
            let tool = json["tool_name"] as? String ?? ""
            if event == "PostToolUse", tool == "Agent" || tool == "Task",
               let response = json["tool_response"] as? [String: Any], response["status"] as? String == "async_launched",
               let agentID = response["agentId"] as? String {
                launched[id, default: []].insert(agentID)
            }
            if let index = working.firstIndex(where: { $0.id == id }) {
                working[index].lastEvent = now
                working[index].steps += event == "PostToolUse" ? 1 : 0
                working[index].action = Self.label(tool: tool, input: json["tool_input"])
                if working[index].project == nil { working[index].project = project }
            } else {
                // If the app was opened mid-job.
                working.append(Session(id: id, agent: agent, project: project, started: now, lastEvent: now,
                                       steps: 1, action: Self.label(tool: tool, input: json["tool_input"])))
            }
        case "Stop":
            // Claude Code wakes the main conversation each time a background agent reports back, and every such
            // turn ends with Stop. The job is only done when nothing is left running in the background.
            let pending = Self.pendingBackground(json) ?? launched[id]?.count ?? 0
            if pending > 0 {
                if let index = working.firstIndex(where: { $0.id == id }) {
                    working[index].lastEvent = now
                    working[index].waitingOn = pending
                    working[index].action = String(localized: "Waiting for background tasks")
                } else {
                    working.append(Session(id: id, agent: agent, project: project, started: now, lastEvent: now,
                                           action: String(localized: "Waiting for background tasks"), waitingOn: pending))
                }
                break
            }
            launched[id] = nil
            guard let index = working.firstIndex(where: { $0.id == id }) else { return }
            let session = working.remove(at: index)
            let duration = now.timeIntervalSince(session.started)
            let done = Finished(agent: agent, project: session.project ?? project, duration: duration, steps: session.steps)
            if duration >= Self.minimumDuration {
                recent.removeAll { now.timeIntervalSince($0.ended) > Self.recentFor }
                recent.insert(done, at: 0)
                recent = Array(recent.prefix(4))
            }
            if AppSettings.shared.agentDoneAlert, duration >= Self.minimumDuration {
                finished = done
                if AppSettings.shared.soundEffects { NSSound(named: "Glass")?.play() }
                LiveActivityCenter.shared.show(.agentDone, for: 6)
            }
        default:
            return
        }
        // Only the event name and count; no command or prompt content is logged.
        logger.notice("agent event: \(event, privacy: .public) \(agent.rawValue, privacy: .public) working=\(self.working.count)")
        update()
    }

    private func update() {
        let active = AppSettings.shared.agentActivity && !working.isEmpty
        if LiveActivityCenter.shared.agentWorkingActive != active {
            withAnimation(.notchActivity) { LiveActivityCenter.shared.agentWorkingActive = active }
        }
        if working.isEmpty {
            sweep?.invalidate()
            sweep = nil
        } else if sweep == nil {
            sweep = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
                MainActor.assumeIsolated { AgentSessions.shared.dropStale() }
            }
        }
    }

    private func dropStale() {
        let before = working.count
        working.removeAll { session in
            Date.now.timeIntervalSince(session.lastEvent) > (session.waitingOn > 0 ? Self.staleWaitingAfter : Self.staleAfter)
        }
        let ids = Set(working.map(\.id))
        launched = launched.filter { ids.contains($0.key) }
        if working.count != before { update() }
    }

    /// Unfinished agents in the `background_tasks` list Claude Code sends with Stop; nil if the list is not there.
    /// Background commands (a dev server, a watcher) can run for hours and do not hold the done alert back.
    nonisolated static func pendingBackground(_ json: [String: Any]) -> Int? {
        guard let tasks = json["background_tasks"] as? [[String: Any]] else { return nil }
        let finished: Set<String> = ["completed", "failed", "killed", "cancelled", "canceled", "stopped", "done", "error"]
        let commands = ["bash", "shell", "monitor", "cron", "command"]
        return tasks.filter { task in
            let type = (task["type"] as? String ?? "").lowercased()
            return !finished.contains((task["status"] as? String ?? "").lowercased())
                && !commands.contains { type.contains($0) }
        }.count
    }

    /// When the setting changes.
    func refresh() { update() }

    /// The tool's short name in the present tense.
    nonisolated static func label(tool: String, input: Any?) -> String {
        switch tool {
        case "Bash", "shell", "exec_command", "local_shell", "unified_exec":
            let command = ((input as? [String: Any])?["command"] as? String) ?? ""
            if command.contains("test") { return String(localized: "Running tests") }
            if command.contains("build") || command.contains("xcodebuild") { return String(localized: "Building") }
            return String(localized: "Running a command")
        case "Edit", "MultiEdit", "apply_patch", "NotebookEdit": return String(localized: "Editing code")
        case "Write": return String(localized: "Writing a file")
        case "Read": return String(localized: "Reading a file")
        case "Grep", "Glob", "LS": return String(localized: "Searching code")
        case "WebFetch", "WebSearch", "web_search": return String(localized: "Searching the web")
        case "Task", "Agent": return String(localized: "Running a subagent")
        case "TodoWrite", "update_plan": return String(localized: "Planning")
        default: return tool.hasPrefix("mcp__") ? String(localized: "Using a tool") : String(localized: "Working")
        }
    }

    /// For tight spaces: "4 min", "1 h 12 min".
    static func shortDuration(_ seconds: TimeInterval) -> String {
        let minutes = max(1, Int(seconds) / 60)
        if minutes < 60 { return String(localized: "\(minutes) min") }
        return String(localized: "\(minutes / 60) h \(minutes % 60) min")
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        if total < 60 { return String(localized: "\(total) s") }
        if total < 3600 { return String(localized: "\(total / 60) min \(total % 60) s") }
        return String(localized: "\(total / 3600) h \(total % 3600 / 60) min")
    }

    // MARK: - Preview

    func clearPreview() {
        working = []
        recent = []
    }

    func loadPreview(done: Bool, home: Bool = false) {
        if home {
            working = [
                Session(id: "a", agent: .claude, project: "benek", started: .now.addingTimeInterval(-134),
                        lastEvent: .now, steps: 12, action: String(localized: "Editing code")),
            ]
            recent = [Finished(agent: .codex, project: "web", duration: 312, steps: 27, ended: .now.addingTimeInterval(-240)),
                      Finished(agent: .claude, project: "website", duration: 1490, steps: 64, ended: .now.addingTimeInterval(-1100))]
            return
        }
        if done {
            working = []
            finished = Finished(agent: .claude, project: "benek", duration: 312, steps: 27)
        } else {
            working = [
                Session(id: "a", agent: .claude, project: "benek", started: .now.addingTimeInterval(-134),
                        lastEvent: .now, steps: 12, action: String(localized: "Editing code")),
                Session(id: "b", agent: .codex, project: "web", started: .now.addingTimeInterval(-40), lastEvent: .now),
            ]
        }
        LiveActivityCenter.shared.agentWorkingActive = !working.isEmpty
    }
}

// MARK: - Closed notch

/// Left wing: the agent's badge and an orange dot that pulses like a heartbeat (layer animation; see `LayerPulse`).
struct AgentWorkingLeading: View {
    @State private var sessions = AgentSessions.shared
    let iconSize: CGFloat

    var body: some View {
        if let session = sessions.current {
            ZStack(alignment: .bottomTrailing) {
                AgentBadge(agent: session.agent, size: iconSize - 4)
                LayerPulse(pulse: .symbol) {
                    Image(systemName: "circle.fill")
                        .font(.system(size: 6.5, weight: .bold))
                        .foregroundStyle(.orange)
                }
                .background(Circle().fill(.black).padding(-1.5))
                .offset(x: 2.5, y: 2.5)
            }
        }
    }
}

/// Right wing: elapsed time, and the count when several agents are working.
struct AgentWorkingTrailing: View {
    @State private var sessions = AgentSessions.shared

    var body: some View {
        if let session = sessions.current {
            HStack(spacing: 5) {
                if sessions.working.count > 1 {
                    Text("+\(sessions.working.count - 1)")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.7))
                        .padding(.horizontal, 5)
                        .frame(height: 15)
                        .background(Capsule().fill(.white.opacity(0.14)))
                }
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let elapsed = Int(context.date.timeIntervalSince(session.started))
                    Text(String(format: "%d:%02d", elapsed / 60, elapsed % 60))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
            .help("\(session.agent.name) · \(session.project ?? "") · \(session.action)")
        }
    }
}

struct AgentDoneLeading: View {
    @State private var sessions = AgentSessions.shared
    let iconSize: CGFloat

    var body: some View {
        if let finished = sessions.finished {
            ZStack(alignment: .bottomTrailing) {
                AgentBadge(agent: finished.agent, size: iconSize - 4)
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white, .green)
                    .offset(x: 3, y: 3)
            }
        }
    }
}

struct AgentDoneTrailing: View {
    var body: some View {
        Text("Done")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.green.mix(with: .white, by: 0.3))
            .symbolEffect(.bounce, options: .nonRepeating)
    }
}

/// Bottom row: which project, how long it took.
struct AgentDoneBanner: View {
    @State private var sessions = AgentSessions.shared

    var body: some View {
        if let finished = sessions.finished {
            HStack(spacing: 5) {
                Image(systemName: "folder.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.white.opacity(0.45))
                Text(finished.project ?? finished.agent.name)
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .layoutPriority(1)
                Text("· \(AgentSessions.duration(finished.duration))")
                    .foregroundStyle(.white.opacity(0.6))
                    .fixedSize()
                if finished.steps > 0 {
                    Text("· \(finished.steps) steps")
                        .foregroundStyle(.white.opacity(0.45))
                        .fixedSize()
                }
            }
            .font(.system(size: 11, weight: .medium))
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 4)
        }
    }
}

// MARK: - Home page

/// Agent jobs that are running or recently finished on the home page: project, status and duration (no details).
struct HomeAgentsWidget: View {
    @State private var sessions = AgentSessions.shared
    /// Maximum number of rows to show.
    var limit = 3

    private enum Row: Identifiable {
        case working(AgentSessions.Session)
        case done(AgentSessions.Finished)
        var id: String {
            switch self {
            case .working(let session): "w-\(session.id)"
            case .done(let finished): "d-\(finished.id)"
            }
        }
    }

    static func hasContent(at date: Date = .now) -> Bool {
        let sessions = AgentSessions.shared
        return !sessions.working.isEmpty
            || sessions.recent.contains { date.timeIntervalSince($0.ended) < AgentSessions.recentFor }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let rows = rows(at: context.date)
            VStack(alignment: .leading, spacing: 3) {
                ForEach(rows.prefix(limit)) { row in
                    rowView(row, now: context.date)
                }
                if rows.count > limit {
                    Text("+\(rows.count - limit) more")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.4))
                        .padding(.leading, 22)
                }
            }
        }
    }

    private func rows(at date: Date) -> [Row] {
        sessions.working.map(Row.working)
            + sessions.recent.filter { date.timeIntervalSince($0.ended) < AgentSessions.recentFor }.map(Row.done)
    }

    @ViewBuilder
    private func rowView(_ row: Row, now: Date) -> some View {
        switch row {
        case .working(let session):
            line(agent: session.agent, project: session.project) {
                LayerPulse(pulse: .symbol) {
                    Image(systemName: "circle.fill")
                        .font(.system(size: 6, weight: .bold))
                        .foregroundStyle(.orange)
                }
            } trailing: {
                let elapsed = Int(now.timeIntervalSince(session.started))
                Text(String(format: "%d:%02d", elapsed / 60, elapsed % 60))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .help(session.agent.name + " · " + session.action)
        case .done(let finished):
            line(agent: finished.agent, project: finished.project) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white, .green)
            } trailing: {
                Text(AgentSessions.shortDuration(finished.duration))
                    .foregroundStyle(.white.opacity(0.5))
            }
            .help(String(localized: "\(finished.agent.name) finished \(finished.ended.formatted(.relative(presentation: .named)))"))
        }
    }

    private func line(agent: CodingAgent, project: String?, @ViewBuilder status: () -> some View,
                      @ViewBuilder trailing: () -> some View) -> some View {
        HStack(spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                AgentBadge(agent: agent, size: 15)
                status()
                    .background(Circle().fill(.black).padding(-1.5))
                    .offset(x: 2.5, y: 2.5)
            }
            .frame(width: 16, height: 16)
            Text(project ?? agent.name)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.8))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 4)
            trailing()
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .fixedSize()
        }
        .frame(height: 18)
    }
}
