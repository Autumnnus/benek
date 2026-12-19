import SwiftUI
import ServiceManagement
import AVFoundation
import EventKit

enum SettingsPage: String, CaseIterable, Identifiable {
    case general, modules, appearance, activities, media, hud, widgets, agents, pets, permissions, about
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: String(localized: "General")
        case .modules: String(localized: "Modules")
        case .appearance: String(localized: "Appearance")
        case .activities: String(localized: "Live Activities")
        case .media: String(localized: "Media")
        case .hud: String(localized: "Sound & Brightness")
        case .widgets: String(localized: "Tools")
        case .agents: String(localized: "AI Agents")
        case .pets: String(localized: "settings.page.pet", defaultValue: "Pet")
        case .permissions: String(localized: "Permissions")
        case .about: String(localized: "About")
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .modules: "square.grid.3x2.fill"
        case .appearance: "paintbrush.fill"
        case .activities: "bolt.horizontal.fill"
        case .media: "music.note"
        case .hud: "speaker.wave.2.fill"
        case .widgets: "square.grid.2x2.fill"
        case .agents: "sparkles"
        case .pets: "pawprint.fill"
        case .permissions: "lock.shield.fill"
        case .about: "info.circle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .general: .gray
        case .modules: .purple
        case .appearance: .indigo
        case .activities: .orange
        case .media: .pink
        case .hud: .blue
        case .widgets: .green
        case .agents: .cyan
        case .pets: .brown
        case .permissions: .teal
        case .about: .secondary
        }
    }
}

/// Which page is open in the settings window; shared so that a specific page can be opened from the notch.
@Observable
final class SettingsRouter {
    static let shared = SettingsRouter()
    var page: SettingsPage = .general

    // Arama
    var query = ""
    /// Narrows the results to a single page.
    var scope: SettingsPage?
    /// Result selected with the keyboard (in on-screen order).
    var selection = 0
    /// Row reached from search: scrolled to and flashes.
    var highlight: String?
    var highlightOn = false
    /// When incremented, the search field gives up focus (on going to a result, on pressing esc).
    var endSearch = 0
    @ObservationIgnored var flashTask: Task<Void, Never>?
}

struct SettingsView: View {
    @Bindable private var router = SettingsRouter.shared
    @FocusState private var searchFocused: Bool

    private var isSearching: Bool { !router.query.trimmingCharacters(in: .whitespaces).isEmpty || searchFocused }

    var body: some View {
        NavigationSplitView {
            List(SettingsPage.allCases, selection: Binding(get: { router.page }, set: { page in
                // While searching, picking a page from the sidebar ends the search.
                router.query = ""
                searchFocused = false
                if let page { router.page = page }
            })) { page in
                let matches = router.query.isEmpty ? 0 : router.results.filter { $0.entry.page == page }.count
                Label {
                    Text(page.title)
                } icon: {
                    Image(systemName: page.symbol)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(page.tint.gradient))
                }
                .badge(matches)
                .opacity(router.query.isEmpty || matches > 0 ? 1 : 0.45)
                .tag(page)
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 210, max: 250)
        } detail: {
            if isSearching {
                SettingsSearchResultsView()
                    .navigationTitle("Search Results")
            } else {
                ScrollViewReader { proxy in
                    Group {
                        switch router.page {
                        case .general: GeneralSettings()
                        case .modules: ModulesSettings()
                        case .appearance: AppearanceSettings()
                        case .activities: ActivitySettings()
                        case .media: MediaSettings()
                        case .hud: HUDSettings()
                        case .widgets: WidgetSettings()
                        case .agents: AgentSettings()
                        case .pets: PetsSettings()
                        case .permissions: PermissionSettings()
                        case .about: AboutSettings()
                        }
                    }
                    .formStyle(.grouped)
                    .navigationTitle(router.page.title)
                    .onChange(of: router.highlight, initial: true) { _, id in
                        guard let id else { return }
                        // If the page was just drawn, let it settle first.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                            withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo(id, anchor: .center) }
                        }
                    }
                }
            }
        }
        .searchable(text: $router.query, placement: .sidebar, prompt: "Search settings")
        .searchFocused($searchFocused)
        .onSubmit(of: .search) { router.openSelected() }
        .onChange(of: router.endSearch) { searchFocused = false }
        .background {
            // ⌘F: move to the search field.
            Button("") { searchFocused = true }
                .keyboardShortcut("f", modifiers: .command)
                .hidden()
        }
        .frame(minWidth: 760, minHeight: 520)
    }
}

// MARK: - Sayfalar

private struct GeneralSettings: View {
    @Bindable private var settings = AppSettings.shared
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var language = AppLanguage.chosen

