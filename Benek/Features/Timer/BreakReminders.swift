import AppKit
import Observation

/// Eye (20-20-20), stand-up and water reminders. While the Mac isn't in use (lock, long idle)
/// the counters reset; no reminders during a Pomodoro break or in full screen.
@Observable
final class BreakReminders {
    static let shared = BreakReminders()

    enum Kind: String, CaseIterable, Identifiable {
        case eyes, stand, water
        var id: String { rawValue }

        var title: String {
            switch self {
            case .eyes: String(localized: "Rest your eyes")
            case .stand: String(localized: "Stand up")
            case .water: String(localized: "Drink some water")
            }
        }

        var detail: String {
            switch self {
            case .eyes: String(localized: "Look 20 feet (6 m) away for 20 seconds")
            case .stand: String(localized: "Stretch a bit and take a few steps")
            case .water: String(localized: "A glass of water will do you good")
            }
        }

        var symbol: String {
            switch self {
            case .eyes: "eye"
            case .stand: "figure.stand"
            case .water: "drop.fill"
            }
        }

        var settingsTitle: String {
            switch self {
            case .eyes: String(localized: "Eye break (20-20-20)")
            case .stand: String(localized: "settings.breaks.stand", defaultValue: "Stand up")
            case .water: String(localized: "Drink some water")
            }
        }
    }

    /// The reminder currently shown.
    private(set) var current: Kind?
    /// 20-second countdown during an eye break.
    private(set) var eyesUntil: Date?

    @ObservationIgnored private var due: [Kind: Date] = [:]
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastActive = Date.now

    func start() {
        guard timer == nil else { return }
        resetAll()
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { _ in
            MainActor.assumeIsolated { BreakReminders.shared.tick() }
        }
    }

    func resetAll() {
        for kind in Kind.allCases { due[kind] = .now.addingTimeInterval(interval(kind)) }
    }

    func interval(_ kind: Kind) -> TimeInterval {
        let settings = AppSettings.shared
        let minutes = switch kind {
        case .eyes: settings.eyeBreakMinutes
        case .stand: settings.standBreakMinutes
        case .water: settings.waterBreakMinutes
        }
        return TimeInterval(60 * max(1, minutes))
    }

    func isEnabled(_ kind: Kind) -> Bool {
        let settings = AppSettings.shared
        return switch kind {
        case .eyes: settings.eyeBreaks
        case .stand: settings.standBreaks
        case .water: settings.waterBreaks
        }
    }

    private func tick() {
        // If idle for more than 5 minutes, the break has already been taken.
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        if idle > 300 || NotchManager.shared.isScreenLocked {
            lastActive = .now
            resetAll()
            return
        }
        let pomodoro = PomodoroController.shared
        if pomodoro.isActive && pomodoro.phase != .focus { return }
        guard current == nil else { return }
        for kind in Kind.allCases where isEnabled(kind) {
            if let date = due[kind], date <= .now {
                show(kind)
                break
            }
        }
    }

    private func show(_ kind: Kind) {
        current = kind
        due[kind] = .now.addingTimeInterval(interval(kind))
        // So simultaneous ones don't overwrite each other: postpone the others by a minute.
        for other in Kind.allCases where other != kind {
            if let date = due[other], date < .now.addingTimeInterval(60) { due[other] = .now.addingTimeInterval(60) }
        }
        let duration: TimeInterval = kind == .eyes ? 22 : 10
        eyesUntil = kind == .eyes ? .now.addingTimeInterval(20) : nil
        if AppSettings.shared.soundEffects { NSSound(named: "Purr")?.play() }
        LiveActivityCenter.shared.show(.breakReminder, for: duration)
        Task {
            try? await Task.sleep(for: .seconds(duration))
            if BreakReminders.shared.current == kind { BreakReminders.shared.current = nil }
        }
    }

    func dismiss() {
        current = nil
        LiveActivityCenter.shared.dismissTransient()
    }

    func snooze() {
        if let current { due[current] = .now.addingTimeInterval(5 * 60) }
        dismiss()
    }

    func loadPreview(_ kind: Kind = .eyes) {
        current = kind
        eyesUntil = kind == .eyes ? .now.addingTimeInterval(14) : nil
    }
}
