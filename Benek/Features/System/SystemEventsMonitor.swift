import AppKit

/// Turns system events such as unlock and Low Power Mode into live activities.
final class SystemEventsMonitor {
    static let shared = SystemEventsMonitor()
    private var observers: [NSObjectProtocol] = []
    private var lockedAt: Date?

    func start() {
        guard observers.isEmpty else { return }
        let distributed = DistributedNotificationCenter.default()
        observers.append(distributed.addObserver(forName: Notification.Name("com.apple.screenIsLocked"),
                                                 object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.lockedAt = .now
                NotchManager.shared.setScreenLocked(true)
            }
        })
        observers.append(distributed.addObserver(forName: Notification.Name("com.apple.screenIsUnlocked"),
                                                 object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.unlocked() }
        })
        observers.append(NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange,
                                                                object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                guard AppSettings.shared.batteryAlerts else { return }
                LiveActivityCenter.shared.show(.lowPower(on: ProcessInfo.processInfo.isLowPowerModeEnabled), for: 2.6)
            }
        })
    }

    private func unlocked() {
        defer { lockedAt = nil }
        NotchManager.shared.setScreenLocked(false)
        guard AppSettings.shared.unlockActivity else { return }
        // Let the screen wake-up animation finish, then show.
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            LiveActivityCenter.shared.show(.unlocked, for: 1.8)
        }
    }
}