    var body: some View {
        Form {
            Section {
                WelcomeHeader()
            }
            Section("Startup") {
                Toggle(String(localized: "settings.general.launchAtLogin", defaultValue: "Open at login"), isOn: $launchAtLogin).settingsAnchor("launchAtLogin")
                    .onChange(of: launchAtLogin) { _, enabled in
                        do {
                            if enabled { try SMAppService.mainApp.register() }
                            else { try SMAppService.mainApp.unregister() }
                        } catch {
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                Toggle("Show icon in menu bar", isOn: $settings.showMenuBarIcon).settingsAnchor("showMenuBarIcon")
                Toggle("Check for updates automatically", isOn: $settings.checkForUpdates).settingsAnchor("checkForUpdates")
                    .onChange(of: settings.checkForUpdates) { UpdateChecker.shared.applySettings() }
            }
            Section {
                Picker("Language", selection: $language) {
                    Text("System Language").tag("")
                    Divider()
                    ForEach(AppLanguage.supported, id: \.code) { item in
                        Text(verbatim: item.name).tag(item.code)
                    }
                }
                .settingsAnchor("language")
                .onChange(of: language) { _, code in AppLanguage.chosen = code }
                if language != AppLanguage.atLaunch {
                    LabeledContent {
                        Button("Restart Now") { AppLanguage.relaunch() }
                    } label: {
                        Text("Benek needs to restart to switch the language.")
                            .foregroundStyle(.secondary)
                    }
                }
            } footer: {
                Text("You can also set it in System Settings › General › Language & Region, under Applications.")
            }
            Section {
                Toggle("Open on hover", isOn: $settings.openOnHover).settingsAnchor("openOnHover")
                if settings.openOnHover {
                    LabeledContent("Opening delay") {
                        HStack {
                            Slider(value: $settings.hoverDelay, in: 0...0.8, step: 0.05)
                                .frame(width: 180)
                            Text(settings.hoverDelay == 0 ? String(localized: "Instant") : String(format: String(localized: "%.2f s"), settings.hoverDelay))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 60, alignment: .trailing)
                        }
                    }
                    .settingsAnchor("hoverDelay")
                }
                Toggle("Swipe with two fingers to open and close", isOn: $settings.swipeGestures).settingsAnchor("swipeGestures")
                Toggle("Haptic feedback (trackpad)", isOn: $settings.hapticsEnabled).settingsAnchor("hapticsEnabled")
                Toggle("Sound effects (connections, charging, Focus)", isOn: $settings.soundEffects).settingsAnchor("soundEffects")
            } header: {
                Text("Interaction")
            } footer: {
                Text(settings.openOnHover
                     ? String(localized: "Opens when you move the pointer over the notch and closes when you move away. To keep it open, click the pin in the top bar. For alerts with buttons (like keyboard cleaning or approval requests), the notch opens only when you click it, not on hover.")
                     : String(localized: "Click the notch to open it. It closes when you move the pointer away. To keep it open, click the pin in the top bar. For alerts with buttons (like keyboard cleaning or approval requests), the notch opens only when you click it, not on hover."))
            }
        }
    }
}

private struct WelcomeHeader: View {
    /// The tour button lives on General only; About shows just the app.
    var showsTour = true

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LinearGradient(colors: [Color(white: 0.22), .black], startPoint: .top, endPoint: .bottom))
                Capsule().fill(.black).frame(width: 34, height: 12)
                    .overlay(Capsule().stroke(.white.opacity(0.15), lineWidth: 0.5))
                    .offset(y: -12)
            }
            .frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text("Benek").font(.title3.weight(.semibold))
                Text("Hover over the notch to find music, your calendar, the Shelf, and timers. Volume, charging, and Bluetooth alerts show up as Live Activities.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if showsTour {
                    Button("Start Welcome Tour") { OnboardingWindowController.shared.show() }
                        .settingsAnchor("onboarding")
                        .padding(.top, 4)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

private struct AppearanceSettings: View {
    @Bindable private var settings = AppSettings.shared
    private let hasPhysicalNotch = NSScreen.screens.contains { $0.physicalNotchSize != nil }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    ForEach(NotchStyle.allCases) { style in
                        StyleCard(style: style, selected: settings.notchStyle == style) {
                            settings.notchStyle = style
                        }
                    }
                }
                .padding(.vertical, 4)
                .settingsAnchor("notchStyle")
            } header: {
                Text("Style on displays without a notch")
            } footer: {
                Text(hasPhysicalNotch ? String(localized: "Displays with a physical notch always use the notch style.")
                                      : String(localized: "This Mac’s display doesn’t have a physical notch, so a virtual one is drawn."))
            }
            Section("Material") {
                Picker("Fill", selection: $settings.material) {
                    ForEach(NotchMaterial.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .settingsAnchor("material")
                if settings.material != .black {
                    LabeledContent("Darkness") {
                        HStack(spacing: 8) {
                            Image(systemName: "sun.max").foregroundStyle(.secondary)
                            Slider(value: $settings.glassDarkness, in: 0...1)
                            Image(systemName: "moon.fill").foregroundStyle(.secondary)
                        }
                    }
                    .settingsAnchor("glassDarkness")
                }
                Picker("Outline", selection: $settings.outline) {
                    ForEach(NotchOutline.allCases) { Text($0.title).tag($0) }
                }
                .settingsAnchor("outline")
                Toggle("Shadow", isOn: $settings.shadowEnabled).settingsAnchor("shadowEnabled")
            }
            Section("Size and motion") {
                Picker("Open notch width", selection: $settings.openWidth) {
                    ForEach(OpenWidth.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .settingsAnchor("openWidth")
                if !hasPhysicalNotch {
                    LabeledContent("Notch width") {
                        Slider(value: $settings.closedWidthOffset, in: -50...80, step: 2) {
                            EmptyView()
                        } minimumValueLabel: { Image(systemName: "minus") } maximumValueLabel: { Image(systemName: "plus") }
                            .frame(width: 220)
                    }
                    .settingsAnchor("closedWidthOffset")
                    LabeledContent("Notch height") {
                        Slider(value: $settings.closedHeightOffset, in: -6...10, step: 1) {
                            EmptyView()
                        } minimumValueLabel: { Image(systemName: "minus") } maximumValueLabel: { Image(systemName: "plus") }
                            .frame(width: 220)
                    }
                    .settingsAnchor("closedHeightOffset")
                }
                Picker("Animation speed", selection: $settings.animationSpeed) {
                    Text("Fast").tag(0.75)
                    Text("Normal").tag(1.0)
                    Text("Slow").tag(1.3)
                }
                .pickerStyle(.segmented)
                .settingsAnchor("animationSpeed")
                Button("Reset to Default Size") {
                    settings.closedWidthOffset = 0
                    settings.closedHeightOffset = 0
                    settings.openWidth = .regular
                }
                .settingsAnchor("resetSize")
            }
            Section("Display") {
                Picker("Show on", selection: $settings.displayTarget) {
                    ForEach(DisplayTarget.allCases) { Text($0.title).tag($0) }
                }
                .settingsAnchor("displayTarget")
                Toggle("Hide on displays without a notch when idle", isOn: $settings.hideIdleOnExternal).settingsAnchor("hideIdleOnExternal")
                Toggle("Hide in full-screen apps", isOn: $settings.hideInFullscreen).settingsAnchor("hideInFullscreen")
                Toggle("Turn off in Game Mode", isOn: $settings.hideInGameMode).settingsAnchor("hideInGameMode")
                Toggle("Hide from screen recordings and screen sharing", isOn: $settings.hideFromScreenRecording).settingsAnchor("hideFromScreenRecording")
            }
            Section {
                ForEach(settings.hiddenApps, id: \.self) { bundle in
                    HStack {
                        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 18, height: 18)
                            Text(FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""))
                        } else {
                            Text(bundle)
                        }
                        Spacer()
                        Button {
                            settings.hiddenApps.removeAll { $0 == bundle }
                        } label: {
                            Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                Button("Add App…") { addApp() }.settingsAnchor("hiddenApps")
            } header: {
                Text("Hide when these apps are in front")
            } footer: {
                Text("For apps that need your full attention, like games, presentations, or video editing.")
            }
        }
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if let bundle = Bundle(url: url)?.bundleIdentifier, !settings.hiddenApps.contains(bundle) {
                settings.hiddenApps.append(bundle)
            }
        }
    }
}

