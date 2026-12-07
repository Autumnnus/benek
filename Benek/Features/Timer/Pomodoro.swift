import AppKit
import Observation

/// Pomodoro: focus → short break, a long break after every four focus sessions. Phases advance on their own.
@Observable
final class PomodoroController {
    static let shared = PomodoroController()

    enum Phase: Equatable {
        case focus, shortBreak, longBreak

        var title: String {
            switch self {
            case .focus: String(localized: "pomodoro.phase.focus", defaultValue: "Focus", comment: "Pomodoro timer: name of the work phase (as opposed to Break). Shown under the ring in the open notch Timer tab and inside the closed-notch banner “Nice work! %@ started”. Not the macOS Focus feature. Single short word.")
            case .shortBreak: String(localized: "Short break")
            case .longBreak: String(localized: "Long break")
            }
        }

        var tint: NSColor {
            switch self {
            case .focus: .systemRed
            case .shortBreak, .longBreak: .systemGreen
            }
        }

        var minutes: Int {
            let settings = AppSettings.shared
            return switch self {
            case .focus: settings.pomodoroFocusMinutes
            case .shortBreak: settings.pomodoroBreakMinutes
            case .longBreak: settings.pomodoroLongBreakMinutes
            }
        }
    }

    private(set) var phase: Phase = .focus
    private(set) var endDate: Date?
    private(set) var pausedRemaining: TimeInterval?
    /// Number of focus sessions finished in this session (for the long break).
    private(set) var completedFocus = 0
    /// Number of focus sessions finished today.
    private(set) var todayCount = 0
    private(set) var duration: TimeInterval = 25 * 60

    @ObservationIgnored private var finishTask: Task<Void, Never>?
    @ObservationIgnored private var todayKey = ""

    var isActive: Bool { endDate != nil || pausedRemaining != nil }
    var isRunning: Bool { endDate != nil }

    func remaining(at date: Date = .now) -> TimeInterval {
        if let endDate { return max(0, endDate.timeIntervalSince(date)) }
        return pausedRemaining ?? TimeInterval(Phase.focus.minutes * 60)
    }

    func progress(at date: Date = .now) -> Double {
        guard isActive, duration > 0 else { return 0 }
        return 1 - remaining(at: date) / duration
    }

    init() {
        loadToday()
    }

    func start() {
        completedFocus = 0
        begin(.focus)
    }

    func pause() {
        guard let endDate else { return }
        pausedRemaining = max(0, endDate.timeIntervalSinceNow)
        self.endDate = nil
        finishTask?.cancel()
        sync()
    }

    func resume() {
        guard let pausedRemaining else { return }
        self.pausedRemaining = nil
        endDate = .now.addingTimeInterval(pausedRemaining)
        schedule()
        sync()
    }

    func stop() {
        finishTask?.cancel()
        endDate = nil
        pausedRemaining = nil
        phase = .focus
        sync()
    }

    /// Move on to the next phase (skip the break / end the focus).
    func skip() {
        advance(countFocus: false)
    }

    private func begin(_ phase: Phase) {
        self.phase = phase
        duration = TimeInterval(phase.minutes * 60)
        pausedRemaining = nil
        endDate = .now.addingTimeInterval(duration)
        schedule()
        sync()
    }

    private func schedule() {
        finishTask?.cancel()
        guard let endDate else { return }
        finishTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, endDate.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            self?.advance(countFocus: true)
        }
    }

    private func advance(countFocus: Bool) {
        let next: Phase
        if phase == .focus {
            if countFocus { recordFocus() }
            completedFocus += 1
            next = completedFocus % max(1, AppSettings.shared.pomodoroLongBreakEvery) == 0 ? .longBreak : .shortBreak
        } else {
            next = .focus
        }
        if countFocus {
            NSSound(named: next == .focus ? "Hero" : "Glass")?.play()
            Haptics.tap(.levelChange)
        }
        begin(next)
        LiveActivityCenter.shared.show(.pomodoroPhase, for: 5)
    }

    private func recordFocus() {
        loadToday()
        todayCount += 1
        UserDefaults.standard.set([todayKey: todayCount], forKey: "pomodoroToday")
    }

    private func loadToday() {
        let key = Date.now.formatted(.iso8601.year().month().day())
        guard key != todayKey else { return }
        todayKey = key
        todayCount = (UserDefaults.standard.dictionary(forKey: "pomodoroToday")?[key] as? Int) ?? 0
    }

    private func sync() {
        LiveActivityCenter.shared.pomodoroActive = isActive
    }

    func loadPreview() {
        phase = .focus
        duration = 25 * 60
        endDate = .now.addingTimeInterval(14 * 60 + 32)
        completedFocus = 2
        todayCount = 3
    }
}

/// Stopwatch and laps.
@Observable
final class StopwatchController {
    static let shared = StopwatchController()

    private(set) var startDate: Date?
    /// Time accumulated until paused.
    private(set) var accumulated: TimeInterval = 0
    private(set) var laps: [TimeInterval] = []

    var isRunning: Bool { startDate != nil }
    var isActive: Bool { isRunning || accumulated > 0 }

    func elapsed(at date: Date = .now) -> TimeInterval {
        accumulated + (startDate.map { date.timeIntervalSince($0) } ?? 0)
    }

    func toggle() {
        if let startDate {
            accumulated += Date.now.timeIntervalSince(startDate)
            self.startDate = nil
        } else {
            startDate = .now
        }
        sync()
    }

    func lap() {
        guard isRunning else { return }
        laps.insert(elapsed(), at: 0)
        if laps.count > 20 { laps.removeLast() }
    }

    func reset() {
        startDate = nil
        accumulated = 0
        laps = []
        sync()
    }

    private func sync() {
        LiveActivityCenter.shared.stopwatchActive = isActive
    }

    func loadPreview() {
        accumulated = 0
        startDate = .now.addingTimeInterval(-(3 * 60 + 41.6))
        laps = [151.2, 72.4]
    }
}

extension TimeInterval {
    /// 1:02:03.4 / 02:03.4 format (stopwatch).
    var stopwatchString: String {
        let total = max(0, self)
        let hours = Int(total) / 3600
        let minutes = Int(total) / 60 % 60
        let seconds = Int(total) % 60
        let tenths = Int((total - total.rounded(.down)) * 10)
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
                         : String(format: "%02d:%02d.%d", minutes, seconds, tenths)
    }
}
