import SwiftUI

// MARK: - Modules (tabs)

extension NotchTab {
    /// Home is always first and cannot be turned off.
    var isRemovable: Bool { self != .home }

    var isEnabled: Bool {
        let settings = AppSettings.shared
        return switch self {
        case .home: true
        case .notifications: settings.mirrorNotifications
        case .clipboard: settings.clipboardEnabled
        case .notes: settings.notesEnabled
        case .shelf: settings.shelfEnabled
        case .calendar: settings.calendarEnabled
        case .timer: settings.timerEnabled
        case .system: settings.systemStatsEnabled
        case .ai: settings.aiEnabled
        }
    }

    /// Turn the module on/off; a disabled module does not run in the background either.
    func setEnabled(_ on: Bool) {
        let settings = AppSettings.shared
        switch self {
        case .home: break
        case .notifications: settings.mirrorNotifications = on
        case .clipboard:
            settings.clipboardEnabled = on
            ClipboardHistory.shared.updateHotKey()
        case .notes: settings.notesEnabled = on
        case .shelf: settings.shelfEnabled = on
        case .calendar: settings.calendarEnabled = on
        case .timer: settings.timerEnabled = on
        case .system: settings.systemStatsEnabled = on
        case .ai:
            settings.aiEnabled = on
            if on { AIUsageService.shared.start() }
        }
    }

    var summary: String {
        switch self {
        case .home: String(localized: "Music, calendar, and Mirror")
        case .notifications: String(localized: "Notification history, replies, and code copying")
        case .clipboard: String(localized: "History of what you copy")
        case .notes: String(localized: "Quick Note and reminders")
        case .shelf: String(localized: "Files you drag and drop")
        case .calendar: String(localized: "Today’s events")
        case .timer: String(localized: "Timer, Pomodoro, and stopwatch")
        case .system: String(localized: "CPU, memory, network, sound, and display")
        case .ai: String(localized: "AI usage limits and spending")
        }
    }

    /// All tabs in the user's order (including disabled ones); home first.
    static var ordered: [NotchTab] {
        let saved = AppSettings.shared.tabOrder.compactMap(NotchTab.init(rawValue:)).filter(\.isRemovable)
        let missing = allCases.filter { $0.isRemovable && !saved.contains($0) }
        return [.home] + saved + missing
    }

    static var visible: [NotchTab] { ordered.filter(\.isEnabled) }

    /// Move the tab one step left (-1) or right (+1) among the enabled tabs.
    func move(by step: Int) {
        var list = Self.ordered.filter(\.isRemovable)
        guard let index = list.firstIndex(of: self) else { return }
        // Swap with the next visible neighbor, skipping disabled tabs.
        var target = index + step
        while list.indices.contains(target), !list[target].isEnabled { target += step }
        guard list.indices.contains(target) else { return }
        list.swapAt(index, target)
        AppSettings.shared.tabOrder = list.map(\.rawValue)
    }

    static func move(from source: IndexSet, to destination: Int) {
        var list = ordered.filter(\.isRemovable)
        list.move(fromOffsets: source, toOffset: destination)
        AppSettings.shared.tabOrder = list.map(\.rawValue)
    }
}

// MARK: - Quick actions

enum QuickAction: String, CaseIterable, Identifiable {
    case microphone, keepAwake, keepOnline, keyboardClean, qr, mirror, keystrokes, pet
    var id: String { rawValue }

    var title: String {
        switch self {
        case .microphone: String(localized: "Microphone")
        case .keepAwake: String(localized: "Keep Awake")
        case .keepOnline: String(localized: "Stay Online")
        case .keyboardClean: String(localized: "Clean Keyboard")
        case .qr: String(localized: "Scan QR")
        case .mirror: String(localized: "Mirror")
        case .keystrokes: String(localized: "Show Keys")
        case .pet: String(localized: "Pet")
        }
    }

