import SwiftUI

// MARK: - Timer tab modes

enum TimerMode: String, CaseIterable, Identifiable {
    case countdown, pomodoro, stopwatch
    var id: String { rawValue }
    var title: String {
        switch self {
        case .countdown: String(localized: "Timer")
        case .pomodoro: String(localized: "Pomodoro")
        case .stopwatch: String(localized: "Stopwatch")
        }
    }
}

/// Mode picker at the top of the Timer tab.
struct TimerModePicker: View {
    @Binding var mode: TimerMode

    var body: some View {
        HStack(spacing: 2) {
            ForEach(TimerMode.allCases) { item in
                Button { withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) { mode = item } } label: {
                    HStack(spacing: 4) {
                        Text(item.title)
                        if indicator(item) {
                            Circle().fill(item == .pomodoro ? Color.red : .cyan).frame(width: 5, height: 5)
                        }
                    }
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(mode == item ? .white : .white.opacity(0.5))
                    .padding(.horizontal, 9)
                    .frame(height: 20)
                    .background(Capsule().fill(.white.opacity(mode == item ? 0.15 : 0)))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Capsule().fill(.white.opacity(0.06)))
    }

    private func indicator(_ item: TimerMode) -> Bool {
        switch item {
        case .countdown: TimerController.shared.isActive && mode != .countdown
        case .pomodoro: PomodoroController.shared.isActive && mode != .pomodoro
        case .stopwatch: StopwatchController.shared.isActive && mode != .stopwatch
        }
    }
}

/// Timer tab: mode picker on top, the selected mode below.
struct TimerTabPage: View {
    @State private var timer = TimerController.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TimerModePicker(mode: $timer.mode)
            ZStack {
                switch timer.mode {
                case .countdown: TimerPage()
                case .pomodoro: PomodoroPage()
                case .stopwatch: StopwatchPage()
                }
            }
            .id(timer.mode)
            .transition(.blurFade)
            .frame(maxHeight: .infinity)
        }
    }
}

// MARK: - Pomodoro

struct PomodoroPage: View {
    @State private var pomodoro = PomodoroController.shared

    var body: some View {
        let tint = Color(nsColor: pomodoro.phase.tint)
        HStack(spacing: 22) {
            ZStack {
                TimelineView(.animation(minimumInterval: 0.1)) { context in
                    ZStack {
                        Circle().stroke(.white.opacity(0.08), lineWidth: 7)
                        Circle()
                            .trim(from: 0, to: pomodoro.isActive ? 1 - pomodoro.progress(at: context.date) : 1)
                            .stroke(tint.gradient, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .opacity(pomodoro.isActive ? 1 : 0.35)
                    }
                }
                VStack(spacing: 2) {
                    TimelineView(.periodic(from: .now, by: 0.5)) { context in
                        Text(pomodoro.remaining(at: context.date).rounded(.up).timeString)
                            .monospacedDigit()
                            .contentTransition(.numericText(countsDown: true))
                    }
                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    Text(pomodoro.isActive ? (pomodoro.isRunning ? pomodoro.phase.title : String(localized: "Paused")) : String(localized: "Ready"))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(tint.mix(with: .white, by: 0.4).opacity(0.8))
                }
            }
            .frame(width: 100, height: 100)

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    ForEach(0..<max(1, AppSettings.shared.pomodoroLongBreakEvery), id: \.self) { index in
                        let done = index < pomodoro.completedFocus % max(1, AppSettings.shared.pomodoroLongBreakEvery)
                        Circle()
                            .fill(done ? Color.red : .white.opacity(0.12))
                            .frame(width: 9, height: 9)
                    }
                    Spacer()
                    Label("\(pomodoro.todayCount) today", systemImage: "flame.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))
                }
                Text(phaseLine)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(2)
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    if pomodoro.isActive {
                        CircleControl(symbol: "xmark", help: String(localized: "Finish")) { pomodoro.stop() }
                        CircleControl(symbol: "forward.end.fill", help: pomodoro.phase == .focus ? String(localized: "Skip to break") : String(localized: "Skip break")) {
                            pomodoro.skip()
                        }
                    }
                    Spacer()
                    FocusPrimaryButton(symbol: pomodoro.isRunning ? "pause.fill" : "play.fill",
                                       title: pomodoro.isRunning ? String(localized: "Pause") : (pomodoro.isActive ? String(localized: "Resume") : String(localized: "Start Focus")),
                                       tint: tint) {
                        if pomodoro.isRunning { pomodoro.pause() }
                        else if pomodoro.isActive { pomodoro.resume() }
                        else { pomodoro.start() }
                    }
                }
            }
            .frame(maxHeight: 100)
        }
        .padding(.horizontal, 6)
    }

    private var phaseLine: String {
        let settings = AppSettings.shared
        guard pomodoro.isActive else {
            return String(localized: "\(settings.pomodoroFocusMinutes) min focus, \(settings.pomodoroBreakMinutes) min break; \(settings.pomodoroLongBreakMinutes) min long break every \(settings.pomodoroLongBreakEvery) focus sessions.")
        }
        return pomodoro.phase == .focus ? String(localized: "A break starts automatically when this ends.") : String(localized: "A new focus session starts after the break.")
    }
}

// MARK: - Stopwatch

struct StopwatchPage: View {
    @State private var stopwatch = StopwatchController.shared

