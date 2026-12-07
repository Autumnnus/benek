import SwiftUI

// MARK: - Open notch page

/// In the open notch: description field, progress of the running job, or its result.
struct PetCreatorPage: View {
    let vm: NotchViewModel
    @State private var creator = PetCreator.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "sparkles")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.yellow.mix(with: .white, by: 0.3))
                Text("New Pet with AI")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer(minLength: 8)
                if creator.phase == .idle && creator.installed.count > 1 {
                    AgentChoice(creator: creator)
                }
                Button {
                    if case .done = creator.phase { creator.reset() }
                    vm.close()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(.white.opacity(0.1)))
                }
                .buttonStyle(.plain)
                .help(Text("Close"))
            }
            Group {
                switch creator.phase {
                case .idle:
                    if creator.installed.isEmpty { NoAgentView(vm: vm) } else { DescribeView(vm: vm, creator: creator) }
                case .working:
                    WorkingView(creator: creator)
                case .done(let name):
                    ResultView(creator: creator, success: true, message: String(localized: "\(name) is here!"))
                case .failed(let reason):
                    ResultView(creator: creator, success: false, message: reason)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .onAppear { creator.refreshAgents() }
    }
}

private struct AgentChoice: View {
    @Bindable var creator: PetCreator

    var body: some View {
        Menu {
            ForEach(creator.installed) { agent in
                Button {
                    creator.agent = agent
                } label: {
                    if agent == creator.agent { Label(agent.name, systemImage: "checkmark") } else { Text(agent.name) }
                }
            }
        } label: {
            HStack(spacing: 4) {
                ProviderBadge(provider: creator.agent.provider, size: 14)
                Text(creator.agent.name)
                Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold))
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.white.opacity(0.8))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .fixedSize()
    }
}

private struct DescribeView: View {
    let vm: NotchViewModel
    @Bindable var creator: PetCreator
    @FocusState private var focused: Bool

    private var canCreate: Bool { !creator.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            field
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 9).fill(.white.opacity(0.09)))
            HStack(alignment: .center, spacing: 8) {
                Text(creator.agent.makesImages
                     ? "\(creator.agent.name) draws it in the background. It takes about 10–20 minutes."
                     : "\(creator.agent.name) draws it with code in the background. It takes a few minutes.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                PillButton(title: String(localized: "Create"), tint: canCreate ? .white : .white.opacity(0.3), text: .black, symbol: "sparkles") {
                    create()
                }
                .disabled(!canCreate)
            }
        }
        .onAppear { DispatchQueue.main.async { focused = true } }
    }

    private var placeholder: Text {
        Text("Describe your pet, e.g. a tiny red dragon that breathes fire")
    }

    @ViewBuilder
    private var field: some View {
        // The preview renderer cannot draw the AppKit-based text field; show the placeholder as plain text.
        if PreviewRenderer.isRendering {
            placeholder.font(.system(size: 13)).foregroundStyle(.white.opacity(0.35))
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            TextField("", text: $creator.text, prompt: placeholder.foregroundStyle(.white.opacity(0.35)))
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(.white)
                .focused($focused)
                .onSubmit(create)
        }
    }

    private func create() {
        guard canCreate else { return }
        creator.start()
        if creator.isWorking { vm.close() }
    }
}

private struct NoAgentView: View {
    let vm: NotchViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("To create pets here, install Codex or Claude Code and sign in. You can also make one step by step with ChatGPT or Gemini.")
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.7))
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                PillButton(title: String(localized: "Step-by-Step Guide…"), tint: .white, text: .black) {
                    vm.close()
                    PetAICreatorWindow.shared.show()
                }
            }
        }
    }
}

private struct WorkingView: View {
    let creator: PetCreator

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            PetCreatorThumbnail(image: creator.thumbnail, size: 66)
            VStack(alignment: .leading, spacing: 3) {
                Text(creator.request)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(creator.status ?? String(localized: "\(creator.runningAgent.name) is working on it…"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(progress(at: context.date))
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.45))
                }
                Spacer(minLength: 0)
                HStack {
                    Text("You can close this; the pet appears on your desktop when it’s ready.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.4))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    PillButton(title: String(localized: "Stop"), tint: .white.opacity(0.12), text: .white) { creator.cancel() }
                }
            }
        }
    }

    private func progress(at date: Date) -> String {
        let elapsed = PetCreatorTrailing.elapsed(since: creator.startedAt, now: date)
        switch creator.pictureCount {
        case 0: return elapsed
        case 1: return String(localized: "\(elapsed) · 1 picture")
        default: return String(localized: "\(elapsed) · \(creator.pictureCount) pictures")
        }
    }
}

private struct ResultView: View {
    let creator: PetCreator
    let success: Bool
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: success ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(success ? .green : .orange)
                Text(message)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Spacer()
                if success {
                    PillButton(title: String(localized: "Edit…"), tint: .white.opacity(0.12), text: .white) { creator.editCreated() }
                    PillButton(title: String(localized: "Make Another"), tint: .white, text: .black) {
                        creator.text = ""
                        creator.reset()
                    }
                } else {
                    PillButton(title: String(localized: "Show Log"), tint: .white.opacity(0.12), text: .white) { creator.revealFailedJob() }
                    PillButton(title: String(localized: "Try Again"), tint: .white, text: .black) {
                        creator.text = creator.request
                        creator.reset()
                    }
                }
            }
        }
    }
}

// MARK: - Closed notch

struct PetCreatorThumbnail: View {
    let image: CGImage?
    let size: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.22).fill(.white.opacity(0.08))
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.none)
                    .scaledToFit()
                    .padding(size * 0.06)
                    .transition(.opacity)
            } else {
                Image(systemName: "sparkles")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(.yellow.mix(with: .white, by: 0.3))
                    .symbolEffect(.pulse, options: .repeating)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22))
    }
}

struct PetCreatorLeading: View {
    @State private var creator = PetCreator.shared
    let iconSize: CGFloat

    var body: some View {
        switch creator.phase {
        case .done:
            Image(systemName: "pawprint.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.green)
                .symbolEffect(.bounce, options: .nonRepeating)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.orange)
        default:
            PetCreatorThumbnail(image: creator.thumbnail, size: iconSize - 2)
        }
    }
}

struct PetCreatorTrailing: View {
    @State private var creator = PetCreator.shared

    var body: some View {
        Group {
            switch creator.phase {
            case .done:
                Text("Pet ready")
                    .foregroundStyle(.green.mix(with: .white, by: 0.3))
            case .failed:
                Text("Didn’t work")
                    .foregroundStyle(.orange.mix(with: .white, by: 0.3))
            default:
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(Self.elapsed(since: creator.startedAt, now: context.date))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
        }
        .font(.system(size: 11.5, weight: .semibold))
        .lineLimit(1)
    }

    static func elapsed(since start: Date?, now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(start ?? now)))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

/// Line under the closed notch when finished.
struct PetCreatedBanner: View {
    @State private var creator = PetCreator.shared

    var body: some View {
        HStack(spacing: 8) {
            switch creator.phase {
            case .done(let name):
                Text("\(name) is here!")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 4)
                PillButton(title: String(localized: "Edit…"), tint: .white.opacity(0.12), text: .white) {
                    creator.editCreated()
                    creator.reset()
                }
            case .failed(let reason):
                Text(reason)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                PillButton(title: String(localized: "Show Log"), tint: .white.opacity(0.12), text: .white) { creator.revealFailedJob() }
            default:
                EmptyView()
            }
        }
        .padding(.bottom, 4)
    }
}
