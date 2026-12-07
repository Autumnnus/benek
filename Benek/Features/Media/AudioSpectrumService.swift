import CoreAudio
import Foundation
import Observation
import OSLog

/// Live spectrum of system audio (Core Audio process tap, macOS 14.2+).
/// The first launch asks for the "System Audio Recording" permission. No audio is recorded; only band levels are computed.
@Observable
final class AudioSpectrumService {
    static let shared = AudioSpectrumService()

    /// Smoothed band levels 0...1, `bandCount` of them. Bass bands first.
    private(set) var levels: [Float] = Array(repeating: 0, count: 6)
    private(set) var isRunning = false
    /// True if the user denied the System Audio Recording permission or the tap could not be created.
    private(set) var unavailable = false
    var bandCount = 6 {
        didSet {
            let clamped = min(max(bandCount, 1), 64)
            if clamped != bandCount { bandCount = clamped }
            guard bandCount != oldValue else { return }
            levels = Array(repeating: 0, count: bandCount)
            if isRunning { openSession() }
        }
    }

    @ObservationIgnored private let engine = AudioTapEngine()
    @ObservationIgnored private var analyzer: AudioTapAnalyzer?
    /// To filter out late results from old sessions.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var timerInterval: TimeInterval = 0
    /// Number of consecutive silent ticks; polling slows down during silence.
    @ObservationIgnored private var silentTicks = 0
    @ObservationIgnored private var lastPermissionCheck = Date.distantPast
    @ObservationIgnored private var incoming: [Float] = []
    @ObservationIgnored private var deviceListener: AudioObjectPropertyListenerBlock?
    @ObservationIgnored private var reopenTask: Task<Void, Never>?
    @ObservationIgnored private var permissionPending = false
    @ObservationIgnored private var lastCallbackCount: UInt64 = 0
    @ObservationIgnored private var lastCallbackChange = Date.now
    @ObservationIgnored private var stallReopens = 0
    @ObservationIgnored private let logger = Logger(subsystem: AppIdentity.subsystem, category: "spectrum")

    private static let activeInterval: TimeInterval = 1 / 30
    private static let idleInterval: TimeInterval = 1 / 10
    private static let changeThreshold: Float = 0.01

    private static var defaultOutputAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                   mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    func start() {
        guard !isRunning else { return }
        let permission = AudioTapPermission.status()
        guard permission != .denied else {
            logger.error("System Audio Recording permission was denied")
            unavailable = true
            return
        }
        isRunning = true
        unavailable = false
        installDeviceListener()
        silentTicks = 0
        stallReopens = 0
        setTimer(interval: Self.activeInterval)
        openSession()
    }

    func stop() {
        guard isRunning else { return }
        teardown()
    }

    // MARK: - Session

    private func openSession() {
        generation += 1
        let generation = generation
        analyzer = nil
        lastCallbackChange = .now
        engine.open(bandCount: bandCount, onFormatChange: { [weak self] in
            Task { @MainActor in self?.scheduleReopen(after: .milliseconds(200)) }
        }, completion: { [weak self] result in
            Task { @MainActor in self?.sessionOpened(result, generation: generation) }
        })
    }

    private func sessionOpened(_ result: Result<AudioTapAnalyzer, AudioTapError>, generation: Int) {
        // If a newer start/stop was requested, the engine is already shutting the old one down.
        guard generation == self.generation, isRunning else { return }
        switch result {
        case .success(let analyzer):
            self.analyzer = analyzer
            lastCallbackCount = analyzer.callbackCount
            lastCallbackChange = .now
            logger.info("tap ready: \(analyzer.sampleRate) Hz, \(analyzer.bandCount) bands")
            // Creating the tap waits until the permission prompt is answered; without permission it doesn't fail either, it just yields silence.
            switch AudioTapPermission.status() {
            case .granted: permissionPending = false
            case .undetermined: permissionPending = true
            case .denied:
                logger.error("System Audio Recording permission was denied")
                unavailable = true
                teardown()
            }
        case .failure(let error):
            logger.error("failed to start spectrum: \(error.description, privacy: .public)")
            unavailable = true
            teardown()
        }
    }