    var body: some View {
        HStack(spacing: 22) {
            VStack(spacing: 4) {
                TimelineView(.animation(minimumInterval: 0.05, paused: !stopwatch.isRunning)) { context in
                    Text(stopwatch.elapsed(at: context.date).stopwatchString)
                        .monospacedDigit()
                }
                .font(.system(size: 30, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                Text(stopwatch.isRunning ? "Running" : (stopwatch.isActive ? "Paused" : "Ready"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.cyan.opacity(0.7))
            }
            .frame(width: 150, height: 100)

            VStack(alignment: .leading, spacing: 8) {
                VerticalScroll {
                    VStack(spacing: 3) {
                        ForEach(Array(stopwatch.laps.enumerated()), id: \.offset) { index, lap in
                            HStack {
                                Text("Lap \(stopwatch.laps.count - index)")
                                    .foregroundStyle(.white.opacity(0.5))
                                Spacer()
                                Text(lap.stopwatchString).monospacedDigit().foregroundStyle(.white.opacity(0.85))
                            }
                            .font(.system(size: 11, weight: .semibold))
                        }
                    }
                }
                .frame(maxHeight: .infinity)
                HStack(spacing: 8) {
                    if stopwatch.isActive {
                        CircleControl(symbol: "arrow.counterclockwise", help: String(localized: "Reset")) { stopwatch.reset() }
                    }
                    if stopwatch.isRunning {
                        CircleControl(symbol: "flag.fill", help: String(localized: "Lap")) { stopwatch.lap() }
                    }
                    Spacer()
                    FocusPrimaryButton(symbol: stopwatch.isRunning ? "pause.fill" : "play.fill",
                                       title: stopwatch.isRunning ? String(localized: "Pause") : (stopwatch.isActive ? String(localized: "Resume") : String(localized: "Start")),
                                       tint: .cyan) {
                        stopwatch.toggle()
                    }
                }
            }
            .frame(maxHeight: 100)
        }
        .padding(.horizontal, 6)
    }
}

struct FocusPrimaryButton: View {
    let symbol: String
    let title: String
    let tint: Color
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol).contentTransition(.symbolEffect(.replace))
                Text(title)
            }
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.black)
            .padding(.horizontal, 14)
            .frame(height: 28)
            .background(Capsule().fill(tint.opacity(hovering ? 1 : 0.9)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

// MARK: - Closed notch

struct PomodoroLeading: View {
    @State private var pomodoro = PomodoroController.shared
    let size: CGFloat

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            ZStack {
                Circle().stroke(Color(nsColor: pomodoro.phase.tint).opacity(0.25), lineWidth: 2.5)
                Circle()
                    .trim(from: 0, to: 1 - pomodoro.progress(at: context.date))
                    .stroke(Color(nsColor: pomodoro.phase.tint), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: pomodoro.phase == .focus ? "brain.head.profile" : "cup.and.saucer.fill")
                    .font(.system(size: size * 0.38, weight: .bold))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .frame(width: size, height: size)
        }
    }
}

struct PomodoroTrailing: View {
    @State private var pomodoro = PomodoroController.shared

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            Text(pomodoro.remaining(at: context.date).rounded(.up).timeString)
                .monospacedDigit()
                .contentTransition(.numericText(countsDown: true))
        }
        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
        .foregroundStyle(Color(nsColor: pomodoro.phase.tint).mix(with: .white, by: 0.35))
        .opacity(pomodoro.isRunning ? 1 : 0.5)
    }
}

struct PomodoroPhaseBanner: View {
    @State private var pomodoro = PomodoroController.shared

    var body: some View {
        Text(pomodoro.phase == .focus ? "Break’s over — time to focus (\(pomodoro.phase.minutes) min)"
                                      : "Nice work! \(pomodoro.phase.title) started (\(pomodoro.phase.minutes) min)")
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(.white.opacity(0.75))
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 4)
    }
}

struct StopwatchLeading: View {
    var body: some View {
        Image(systemName: "stopwatch.fill")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.cyan)
    }
}

struct StopwatchTrailing: View {
    @State private var stopwatch = StopwatchController.shared

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { context in
            Text(stopwatch.elapsed(at: context.date).stopwatchString)
                .monospacedDigit()
        }
        .font(.system(size: 12, weight: .semibold, design: .rounded))
        .foregroundStyle(.cyan.mix(with: .white, by: 0.4))
        .opacity(stopwatch.isRunning ? 1 : 0.5)
    }
}

// MARK: - Break reminder

struct BreakLeading: View {
    @State private var reminders = BreakReminders.shared

    var body: some View {
        Image(systemName: reminders.current?.symbol ?? "leaf.fill")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.mint)
            .symbolEffect(.bounce, options: .nonRepeating)
    }
}

struct BreakTrailing: View {
    @State private var reminders = BreakReminders.shared

    var body: some View {
        if let until = reminders.eyesUntil {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text("\(Int(max(0, until.timeIntervalSince(context.date)).rounded(.up))) sec")
                    .monospacedDigit()
            }
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(.mint.mix(with: .white, by: 0.3))
        } else {
            Text("Break")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.mint.mix(with: .white, by: 0.3))
        }
    }
}

struct BreakBanner: View {
    @State private var reminders = BreakReminders.shared

    var body: some View {
        HStack(spacing: 8) {
            if let kind = reminders.current {
                VStack(alignment: .leading, spacing: 0) {
                    Text(kind.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(kind.detail)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .lineLimit(1)
                Spacer(minLength: 4)
                PillButton(title: String(localized: "Snooze 5 min"), tint: .white.opacity(0.12), text: .white) { reminders.snooze() }
                PillButton(title: String(localized: "OK"), tint: .mint, text: .black) { reminders.dismiss() }
            }
        }
        .padding(.bottom, 4)
    }
}
