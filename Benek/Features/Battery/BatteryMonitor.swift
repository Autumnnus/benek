import Foundation
import IOKit.ps
import Observation

/// Built-in battery status; shows a live activity when the charger is plugged in or removed and when the battery is low.
@Observable
final class BatteryMonitor {
    static let shared = BatteryMonitor()

    struct State: Equatable {
        var level: Int
        var isCharging: Bool
        var isPluggedIn: Bool
    }

    private(set) var state: State?
    @ObservationIgnored private var source: CFRunLoopSource?
    @ObservationIgnored private var lowLevelNotified: Int?

    func start() {
        guard source == nil else { return }
        if let src = IOPSNotificationCreateRunLoopSource(powerSourceCallback, nil)?.takeRetainedValue() {
            source = src
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
        }
        state = Self.read()
    }

    fileprivate func refresh() {
        let old = state
        let new = Self.read()
        state = new
        guard let new, let old, AppSettings.shared.batteryAlerts else { return }

        if new.isPluggedIn != old.isPluggedIn {
            LiveActivityCenter.shared.show(.charging(level: new.level, isCharging: new.isPluggedIn), for: 3)
            if new.isPluggedIn { Haptics.tap(.levelChange) }
            lowLevelNotified = nil
        } else if !new.isPluggedIn {
            for threshold in [10, 20] where new.level <= threshold && old.level > threshold && lowLevelNotified != threshold {
                lowLevelNotified = threshold
                LiveActivityCenter.shared.show(.lowBattery(level: new.level), for: 4)
                break
            }
        }
    }

    private static func read() -> State? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for ps in list {
            guard let desc = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  (desc[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
            let current = desc[kIOPSCurrentCapacityKey] as? Int ?? 0
            let max = desc[kIOPSMaxCapacityKey] as? Int ?? 100
            let level = max > 0 ? Int((Double(current) / Double(max) * 100).rounded()) : current
            let charging = desc[kIOPSIsChargingKey] as? Bool ?? false
            let plugged = (desc[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            return State(level: level, isCharging: charging || (plugged && level >= 100), isPluggedIn: plugged)
        }
        return nil
    }
}

private nonisolated func powerSourceCallback(_ context: UnsafeMutableRawPointer?) {
    MainActor.assumeIsolated { BatteryMonitor.shared.refresh() }
}
