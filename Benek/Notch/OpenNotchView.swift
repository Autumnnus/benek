import SwiftUI

/// Open notch: top row (tabs + shortcuts) and the selected page.
struct OpenNotchView: View {
    let vm: NotchViewModel
    let namespace: Namespace.ID

    var body: some View {
        let geometry = vm.geometry
        VStack(spacing: 0) {
            OpenHeader(vm: vm)
                .frame(height: geometry.headerHeight)
                .padding(.top, geometry.style == .island ? 6 : 0)
                // The tab name label overflows above the page; keep it from ending up underneath.
                .zIndex(1)

            ZStack {
                if vm.showsControls {
                    ControlPanel(vm: vm)
                        .transition(.blurFade)
                } else if vm.showsPetCreator {
                    PetCreatorPage(vm: vm)
                        .transition(.blurFade)
                } else {
                switch vm.tab {
                case .home:
                    HomePage(vm: vm, namespace: namespace)
                        .transition(.blurFade)
                case .notifications:
                    NotificationsPage(vm: vm)
                        .transition(.blurFade)
                case .clipboard:
                    ClipboardPage()
                        .transition(.blurFade)
                case .notes:
                    NotesPage()
                        .transition(.blurFade)
                case .shelf:
                    ShelfPage(vm: vm)
                        .transition(.blurFade)
                case .calendar:
                    CalendarPage()
                        .transition(.blurFade)
                case .timer:
                    TimerTabPage()
                        .transition(.blurFade)
                case .system:
                    SystemStatsPage()
                        .transition(.blurFade)
                case .ai:
                    AIUsagePage()
                        .transition(.blurFade)
                }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 18)
            .padding(.top, 4)
            .padding(.bottom, 14)
            .animation(.spring(response: 0.35, dampingFraction: 0.86), value: vm.tab)
            .animation(.spring(response: 0.35, dampingFraction: 0.86), value: vm.showsControls)
            .animation(.spring(response: 0.35, dampingFraction: 0.86), value: vm.showsPetCreator)
        }
        .padding(.horizontal, geometry.openEar)
        .frame(width: geometry.openSize.width, height: geometry.openSize.height, alignment: .top)
    }
}

private struct OpenHeader: View {
    let vm: NotchViewModel
    @State private var battery = BatteryMonitor.shared
    @State private var shelf = ShelfStore.shared
    @State private var focus = FocusMonitor.shared
    @State private var notifications = NotificationMirror.shared
    @State private var cleaner = KeyboardCleaner.shared
    // The icons/state of pinned actions are read from these.
    @State private var microphone = MicrophoneMute.shared
    @State private var keepAwake = KeepAwake.shared
    @State private var mirror = MirrorController.shared

    private func badge(for tab: NotchTab) -> Int {
        switch tab {
        case .shelf: shelf.items.count
        case .notifications: notifications.unreadCount
        default: 0
        }
    }

    var body: some View {
        // Redraw when the order and on/off state change.
        let _ = (vm.settings.tabOrder, vm.settings.headerActions)
        if vm.geometry.hasPhysicalNotch {
            // A MacBook's notch has no pixels (the camera sits there). Both sides get exactly half of what is
            // left, so nothing can slide under it; if the tabs don't fit, the selected tab drops its name.
            let gap = vm.geometry.closedBody.width + 12
            let side = max(0, (vm.geometry.openWidth - 36 - gap) / 2)
            HStack(spacing: 0) {
                ViewThatFits(in: .horizontal) {
                    tabs(showTitles: true)
                    tabs(showTitles: false)
                }
                .frame(width: side, alignment: .leading)
                Color.clear.frame(width: gap)
                trailing
                    .frame(width: side, alignment: .trailing)
            }
            .padding(.horizontal, 18)
        } else {
            HStack(spacing: 0) {
                tabs(showTitles: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: 24)
                trailing
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.horizontal, 18)
        }
    }

    private func tabs(showTitles: Bool) -> some View {
        HStack(spacing: 2) {
            ForEach(NotchTab.visible) { tab in
                let selected = vm.tab == tab && !vm.showsControls && !vm.showsPetCreator
                TabPill(tab: tab, selected: selected, showsTitle: showTitles, badge: badge(for: tab)) {
                    vm.tab = tab
                    vm.showsControls = false
                    vm.showsPetCreator = false
                }
                .contextMenu {
                    if tab.isRemovable {
                        Button("Move Left") { withAnimation(.spring(response: 0.3)) { tab.move(by: -1) } }
                        Button("Move Right") { withAnimation(.spring(response: 0.3)) { tab.move(by: 1) } }
                        Divider()
                        Button("Turn Off \(tab.title)") {
                            if vm.tab == tab { vm.tab = .home }
                            withAnimation(.spring(response: 0.3)) { tab.setEnabled(false) }
                        }
                    }
                    Button("Edit Modules…") { vm.showsControls = true }
                }
            }
        }
    }

