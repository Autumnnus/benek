import SwiftUI

// MARK: - Closed notch

struct AgentControlLeading: View {
    @State private var control = AgentControl.shared
    let iconSize: CGFloat

    var body: some View {
        if let note = control.shown, let symbol = note.symbol {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(note.tint.color)
        } else if let provider = control.shown?.provider {
            ProviderBadge(provider: provider, size: iconSize - 4)
        } else if control.shown?.client == "OpenCode" {
            AgentBadge(agent: .opencode, size: iconSize - 4)
        } else {
            Image(systemName: "sparkles")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.yellow.mix(with: .white, by: 0.3))
        }
    }
}

struct AgentControlTrailing: View {
    @State private var control = AgentControl.shared

    var body: some View {
        if let progress = control.shown?.progress {
            if progress >= 0 {
                Text(progress, format: .percent.precision(.fractionLength(0)))
                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.85))
                    .contentTransition(.numericText())
            } else {
                LayerPulse(pulse: .symbol) {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
        } else {
            Text(control.shown?.title ?? "")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
    }
}

extension AgentControl.NoticeTint {
    var color: Color {
        switch self {
        case .plain: .white.opacity(0.85)
        case .success: .green
        case .warning: .yellow
        case .error: .red
        }
    }
}

/// The row underneath: who did what and Undo, a message, or the progress of the work.
struct AgentControlBanner: View {
    @State private var control = AgentControl.shared

    var body: some View {
        if let notice = control.shown {
            HStack(spacing: 8) {
                if let progress = notice.progress {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(notice.summary.isEmpty ? notice.title : "\(notice.title) · \(notice.summary)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.8))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        ProgressBar(value: progress)
                    }
                } else {
                    Text(notice.summary.isEmpty ? notice.client : "\(notice.client): \(notice.summary)")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(notice.summary)
                }
                Spacer(minLength: 4)
                if notice.undo != nil {
                    PillButton(title: String(localized: "Undo"), tint: .white.opacity(0.12), text: .white, symbol: "arrow.uturn.backward") {
                        control.performNoticeAction()
                    }
                }
            }
            .padding(.bottom, 4)
        }
    }
}

/// Thin bar for show_progress; a value below zero (length of the work unknown) makes the whole bar breathe.
private struct ProgressBar: View {
    let value: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.14))
                if value >= 0 {
                    Capsule().fill(.white.opacity(0.85))
                        .frame(width: max(4, proxy.size.width * min(1, value)))
                        .animation(.smooth, value: value)
                } else {
                    // Length unknown: the whole bar breathes. Core Animation does it, so the app stays idle (see LayerPulse).
                    LayerPulse(pulse: .easeInOut(low: 0.25, duration: 0.9)) {
                        Capsule().fill(.white.opacity(0.7))
                    }
                }
            }
        }
        .frame(height: 4)
    }
}

// MARK: - Settings

/// Settings › AI Agents: approvals from coding agents, and Benek's MCP server that lets AI tools use the notch.
struct AgentSettings: View {
    var body: some View {
        Form {
            Section {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(.cyan)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Benek works with your AI agents")
                            .font(.headline)
                        Text("Approve commands, follow long tasks, and answer an agent’s questions right from the notch. Connected over MCP, agents can also show progress, hand you files, start timers, and set up Benek for you.")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 4)
            }
            AgentApprovalSettingsSection()
            AgentControlSettingsSection()
            AgentCapabilitiesSection()
            AgentPromptExamplesSection()
        }
    }
}

struct AgentControlSettingsSection: View {
    @Bindable private var settings = AppSettings.shared
    @State private var connected: Set<AgentConnector.Tool> = Set(AgentConnector.Tool.allCases.filter { AgentConnector.isConnected($0) })
    @State private var busy: AgentConnector.Tool?
    @State private var failures: [AgentConnector.Tool: String] = [:]
    @State private var copied = false

