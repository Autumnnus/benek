import AppKit
import Observation
import SwiftUI

/// Keyboard cleaning mode: keys (including media keys) do nothing for a while; the mouse keeps working.
/// If the app quits, the event tap goes away too and the keyboard comes back on its own.
@Observable
final class KeyboardCleaner {
    static let shared = KeyboardCleaner()
    static let duration: TimeInterval = 60

    private(set) var until: Date?
    var isActive: Bool { until != nil }

    @ObservationIgnored private var tap: CFMachPort?
    @ObservationIgnored private var source: CFRunLoopSource?
    @ObservationIgnored private var endTask: Task<Void, Never>?

    func toggle() {
        isActive ? stop() : start()
    }

    func start() {
        guard !isActive else { return }
        guard AXIsProcessTrusted() else {
            HUDController.shared.requestAccessibility()
            return
        }
        // keyDown, keyUp, flagsChanged, NX_SYSDEFINED (volume, brightness, media keys)
        let mask = CGEventMask((1 << 10) | (1 << 11) | (1 << 12) | (1 << 14))
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: mask, callback: keyboardCleanerCallback, userInfo: nil) else { return }
        self.tap = tap
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        until = .now.addingTimeInterval(Self.duration)
        LiveActivityCenter.shared.keyboardCleanActive = true
        endTask = Task {
            try? await Task.sleep(for: .seconds(Self.duration))
            guard !Task.isCancelled else { return }
            KeyboardCleaner.shared.stop()
        }
    }

    func stop() {
        endTask?.cancel()
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        guard until != nil else { return }
        until = nil
        LiveActivityCenter.shared.keyboardCleanActive = false
        Haptics.tap(.levelChange)
    }

    fileprivate func reenable() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    func loadPreview(_ on: Bool = true) {
        until = on ? .now.addingTimeInterval(42) : nil
    }
}

private nonisolated func keyboardCleanerCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                                     userInfo: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        MainActor.assumeIsolated { KeyboardCleaner.shared.reenable() }
        return Unmanaged.passUnretained(event)
    }
    // Consumed.
    return nil
}

/// Shows pressed shortcuts (keys pressed together with ⌘, ⌃ or ⌥, and ⎋) as keys in the notch.
/// For screen recordings and presentations; plain typed text is not shown and never stored anywhere.
@Observable
final class KeystrokeOverlay {
    static let shared = KeystrokeOverlay()

    private(set) var keys: [String] = []
    /// Counter when the same shortcut is pressed repeatedly (×3).
    private(set) var repeatCount = 1

    @ObservationIgnored private var tap: CFMachPort?
    @ObservationIgnored private var source: CFRunLoopSource?
    @ObservationIgnored private var lastPress = Date.distantPast

    /// Called when a setting or permission changes.
    func refresh() {
        let wanted = AppSettings.shared.showKeystrokes && AXIsProcessTrusted() && !PreviewRenderer.isRendering
        if wanted && tap == nil { install() }
        if !wanted && tap != nil { remove() }
    }

