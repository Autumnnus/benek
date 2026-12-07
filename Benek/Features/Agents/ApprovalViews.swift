import SwiftUI

/// Left wing: agent badge and name.
struct ApprovalLeading: View {
    @State private var approvals = AgentApprovals.shared
    let iconSize: CGFloat

    var body: some View {
        if let request = approvals.current {
            HStack(spacing: 6) {
                if let provider = request.provider {
                    ProviderBadge(provider: provider, size: iconSize - 4)
                } else if request.client != nil && request.agent != .opencode {
                    Image(systemName: "sparkles").font(.system(size: 12, weight: .semibold)).foregroundStyle(.cyan)
                } else {
                    AgentBadge(agent: request.agent, size: iconSize - 4)
                }
                Text(request.client ?? request.agent.name)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
            }
        }
    }
}

/// Right wing: remaining-time ring and number of pending questions.
struct ApprovalTrailing: View {
    @State private var approvals = AgentApprovals.shared

    var body: some View {
        if let request = approvals.current {
            HStack(spacing: 6) {
                if approvals.queue.count > 1 {
                    Text("+\(approvals.queue.count - 1)")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.7))
                        .padding(.horizontal, 5)
                        .frame(height: 15)
                        .background(Capsule().fill(.white.opacity(0.14)))
                        .fixedSize()
                }
                Text(request.isQuestion ? questionTitle(request) : String(localized: "Approve?"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(request.isQuestion ? Color.cyan.mix(with: .white, by: 0.35) : .orange.mix(with: .white, by: 0.3))
                    .lineLimit(1)
                    .layoutPriority(1)
                    .contentTransition(.numericText())
                CountdownRing(deadline: request.deadline, total: request.total)
                    .id(request.id)
            }
        }
    }
}

private func questionTitle(_ request: ApprovalRequest) -> String {
    let count = request.questions.count
    return count > 1 ? String(localized: "Question \(AgentApprovals.shared.questionStep + 1)/\(count)")
        : String(localized: "Asking a question")
}

private struct CountdownRing: View {
    let deadline: Date
    let total: TimeInterval

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let left = max(0, deadline.timeIntervalSince(context.date))
            ZStack {
                Circle().stroke(.white.opacity(0.15), lineWidth: 2)
                Circle()
                    .trim(from: 0, to: left / total)
                    .stroke(left < 10 ? Color.orange : .white.opacity(0.7),
                            style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 1), value: left)
                Text("\(Int(left.rounded(.up)))")
                    .font(.system(size: 7.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.8))
            }
            .frame(width: 17, height: 17)
        }
    }
}

/// Bottom row: what it asks for, the project, and Allow / Deny buttons.
struct ApprovalBanner: View {
    @State private var approvals = AgentApprovals.shared

    var body: some View {
        if let request = approvals.current, request.isQuestion, let question = approvals.currentQuestion {
            QuestionCard(request: request, question: question)
                .id("\(request.id)-\(approvals.questionStep)")
                .transition(.blurFade)
        } else if let request = approvals.current {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(request.action)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(1)
                        .layoutPriority(1)
                    if let project = request.project {
                        Label(project, systemImage: "folder.fill")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.45))
                            .labelStyle(CompactLabelStyle())
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    ApprovalButton(title: String(localized: "Hide"), style: .plain,
                                   help: String(localized: "Hide this card and answer in the agent’s own window")) {
                        approvals.decide(request.id, allow: nil)
                    }
                    ApprovalButton(title: String(localized: "Deny"), style: .deny) {
                        approvals.decide(request.id, allow: false)
                    }
                    ApprovalButton(title: String(localized: "Allow"), style: .allow) {
                        approvals.decide(request.id, allow: true)
                    }
                }
                Text(request.detail.isEmpty ? request.tool : request.detail)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(0.08)))
                    .help(request.detail)
            }
            .id(request.id)
            .transition(.blurFade)
        }
    }
}

private struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.font(.system(size: 8))
            configuration.title
        }
    }
}