private struct StyleCard: View {
    let style: NotchStyle
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                ZStack(alignment: .top) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(LinearGradient(colors: [.indigo.opacity(0.55), .purple.opacity(0.35)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                    Rectangle().fill(.white.opacity(0.25)).frame(height: 9)
                    if style == .notch {
                        NotchShape(earRadius: 3, bottomRadius: 5)
                            .fill(.black)
                            .frame(width: 62, height: 13)
                    } else {
                        Capsule().fill(.black).frame(width: 52, height: 14).padding(.top, 3)
                    }
                }
                .frame(width: 150, height: 86)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(selected ? Color.accentColor : .secondary.opacity(0.25), lineWidth: selected ? 2.5 : 1)
                )
                Text(style.title).font(.callout.weight(selected ? .semibold : .regular))
            }
        }
        .buttonStyle(.plain)
    }
}

private struct NotificationSettingsSection: View {
    @Bindable private var settings = AppSettings.shared
    @State private var mirror = NotificationMirror.shared

    var body: some View {
        Section {
            Toggle("Show notifications in the notch", isOn: $settings.mirrorNotifications).settingsAnchor("mirrorNotifications")
            if settings.mirrorNotifications {
                Toggle("Show even when a Focus is on", isOn: $settings.notificationsDuringFocus).settingsAnchor("notificationsDuringFocus")
                Toggle(isOn: $settings.autoCopyCodes) {
                    Text("Copy verification codes automatically")
                    Text("When a notification contains a one-time code, it’s copied to the clipboard. It isn’t saved in Clipboard history and is cleared after 2 minutes. When this is off, you can copy the code with one click using the button next to it.")
                }
                .settingsAnchor("autoCopyCodes")
                Picker("Time on screen", selection: $settings.notificationDuration) {
                    ForEach([3.0, 5.0, 8.0, 12.0], id: \.self) { Text("\(Int($0)) seconds").tag($0) }
                }
                .settingsAnchor("notificationDuration")
                LabeledContent("Access") {
                    if mirror.hasAccess {
                        Label("Reading notifications", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Button("Grant Full Disk Access") { FocusMonitor.shared.openFullDiskAccessSettings() }
                    }
                }
                ForEach(settings.mutedNotificationApps, id: \.self) { bundle in
                    HStack {
                        AppIcon(bundleID: bundle, size: 18)
                        Text(NotificationMirror.Item(id: 0, bundleID: bundle, title: "", body: "").appName)
                        Text("muted").foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            settings.mutedNotificationApps.removeAll { $0 == bundle }
                        } label: {
                            Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Unmute this app")
                    }
                }
            }
        } header: {
            Text("Notifications")
        } footer: {
            Text("Incoming notifications appear in the notch for a few seconds and are grouped by app in the Notifications tab. Notifications silenced by a Focus collect there too. To mute an app, right-click one of its notifications in the tab. Requires Full Disk Access; notifications never leave this Mac.")
        }
    }
}

private struct ActivitySettings: View {
    @Bindable private var settings = AppSettings.shared
    @State private var focus = FocusMonitor.shared

    var body: some View {
        Form {
            Section {
                Toggle("Now playing", isOn: $settings.mediaLiveActivity).settingsAnchor("mediaLiveActivity")
                Toggle("Brief preview when the song changes", isOn: $settings.showSongChangeBanner).settingsAnchor("showSongChangeBanner")
                Toggle("Upcoming calendar event", isOn: $settings.eventActivity).settingsAnchor("eventActivity")
                if settings.eventActivity {
                    Picker("How early", selection: $settings.eventLeadMinutes) {
                        ForEach([5, 10, 15, 30], id: \.self) { Text("\($0) minutes").tag($0) }
                    }
                    .settingsAnchor("eventLeadMinutes")
                }
                Toggle("Charging, low battery, and Low Power Mode", isOn: $settings.batteryAlerts).settingsAnchor("batteryAlerts")
                Toggle("Bluetooth devices (AirPods, keyboards…)", isOn: $settings.bluetoothAlerts).settingsAnchor("bluetoothAlerts")
                    .onChange(of: settings.bluetoothAlerts) { _, enabled in
                        if enabled { BluetoothMonitor.shared.start() }
                    }
                Toggle("Animation when you unlock", isOn: $settings.unlockActivity).settingsAnchor("unlockActivity")
                Toggle("Show on the Lock Screen", isOn: $settings.showOnLockScreen).settingsAnchor("showOnLockScreen")
                if settings.showOnLockScreen {
                    Toggle("Music player on the Lock Screen", isOn: $settings.lockScreenMedia).settingsAnchor("lockScreenMedia")
                    Toggle("Weather, calendar, and battery on the Lock Screen", isOn: $settings.lockScreenWidgets).settingsAnchor("lockScreenWidgets")
                }
                Toggle("Camera and microphone indicators", isOn: $settings.privacyIndicators).settingsAnchor("privacyIndicators")
            } header: {
                Text("Show in the closed notch")
            } footer: {
                Text("Live Activities appear compactly on both sides of the notch; hover over them to see details. On the Lock Screen, the music that’s playing appears below the notch and the clock, and the playback controls work without unlocking.")
            }
            Section {
                Toggle("Duo: two activities at once", isOn: $settings.duoMode).settingsAnchor("duoMode")
            } footer: {
                Text("For example, if a timer is running while music plays, the second one appears in a small bubble on the right. Click the bubble to bring it to the front, or middle-click the notch to cycle through activities.")
            }
            Section {
                Toggle("Calls (Zoom, Meet, Teams, Slack, FaceTime…)", isOn: $settings.meetingActivity).settingsAnchor("meetingActivity")
                if settings.meetingActivity {
                    Toggle("Pause music when a call starts", isOn: $settings.meetingPausesMedia).settingsAnchor("meetingPausesMedia")
                }
                Toggle("Screen sharing", isOn: $settings.screenShareActivity).settingsAnchor("screenShareActivity")
                Toggle("Hide notifications while sharing your screen", isOn: $settings.meetingHidesNotifications)
                    .settingsAnchor("meetingHidesNotifications")
            } header: {
                Text("Calls and screen sharing")
            } footer: {
                Text("During a call in Zoom, Teams, Slack, FaceTime, Discord, WhatsApp, Telegram, Webex, or Skype — or in a Meet, Teams, Zoom, Webex, Jitsi, or Whereby browser tab — the notch shows the call time and your microphone and camera status. Hover over it for buttons to mute, show the window, or leave. In the Zoom app, the microphone and camera buttons work just like Zoom’s own; in other apps, the microphone is muted for the whole Mac. In a browser, Leave closes the call’s tab. While your screen is being shared or recorded, a purple indicator appears in the notch, and you can stop sharing from a browser there. Notifications that arrive meanwhile don’t appear in the notch; they collect in the Notifications tab.")
            }
            NotificationSettingsSection()
            Section {
                Toggle("Download progress", isOn: $settings.downloadActivity).settingsAnchor("downloadActivity")
                Toggle("Add finished downloads to the Shelf", isOn: $settings.downloadsToShelf).settingsAnchor("downloadsToShelf")
                    .disabled(!settings.downloadActivity || !settings.shelfEnabled)
                Toggle("New screenshots", isOn: $settings.screenshotActivity).settingsAnchor("screenshotActivity")
                Toggle("Add screenshots to the Shelf", isOn: $settings.screenshotsToShelf).settingsAnchor("screenshotsToShelf")
                    .disabled(!settings.screenshotActivity || !settings.shelfEnabled)
                Toggle("“Eject” button when a disk is connected", isOn: $settings.diskActivity).settingsAnchor("diskActivity")
            } header: {
                Text("Downloads, screenshots, and disks")
            } footer: {
                Text("Progress of files downloading to your Downloads folder appears in the notch (Safari, Chrome, Firefox, and other apps that report progress). You can drag a screenshot added to the Shelf from the notch to wherever you like.")
            }
            Section {
                Toggle("Show when Focus changes", isOn: $settings.focusActivity).settingsAnchor("focusActivity")
                LabeledContent("Status") {
                    if focus.hasAccess {
                        Label(focus.active?.name ?? String(localized: "Focus off"), systemImage: focus.active?.symbol ?? "moon")
                            .foregroundStyle(.secondary)
                    } else {
                        Button("Grant Full Disk Access") { focus.openFullDiskAccessSettings() }
                    }
                }
            } header: {
                Text("Focus")
            } footer: {
                Text("macOS only shares the active Focus with apps that have Full Disk Access. Add Benek to the list in System Settings.")
            }
            Section("Previews") {
                HStack {
                    PreviewButton(title: String(localized: "Sound"), symbol: "speaker.wave.2.fill") {
                        LiveActivityCenter.shared.show(.hud(.volume, level: 0.62, muted: false), for: 2)
                    }
                    PreviewButton(title: String(localized: "Charging"), symbol: "bolt.fill") {
                        LiveActivityCenter.shared.show(.charging(level: 76, isCharging: true), for: 3)
                    }
                    PreviewButton(title: "AirPods", symbol: "airpodspro") {
                        LiveActivityCenter.shared.show(.bluetooth(name: "AirPods Pro", symbol: "airpodspro",
                                                                  battery: 84, connected: true), for: 3)
                    }
                    PreviewButton(title: String(localized: "Unlock"), symbol: "lock.open.fill") {
                        LiveActivityCenter.shared.show(.unlocked, for: 1.8)
                    }
                    PreviewButton(title: String(localized: "Lock Screen"), symbol: "lock.rectangle") {
                        LockScreenController.shared.preview()
                    }
                    PreviewButton(title: String(localized: "Focus"), symbol: "moon.fill") {
                        LiveActivityCenter.shared.show(.focus(name: String(localized: "Do Not Disturb"), symbol: "moon.fill", on: true), for: 2.5)
                    }
                }
                .settingsAnchor("activityPreview")
            }
        }
    }
}

private struct PreviewButton: View {
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
        }
        .controlSize(.regular)
    }
}

