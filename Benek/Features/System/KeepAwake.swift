import AppKit
import IOKit.pwr_mgt
import Observation

/// Temporarily keeps the Mac and the display from going to sleep (like caffeinate).
/// In online mode it also presses a no-op F15 key every few minutes, so apps like Slack and Teams
/// do not show you as "away".
@Observable
final class KeepAwake {
    static let shared = KeepAwake()

    /// Teams shows "away" after 5 minutes of inactivity, Slack after 10; act before that.
    static let pulseInterval: TimeInterval = 4 * 60

    private(set) var isActive = false
    private(set) var until: Date?
    /// Online mode: besides staying awake, activity is also imitated.
    private(set) var appearsOnline = false
    @ObservationIgnored private var assertion: IOPMAssertionID = 0
    @ObservationIgnored private var expiry: Task<Void, Never>?
    @ObservationIgnored private var pulse: Task<Void, Never>?

    func toggle() {
        isActive && !appearsOnline ? stop() : start(minutes: nil)
    }

    func toggleOnline() {
        appearsOnline ? stop() : start(minutes: nil, online: true)
    }

    /// minutes == nil: indefinite.
    func start(minutes: Int?, online: Bool = false) {
        stop()
        let reason = "Benek: keep awake" as CFString
        let result = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                                 IOPMAssertionLevel(kIOPMAssertionLevelOn), reason, &assertion)
        guard result == kIOReturnSuccess else { return }
        isActive = true
        appearsOnline = online
        Haptics.tap()
        if let minutes {
            until = .now.addingTimeInterval(TimeInterval(minutes * 60))
            expiry = Task { [weak self] in
                try? await Task.sleep(for: .seconds(minutes * 60))
                guard !Task.isCancelled else { return }
                self?.stop()
            }
        }
        if online {
            // Sending keys needs the Accessibility permission; without it, activity is only reported to macOS.
            if !AXIsProcessTrusted() { HUDController.shared.requestAccessibility() }
            pulse = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(30))
                    guard !Task.isCancelled else { return }
                    self?.pulseIfIdle()
                }
            }
        }
    }

    func stop() {
        expiry?.cancel()
        pulse?.cancel()
        pulse = nil
        if assertion != 0 { IOPMAssertionRelease(assertion) }
        assertion = 0
        isActive = false
        appearsOnline = false
        until = nil
    }

    /// Only if you haven't touched it for a while; does not interrupt while you work.
    private func pulseIfIdle() {
        let anyInput = CGEventType(rawValue: ~0)!
        let idle = CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: anyInput)
        guard idle >= Self.pulseInterval, !NotchManager.shared.isScreenLocked else { return }
        var activity: IOPMAssertionID = 0
        IOPMAssertionDeclareUserActivity("Benek: stay online" as CFString, kIOPMUserActiveLocal, &activity)
        guard AXIsProcessTrusted() else { return }
        // F15 (113): a key with no meaning in any app. Sent at the HID level so that
        // the system's "last activity" counter resets.
        let source = CGEventSource(stateID: .hidSystemState)
        CGEvent(keyboardEventSource: source, virtualKey: 113, keyDown: true)?.post(tap: .cghidEventTap)
        CGEvent(keyboardEventSource: source, virtualKey: 113, keyDown: false)?.post(tap: .cghidEventTap)
    }
}
