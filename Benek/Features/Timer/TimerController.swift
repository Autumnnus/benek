import AppKit
import Observation

/// At most five concurrent timers. The "primary" one is shown in the compact view and the big ring.
@Observable
final class TimerController {
    static let shared = TimerController()
    static let maxTimers = 5

    struct Item: Identifiable, Equatable {
        let id = UUID()
        var name: String
        var duration: TimeInterval
        var endDate: Date?
        var pausedRemaining: TimeInterval?

        var isRunning: Bool { endDate != nil }

        func remaining(at date: Date) -> TimeInterval {
            if let endDate { return max(0, endDate.timeIntervalSince(date)) }
            return pausedRemaining ?? duration
        }
    }

    private(set) var timers: [Item] = []
    /// The timer the user picked; otherwise the one ending soonest.
    private(set) var selectedID: UUID?
    /// Mode shown in the tab (timer / Pomodoro / stopwatch).
    var mode: TimerMode = .countdown
    /// Duration chosen before starting (minutes).
    var selectedMinutes: Int = 5

    @ObservationIgnored private var finishTasks: [UUID: Task<Void, Never>] = [:]

    var primary: Item? {
        if let selectedID, let item = timers.first(where: { $0.id == selectedID }) { return item }
        return timers.min { $0.remaining(at: .now) < $1.remaining(at: .now) }
    }

    var others: [Item] { timers.filter { $0.id != primary?.id } }

    var isRunning: Bool { primary?.isRunning ?? false }
    var isPaused: Bool { primary.map { !$0.isRunning } ?? false }
    var isActive: Bool { primary != nil }
    var canAddMore: Bool { timers.count < Self.maxTimers }

    func remaining(at date: Date = .now) -> TimeInterval {
        primary?.remaining(at: date) ?? TimeInterval(selectedMinutes * 60)
    }

    func progress(at date: Date = .now) -> Double {
        guard let primary, primary.duration > 0 else { return 0 }
        return 1 - primary.remaining(at: date) / primary.duration
    }

    // MARK: - Commands

    /// Adds a new timer and makes it the primary one.
    func start(minutes: Int? = nil, name: String? = nil) {
        if let minutes { selectedMinutes = minutes }
        guard canAddMore else { return }
        let duration = TimeInterval(selectedMinutes * 60)
        let label = name ?? (timers.isEmpty ? String(localized: "Timer") : String(localized: "Timer \(timers.count + 1)"))
        let item = Item(name: label, duration: duration, endDate: .now.addingTimeInterval(duration))
        timers.append(item)
        selectedID = item.id
        schedule(item.id)
        sync()
    }

    func select(_ id: UUID) {
        selectedID = id
    }

    func pause(_ id: UUID? = nil) {
        guard let index = index(of: id), let end = timers[index].endDate else { return }
        timers[index].pausedRemaining = max(0, end.timeIntervalSinceNow)
        timers[index].endDate = nil
        finishTasks[timers[index].id]?.cancel()
        sync()
    }

    func resume(_ id: UUID? = nil) {
        guard let index = index(of: id), let remaining = timers[index].pausedRemaining else { return }
        timers[index].pausedRemaining = nil
        timers[index].endDate = .now.addingTimeInterval(remaining)
        schedule(timers[index].id)
        sync()
    }

    /// Removes the primary (or the given) timer.
    func reset(_ id: UUID? = nil) {
        guard let index = index(of: id) else { return }
        remove(timers[index].id)
    }

    func remove(_ id: UUID) {
        finishTasks[id]?.cancel()
        finishTasks[id] = nil
        timers.removeAll { $0.id == id }
        if selectedID == id { selectedID = nil }
        sync()
    }

    func add(minutes: Int) {
        guard let index = index(of: nil) else {
            selectedMinutes = min(max(selectedMinutes + minutes, 1), 180)
            return
        }
        let delta = TimeInterval(minutes * 60)
        if let end = timers[index].endDate {
            let remaining = end.timeIntervalSinceNow + delta
            guard remaining > 1 else { return }
            timers[index].endDate = end.addingTimeInterval(delta)
            schedule(timers[index].id)
        } else if let paused = timers[index].pausedRemaining {
            timers[index].pausedRemaining = max(1, paused + delta)
        }
        timers[index].duration = max(timers[index].duration + delta, 1)
    }

    // MARK: - Custom

    private func index(of id: UUID?) -> Int? {
        guard let target = id ?? primary?.id else { return nil }
        return timers.firstIndex { $0.id == target }
    }

    private func schedule(_ id: UUID) {
        finishTasks[id]?.cancel()
        guard let item = timers.first(where: { $0.id == id }), let end = item.endDate else { return }
        finishTasks[id] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            self?.finish(id)
        }
    }

    private func finish(_ id: UUID) {
        remove(id)
        NSSound(named: "Glass")?.play()
        Haptics.tap(.levelChange)
        LiveActivityCenter.shared.show(.timerFinished, for: 6)
    }

    private func sync() {
        LiveActivityCenter.shared.timerActive = !timers.isEmpty
    }
}