private struct MediaSettings: View {
    @Bindable private var settings = AppSettings.shared

    var body: some View {
        Form {
            Section {
                Toggle("Show media player", isOn: $settings.mediaEnabled).settingsAnchor("mediaEnabled")
                Toggle("Audio visualizer", isOn: $settings.showVisualizer).settingsAnchor("showVisualizer")
                Toggle("Visualizer reacts to the actual audio", isOn: $settings.liveVisualizer).settingsAnchor("liveVisualizer")
                    .disabled(!settings.showVisualizer)
                    .onChange(of: settings.liveVisualizer) { _, _ in MediaController.shared.updateSpectrum() }
                Toggle("Use colors from album artwork", isOn: $settings.tintFromArtwork).settingsAnchor("tintFromArtwork")
                Toggle("Search the iTunes catalog for missing artwork", isOn: $settings.artworkLookup).settingsAnchor("artworkLookup")
                Toggle("Lyrics (lrclib.net)", isOn: $settings.lyricsEnabled).settingsAnchor("lyricsEnabled")
                Toggle("Show lyrics below the closed notch", isOn: $settings.compactLyrics).settingsAnchor("compactLyrics")
                    .disabled(!settings.lyricsEnabled)
                Toggle("Swipe sideways to change songs", isOn: $settings.swipeToSkip).settingsAnchor("swipeToSkip")
                Toggle("Hide the music activity when its app is in front", isOn: $settings.hideMediaWhenSourceFront).settingsAnchor("hideMediaWhenSourceFront")
                Toggle("Show remaining time", isOn: $settings.showRemainingTime).settingsAnchor("showRemainingTime")
                Toggle("Show song progress along the edge of the closed notch", isOn: $settings.progressOutline).settingsAnchor("progressOutline")
            } footer: {
                Text("Works with Music, Spotify, Podcasts, and media in browsers (YouTube and others). Browsers often don’t provide artwork; in that case, artwork is looked up by track name in Apple’s iTunes catalog. For the visualizer that reacts to the actual audio, macOS asks once for “System Audio Recording” permission; audio is only analyzed in real time, never recorded.")
            }
        }
    }
}

private struct HUDSettings: View {
    @Bindable private var settings = AppSettings.shared
    @State private var hud = HUDController.shared

    var body: some View {
        Form {
            Section {
                Toggle("Replace the system indicator with the notch", isOn: $settings.hudEnabled).settingsAnchor("hudEnabled")
                    .onChange(of: settings.hudEnabled) { _, enabled in
                        if enabled && !hud.accessibilityGranted { hud.requestAccessibility() }
                        hud.refreshInterception()
                    }
                Toggle("Volume", isOn: $settings.hudVolume).settingsAnchor("hudVolume")
                    .disabled(!settings.hudEnabled)
                Toggle("Display brightness", isOn: $settings.hudBrightness).settingsAnchor("hudBrightness")
                    .disabled(!settings.hudEnabled)
                Toggle("Show percentage", isOn: $settings.hudShowPercent).settingsAnchor("hudShowPercent")
                Toggle("Orange warning at high volume", isOn: $settings.hudLoudWarning).settingsAnchor("hudLoudWarning")
            } footer: {
                Text("When you press the volume keys, a sleek bar appears in the notch instead of the macOS indicator. Hiding the system indicator requires Accessibility permission.")
            }
            ExternalBrightnessSettingsSection()
            Section("Status") {
                PermissionRow(title: String(localized: "Accessibility"), detail: String(localized: "To capture the volume and brightness keys"),
                              granted: hud.accessibilityGranted) {
                    hud.requestAccessibility()
                }
                LabeledContent("Key capture") {
                    Text(hud.isIntercepting ? String(localized: "Active") : String(localized: "Inactive"))
                        .foregroundStyle(hud.isIntercepting ? .green : .secondary)
                }
                .settingsAnchor("hudStatus")
            }
        }
    }
}

