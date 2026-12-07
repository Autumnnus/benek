import AppKit
import CoreAudio
import Observation
import OSLog
import Synchronization

/// Per-app audio: level, mute, equalizer and output device (macOS 14.4+ process taps).
/// The audio of an app whose setting changed is "muted when tapped"; its processed version is played through the chosen device.
/// Apps whose settings are at default are never touched.
@Observable
final class AppAudioMixer {
    static let shared = AppAudioMixer()

    nonisolated enum EQ: String, CaseIterable, Identifiable, Codable {
        case flat, bass, voice, treble
        var id: String { rawValue }

        var title: String {
            switch self {
            case .flat: String(localized: "Flat")
            case .bass: String(localized: "Bass")
            case .voice: String(localized: "Voice")
            case .treble: String(localized: "Treble")
            }
        }

        /// Low shelf (110 Hz), peak (1.8 kHz), high shelf (7 kHz) gains and pre-gain, in dB.
        var bands: (low: Float, mid: Float, high: Float, preamp: Float) {
            switch self {
            case .flat: (0, 0, 0, 0)
            case .bass: (7, -1, 0, -5)
            case .voice: (-4, 4, 2, -3)
            case .treble: (-1, 0, 6, -4)
            }
        }
    }

    struct Setting: Equatable, Codable {
        var volume: Double = 1
        var muted = false
        var eq: EQ = .flat
        /// nil: the system's default output.
        var outputUID: String?
        var isDefault: Bool { abs(volume - 1) < 0.005 && !muted && eq == .flat && outputUID == nil }
    }

    struct App: Identifiable, Equatable {
        /// Bundle identifier (helper processes are grouped under the responsible app).
        let id: String
        let pid: pid_t
        let name: String
        var objects: [AudioObjectID]
        var playing: Bool
    }

    nonisolated struct Device: Identifiable, Hashable {
        /// Device UID.
        let id: String
        let name: String
    }

    static let maxVolume = 1.5

    private(set) var apps: [App] = []
    private(set) var devices: [Device] = []
    private(set) var defaultDevice: Device?
    private(set) var settings: [String: Setting] = [:]
    private(set) var permissionDenied = false
    /// Whether an app's audio is currently going through the mixer.
    private(set) var routed: Set<String> = []

    @ObservationIgnored private var routes: [String: AppAudioRoute] = [:]
    @ObservationIgnored private var lastPlayed: [String: Date] = [:]
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var refreshPending = false
    @ObservationIgnored private var previewing = false
    private let logger = Logger(subsystem: AppIdentity.subsystem, category: "mixer")

    var playingCount: Int { apps.filter(\.playing).count }
    var hasChanges: Bool { settings.values.contains { !$0.isDefault } }

    func setting(for id: String) -> Setting { settings[id] ?? Setting() }

    func start() {
        guard !started, !PreviewRenderer.isRendering else { return }
        started = true
        if let data = UserDefaults.standard.data(forKey: "appAudioSettings"),
           let saved = try? JSONDecoder().decode([String: Setting].self, from: data) {
            settings = saved.filter { !$0.value.isDefault }
        }
        let system = AudioObjectID(kAudioObjectSystemObject)
        for selector in [kAudioHardwarePropertyProcessObjectList, kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDevices] {
            var address = HAL.address(selector)
            AudioObjectAddPropertyListenerBlock(system, &address, .main) { _, _ in
                MainActor.assumeIsolated { AppAudioMixer.shared.scheduleRefresh() }
            }
        }
        refresh()
    }

    /// While System › Sound is open, playback states refresh every 1.5 s.
    func setVisible(_ visible: Bool) {
        timer?.invalidate()
        timer = nil
        guard visible, !previewing else { return }
        start()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { _ in
            MainActor.assumeIsolated { AppAudioMixer.shared.refresh() }
        }
    }