    var body: some View {
        Section {
            ForEach(AgentConnector.Tool.allCases) { tool in
                HStack(spacing: 8) {
                    if let provider = tool.provider {
                        ProviderBadge(provider: provider, size: 20)
                    } else {
                        AgentBadge(agent: .opencode, size: 20)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(tool.name)
                        Text(status(tool)).font(.caption).foregroundStyle(failures[tool] != nil ? .red : .secondary)
                    }
                    Spacer()
                    if busy == tool {
                        ProgressView().controlSize(.small)
                    } else if connected.contains(tool) {
                        Button("Disconnect") { set(tool, false) }
                    } else {
                        Button("Connect") { set(tool, true) }
                            .disabled(!AgentConnector.isPresent(tool))
                    }
                }
            }
            HStack(spacing: 8) {
                Image(systemName: "puzzlepiece.extension")
                    .font(.system(size: 13))
                    .frame(width: 20)
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Other apps")
                    Text("Cursor, Zed, Claude Desktop, or any app that supports MCP").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(copied ? String(localized: "Copied") : String(localized: "Copy Setup")) { copySetup() }
            }
            Toggle("Let AI tools control Benek", isOn: $settings.agentControlEnabled).settingsAnchor("agentControlEnabled")
            Toggle("Let them read my calendar, clipboard history, and notifications", isOn: $settings.agentPersonalData)
                .settingsAnchor("agentPersonalData")
                .disabled(!settings.agentControlEnabled)
        } header: {
            Text("MCP server")
        } footer: {
            Text("Connecting adds Benek to the tool’s list of MCP servers; it applies to new sessions. If “Let AI tools control Benek” is off, Benek asks the first time a tool wants to use it. Reading your calendar, clipboard history, and notifications needs its own permission, and privacy settings are always off-limits. Every change an agent makes shows up in the notch with an Undo button.")
        }
    }

    private func status(_ tool: AgentConnector.Tool) -> String {
        if let failure = failures[tool] { return failure }
        if connected.contains(tool) { return String(localized: "Connected — applies to new sessions") }
        return AgentConnector.isPresent(tool) ? String(localized: "Not connected") : String(localized: "Not found on this Mac")
    }

    private func set(_ tool: AgentConnector.Tool, _ on: Bool) {
        busy = tool
        Task {
            let failure = await AgentConnector.set(tool, connected: on)
            failures[tool] = failure
            connected = Set(AgentConnector.Tool.allCases.filter { AgentConnector.isConnected($0) })
                        // Connecting means they want to use it.
            if on && failure == nil { settings.agentControlEnabled = true }
            busy = nil
        }
    }

    /// The JSON most MCP apps accept in their settings ("mcpServers").
    private func copySetup() {
        let setup: [String: Any] = ["mcpServers": [AgentConnector.serverName: ["command": AgentConnector.executable, "args": ["--mcp"]]]]
        guard let data = try? JSONSerialization.data(withJSONObject: setup, options: [.prettyPrinted, .withoutEscapingSlashes]) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(String(decoding: data, as: UTF8.self), forType: .string)
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            copied = false
        }
    }
}

/// What a connected agent can do, in plain words.
private struct AgentCapabilitiesSection: View {
    var body: some View {
        Section {
            capability("rectangle.topthird.inset.filled", "Notch messages and progress",
                       "A progress bar while a long task runs, and a note when it’s done or something needs you.")
            capability("questionmark.bubble", "Questions in the notch",
                       "Quick multiple-choice questions you can answer without switching to the agent.")
            capability("tray.and.arrow.down", "Files, timers, and music",
                       "Puts files it made on the Shelf, starts timers, and plays or pauses music.")
            capability("gauge.with.dots.needle.50percent", "Mac status",
                       "CPU, memory, battery, and which apps used the most over the last hour.")
            capability("slider.horizontal.3", "Settings and pets",
                       "Changes Benek’s settings for you, and designs, edits, and installs desktop pets.")
            capability("person.badge.key", "Calendar, clipboard, and notifications",
                       "Only with the separate permission above.")
        } header: {
            Text("What agents can do")
        }
    }

    private func capability(_ symbol: String, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Things to ask a connected agent, with a copy button each.
private struct AgentPromptExamplesSection: View {
    @State private var copied: String?

    private var examples: [String] {
        [
            String(localized: "Run the tests and show the progress in the notch. Ask me in the notch before you push."),
            String(localized: "Why is my Mac so slow? Check which apps used the most in the last hour."),
            String(localized: "Make the release build and put the .dmg on the Benek shelf."),
            String(localized: "Set a 25-minute timer called Focus and pause my music."),
            String(localized: "Show lyrics in the notch and make the pet a bit bigger."),
        ]
    }

    var body: some View {
        Section {
            ForEach(examples, id: \.self) { example in
                HStack(spacing: 8) {
                    Text("“\(example)”")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(example, forType: .string)
                        copied = example
                    } label: {
                        Image(systemName: copied == example ? "checkmark" : "doc.on.doc")
                    }
                    .buttonStyle(.borderless)
                    .help(String(localized: "Copy"))
                }
            }
        } header: {
            Text("Try asking")
        }
    }
}