private struct ApprovalButton: View {
    enum Style { case plain, deny, allow }
    let title: String
    let style: Style
    var help: String?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: .bold))
                .lineLimit(1)
                // The button label is never truncated; when space is tight, the command name next to it is shortened.
                .fixedSize()
                .foregroundStyle(style == .allow ? Color.black : .white.opacity(style == .plain ? 0.6 : 0.9))
                .padding(.horizontal, style == .plain ? 6 : 10)
                .frame(height: 22)
                .background(Capsule().fill(fill.opacity(hovering ? 1 : 0.85)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help ?? title)
    }

    private var fill: Color {
        switch style {
        case .plain: .white.opacity(hovering ? 0.1 : 0)
        case .deny: .red.opacity(0.55)
        case .allow: .green.mix(with: .white, by: 0.15)
        }
    }
}

/// AskUserQuestion: the question, options (answered on click) and, in the bottom row, Terminal / Back / Send.
struct QuestionCard: View {
    @State private var approvals = AgentApprovals.shared
    let request: ApprovalRequest
    let question: AgentQuestion

    static let rowHeight: CGFloat = 22
    static let rowSpacing: CGFloat = 3

    /// Card height (the area added below the notch).
    static func height(for question: AgentQuestion) -> CGFloat {
        let rows = CGFloat(question.options.count)
        return 32 + rows * rowHeight + max(0, rows - 1) * rowSpacing + 8 + 22 + 4
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if !question.header.isEmpty {
                    Text(question.header)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.cyan.mix(with: .white, by: 0.4))
                        .padding(.horizontal, 5)
                        .frame(height: 15)
                        .background(Capsule().fill(.cyan.opacity(0.18)))
                        .fixedSize()
                }
                Text(question.question)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(question.question)
                Spacer(minLength: 0)
            }
            .frame(height: 32, alignment: .topLeading)

            VStack(spacing: Self.rowSpacing) {
                ForEach(Array(question.options.enumerated()), id: \.offset) { index, option in
                    OptionRow(index: index, option: option, multi: question.multiSelect,
                              selected: approvals.questionSelection.contains(option.label)) {
                        approvals.choose(option.label)
                    }
                }
            }

            HStack(spacing: 6) {
                if let project = request.project {
                    Label(project, systemImage: "folder.fill")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.4))
                        .labelStyle(CompactLabelStyle())
                        .lineLimit(1)
                }
                if question.multiSelect {
                    Text("You can choose more than one")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.4))
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                ApprovalButton(title: String(localized: "Hide"), style: .plain,
                               help: request.client == nil ? String(localized: "Hide this card and answer the question in the agent’s own window")
                                   : String(localized: "Skip this question")) {
                    approvals.decide(request.id, allow: nil)
                }
                if approvals.questionStep > 0 {
                    ApprovalButton(title: String(localized: "Back"), style: .plain, help: String(localized: "Previous question")) { approvals.previousQuestion() }
                }
                if question.multiSelect {
                    let last = approvals.questionStep + 1 == request.questions.count
                    ApprovalButton(title: last ? String(localized: "Submit") : String(localized: "Next"), style: .allow) { approvals.confirmSelection() }
                        .disabled(approvals.questionSelection.isEmpty)
                        .opacity(approvals.questionSelection.isEmpty ? 0.45 : 1)
                }
            }
            .frame(height: 22)
            .padding(.top, 8)
        }
    }
}

private struct OptionRow: View {
    let index: Int
    let option: AgentQuestion.Option
    let multi: Bool
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                ZStack {
                    if multi {
                        Image(systemName: selected ? "checkmark.square.fill" : "square")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(selected ? Color.cyan : .white.opacity(0.5))
                    } else {
                        Text("\(index + 1)")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.white.opacity(hovering ? 0.95 : 0.6))
                            .frame(width: 15, height: 15)
                            .background(Circle().fill(.white.opacity(hovering ? 0.22 : 0.12)))
                    }
                }
                .frame(width: 16)
                Text(option.label)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
                    .layoutPriority(1)
                if !option.detail.isEmpty {
                    Text(option.detail)
                        .font(.system(size: 10, weight: .regular))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .frame(height: QuestionCard.rowHeight)
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(selected ? Color.cyan.opacity(0.2) : .white.opacity(hovering ? 0.14 : 0.07)))
            .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(option.detail.isEmpty ? option.label : "\(option.label) — \(option.detail)")
    }
}