private struct ClipboardSettingsSection: View {
    @Bindable private var settings = AppSettings.shared

    var body: some View {
        Section {
            Toggle("Clipboard history", isOn: $settings.clipboardEnabled).settingsAnchor("clipboardEnabled")
                .onChange(of: settings.clipboardEnabled) { ClipboardHistory.shared.updateHotKey() }
            if settings.clipboardEnabled {
                Toggle("Open with ⌃⌘V", isOn: $settings.clipboardHotkey).settingsAnchor("clipboardHotkey")
                    .onChange(of: settings.clipboardHotkey) { ClipboardHistory.shared.updateHotKey() }
                Picker("Items to keep", selection: $settings.clipboardLimit) {
                    ForEach([25, 50, 100, 200], id: \.self) { Text("\($0)").tag($0) }
                }
                .settingsAnchor("clipboardLimit")
                ForEach(settings.clipboardExcludedApps, id: \.self) { bundle in
                    if NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) != nil {
                        HStack {
                            AppIcon(bundleID: bundle, size: 18)
                            Text(NotificationMirror.Item(id: 0, bundleID: bundle, title: "", body: "").appName)
                            Text("not saved").foregroundStyle(.secondary)
                            Spacer()
                            Button {
                                settings.clipboardExcludedApps.removeAll { $0 == bundle }
                            } label: {
                                Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                HStack {
                    Button("Add App to Exclude…") { addApp() }
                    Spacer()
                    Button("Clear History") { ClipboardHistory.shared.clear() }
                }
                .settingsAnchor("clipboardClear")
            }
        } header: {
            Text("Clipboard")
        } footer: {
            Text("Text, images, and files you copy collect in the Clipboard tab; click one to copy it again. Nothing is saved from password managers or from copies marked as confidential. History stays on this Mac only, and pinned items aren’t cleared.")
        }
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if let bundle = Bundle(url: url)?.bundleIdentifier, !settings.clipboardExcludedApps.contains(bundle) {
                settings.clipboardExcludedApps.append(bundle)
            }
        }
    }
}

private struct AISettingsSection: View {
    @Bindable private var settings = AppSettings.shared
    @State private var keys: [AIProvider: String] = [:]
    @State private var saved: Set<AIProvider> = Set(AIProvider.allCases.filter { APIKeyStore.get($0) != nil })

    var body: some View {
        Section {
            Toggle("AI tab", isOn: $settings.aiEnabled).settingsAnchor("aiEnabled")
                .onChange(of: settings.aiEnabled) { _, enabled in
                    if enabled { AIUsageService.shared.start() }
                }
            if settings.aiEnabled {
                ForEach(AIProvider.allCases) { provider in
                    providerRow(provider)
                        .settingsAnchor(provider == AIProvider.allCases.first ? "aiProviders" : "aiProvider.\(provider.rawValue)")
                }
                Toggle("Usage limit ring in the closed notch", isOn: $settings.aiMeterInNotch).settingsAnchor("aiMeterInNotch")
                    .onChange(of: settings.aiMeterInNotch) { AIUsageService.shared.reschedule() }
                if settings.aiMeterInNotch {
                    Picker("Show usage for", selection: $settings.aiMeterProvider) {
                        ForEach(AIProvider.allCases) { Text($0.name).tag($0.rawValue) }
                    }
                }
                Toggle("Alerts (80%, 95%, and when it resets)", isOn: $settings.aiAlerts).settingsAnchor("aiAlerts")
            }
        } header: {
            Text("AI usage limits")
        } footer: {
            Text("Claude, Codex, and Gemini are read from the sessions on this Mac. In Claude, each sign-in (CLI, VS Code…) is listed as a separate account, and macOS asks once for keychain access for each one — choose “Always Allow”. Antigravity’s usage limit is read from its local server on this Mac while the app is open. Session details and API keys are sent only to that provider’s own server; keys are stored in the keychain. Usage limits refresh every 5 minutes, or every minute while the tab is open.")
        }
    }

    @ViewBuilder
    private func providerRow(_ provider: AIProvider) -> some View {
        let enabled = Binding(
            get: { !settings.disabledAIProviders.contains(provider.rawValue) },
            set: { on in
                settings.disabledAIProviders.removeAll { $0 == provider.rawValue }
                if !on { settings.disabledAIProviders.append(provider.rawValue) }
                reload()
            })
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: enabled) {
                HStack(spacing: 8) {
                    ProviderBadge(provider: provider, size: 20)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(provider.name)
                        Text(status(provider)).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if provider.needsAPIKey && enabled.wrappedValue {
                HStack {
                    SecureField(saved.contains(provider) ? String(localized: "Key saved — enter a new key to replace it") : String(localized: "API key"),
                                text: Binding(get: { keys[provider] ?? "" }, set: { keys[provider] = $0 }))
                        .textFieldStyle(.roundedBorder)
                    Button("Save") {
                        APIKeyStore.set(keys[provider], for: provider)
                        keys[provider] = nil
                        refreshSaved()
                        reload()
                    }
                    .disabled((keys[provider] ?? "").isEmpty)
                    if saved.contains(provider) {
                        Button("Delete", role: .destructive) {
                            APIKeyStore.set(nil, for: provider)
                            refreshSaved()
                            reload()
                        }
                    }
                }
                .padding(.leading, 28)
            }
        }
    }

    private func status(_ provider: AIProvider) -> String {
        if provider.needsAPIKey { return saved.contains(provider) ? String(localized: "Key saved") : String(localized: "Key required") }
        if provider == .claude {
            let count = AIFetchers.claudeSources().count
            return count > 1 ? String(localized: "\(count) sign-ins found (CLI, VS Code…)") : (count == 1 ? String(localized: "Session found on this Mac") : String(localized: "No session found"))
        }
        if provider == .antigravity {
            return AIUsageService.isAvailable(provider) ? String(localized: "App found — read while it’s open") : String(localized: "App not found")
        }
        return AIUsageService.isAvailable(provider) ? String(localized: "Session found on this Mac") : String(localized: "No session found")
    }

    private func reload() {
        AIUsageService.shared.discoverAccounts()
        AIUsageService.shared.refreshAll(interactive: false)
    }

    private func refreshSaved() {
        saved = Set(AIProvider.allCases.filter { APIKeyStore.get($0) != nil })
    }
}

private struct ExternalBrightnessSettingsSection: View {
    @Bindable private var settings = AppSettings.shared
    @State private var brightness = ExternalBrightness.shared

    var body: some View {
        Section {
            Toggle("External display brightness", isOn: $settings.externalBrightness).settingsAnchor("externalBrightness")
                .onChange(of: settings.externalBrightness) { _, enabled in
                    if enabled { brightness.start() } else { brightness.restore() }
                }
            if settings.externalBrightness {
                ForEach(brightness.displays) { display in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(display.name)
                            Spacer()
                            Text(String(format: String(localized: "%lld%%"), Int((display.level * 100).rounded()))).monospacedDigit().foregroundStyle(.secondary)
                        }
                        Slider(value: Binding(get: { display.level },
                                              set: { brightness.setLevel($0, for: display.id) }), in: 0...1)
                        Picker("Method", selection: Binding(get: { display.method },
                                                            set: { brightness.setMethod($0, for: display.id) })) {
                            ForEach(ExternalBrightness.Method.allCases) { method in
                                Text(method.title).tag(method)
                                    .disabled(method == .ddc && !display.hasDDC)
                            }
                        }
                    }
                }
                if brightness.displays.isEmpty {
                    Text("No external display connected").foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("External display")
        } footer: {
            Text("The brightness keys adjust the display the pointer is on. “Monitor’s own brightness” works with most monitors; DDC/CI must be turned on in the monitor’s menu. If the monitor’s brightness doesn’t change when you drag the slider, choose “Software dimming”: the image gets darker, but the backlight stays the same.")
        }
    }
}

private struct DesktopKeyboardSettingsSection: View {
    @Bindable private var settings = AppSettings.shared
    @Bindable private var spaces = SpaceMonitor.shared
    @State private var desktopCount = 1

    var body: some View {
        Section {
            Toggle("Show the desktop’s name when you switch desktops", isOn: $settings.spaceIndicator).settingsAnchor("spaceIndicator")
            if settings.spaceIndicator {
                ForEach(0..<desktopCount, id: \.self) { index in
                    TextField("Desktop \(index + 1)", text: name(index), prompt: Text("Desktop \(index + 1)"))
                        .settingsAnchor(index == 0 ? "desktopNames" : "desktopName.\(index)")
                }
            }
            Toggle("Show the shortcuts you press in the notch", isOn: $settings.showKeystrokes).settingsAnchor("showKeystrokes")
                .onChange(of: settings.showKeystrokes) { _, on in
                    if on && !AXIsProcessTrusted() { HUDController.shared.requestAccessibility() }
                    KeystrokeOverlay.shared.refresh()
                }
        } header: {
            Text("Desktops and keyboard")
        } footer: {
            Text("You can name your desktops; unnamed ones appear as “Desktop 2” and so on. Keyboard cleaning locks the keys for 60 seconds while the mouse keeps working; click “Finish” in the notch to stop early. Shortcut display only shows keys pressed with ⌘, ⌃, or ⌥ — never plain typed text — and doesn’t save anything; it requires Accessibility permission.")
        }
        .onAppear { desktopCount = max(1, min(SpaceMonitor.shared.desktopCount, 16)) }
    }

    private func name(_ index: Int) -> Binding<String> {
        Binding {
            spaces.names.indices.contains(index) ? spaces.names[index] : ""
        } set: { value in
            var names = spaces.names
            while names.count <= index { names.append("") }
            names[index] = value
            spaces.names = names
        }
    }
}

private struct BreakSettingsSection: View {
    @Bindable private var settings = AppSettings.shared

    var body: some View {
        Section {
            Toggle("Eye breaks (20-20-20)", isOn: $settings.eyeBreaks).settingsAnchor("eyeBreaks")
            if settings.eyeBreaks {
                Stepper("Every \(settings.eyeBreakMinutes) minutes", value: $settings.eyeBreakMinutes, in: 10...60, step: 5)
            }
            Toggle(String(localized: "settings.breaks.stand", defaultValue: "Stand up", comment: "Settings › Tools › Break Reminders: toggle that turns on the reminder to get up and move. Settings label, so use the form your language uses for toggles (siblings: “Eye breaks (20-20-20)”, “Drink water”), not the banner’s direct call to action."), isOn: $settings.standBreaks).settingsAnchor("standBreaks")
            if settings.standBreaks {
                Stepper("Every \(settings.standBreakMinutes) minutes", value: $settings.standBreakMinutes, in: 15...120, step: 5)
            }
            Toggle("Drink water", isOn: $settings.waterBreaks).settingsAnchor("waterBreaks")
            if settings.waterBreaks {
                Stepper("Every \(settings.waterBreakMinutes) minutes", value: $settings.waterBreakMinutes, in: 30...180, step: 10)
            }
        } header: {
            Text("Break reminders")
        } footer: {
            Text("A short reminder appears in the notch. Eye breaks count down 20 seconds. If you’re away from your Mac for more than 5 minutes or lock the screen, the timers start over. You won’t be reminded during a Pomodoro break.")
        }
        .onChange(of: [settings.eyeBreakMinutes, settings.standBreakMinutes, settings.waterBreakMinutes]) {
            BreakReminders.shared.resetAll()
        }
    }
}

struct AgentApprovalSettingsSection: View {
    @Bindable private var settings = AppSettings.shared
    @State private var installed: Set<CodingAgent> = Set(CodingAgent.allCases.filter(AgentHookInstaller.isInstalled))
    @State private var failed: CodingAgent?

    var body: some View {
        Section {
            Toggle("Show approval requests in the notch", isOn: $settings.agentApprovalsEnabled).settingsAnchor("agentApprovalsEnabled")
                .onChange(of: settings.agentApprovalsEnabled) { _, enabled in
                    if enabled { AgentApprovals.shared.start() } else { AgentApprovals.shared.stop() }
                }
            if settings.agentApprovalsEnabled {
                ForEach(CodingAgent.allCases) { agent in
                    Toggle(isOn: Binding(get: { installed.contains(agent) }, set: { on in set(agent, on) })) {
                        HStack(spacing: 8) {
                            AgentBadge(agent: agent, size: 20)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(agent.name)
                                Text(status(agent)).font(.caption).foregroundStyle(failed == agent ? .red : .secondary)
                            }
                        }
                    }
                    .disabled(!AgentHookInstaller.isAgentPresent(agent) && !installed.contains(agent))
                }
                Toggle("Show in the notch while an agent is working", isOn: $settings.agentActivity).settingsAnchor("agentActivity")
                    .onChange(of: settings.agentActivity) { AgentSessions.shared.refresh() }
                Toggle("Let me know when a long task finishes", isOn: $settings.agentDoneAlert).settingsAnchor("agentDoneAlert")
            }
        } header: {
            Text("Coding agents")
        } footer: {
            Text("When Claude Code (CLI, VS Code, desktop), Codex, or OpenCode asks for permission — to run a command or edit a file, for example — “Allow / Deny” appears in the notch. When Claude Code asks you a question, the options are listed in the notch; click one to send your answer (multiple questions come one at a time). Turning this on adds a small hook to the agent’s settings file (after making a backup), or a small plugin file for OpenCode; your other settings aren’t touched. If you don’t answer within \(Int(AgentApprovals.waitSeconds)) seconds, or the app isn’t running, the agent asks in its own way as usual. Codex may ask you to trust the new hook once. While an agent is working, its badge and elapsed time appear in the notch; when a task that took longer than \(Int(AgentSessions.minimumDuration)) seconds finishes, it says “Done” once, after any background agents it started have finished too.")
        }
    }

    private func status(_ agent: CodingAgent) -> String {
        if failed == agent { return String(localized: "Couldn’t read the settings file; nothing was changed") }
        if installed.contains(agent) { return String(localized: "Connected — applies to new sessions") }
        return AgentHookInstaller.isAgentPresent(agent) ? String(localized: "Not connected") : String(localized: "Not found on this Mac")
    }

    private func set(_ agent: CodingAgent, _ on: Bool) {
        let ok = on ? AgentHookInstaller.install(agent) : AgentHookInstaller.uninstall(agent)
        failed = ok ? nil : agent
        installed = Set(CodingAgent.allCases.filter(AgentHookInstaller.isInstalled))
    }
}

private struct WidgetSettings: View {
    @Bindable private var settings = AppSettings.shared

