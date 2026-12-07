import SwiftUI

struct TimerRing: View {
    var size: CGFloat
    var lineWidth: CGFloat = 2.5
    private let timer = TimerController.shared

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.25)) { context in
            ZStack {
                Circle().stroke(.orange.opacity(0.25), lineWidth: lineWidth)
                Circle()
                    .trim(from: 0, to: 1 - timer.progress(at: context.date))
                    .stroke(.orange, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
        .frame(width: size, height: size)
    }
}

struct TimerCountdownText: View {
    private let timer = TimerController.shared

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            Text(timer.remaining(at: context.date).rounded(.up).timeString)
                .monospacedDigit()
                .contentTransition(.numericText(countsDown: true))
        }
    }
}

struct TimerPage: View {
    @State private var timer = TimerController.shared
    private let presets = [1, 3, 5, 10, 15, 25, 45, 60]

    var body: some View {
        HStack(spacing: 22) {
            ZStack {
                TimelineView(.animation(minimumInterval: 0.1)) { context in
                    let progress = timer.isActive ? timer.progress(at: context.date) : 0
                    ZStack {
                        Circle().stroke(.white.opacity(0.08), lineWidth: 7)
                        Circle()
                            .trim(from: 0, to: timer.isActive ? 1 - progress : 1)
                            .stroke(AngularGradient(colors: [.orange, .yellow, .orange], center: .center),
                                    style: StrokeStyle(lineWidth: 7, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .opacity(timer.isActive ? 1 : 0.35)
                    }
                }
                VStack(spacing: 2) {
                    TimerCountdownText()
                        .font(.system(size: 24, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                    Text(timer.isPaused ? "Paused" : (timer.isRunning ? "Remaining" : "Ready"))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            .frame(width: 100, height: 100)

            VStack(alignment: .leading, spacing: timer.others.isEmpty ? 12 : 8) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                    ForEach(presets, id: \.self) { minutes in
                        PresetChip(title: minutes >= 60 ? String(localized: "\(minutes / 60) hr") : String(localized: "\(minutes) min"),
                                   selected: !timer.isActive && timer.selectedMinutes == minutes) {
                            timer.start(minutes: minutes)
                        }
                        .disabled(!timer.canAddMore)
                        .help(timer.isActive ? "Add a new timer" : "Start")
                    }
                }
                if !timer.others.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(timer.others) { item in
                                OtherTimerChip(item: item)
                            }
                        }
                    }
                    .frame(height: 24)
                }
                HStack(spacing: 8) {
                    CircleControl(symbol: "minus", help: String(localized: "Subtract 1 minute")) { timer.add(minutes: -1) }
                    CircleControl(symbol: "plus", help: String(localized: "Add 1 minute")) { timer.add(minutes: 1) }
                    Spacer()
                    if timer.isActive {
                        CircleControl(symbol: "xmark", help: String(localized: "Reset")) { timer.reset() }
                    }
                    PrimaryControl(symbol: timer.isRunning ? "pause.fill" : "play.fill",
                                   title: timer.isRunning ? String(localized: "Pause") : (timer.isPaused ? String(localized: "Resume") : String(localized: "Start"))) {
                        if timer.isRunning { timer.pause() }
                        else if timer.isPaused { timer.resume() }
                        else { timer.start() }
                    }
                }
            }
        }
        .padding(.horizontal, 6)
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: timer.isActive)
    }
}

/// Non-primary timer: comes to the front when clicked.
private struct OtherTimerChip: View {
    let item: TimerController.Item
    private let timer = TimerController.shared

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: item.isRunning ? "timer" : "pause.fill")
                .font(.system(size: 9, weight: .bold))
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(item.remaining(at: context.date).rounded(.up).timeString)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            Button {
                timer.remove(item.id)
            } label: {
                Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white.opacity(0.5))
        }
        .foregroundStyle(.orange)
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(Capsule().fill(.orange.opacity(0.14)))
        .contentShape(Capsule())
        .onTapGesture { withAnimation(.spring(response: 0.3)) { timer.select(item.id) } }
        .help("\(item.name) — bring to front")
    }
}

private struct PresetChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(selected ? .black : .white.opacity(0.9))
                .frame(maxWidth: .infinity)
                .frame(height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(selected ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.white.opacity(hovering ? 0.14 : 0.08)))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

struct CircleControl: View {
    let symbol: String
    var help = ""
    var size: CGFloat = 28
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: size, height: size)
                .background(Circle().fill(.white.opacity(hovering ? 0.16 : 0.09)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hovering = $0 }
    }
}

private struct PrimaryControl: View {
    let symbol: String
    let title: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .contentTransition(.symbolEffect(.replace))
                Text(title)
            }
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.black)
            .padding(.horizontal, 14)
            .frame(height: 28)
            .background(Capsule().fill(Color.orange.opacity(hovering ? 1 : 0.92)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
