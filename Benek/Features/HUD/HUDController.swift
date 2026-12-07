import AppKit
import ApplicationServices
import CoreAudio
import Observation

enum HUDSymbol {
    static func symbol(for kind: HUDKind, level: Double, muted: Bool) -> String {
        switch kind {
        case .volume:
            // The device's own icon for outputs like headphones/AirPods.
            let device = HUDController.shared.outputSymbol
            if !device.isEmpty && !muted && level > 0.001 { return device }
            if muted || level <= 0.001 { return "speaker.slash.fill" }
            if level < 0.34 { return "speaker.wave.1.fill" }
            if level < 0.67 { return "speaker.wave.2.fill" }
            return "speaker.wave.3.fill"
        case .brightness:
            return level < 0.5 ? "sun.min.fill" : "sun.max.fill"
        case .keyboard:
            return level <= 0.001 ? "light.min" : "light.max"
        }
    }
}

/// Captures volume/brightness keys (if Accessibility permission is granted) and shows them in the notch
/// instead of the system HUD. Without permission, it only passively watches volume changes.
@Observable
final class HUDController {
    static let shared = HUDController()

    private(set) var isIntercepting = false
    private(set) var accessibilityGranted = AXIsProcessTrusted()
    /// Icon of the default output device (standard speaker icons if empty).
    private(set) var outputSymbol = ""
    /// Increases when the key is pressed at the limit (0/100); the bar stretches. The sign indicates direction.
    private(set) var overshoot = 0
    private(set) var overshootDirection: Double = 1

    @ObservationIgnored private var tap: CFMachPort?
    @ObservationIgnored private var tapSource: CFRunLoopSource?
    @ObservationIgnored private var observedDevice = AudioObjectID(kAudioObjectUnknown)
    @ObservationIgnored private var lastVolume: Float?
    @ObservationIgnored private var lastMuted = false
    @ObservationIgnored private var suppressPassiveUntil = Date.distantPast
    @ObservationIgnored private var permissionPoll: Timer?
    @ObservationIgnored private var feedbackSound: NSSound?

    func start() {
        observeDefaultDevice()
        refreshInterception()
    }

    /// Called when settings or permission change.
    func refreshInterception() {
        accessibilityGranted = AXIsProcessTrusted()
        let settings = AppSettings.shared
        let wanted = settings.hudEnabled && accessibilityGranted
        if wanted && tap == nil { installTap() }
        if !wanted && tap != nil { removeTap() }
    }