    var body: some View {
        Form {
            Section("Home tab") {
                Toggle("Calendar", isOn: $settings.calendarEnabled).settingsAnchor("calendarEnabled")
                Toggle("Mirror (camera)", isOn: $settings.mirrorEnabled).settingsAnchor("mirrorEnabled")
            }
            Section {
                Toggle("Shelf", isOn: $settings.shelfEnabled).settingsAnchor("shelfEnabled")
                Toggle("Keep a copy of dropped files", isOn: $settings.shelfCopiesFiles).settingsAnchor("shelfCopiesFiles")
                    .disabled(!settings.shelfEnabled)
            } header: {
                Text("Shelf")
            } footer: {
                Text("Drag files onto the notch to open the Shelf. Then drag them wherever you like, or send them with AirDrop.")
            }
            ClipboardSettingsSection()
            Section {
                Toggle("Notes tab", isOn: $settings.notesEnabled).settingsAnchor("notesEnabled")
            } header: {
                Text("Notes and Reminders")
            } footer: {
                Text("Check off your unfinished reminders or add new ones, and save a Quick Note to the Notes app with one click. The first time you save, macOS asks for permission to control Notes.")
            }
            AISettingsSection()
            Section("Timer") {
                Toggle("Timer tab", isOn: $settings.timerEnabled).settingsAnchor("timerEnabled")
                Stepper("Pomodoro focus: \(settings.pomodoroFocusMinutes) min", value: $settings.pomodoroFocusMinutes, in: 5...90, step: 5).settingsAnchor("pomodoroFocusMinutes")
                Stepper("Short break: \(settings.pomodoroBreakMinutes) min", value: $settings.pomodoroBreakMinutes, in: 1...30).settingsAnchor("pomodoroBreakMinutes")
                Stepper("Long break: \(settings.pomodoroLongBreakMinutes) min", value: $settings.pomodoroLongBreakMinutes, in: 5...60, step: 5).settingsAnchor("pomodoroLongBreakMinutes")
                Stepper("Long break every \(settings.pomodoroLongBreakEvery) focus sessions", value: $settings.pomodoroLongBreakEvery, in: 2...8).settingsAnchor("pomodoroLongBreakEvery")
            }
            BreakSettingsSection()
            DesktopKeyboardSettingsSection()
            Section {
                Toggle("System tab", isOn: $settings.systemStatsEnabled).settingsAnchor("systemStatsEnabled")
                    .onChange(of: settings.systemStatsEnabled) { AppUsageHistory.shared.reschedule() }
                Toggle("CPU and network meter in the closed notch", isOn: $settings.systemStatsInNotch).settingsAnchor("systemStatsInNotch")
                    .onChange(of: settings.systemStatsInNotch) { SystemStats.shared.reschedule() }
                Toggle("Alerts", isOn: $settings.systemAlerts).settingsAnchor("systemAlerts")
                    .onChange(of: settings.systemAlerts) { SystemStats.shared.reschedule() }
            } header: {
                Text("System")
            } footer: {
                Text("The System tab shows CPU, GPU, memory, network, disk, and apps, and you can quit apps from there. Alerts: the notch lets you know when an app has been using more than one CPU core for a minute, memory pressure is critical, or your disk is almost full. While the meter or alerts are on, measurements are taken occasionally in the background.")
            }
            Section {
                Toggle("Weather", isOn: $settings.weatherEnabled).settingsAnchor("weatherEnabled")
                    .onChange(of: settings.weatherEnabled) { _, enabled in
                        if enabled { WeatherService.shared.start() }
                    }
                TextField("City (leave empty to use your location)", text: $settings.weatherCity)
                    .settingsAnchor("weatherCity")
                    .onSubmit { WeatherService.shared.refresh() }
                    .disabled(!settings.weatherEnabled)
            } header: {
                Text("Weather")
            } footer: {
                Text("Uses Open-Meteo. If no city is set, your approximate location comes from Location Services.")
            }
        }
    }
}

private struct PermissionSettings: View {
    @State private var hud = HUDController.shared
    @State private var calendar = CalendarService.shared
    @State private var reminders = RemindersService.shared
    @State private var weather = WeatherService.shared
    @State private var focus = FocusMonitor.shared
    @State private var cameraStatus = AVCaptureDevice.authorizationStatus(for: .video)