    private func install() {
        let mask = CGEventMask(1 << 10)
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
                                          eventsOfInterest: mask, callback: keystrokeCallback, userInfo: nil) else { return }
        self.tap = tap
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func remove() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
    }

    fileprivate func reenable() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    fileprivate func handle(code: Int, flags: CGEventFlags, key: String) {
        let command = flags.contains(.maskCommand), control = flags.contains(.maskControl), option = flags.contains(.maskAlternate)
        guard command || control || option || code == 53 else { return }
        guard !KeyboardCleaner.shared.isActive else { return }
        var caps: [String] = []
        if control { caps.append("⌃") }
        if option { caps.append("⌥") }
        if flags.contains(.maskShift) { caps.append("⇧") }
        if command { caps.append("⌘") }
        caps.append(key)
        if caps == keys, Date.now.timeIntervalSince(lastPress) < 1.4 {
            repeatCount += 1
        } else {
            keys = caps
            repeatCount = 1
        }
        lastPress = .now
        LiveActivityCenter.shared.show(.keystroke, for: 1.4)
    }

    private nonisolated static let special: [Int: String] = [
        36: "↩", 76: "⌤", 48: "⇥", 49: String(localized: "key.space", defaultValue: "Space"), 51: "⌫", 117: "⌦", 53: "⎋",
        123: "←", 124: "→", 125: "↓", 126: "↑", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12",
    ]

    fileprivate nonisolated static func name(of code: Int, event: CGEvent) -> String {
        if let name = special[code] { return name }
        // The character from the keyboard layout without modifier keys (not the special character produced with ⌥).
        var length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        if let copy = event.copy() {
            copy.flags = []
            copy.keyboardGetUnicodeString(maxStringLength: 4, actualStringLength: &length, unicodeString: &characters)
        }
        let text = String(utf16CodeUnits: characters, count: length).uppercased(with: keyCaseLocale)
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "?" : text
    }

    func loadPreview() {
        keys = ["⇧", "⌘", "4"]
        repeatCount = 1
    }
}

/// Rule for uppercasing key names. On a Turkish keyboard the "i" key types "İ"; in other languages this rule breaks "i".
/// Since the keyboard layout's language can't be read safely from the event listener's thread, the Mac's language list is used.
private nonisolated let keyCaseLocale: Locale = Locale.preferredLanguages.contains { $0.hasPrefix("tr") }
    ? Locale(identifier: "tr_TR") : Locale(identifier: "en_US_POSIX")

private nonisolated func keystrokeCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                               userInfo: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        MainActor.assumeIsolated { KeystrokeOverlay.shared.reenable() }
    } else if type == .keyDown {
        let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
        let flags = event.flags
        // For plain typing the character is never resolved.
        guard flags.contains(.maskCommand) || flags.contains(.maskControl) || flags.contains(.maskAlternate) || code == 53 else {
            return Unmanaged.passUnretained(event)
        }
        let key = KeystrokeOverlay.name(of: code, event: event)
        MainActor.assumeIsolated { KeystrokeOverlay.shared.handle(code: code, flags: flags, key: key) }
    }
    return Unmanaged.passUnretained(event)
}

// MARK: - Views

struct KeyboardCleanLeading: View {
    var body: some View {
        Image(systemName: "keyboard.badge.ellipsis")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.cyan)
            .symbolEffect(.pulse, isActive: !PreviewRenderer.isRendering)
    }
}

struct KeyboardCleanTrailing: View {
    @State private var cleaner = KeyboardCleaner.shared

    var body: some View {
        if let until = cleaner.until {
            Text(timerInterval: Date.now...max(until, .now), countsDown: true, showsHours: false)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.cyan.mix(with: .white, by: 0.3))
                .multilineTextAlignment(.trailing)
        }
    }
}

struct KeyboardCleanBanner: View {
    var body: some View {
        HStack(spacing: 8) {
            Text("Keyboard locked for cleaning")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))
                .lineLimit(1)
            Spacer(minLength: 4)
            PillButton(title: String(localized: "Finish"), tint: .white, text: .black) { KeyboardCleaner.shared.stop() }
        }
        .padding(.bottom, 4)
    }
}

struct KeystrokeLeading: View {
    var body: some View {
        Image(systemName: "command")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.white.opacity(0.7))
    }
}

struct KeystrokeTrailing: View {
    @State private var overlay = KeystrokeOverlay.shared

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(overlay.keys.enumerated()), id: \.offset) { _, key in
                Text(key)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, key.count > 1 ? 5 : 0)
                    .frame(minWidth: 18, minHeight: 18)
                    .background(RoundedRectangle(cornerRadius: 4.5).fill(.white.opacity(0.16)))
                    .overlay(RoundedRectangle(cornerRadius: 4.5).stroke(.white.opacity(0.22), lineWidth: 0.5))
            }
            if overlay.repeatCount > 1 {
                Text(verbatim: "×\(overlay.repeatCount)")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .lineLimit(1)
        .fixedSize()
    }
}