    private func scheduleRefresh() {
        guard !refreshPending else { return }
        refreshPending = true
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            refreshPending = false
            refresh()
        }
    }

    func refresh() {
        guard !previewing else { return }
        devices = HAL.outputDevices()
        let defaultID = HAL.defaultOutputDevice()
        defaultDevice = HAL.uid(of: defaultID).map { Device(id: $0, name: HAL.name(of: defaultID) ?? String(localized: "Speaker")) }

        let own = getpid()
        var grouped: [String: App] = [:]
        for object in HAL.processObjects() {
            let pid = HAL.pid(of: object)
            guard pid > 0, pid != own, let owner = Self.owner(of: pid) else { continue }
            let id = owner.bundleIdentifier ?? "pid:\(owner.processIdentifier)"
            let playing = HAL.isRunningOutput(object)
            if var app = grouped[id] {
                app.objects.append(object)
                app.playing = app.playing || playing
                grouped[id] = app
            } else {
                grouped[id] = App(id: id, pid: owner.processIdentifier, name: owner.localizedName ?? id,
                                  objects: [object], playing: playing)
            }
        }
        let now = Date.now
        for app in grouped.values where app.playing { lastPlayed[app.id] = now }
        // A stopped app stays in the list for a minute (so the slider does not slip away from under the user's hand).
        let visible = grouped.values.filter { app in
            app.playing || !(settings[app.id]?.isDefault ?? true) || (lastPlayed[app.id].map { now.timeIntervalSince($0) < 60 } ?? false)
        }
        let sorted = visible.sorted { ($0.playing ? 0 : 1, $0.name.lowercased()) < ($1.playing ? 0 : 1, $1.name.lowercased()) }
        if sorted != apps { apps = sorted }

        for app in grouped.values { apply(app) }
        for id in routes.keys where grouped[id] == nil { removeRoute(id) }
    }

    // MARK: - Settings

    func setVolume(_ volume: Double, for app: App) {
        update(app) { $0.volume = min(max(volume, 0), Self.maxVolume); if volume > 0.01 { $0.muted = false } }
    }

    func toggleMute(_ app: App) {
        update(app) { $0.muted.toggle() }
    }

    func setEQ(_ eq: EQ, for app: App) {
        update(app) { $0.eq = eq }
    }

    func setOutput(_ uid: String?, for app: App) {
        update(app) { $0.outputUID = uid }
    }

    func reset(_ app: App) {
        update(app) { $0 = Setting() }
    }

    func resetAll() {
        settings = [:]
        save()
        for id in routes.keys { removeRoute(id) }
    }

    private func update(_ app: App, _ change: (inout Setting) -> Void) {
        var setting = self.setting(for: app.id)
        change(&setting)
        settings[app.id] = setting.isDefault ? nil : setting
        guard !previewing else { return }
        save()
        apply(app)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: "appAudioSettings")
        }
    }

    // MARK: - Routing

    private func apply(_ app: App) {
        let setting = self.setting(for: app.id)
        guard !setting.isDefault else { removeRoute(app.id); return }
        // If the selected device was removed, fall back to the default.
        guard let output = setting.outputUID.flatMap({ uid in devices.contains { $0.id == uid } ? uid : nil }) ?? defaultDevice?.id else { return }
        let gain = Float(setting.muted ? 0 : setting.volume)
        if let route = routes[app.id], route.objects == app.objects, route.outputUID == output {
            route.set(gain: gain, eq: setting.eq)
            return
        }
        routes.removeValue(forKey: app.id)?.close()
        let route = AppAudioRoute(objects: app.objects, outputUID: output)
        route.set(gain: gain, eq: setting.eq)
        routes[app.id] = route
        let id = app.id
        let count = app.objects.count
        route.open { result in
            Task { @MainActor in
                let mixer = AppAudioMixer.shared
                guard mixer.routes[id] === route else { return }
                switch result {
                case .success:
                    mixer.permissionDenied = false
                    mixer.routed.insert(id)
                    mixer.logger.notice("route up: \(count, privacy: .public) process(es)")
                case .failure(let error):
                    mixer.routes[id] = nil
                    mixer.routed.remove(id)
                    if case .tap = error, AudioTapPermission.status() != .granted { mixer.permissionDenied = true }
                    mixer.logger.error("route failed: \(error.description, privacy: .public)")
                }
            }
        }
    }

    private func removeRoute(_ id: String) {
        routes.removeValue(forKey: id)?.close()
        routed.remove(id)
    }

    /// On app quit: when the taps are lifted, sounds return to normal on their own.
    func stop() {
        for route in routes.values { route.closeSync() }
        routes = [:]
    }

    func openPrivacySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture")!)
    }

    // MARK: - Process → app

    private typealias Responsible = @convention(c) (pid_t) -> pid_t
    private static let responsible: Responsible? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") else { return nil }
        return unsafeBitCast(symbol, to: Responsible.self)
    }()

    /// Visible app that the audio-playing process belongs to (e.g. WebKit/Chrome helpers → browser). System processes are nil.
    static func owner(of pid: pid_t) -> NSRunningApplication? {
        let candidates = [responsible?(pid), pid].compactMap { $0 }.filter { $0 > 0 }
        for candidate in candidates {
            if let app = NSRunningApplication(processIdentifier: candidate), app.activationPolicy == .regular { return app }
        }
        return nil
    }

    // MARK: - Preview

    func loadPreview() {
        previewing = true
        apps = [
            App(id: "com.spotify.client", pid: 1, name: "Spotify", objects: [], playing: true),
            App(id: "com.apple.Safari", pid: 2, name: "Safari", objects: [], playing: true),
            App(id: "us.zoom.xos", pid: 3, name: "zoom.us", objects: [], playing: false),
        ]
        devices = [Device(id: "builtin", name: PreviewSample.text("MacBook Pro Speakers", tr: "MacBook Pro Hoparlörü")), Device(id: "airpods", name: "AirPods Pro")]
        defaultDevice = devices[0]
        settings = [
            "com.spotify.client": Setting(volume: 0.8, eq: .bass, outputUID: "airpods"),
            "com.apple.Safari": Setting(volume: 0.45),
            "us.zoom.xos": Setting(muted: true),
        ]
        routed = Set(settings.keys)
    }
}