    var symbol: String {
        switch self {
        case .microphone: MicrophoneMute.shared.isMuted ? "mic.slash.fill" : "mic.fill"
        case .keepAwake: keepAwakeOnly ? "cup.and.saucer.fill" : "cup.and.saucer"
        case .keepOnline: KeepAwake.shared.appearsOnline ? "person.wave.2.fill" : "person.wave.2"
        case .keyboardClean: "keyboard"
        case .qr: "qrcode.viewfinder"
        case .mirror: MirrorController.shared.isRunning ? "web.camera.fill" : "web.camera"
        case .keystrokes: "command"
        case .pet: "pawprint.fill"
        }
    }

    var isActive: Bool {
        switch self {
        case .microphone: MicrophoneMute.shared.isMuted
        case .keepAwake: keepAwakeOnly
        case .keepOnline: KeepAwake.shared.appearsOnline
        case .keyboardClean: KeyboardCleaner.shared.isActive
        case .qr: false
        case .mirror: MirrorController.shared.isRunning
        case .keystrokes: AppSettings.shared.showKeystrokes
        case .pet: AppSettings.shared.petEnabled
        }
    }

    var tint: Color {
        switch self {
        case .microphone: .red
        case .keepAwake: .orange
        case .keepOnline: .green
        case .keyboardClean: .cyan
        case .qr: .accentColor
        case .mirror: .green
        case .keystrokes: .purple
        case .pet: .orange
        }
    }

    /// Short text under the tile describing its state.
    var status: String {
        switch self {
        case .microphone: MicrophoneMute.shared.isMuted ? String(localized: "Muted") : String(localized: "On")
        case .keepAwake, .keepOnline:
            if !isActive { String(localized: "Off") }
            else if let until = KeepAwake.shared.until { String(localized: "Until \(until.formatted(date: .omitted, time: .shortened))") }
            else { String(localized: "No limit") }
        case .keyboardClean: KeyboardCleaner.shared.isActive ? String(localized: "Locked") : String(localized: "60 sec")
        case .qr: String(localized: "From screen")
        case .mirror, .keystrokes, .pet: isActive ? String(localized: "On") : String(localized: "Off")
        }
    }

    /// If the action depends on another setting (mirror module), it is shown only while that is on.
    var isAvailable: Bool {
        switch self {
        case .mirror: AppSettings.shared.mirrorEnabled
        default: true
        }
    }

    /// Keep awake and stay online cannot both be on; online mode already includes keeping awake.
    private var keepAwakeOnly: Bool { KeepAwake.shared.isActive && !KeepAwake.shared.appearsOnline }

    var isPinned: Bool { AppSettings.shared.headerActions.contains(rawValue) }

    func togglePinned() {
        var list = AppSettings.shared.headerActions
        if let index = list.firstIndex(of: rawValue) { list.remove(at: index) } else { list.append(rawValue) }
        AppSettings.shared.headerActions = list
    }

    /// If `vm` is given, closes the notch when the action requires it (QR, keyboard).
    func perform(_ vm: NotchViewModel?) {
        switch self {
        case .microphone: MicrophoneMute.shared.toggle()
        case .keepAwake: KeepAwake.shared.toggle()
        case .keepOnline: KeepAwake.shared.toggleOnline()
        case .keyboardClean:
            if KeyboardCleaner.shared.isActive {
                KeyboardCleaner.shared.stop()
            } else {
                vm?.unpin()
                vm?.close()
                KeyboardCleaner.shared.start()
            }
        case .qr:
            vm?.close()
            QRScanner.shared.scan()
        case .mirror:
            if !MirrorController.shared.isRunning { vm?.tab = .home }
            MirrorController.shared.toggle()
        case .keystrokes:
            let settings = AppSettings.shared
            settings.showKeystrokes.toggle()
            if settings.showKeystrokes && !AXIsProcessTrusted() { HUDController.shared.requestAccessibility() }
            KeystrokeOverlay.shared.refresh()
        case .pet:
            AppSettings.shared.petEnabled.toggle()
            DesktopPet.shared.setEnabled(AppSettings.shared.petEnabled)
        }
    }