    var body: some View {
        Form {
            Section {
                PermissionRow(title: String(localized: "Accessibility"), detail: String(localized: "Volume and brightness indicator"),
                              granted: hud.accessibilityGranted) { hud.requestAccessibility() }
                    .settingsAnchor("perm.accessibility")
                PermissionRow(title: String(localized: "Calendar"), detail: String(localized: "Upcoming events and month view"),
                              granted: calendar.hasAccess) { calendar.requestAccess() }
                    .settingsAnchor("perm.calendar")
                PermissionRow(title: String(localized: "Reminders"), detail: String(localized: "To-do list in the Notes tab"),
                              granted: reminders.hasAccess) {
                    if reminders.status == .notDetermined { reminders.requestAccess() } else { openPrivacy("Privacy_Reminders") }
                }
                .settingsAnchor("perm.reminders")
                PermissionRow(title: String(localized: "Location"), detail: String(localized: "Weather where you are (you can also enter a city)"),
                              granted: weather.locationStatus == .authorized || weather.locationStatus == .authorizedAlways) {
                    if weather.locationStatus == .notDetermined { weather.refresh() } else { openPrivacy("Privacy_LocationServices") }
                }
                .settingsAnchor("perm.location")
                PermissionRow(title: String(localized: "Full Disk Access"), detail: String(localized: "To show your Focus"),
                              granted: focus.hasAccess) { focus.openFullDiskAccessSettings() }
                    .settingsAnchor("perm.fullDisk")
                PermissionRow(title: String(localized: "Camera"), detail: String(localized: "Mirror"), granted: cameraStatus == .authorized) {
                    Task {
                        _ = await AVCaptureDevice.requestAccess(for: .video)
                        cameraStatus = AVCaptureDevice.authorizationStatus(for: .video)
                        if cameraStatus == .denied { openPrivacy("Privacy_Camera") }
                    }
                }
                .settingsAnchor("perm.camera")
                LabeledContent {
                    Button("Open Settings") { openPrivacy("Privacy_Bluetooth") }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Bluetooth")
                        Text("Alerts for AirPods and other devices").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .settingsAnchor("perm.bluetooth")
            } footer: {
                Text("Each permission is used only for its own feature. Benek goes online only for weather (your approximate location, Open-Meteo), artwork and lyrics (the song’s name, iTunes and lrclib.net), AI usage limits (your own sign-ins), and a daily check for a new version (GitHub). Nothing else leaves your Mac.")
            }
        }
        .onAppear {
            calendar.refresh()
            reminders.refresh()
            hud.refreshInterception()
            cameraStatus = AVCaptureDevice.authorizationStatus(for: .video)
        }
    }

    private func openPrivacy(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }
}

private struct PermissionRow: View {
    let title: String
    let detail: String
    let granted: Bool
    let request: () -> Void