// MARK: - Path of a single app

/// A tap that silences an app's processes + a private aggregate device containing the output device + IOProc.
/// Core Audio setup runs on its own serial queue; no locks or memory allocation on the audio thread.
nonisolated final class AppAudioRoute: @unchecked Sendable {
    let objects: [AudioObjectID]
    let outputUID: String

    private let queue = DispatchQueue(label: "\(AppIdentity.bundleID).mixer", qos: .userInitiated)
    // The following are accessed only on `queue`.
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let dsp = MixerDSP()

    init(objects: [AudioObjectID], outputUID: String) {
        self.objects = objects
        self.outputUID = outputUID
    }

    func set(gain: Float, eq: AppAudioMixer.EQ) {
        dsp.set(gain: gain, eq: eq)
    }

    func open(completion: @escaping @Sendable (Result<Void, AudioTapError>) -> Void) {
        queue.async { [self] in
            do throws(AudioTapError) {
                try build()
                completion(.success(()))
            } catch {
                teardown()
                completion(.failure(error))
            }
        }
    }

    func close() {
        queue.async { [self] in teardown() }
    }

    func closeSync() {
        queue.sync { teardown() }
    }

    private func build() throws(AudioTapError) {
        let description = CATapDescription(stereoMixdownOfProcesses: objects)
        description.name = "Benek Mikser"
        description.uuid = UUID()
        description.isPrivate = true
        // While the tap is being read, the app's own output goes silent; our processed audio plays in its place.
        description.muteBehavior = .mutedWhenTapped

        var tap = AudioObjectID(kAudioObjectUnknown)
        var status = AudioHardwareCreateProcessTap(description, &tap)
        guard status == noErr, tap != kAudioObjectUnknown else { throw .tap(status) }
        tapID = tap

        let composition: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Benek Mikser",
            kAudioAggregateDeviceUIDKey: "\(AppIdentity.bundleID).mixer.\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: 1,
            kAudioAggregateDeviceIsStackedKey: 0,
            kAudioAggregateDeviceTapAutoStartKey: 1,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [
                [kAudioSubTapUIDKey: description.uuid.uuidString,
                 kAudioSubTapDriftCompensationKey: 1],
            ],
        ]
        var aggregate = AudioObjectID(kAudioObjectUnknown)
        status = AudioHardwareCreateAggregateDevice(composition as CFDictionary, &aggregate)
        guard status == noErr, aggregate != kAudioObjectUnknown else { throw .aggregate(status) }
        aggregateID = aggregate

        var rate: Float64 = 0
        var size = UInt32(MemoryLayout<Float64>.size)
        var address = HAL.address(kAudioDevicePropertyNominalSampleRate)
        AudioObjectGetPropertyData(aggregate, &address, 0, nil, &size, &rate)
        dsp.prepare(sampleRate: rate > 0 ? rate : 48_000)

        let dsp = self.dsp
        var proc: AudioDeviceIOProcID?
        status = AudioDeviceCreateIOProcIDWithBlock(&proc, aggregate, nil) { _, input, _, output, _ in
            dsp.render(input: input, output: output)
        }
        guard status == noErr, let proc else { throw .ioProc(status) }
        procID = proc

        status = AudioDeviceStart(aggregate, proc)
        guard status == noErr else { throw .start(status) }
    }

    private func teardown() {
        if aggregateID != kAudioObjectUnknown {
            if let procID {
                AudioDeviceStop(aggregateID, procID)
                AudioDeviceDestroyIOProcID(aggregateID, procID)
            }
            AudioHardwareDestroyAggregateDevice(aggregateID)
        }
        procID = nil
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
        tapID = AudioObjectID(kAudioObjectUnknown)
    }
}

