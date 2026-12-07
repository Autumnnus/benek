import SwiftUI

// MARK: - Closed notch

struct AgentControlLeading: View {
    @State private var control = AgentControl.shared
    let iconSize: CGFloat

    var body: some View {
        if let provider = control.notice?.provider {
            ProviderBadge(provider: provider, size: iconSize - 4)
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
        Text(control.notice?.title ?? "")
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.white.opacity(0.85))
            .lineLimit(1)
            .minimumScaleFactor(0.85)
    }
}

/// The row underneath: who changed what, and Undo.
struct AgentControlBanner: View {
    @State private var control = AgentControl.shared

    var body: some View {
        if let notice = control.notice {
            HStack(spacing: 8) {
                Text("\(notice.client): \(notice.summary)")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(1)
                    .truncationMode(.tail)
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

// MARK: - Settings

struct AgentControlSettingsSection: View {
    @Bindable private var settings = AppSettings.shared
    @State private var connected: Set<AgentConnector.Tool> = Set(AgentConnector.Tool.allCases.filter { AgentConnector.isConnected($0) })
    @State private var busy: AgentConnector.Tool?
    @State private var failures: [AgentConnector.Tool: String] = [:]

    var body: some View {
        Section {
            Toggle("Let AI tools control Benek", isOn: $settings.agentControlEnabled).settingsAnchor("agentControlEnabled")
            ForEach(AgentConnector.Tool.allCases) { tool in
                HStack(spacing: 8) {
                    ProviderBadge(provider: tool.provider, size: 20)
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
        } header: {
            Text("AI tools")
        } footer: {
            Text("Connect Claude Code, Codex, or Antigravity, then just ask them, for example “show lyrics in the notch” or “make me a purple octopus pet”. They can read and change settings and create, edit, and choose pets; privacy settings stay off-limits. Every change shows up in the notch with an Undo button. Connecting adds Benek to the tool’s list of MCP servers; it applies to new sessions.")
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
}