    @ViewBuilder
    var contextMenu: some View {
        if self == .keepAwake || self == .keepOnline {
            let online = self == .keepOnline
            Button("30 Minutes") { KeepAwake.shared.start(minutes: 30, online: online) }
            Button("1 Hour") { KeepAwake.shared.start(minutes: 60, online: online) }
            Button("2 Hours") { KeepAwake.shared.start(minutes: 120, online: online) }
            Button("4 Hours") { KeepAwake.shared.start(minutes: 240, online: online) }
            Button("Indefinitely") { KeepAwake.shared.start(minutes: nil, online: online) }
            if isActive { Button("Turn Off") { KeepAwake.shared.stop() } }
            Divider()
        }
        Button(isPinned ? "Remove from Top Bar" : "Pin to Top Bar") { togglePinned() }
    }

    static var pinned: [QuickAction] {
        AppSettings.shared.headerActions.compactMap(QuickAction.init(rawValue:)).filter(\.isAvailable)
    }
}

// MARK: - Control panel

/// Panel opened with the grid button in the top bar of the open notch: quick actions and modules.
struct ControlPanel: View {
    let vm: NotchViewModel
    // Observation: the tiles' state is read from these objects.
    @State private var settings = AppSettings.shared
    @State private var microphone = MicrophoneMute.shared
    @State private var keepAwake = KeepAwake.shared
    @State private var mirror = MirrorController.shared
    @State private var cleaner = KeyboardCleaner.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                ForEach(QuickAction.allCases.filter(\.isAvailable)) { action in
                    QuickActionTile(action: action) { action.perform(vm) }
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("MODULES")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.4))
                    Spacer()
                    Button {
                        vm.close()
                        SettingsWindowController.shared.show(page: .modules)
                    } label: {
                        Text("Reorder and Edit…")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    .buttonStyle(.plain)
                }
                HStack(spacing: 4) {
                    ForEach(NotchTab.ordered.filter(\.isRemovable)) { tab in
                        ModuleChip(tab: tab, on: tab.isEnabled) {
                            if tab.isEnabled && vm.tab == tab { vm.tab = .home; vm.showsControls = true }
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { tab.setEnabled(!tab.isEnabled) }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.top, 2)
    }
}

private struct QuickActionTile: View {
    let action: QuickAction
    let perform: () -> Void
    @State private var hovering = false

    var body: some View {
        let active = action.isActive
        Button(action: perform) {
            VStack(spacing: 4) {
                Image(systemName: action.symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(active ? .white : .white.opacity(0.8))
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(active ? action.tint.opacity(0.9) : .white.opacity(hovering ? 0.16 : 0.1)))
                    .contentTransition(.symbolEffect(.replace))
                Text(action.title)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(action.status)
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.4))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.white.opacity(hovering ? 0.07 : 0.035)))
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            // Pinning to the top bar: if pinned, always visible; otherwise visible on hover.
            if action.isPinned || hovering {
                Button(action: action.togglePinned) {
                    Image(systemName: action.isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(action.isPinned ? Color.accentColor : .white.opacity(0.55))
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(action.isPinned ? "Remove from Top Bar" : "Pin to Top Bar")
                .padding(2)
                .transition(.opacity)
            }
        }
        .contextMenu { action.contextMenu }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: active)
    }
}

private struct ModuleChip: View {
    let tab: NotchTab
    let on: Bool
    let toggle: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 4) {
                Image(systemName: tab.symbol).font(.system(size: 9, weight: .semibold))
                Text(tab.title).font(.system(size: 9.5, weight: .semibold)).lineLimit(1)
            }
            .foregroundStyle(.white.opacity(on ? 0.92 : 0.38))
            .padding(.horizontal, 7)
            .frame(height: 20)
            .background(Capsule().fill(.white.opacity(on ? 0.15 : (hovering ? 0.06 : 0))))
            .overlay(Capsule().strokeBorder(.white.opacity(on ? 0 : 0.14), style: StrokeStyle(lineWidth: 0.8, dash: [2.5, 2])))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help(on ? "Turn off the \(tab.title) module" : "Turn on the \(tab.title) module")
        .onHover { hovering = $0 }
    }
}