/// Gain and a three-band biquad equalizer. Parameters are atomic; coefficients are recomputed from scratch for each preset.
nonisolated final class MixerDSP: @unchecked Sendable {
    private static var bandCount: Int { 3 }
    private static var coefficientCount: Int { 5 }

    private let targetGain = Atomic<UInt32>(Float(1).bitPattern)
    private let eqIndex = Atomic<Int>(0)
    /// [preset][band][b0 b1 b2 a1 a2]
    private let coefficients: UnsafeMutablePointer<Float>
    private let preamps: UnsafeMutablePointer<Float>
    /// [channel][band][z1 z2]
    private let state: UnsafeMutablePointer<Float>
    // Audio thread only.
    private var gain: Float = 1
    private var activeEQ = 0

    private let presets = AppAudioMixer.EQ.allCases

    init() {
        coefficients = .allocate(capacity: presets.count * Self.bandCount * Self.coefficientCount)
        preamps = .allocate(capacity: presets.count)
        state = .allocate(capacity: 2 * Self.bandCount * 2)
        state.initialize(repeating: 0, count: 2 * Self.bandCount * 2)
        prepare(sampleRate: 48_000)
    }

    deinit {
        coefficients.deallocate()
        preamps.deallocate()
        state.deallocate()
    }

    func set(gain: Float, eq: AppAudioMixer.EQ) {
        targetGain.store(gain.bitPattern, ordering: .relaxed)
        eqIndex.store(presets.firstIndex(of: eq) ?? 0, ordering: .relaxed)
    }

    /// Called before the IOProc starts.
    func prepare(sampleRate: Double) {
        for (index, preset) in presets.enumerated() {
            let bands = preset.bands
            let base = coefficients + index * Self.bandCount * Self.coefficientCount
            Self.shelf(low: true, frequency: 110, gain: bands.low, rate: sampleRate, into: base)
            Self.peak(frequency: 1800, q: 0.9, gain: bands.mid, rate: sampleRate, into: base + Self.coefficientCount)
            Self.shelf(low: false, frequency: 7000, gain: bands.high, rate: sampleRate, into: base + 2 * Self.coefficientCount)
            preamps[index] = powf(10, bands.preamp / 20)
        }
    }

    func render(input: UnsafePointer<AudioBufferList>, output: UnsafeMutablePointer<AudioBufferList>) {
        let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let outputs = UnsafeMutableAudioBufferListPointer(output)
        for buffer in outputs {
            if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
        }
        guard inputs.count > 0, outputs.count > 0 else { return }

        // The tap stream is at the end of the list (if the output device has a microphone, it comes first).
        let last = inputs[inputs.count - 1]
        guard let lastData = last.mData?.assumingMemoryBound(to: Float.self) else { return }
        let left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, inStride: Int, inFrames: Int
        if last.mNumberChannels >= 2 || inputs.count < 2 {
            inStride = max(1, Int(last.mNumberChannels))
            left = lastData
            right = inStride > 1 ? lastData + 1 : lastData
            inFrames = Int(last.mDataByteSize) / (4 * inStride)
        } else {
            guard let leftData = inputs[inputs.count - 2].mData?.assumingMemoryBound(to: Float.self) else { return }
            inStride = 1
            left = leftData
            right = lastData
            inFrames = Int(last.mDataByteSize) / 4
        }

        let first = outputs[0]
        guard let firstData = first.mData?.assumingMemoryBound(to: Float.self) else { return }
        let outLeft: UnsafeMutablePointer<Float>, outRight: UnsafeMutablePointer<Float>?, outStride: Int, outFrames: Int
        if first.mNumberChannels >= 2 {
            outStride = Int(first.mNumberChannels)
            outLeft = firstData
            outRight = firstData + 1
            outFrames = Int(first.mDataByteSize) / (4 * outStride)
        } else {
            outStride = 1
            outLeft = firstData
            outRight = outputs.count > 1 ? outputs[1].mData?.assumingMemoryBound(to: Float.self) : nil
            outFrames = Int(first.mDataByteSize) / 4
        }
        let frames = min(inFrames, outFrames)
        guard frames > 0 else { return }

        let eq = eqIndex.load(ordering: .relaxed)
        if eq != activeEQ {
            activeEQ = eq
            state.update(repeating: 0, count: 2 * Self.bandCount * 2)
        }
        let filtering = eq != 0
        let coefficients = self.coefficients + eq * Self.bandCount * Self.coefficientCount
        let preamp = preamps[eq]
        let target = Float(bitPattern: targetGain.load(ordering: .relaxed))
        // No crackling while the slider is dragged: the gain changes smoothly across the buffer.
        let step = (target - gain) / Float(frames)
        var current = gain

        for frame in 0..<frames {
            current += step
            var l = left[frame * inStride]
            var r = right[frame * inStride]
            if filtering {
                l = filter(l * preamp, channel: 0, coefficients: coefficients)
                r = filter(r * preamp, channel: 1, coefficients: coefficients)
            }
            l = min(max(l * current, -1), 1)
            r = min(max(r * current, -1), 1)
            if let outRight {
                outLeft[frame * outStride] = l
                outRight[frame * outStride] = r
            } else {
                outLeft[frame] = (l + r) * 0.5
            }
        }
        gain = target
    }

    @inline(__always)
    private func filter(_ sample: Float, channel: Int, coefficients: UnsafeMutablePointer<Float>) -> Float {
        var x = sample
        for band in 0..<Self.bandCount {
            let c = coefficients + band * Self.coefficientCount
            let z = state + (channel * Self.bandCount + band) * 2
            // Transposed direct form II.
            let y = c[0] * x + z[0]
            z[0] = c[1] * x - c[3] * y + z[1]
            z[1] = c[2] * x - c[4] * y
            x = y
        }
        return x
    }

    // RBJ audio equalizer formulas.
    private static func shelf(low: Bool, frequency: Double, gain: Float, rate: Double, into c: UnsafeMutablePointer<Float>) {
        let a = pow(10, Double(gain) / 40)
        let w = 2 * Double.pi * frequency / rate
        let cosw = cos(w)
        let alpha = sin(w) / 2 * sqrt(2.0)
        let root = 2 * sqrt(a) * alpha
        let b0, b1, b2, a0, a1, a2: Double
        if low {
            b0 = a * ((a + 1) - (a - 1) * cosw + root)
            b1 = 2 * a * ((a - 1) - (a + 1) * cosw)
            b2 = a * ((a + 1) - (a - 1) * cosw - root)
            a0 = (a + 1) + (a - 1) * cosw + root
            a1 = -2 * ((a - 1) + (a + 1) * cosw)
            a2 = (a + 1) + (a - 1) * cosw - root
        } else {
            b0 = a * ((a + 1) + (a - 1) * cosw + root)
            b1 = -2 * a * ((a - 1) + (a + 1) * cosw)
            b2 = a * ((a + 1) + (a - 1) * cosw - root)
            a0 = (a + 1) - (a - 1) * cosw + root
            a1 = 2 * ((a - 1) - (a + 1) * cosw)
            a2 = (a + 1) - (a - 1) * cosw - root
        }
        store(b0, b1, b2, a0, a1, a2, into: c)
    }

    private static func peak(frequency: Double, q: Double, gain: Float, rate: Double, into c: UnsafeMutablePointer<Float>) {
        let a = pow(10, Double(gain) / 40)
        let w = 2 * Double.pi * frequency / rate
        let alpha = sin(w) / (2 * q)
        store(1 + alpha * a, -2 * cos(w), 1 - alpha * a, 1 + alpha / a, -2 * cos(w), 1 - alpha / a, into: c)
    }

    private static func store(_ b0: Double, _ b1: Double, _ b2: Double, _ a0: Double, _ a1: Double, _ a2: Double,
                              into c: UnsafeMutablePointer<Float>) {
        c[0] = Float(b0 / a0)
        c[1] = Float(b1 / a0)
        c[2] = Float(b2 / a0)
        c[3] = Float(a1 / a0)
        c[4] = Float(a2 / a0)
    }
}