    private var trailing: some View {
        HStack(spacing: 4) {
            if cleaner.isActive {
                KeyboardCleanPill()
            } else {
                if let state = battery.state {
                    BatteryLabel(level: state.level, isCharging: state.isCharging)
                        .padding(.trailing, 4)
                }
                if let active = focus.active {
                    Image(systemName: active.symbol)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.indigo.mix(with: .white, by: 0.35))
                        .help(active.name)
                        .padding(.trailing, 2)
                }
                ForEach(QuickAction.pinned) { action in
                    HeaderButton(symbol: action.symbol, active: action.isActive,
                                 tint: action == .microphone && action.isActive ? .red : nil,
                                 help: String(localized: "\(action.title): \(action.status)")) {
                        action.perform(vm)
                    }
                    .contextMenu { action.contextMenu }
                }
            }
            HeaderButton(symbol: vm.showsControls ? "square.grid.2x2.fill" : "square.grid.2x2",
                         active: vm.showsControls, help: String(localized: "Quick actions and modules")) {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { vm.showsControls.toggle() }
            }
            HeaderButton(symbol: vm.isPinned ? "pin.fill" : "pin", active: vm.isPinned,
                         help: vm.isPinned ? String(localized: "Pinned — stays open when the pointer moves away. Click to unpin.") : String(localized: "Keep open (pin)")) {
                vm.togglePin()
            }
            .rotationEffect(.degrees(vm.isPinned ? 0 : 35))
            HeaderButton(symbol: "gearshape.fill", help: String(localized: "Settings")) {
                vm.close()
                SettingsWindowController.shared.show()
            }
        }
    }
}

/// Time left in the top bar while the keyboard is being cleaned, and "End".
private struct KeyboardCleanPill: View {
    @State private var cleaner = KeyboardCleaner.shared

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "keyboard.badge.ellipsis")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.cyan)
            if let until = cleaner.until {
                Text(timerInterval: Date.now...max(until, .now), countsDown: true, showsHours: false)
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 30)
            }
            PillButton(title: String(localized: "Finish"), tint: .white, text: .black) { cleaner.stop() }
        }
        .padding(.leading, 8)
        .padding(.trailing, 2)
        .frame(height: 24)
        .background(Capsule().fill(.cyan.opacity(0.14)))
        .padding(.trailing, 4)
    }
}

private struct TabPill: View {
    let tab: NotchTab
    /// Expands only with the selected tab's name. Expanding on hover shifted the neighbors and
    /// changed the tab under the mouse; the name now appears as a label below instead.
    let selected: Bool
    /// False on MacBooks when the tabs would not fit next to the notch: the selected tab is only highlighted.
    var showsTitle = true
    var badge: Int = 0
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: tab.symbol)
                    .font(.system(size: 11, weight: .semibold))
                if selected && showsTitle {
                    Text(tab.title)
                        .font(.system(size: 11, weight: .semibold))
                        .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .leading)))
                }
                if badge > 0 && !selected {
                    Text("\(badge)")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(.white.opacity(0.22)))
                }
            }
            .foregroundStyle(selected ? .white : .white.opacity(hovering ? 0.85 : 0.55))
            .padding(.horizontal, 7)
            .frame(height: 22)
            .background(
                Capsule().fill(.white.opacity(selected ? 0.16 : (hovering ? 0.08 : 0)))
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .overlay(alignment: .top) {
            if hovering && !selected {
                Text(tab.title)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .frame(height: 18)
                    .background(Capsule().fill(Color(white: 0.2)))
                    .fixedSize()
                    .offset(y: 26)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .onHover { hovering = $0 }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: selected)
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

struct HeaderButton: View {
    let symbol: String
    var active = false
    /// Constant color (e.g. red while muted); overrides `active`'s highlight color.
    var tint: Color? = nil
    var help: String = ""
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint ?? (active ? Color.accentColor : .white.opacity(hovering ? 0.95 : 0.6)))
                .frame(width: 24, height: 22)
                .background(Circle().fill(.white.opacity(hovering ? 0.1 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

/// Home page: media player + calendar or mirror; if coding agents are running or just
/// finished, a short list above the right column.
private struct HomePage: View {
    let vm: NotchViewModel
    let namespace: Namespace.ID
    @State private var mirror = MirrorController.shared
    @State private var agents = AgentSessions.shared

    var body: some View {
        let showsMirror = mirror.isRunning && vm.settings.mirrorEnabled
        let showsAgents = !showsMirror && vm.settings.agentActivity && HomeAgentsWidget.hasContent()
        let hasSide = showsMirror || vm.settings.calendarEnabled || showsAgents
        HStack(spacing: 16) {
            if vm.settings.mediaEnabled {
                MediaPlayerView(vm: vm, namespace: namespace)
                    .frame(maxWidth: .infinity)
            }
            if hasSide && vm.settings.mediaEnabled {
                Rectangle()
                    .fill(.white.opacity(0.08))
                    .frame(width: 1)
                    .padding(.vertical, 6)
            }
            if showsMirror {
                MirrorView()
                    .frame(width: 132)
                    .transition(.blurFade)
            } else if vm.settings.calendarEnabled || showsAgents {
                VStack(alignment: .leading, spacing: 8) {
                    if showsAgents {
                        HomeAgentsWidget(limit: vm.settings.calendarEnabled ? 2 : 6)
                            .transition(.blurFade)
                    }
                    if vm.settings.calendarEnabled {
                        CalendarWidget()
                    }
                }
                .frame(width: vm.settings.mediaEnabled ? 180 : nil)
                .frame(maxWidth: vm.settings.mediaEnabled ? nil : .infinity, maxHeight: .infinity, alignment: .top)
                .transition(.blurFade)
            }
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.85), value: mirror.isRunning)
        .animation(.spring(response: 0.38, dampingFraction: 0.85), value: showsAgents)
    }
}
