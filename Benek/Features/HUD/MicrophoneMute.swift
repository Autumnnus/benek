import AppKit
import CoreAudio
import Observation

/// Mutes the default input device (microphone) from the notch.
/// If the device has no mute switch of its own, the input level is set to zero and the old level is restored later.
@Observable
final class MicrophoneMute {
    static let shared = MicrophoneMute()

    private(set) var isMuted = false
    /// The device can be neither muted nor have its level changed.
    private(set) var isUnsupported = false

    @ObservationIgnored private var timer: Timer?
    private let defaults = UserDefaults.standard
    /// If we muted it: the device ID and (if we muted via level) the previous level.
    private let mutedDeviceKey = "micMutedDeviceUID"
    private let savedVolumeKey = "micSavedVolume"

    func start() {
        // If the previous session ended while muted (including a crash), unmute the microphone.
        if defaults.string(forKey: mutedDeviceKey) != nil { setMuted(false) }
        refresh()
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    /// On app quit, leave the microphone we muted unmuted.
    func restoreOnQuit() {
        if defaults.string(forKey: mutedDeviceKey) != nil { setMuted(false) }
    }

    func toggle() {
        setMuted(!isMuted)
        refresh()
        Haptics.tap()
        if isUnsupported {
            LiveActivityCenter.shared.show(.micMute(muted: false, unsupported: true), for: 2.2)
        } else {
            LiveActivityCenter.shared.show(.micMute(muted: isMuted, unsupported: false), for: 1.8)
        }
    }

    private func setMuted(_ muted: Bool) {
        let device = Self.defaultInputDevice()
        guard device != kAudioObjectUnknown else { return }
        if muted {
            if Self.setMute(true, device) {
                defaults.removeObject(forKey: savedVolumeKey)
            } else if let volume = Self.volume(device), Self.setVolume(0, device) {
                defaults.set(volume, forKey: savedVolumeKey)
            } else {
                isUnsupported = true
                return
            }
            defaults.set(Self.uid(of: device) ?? "", forKey: mutedDeviceKey)
        } else {
            // The device may have changed while it was muted; find the device we saved.
            let target = defaults.string(forKey: mutedDeviceKey).flatMap(Self.device(withUID:)) ?? device
            if defaults.object(forKey: savedVolumeKey) != nil {
                _ = Self.setVolume(Float(defaults.double(forKey: savedVolumeKey)), target)
                defaults.removeObject(forKey: savedVolumeKey)
            }
            _ = Self.setMute(false, target)
            defaults.removeObject(forKey: mutedDeviceKey)
        }
        isUnsupported = false
    }

    private func refresh() {
        let device = Self.defaultInputDevice()
        let muted = device != kAudioObjectUnknown
            && (Self.isMuteOn(device) || (defaults.object(forKey: savedVolumeKey) != nil && (Self.volume(device) ?? 1) == 0))
        if muted != isMuted { isMuted = muted }
    }

    // MARK: - CoreAudio

    private static func address(_ selector: AudioObjectPropertySelector,
                                scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeInput) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func defaultInputDevice() -> AudioObjectID {
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = address(kAudioHardwarePropertyDefaultInputDevice, scope: kAudioObjectPropertyScopeGlobal)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return device
    }

    private static func isSettable(_ device: AudioObjectID, _ address: AudioObjectPropertyAddress) -> Bool {
        var address = address
        guard AudioObjectHasProperty(device, &address) else { return false }
        var settable: DarwinBoolean = false
        return AudioObjectIsPropertySettable(device, &address, &settable) == noErr && settable.boolValue
    }

    private static func isMuteOn(_ device: AudioObjectID) -> Bool {
        var address = address(kAudioDevicePropertyMute)
        guard AudioObjectHasProperty(device, &address) else { return false }
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr && value != 0
    }

    private static func setMute(_ muted: Bool, _ device: AudioObjectID) -> Bool {
        var address = address(kAudioDevicePropertyMute)
        guard isSettable(device, address) else { return false }
        var value: UInt32 = muted ? 1 : 0
        return AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) == noErr
    }

    private static func volume(_ device: AudioObjectID) -> Float? {
        var address = address(kAudioDevicePropertyVolumeScalar)
        guard AudioObjectHasProperty(device, &address) else { return nil }
        var value: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func setVolume(_ volume: Float, _ device: AudioObjectID) -> Bool {
        var address = address(kAudioDevicePropertyVolumeScalar)
        guard isSettable(device, address) else { return false }
        var value = Float32(min(max(volume, 0), 1))
        return AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &value) == noErr
    }

    private static func uid(of device: AudioObjectID) -> String? {
        var uid: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var address = address(kAudioDevicePropertyDeviceUID, scope: kAudioObjectPropertyScopeGlobal)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &uid) == noErr else { return nil }
        return uid?.takeRetainedValue() as String?
    }

    private static func device(withUID uid: String) -> AudioObjectID? {
        var address = address(kAudioHardwarePropertyDevices, scope: kAudioObjectPropertyScopeGlobal)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return nil }
        var devices = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &devices) == noErr else { return nil }
        return devices.first { self.uid(of: $0) == uid }
    }
}