    var body: some View {
        LabeledContent {
            if granted {
                Label("Allowed", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                Button("Allow", action: request)
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private struct AboutSettings: View {
    @State private var updates = UpdateChecker.shared
    @State private var showsHistory = false

    private var updateStatus: String {
        switch updates.state {
        case .idle: ""
        case .checking: String(localized: "Checking…")
        case .upToDate: String(localized: "You’re up to date")
        case .available(let version): String(localized: "Version \(version) is available")
        case .downloading(let version): String(localized: "Downloading version \(version)…")
        case .ready(let version): String(localized: "Version \(version) is ready to install")
        case .installing: String(localized: "Installing. Benek will restart…")
        case .failed: String(localized: "Couldn’t check. Try again later.")
        }
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0", build = info?["CFBundleVersion"] as? String ?? short
        return build == short ? short : "\(short) (\(build))"
    }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 10) {
                    WelcomeHeader(showsTour: false)
                    Text("Version \(version)").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
            Section {
                LabeledContent {
                    HStack(spacing: 10) {
                        if updates.isBusy { ProgressView().controlSize(.small) }
                        if case .ready = updates.state {
                            Button(String(localized: "update.install", defaultValue: "Update")) { updates.install() }
                                .buttonStyle(.borderedProminent)
                        } else if updates.availableVersion != nil {
                            Button(String(localized: "update.install", defaultValue: "Update")) { updates.install() }
                        } else if updates.newVersion == nil {
                            Button("Check Now") { updates.checkNow() }
                                .disabled(updates.isBusy)
                        }
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Updates")
                        Text("Installed version: \(updates.current)")
                            .font(.caption).foregroundStyle(.secondary)
                        if !updateStatus.isEmpty {
                            Text(updateStatus)
                                .font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .settingsAnchor("about.updates")
                Link(destination: AppLinks.repository) { Label("Source code on GitHub", systemImage: "chevron.left.forwardslash.chevron.right") }
                Link(destination: AppLinks.newIssue) { Label("Report a problem", systemImage: "exclamationmark.bubble") }
                Link(destination: AppLinks.license) { Label("License: GNU GPL v3.0", systemImage: "doc.text") }
                if let sponsor = AppLinks.sponsor {
                    Link(destination: sponsor) { Label("Support Benek’s development", systemImage: "heart") }
                }
            } footer: {
                Text("Benek is free software and is not affiliated with Apple.")
            }
            if let release = Changelog.featured {
                Section {
                    ReleaseChangesList(release: release)
                        .padding(.vertical, 2)
                        .settingsAnchor("about.whatsNew")
                    Button("Version History…") { showsHistory = true }
                } header: {
                    Text("What’s New in Benek \(release.version)")
                }
                .sheet(isPresented: $showsHistory) { VersionHistoryView() }
            }
            Section("Shortcuts") {
                LabeledContent("Open", value: String(localized: "Hover, click, or swipe down with two fingers")).settingsAnchor("shortcut.open")
                LabeledContent("Close", value: String(localized: "Move the pointer away, or swipe up")).settingsAnchor("shortcut.close")
                LabeledContent("Next / previous song", value: String(localized: "Swipe left or right with two fingers on the notch")).settingsAnchor("shortcut.skip")
                LabeledContent("Cycle through activities", value: String(localized: "Middle-click, or click the bubble on the right")).settingsAnchor("shortcut.cycle")
                LabeledContent("Remaining / total time", value: String(localized: "Click the time in the player")).settingsAnchor("shortcut.time")
                LabeledContent("Weather forecast", value: String(localized: "Click the temperature on Home")).settingsAnchor("shortcut.forecast")
                LabeledContent("Fine volume control", value: String(localized: "⌥⇧ + volume keys")).settingsAnchor("shortcut.fineVolume")
                LabeledContent("Menu", value: String(localized: "Right-click the notch")).settingsAnchor("shortcut.menu")
                LabeledContent("Clipboard history", value: "⌃⌘V").settingsAnchor("shortcut.clipboard")
            }
        }
    }
}