// MARK: - Core Audio helpers

nonisolated enum HAL {
    static func address(_ selector: AudioObjectPropertySelector,
                        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func objects(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        var address = address(selector)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    static func processObjects() -> [AudioObjectID] {
        objects(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList)
    }

    static func pid(of process: AudioObjectID) -> pid_t {
        var address = address(kAudioProcessPropertyPID)
        var pid: pid_t = -1
        var size = UInt32(MemoryLayout<pid_t>.size)
        AudioObjectGetPropertyData(process, &address, 0, nil, &size, &pid)
        return pid
    }

    static func isRunningInput(_ process: AudioObjectID) -> Bool {
        var address = address(kAudioProcessPropertyIsRunningInput)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value)
        return value != 0
    }

    static func isRunningOutput(_ process: AudioObjectID) -> Bool {
        var address = address(kAudioProcessPropertyIsRunningOutput)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value)
        return value != 0
    }

    static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    static func uid(of device: AudioObjectID) -> String? { string(device, kAudioDevicePropertyDeviceUID) }
    static func name(of device: AudioObjectID) -> String? { string(device, kAudioObjectPropertyName) }

    static func defaultOutputDevice() -> AudioObjectID {
        var address = address(kAudioHardwarePropertyDefaultOutputDevice)
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return device
    }

    /// Real devices with an output stream (aggregate devices, including our own mixer devices, excluded).
    static func outputDevices() -> [AppAudioMixer.Device] {
        objects(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices).compactMap { device in
            var transport: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            var address = address(kAudioDevicePropertyTransportType)
            AudioObjectGetPropertyData(device, &address, 0, nil, &size, &transport)
            guard transport != kAudioDeviceTransportTypeAggregate,
                  !objects(device, kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeOutput).isEmpty,
                  let uid = uid(of: device), let name = name(of: device) else { return nil }
            return AppAudioMixer.Device(id: uid, name: name)
        }
    }

    private static func objects(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                scope: AudioObjectPropertyScope) -> [AudioObjectID] {
        var address = address(selector, scope: scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }
}