    private func teardown() {
        isRunning = false
        permissionPending = false
        generation += 1
        reopenTask?.cancel()
        reopenTask = nil
        removeDeviceListener()
        analyzer = nil
        engine.close()
        // The timer runs until the levels fall to zero, then stops itself.
    }

    private func scheduleReopen(after delay: Duration) {
        guard isRunning else { return }
        reopenTask?.cancel()
        reopenTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self, self.isRunning else { return }
            self.openSession()
        }
    }

    // MARK: - Default output device

    private func installDeviceListener() {
        guard deviceListener == nil else { return }
        var address = Self.defaultOutputAddress
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated {
                // Several notifications can arrive back to back on a device change.
                self?.scheduleReopen(after: .milliseconds(400))
            }
        }
        if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, listener) == noErr {
            deviceListener = listener
        }
    }

    private func removeDeviceListener() {
        guard let deviceListener else { return }
        var address = Self.defaultOutputAddress
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, deviceListener)
        self.deviceListener = nil
    }

    // MARK: - Publishing (at most 30/s)

    private func setTimer(interval: TimeInterval?) {
        guard timer == nil || interval != timerInterval else { return }
        timer?.invalidate()
        timer = nil
        guard let interval else { return }
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = interval * 0.15
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        timerInterval = interval
    }

    private func tick() {
        guard isRunning else {
            // Stopped: ease the levels down to zero, then stop the timer.
            if decayLevels() { setTimer(interval: nil) }
            return
        }
        if permissionPending, Date.now.timeIntervalSince(lastPermissionCheck) >= 1 {
            lastPermissionCheck = .now
            checkPermission()
        }
        guard let analyzer else {
            // The session is being rebuilt (device change): don't freeze.
            _ = decayLevels()
            return
        }
        if analyzer.readLatest(into: &incoming) { publish(incoming) }

        // After ~1 s of silence drop to 10/s polling, and go back to 30/s when audio arrives.
        if levels.allSatisfy({ $0 == 0 }) {
            silentTicks += 1
            if silentTicks == 30 { setTimer(interval: Self.idleInterval) }
        } else {
            if silentTicks >= 30 { setTimer(interval: Self.activeInterval) }
            silentTicks = 0
        }

        let count = analyzer.callbackCount
        if count != lastCallbackCount {
            lastCallbackCount = count
            lastCallbackChange = .now
            stallReopens = 0
        } else if Date.now.timeIntervalSince(lastCallbackChange) > 3 {
            // IO stopped (sleep, coreaudiod restarted…): rebuild the session, give up if that fails.
            stallReopens += 1
            guard stallReopens <= 3 else {
                logger.error("spectrum IO is not starting")
                unavailable = true
                teardown()
                return
            }
            logger.info("spektrum IO durdu, yeniden kuruluyor")
            openSession()
        }
    }

    /// Moves the levels one step closer to zero; true if all are zero.
    private func decayLevels() -> Bool {
        let decayed = levels.map { $0 < 0.02 ? 0 : $0 * 0.72 }
        if decayed != levels { levels = decayed }
        return decayed.allSatisfy { $0 == 0 }
    }

    private func checkPermission() {
        switch AudioTapPermission.status() {
        case .undetermined:
            break
        case .denied:
            logger.error("System Audio Recording permission was denied")
            unavailable = true
            teardown()
        case .granted:
            // A tap created while permission was undetermined may stay silent; create a fresh one once permission is granted.
            permissionPending = false
            openSession()
        }
    }

    private func publish(_ values: [Float]) {
        let snapped = values.map { $0 < 0.005 ? 0 : min($0, 1) }
        guard snapped.count == levels.count else {
            levels = snapped
            return
        }
        for index in snapped.indices {
            let old = levels[index], new = snapped[index]
            if abs(new - old) >= Self.changeThreshold || (new == 0) != (old == 0) {
                levels = snapped
                return
            }
        }
    }
}