    func requestAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        accessibilityGranted = AXIsProcessTrustedWithOptions(options)
        guard !accessibilityGranted else { refreshInterception(); return }
        // Poll at short intervals until permission is granted.
        permissionPoll?.invalidate()
        permissionPoll = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, AXIsProcessTrusted() else { return }
                self.permissionPoll?.invalidate()
                self.permissionPoll = nil
                self.refreshInterception()
            }
        }
    }

    // MARK: - Event capture

    private func installTap() {
        let mask = CGEventMask(1 << 14) // NX_SYSDEFINED
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                          options: .defaultTap, eventsOfInterest: mask,
                                          callback: mediaKeyTapCallback, userInfo: nil) else {
            isIntercepting = false
            return
        }
        self.tap = tap
        tapSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), tapSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        isIntercepting = true
    }

    private func removeTap() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        tap = nil
        tapSource = nil
        isIntercepting = false
    }

    fileprivate func reenableTap() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    /// If it returns true, the event is consumed and the system HUD doesn't appear.
    fileprivate func handleMediaKey(code: Int, isDown: Bool, modifiers: NSEvent.ModifierFlags) -> Bool {
        let settings = AppSettings.shared
        let fine = modifiers.contains(.option) && modifiers.contains(.shift)
        let step: Float = fine ? 1 / 64 : 1 / 16
        switch code {
        case 0, 1, 7: // volume +, volume −, mute
            guard settings.hudVolume else { return false }
            let device = SystemAudio.defaultOutputDevice()
            guard SystemAudio.canSetVolume(of: device) else { return false }
            guard isDown else { return true }
            var volume = SystemAudio.volume(of: device) ?? 0
            var muted = SystemAudio.isMuted(device)
            if code == 7 {
                muted.toggle()
                SystemAudio.setMuted(muted, of: device)
            } else {
                if (code == 0 && volume >= 0.999) || (code == 1 && volume <= 0.001) {
                    overshootDirection = code == 0 ? 1 : -1
                    overshoot &+= 1
                }
                volume = (volume / step).rounded() * step + (code == 0 ? step : -step)
                volume = min(max(volume, 0), 1)
                SystemAudio.setVolume(volume, of: device)
                if muted || volume > 0 { muted = volume == 0; SystemAudio.setMuted(muted, of: device) }
            }
            suppressPassiveUntil = .now.addingTimeInterval(0.3)
            lastVolume = volume
            lastMuted = muted
            showVolume(Double(volume), muted: muted)
            if code != 7 { playFeedbackIfEnabled() }
            return true
        case 2, 3: // brightness +, −
            guard settings.hudBrightness else { return false }
            // If the mouse is on an external display (or there is no built-in display), that display's brightness.
            if settings.externalBrightness, let external = ExternalBrightness.shared.displayUnderMouse,
               DisplayBrightness.builtInDisplay == nil || !Self.mouseOnBuiltIn {
                guard isDown else { return true }
                var level = external.level
                if (code == 2 && level >= 0.999) || (code == 3 && level <= 0.001) {
                    overshootDirection = code == 2 ? 1 : -1
                    overshoot &+= 1
                }
                level = (level / Double(step)).rounded() * Double(step) + Double(code == 2 ? step : -step)
                ExternalBrightness.shared.setLevel(level, for: external.id)
                LiveActivityCenter.shared.show(.hud(.brightness, level: min(max(level, 0), 1), muted: false), for: 1.6)
                return true
            }
            guard let display = DisplayBrightness.builtInDisplay,
                  var level = DisplayBrightness.brightness(of: display) else { return false }
            guard isDown else { return true }
            if (code == 2 && level >= 0.999) || (code == 3 && level <= 0.001) {
                overshootDirection = code == 2 ? 1 : -1
                overshoot &+= 1
            }
            level = (level / step).rounded() * step + (code == 2 ? step : -step)
            level = min(max(level, 0), 1)
            DisplayBrightness.setBrightness(level, of: display)
            LiveActivityCenter.shared.show(.hud(.brightness, level: Double(level), muted: false), for: 1.6)
            return true
        default:
            return false
        }
    }

    private static var mouseOnBuiltIn: Bool {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }),
              let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return true }
        return CGDisplayIsBuiltin(id) != 0
    }

    /// If "play feedback when volume is changed" is on in System Settings, play macOS's own click sound.
    private func playFeedbackIfEnabled() {
        let global = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)
        guard (global?["com.apple.sound.beep.feedback"] as? Int) == 1 else { return }
        if feedbackSound == nil {
            feedbackSound = NSSound(contentsOfFile: "/System/Library/LoginPlugins/BezelServices.loginPlugin/Contents/Resources/volume.aiff",
                                    byReference: true)
        }
        feedbackSound?.stop()
        feedbackSound?.play()
    }

    private func showVolume(_ level: Double, muted: Bool) {
        LiveActivityCenter.shared.show(.hud(.volume, level: level, muted: muted), for: 1.6)
    }

    // MARK: - Passive volume watching

    private func observeDefaultDevice() {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
            self?.attachToDefaultDevice()
        }
        attachToDefaultDevice()
    }

    private func attachToDefaultDevice() {
        let device = SystemAudio.defaultOutputDevice()
        guard device != observedDevice else { return }
        observedDevice = device
        outputSymbol = SystemAudio.outputSymbol(for: device)
        lastVolume = SystemAudio.volume(of: device)
        lastMuted = SystemAudio.isMuted(device)
        for var address in [SystemAudio.volumeAddress, SystemAudio.muteAddress] {
            AudioObjectAddPropertyListenerBlock(device, &address, .main) { [weak self] _, _ in
                self?.volumeChanged(on: device)
            }
        }
    }

    private func volumeChanged(on device: AudioObjectID) {
        guard device == observedDevice else { return }
        let volume = SystemAudio.volume(of: device)
        let muted = SystemAudio.isMuted(device)
        defer { lastVolume = volume; lastMuted = muted }
        guard Date.now > suppressPassiveUntil else { return }
        guard volume != lastVolume || muted != lastMuted else { return }
        let settings = AppSettings.shared
        guard settings.hudEnabled, settings.hudVolume, let volume else { return }
        showVolume(Double(volume), muted: muted)
    }
}

private nonisolated func mediaKeyTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                                             refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        MainActor.assumeIsolated { HUDController.shared.reenableTap() }
        return Unmanaged.passUnretained(event)
    }
    guard type.rawValue == 14, let nsEvent = NSEvent(cgEvent: event), nsEvent.subtype.rawValue == 8 else {
        return Unmanaged.passUnretained(event)
    }
    let data = nsEvent.data1
    let code = (data & 0xFFFF_0000) >> 16
    let state = (data & 0xFF00) >> 8
    guard state == 0xA || state == 0xB else { return Unmanaged.passUnretained(event) }
    let modifiers = nsEvent.modifierFlags.rawValue
    let consumed: Bool = MainActor.assumeIsolated {
        HUDController.shared.handleMediaKey(code: code, isDown: state == 0xA,
                                            modifiers: NSEvent.ModifierFlags(rawValue: modifiers))
    }
    return consumed ? nil : Unmanaged.passUnretained(event)
}
