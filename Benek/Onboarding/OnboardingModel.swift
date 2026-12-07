import AppKit
import AVFoundation
import CoreBluetooth
import CoreLocation
import EventKit
import Observation
import ServiceManagement
import SwiftUI

/// First-launch guide: steps, trial tasks on the real notch and permission states.
@Observable
final class OnboardingModel {
    enum Step: Int, CaseIterable, Identifiable {
        case welcome, tryIt, features, agents, permissions, pet, done
        var id: Int { rawValue }
        var title: String {
            switch self {
            case .welcome: String(localized: "Welcome")
            case .tryIt: String(localized: "Try It")
            case .features: String(localized: "Features")
            case .agents: String(localized: "Coding agents")
            case .permissions: String(localized: "Permissions")
            case .pet: String(localized: "Pet")
            case .done: String(localized: "All Set")
            }
        }
    }

    /// Things to do on the real notch in the trial step; checked off as they are done.
    enum Goal: CaseIterable, Identifiable {
        case open, pin, controls, close
        var id: Self { self }
        var title: String {
            switch self {
            case .open: String(localized: "Move the pointer over the notch")
            case .pin: String(localized: "Click the pin to keep it open")
            case .controls: String(localized: "Open quick actions with the grid button")
            case .close: String(localized: "Unpin it and move the pointer away")
            }
        }
        var detail: String {
            switch self {
            case .open: String(localized: "It’s at the top center of your screen. Clicking works too.")
            case .pin: String(localized: "The pin at the top right keeps it open when you move away.")
            case .controls: String(localized: "Microphone, Keep Awake, Stay Online, Clean Keyboard…")
            case .close: String(localized: "Or swipe up with two fingers.")
            }
        }
        var symbol: String {
            switch self {
            case .open: "cursorarrow.motionlines"
            case .pin: "pin.fill"
            case .controls: "square.grid.2x2.fill"
            case .close: "arrow.up.to.line"
            }
        }
    }

    enum Permission: CaseIterable, Identifiable {
        case accessibility, fullDisk, calendar, reminders, location, camera, screen
        var id: Self { self }
        var title: String {
            switch self {
            case .accessibility: String(localized: "Accessibility")
            case .fullDisk: String(localized: "Full Disk Access")
            case .calendar: String(localized: "Calendar")
            case .reminders: String(localized: "Reminders")
            case .location: String(localized: "Location")
            case .camera: String(localized: "Camera")
            case .screen: String(localized: "Screen Recording")
            }
        }
        var reason: String {
            switch self {
            case .accessibility: String(localized: "Volume and brightness indicators, Clean Keyboard, Show Keys, and Stay Online.")
            case .fullDisk: String(localized: "To show incoming notifications in the notch and detect Focus.")
            case .calendar: String(localized: "Upcoming events and today’s schedule.")
            case .reminders: String(localized: "To-dos in the Notes tab.")
            case .location: String(localized: "For weather. Only your approximate location is sent to Open-Meteo.")
            case .camera: String(localized: "For Mirror. Used only while Mirror is on.")
            case .screen: String(localized: "To scan QR codes on your screen. Images aren’t saved.")
            }
        }
        var symbol: String {
            switch self {
            case .accessibility: "accessibility"
            case .fullDisk: "bell.badge.fill"
            case .calendar: "calendar"
            case .reminders: "checklist"
            case .location: "location.fill"
            case .camera: "web.camera.fill"
            case .screen: "qrcode.viewfinder"
            }
        }
        var tint: Color {
            switch self {
            case .accessibility: .blue
            case .fullDisk: .red
            case .calendar: .orange
            case .reminders: .yellow
            case .location: .teal
            case .camera: .green
            case .screen: .purple
            }
        }
        /// Without the recommended ones the core features don't work; the others are also asked on first use.
        var isRecommended: Bool { self == .accessibility || self == .fullDisk }
        /// Shown as small checkboxes; also asked when the feature is first used.
        var isOptional: Bool { self == .location || self == .camera || self == .screen }
        /// Must be enabled manually in System Settings (macOS can only open the window).
        var needsSystemSettings: Bool { self == .fullDisk }
    }

    /// Permissions macOS asks for on its own when a feature is first used. They can't be requested from here;
    /// the user is warned in advance so they aren't surprised.
    enum LaterPrompt: CaseIterable, Identifiable {
        case bluetooth, folders, automation, audio, keychain
        var id: Self { self }
        var title: String {
            switch self {
            case .bluetooth: String(localized: "Bluetooth")
            case .folders: String(localized: "Files and Folders")
            case .automation: String(localized: "Automation")
            case .audio: String(localized: "System Audio Recording")
            case .keychain: String(localized: "Keychain")
            }
        }
        var reason: String {
            switch self {
            case .bluetooth: String(localized: "To show AirPods and other devices when they connect.")
            case .folders: String(localized: "To notice downloads and new screenshots. Asked once per folder; files aren’t uploaded.")
            case .automation: String(localized: "To control music apps and save Quick Notes. Asked once per app.")
            case .audio: String(localized: "For the live visualizer and per-app volume. Sound isn’t saved.")
            case .keychain: String(localized: "To read your Claude Code sign-in for usage limits.")
            }
        }
        var symbol: String {
            switch self {
            case .bluetooth: "airpodspro"
            case .folders: "folder.fill"
            case .automation: "gearshape.2.fill"
            case .audio: "waveform"
            case .keychain: "key.fill"
            }
        }
    }

    var step: Step = .welcome {
        // Some permissions (Full Disk Access, Screen Recording) restart the app; the guide should continue from the step where it left off.
        didSet {
            focusShot = nil
            if !PreviewRenderer.isRendering { UserDefaults.standard.set(step.rawValue, forKey: OnboardingWindowController.stepKey) }
        }
    }
    /// The notch image to show on the stage: the item hovered or last changed in the list. If nil, the step's own image.
    var focusShot: String?
    /// To try dark appearance in the preview; the real window follows the system.
    var previewScheme: ColorScheme?
    private(set) var completedTasks: Set<Goal> = []
    private(set) var granted: Set<Permission> = []
    private(set) var grantedLater: Set<LaterPrompt> = []
    private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private let location = CLLocationManager()

    /// Permissions to show according to the selected modules.
    var permissions: [Permission] {
        let settings = AppSettings.shared
        return Permission.allCases.filter { permission in
            switch permission {
            case .accessibility: true
            case .fullDisk: settings.mirrorNotifications
            case .calendar: settings.calendarEnabled
            case .reminders: settings.notesEnabled
            case .location: settings.weatherEnabled
            case .camera: settings.mirrorEnabled
            case .screen: true
            }
        }
    }

    var grantedCount: Int { permissions.filter(granted.contains).count }

    /// Permissions macOS will ask for later, based on the enabled features.
    var laterPrompts: [LaterPrompt] {
        let settings = AppSettings.shared
        return LaterPrompt.allCases.filter { prompt in
            switch prompt {
            case .bluetooth: settings.bluetoothAlerts
            case .folders: settings.downloadActivity || settings.screenshotActivity
            case .automation: true
            case .audio: settings.showVisualizer && settings.liveVisualizer
            case .keychain: NotchTab.ai.isEnabled
            }
        }
    }

    func start() {
        refresh()
        guard timer == nil, !PreviewRenderer.isRendering else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { _ in
            MainActor.assumeIsolated { OnboardingWindowController.shared.model.refresh() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// If neither Claude Code nor Codex is installed, the agent step is skipped; it's of no use to the user.
    private func skips(_ step: Step) -> Bool {
        step == .agents && !PreviewRenderer.isRendering && !CodingAgent.allCases.contains(where: AgentHookInstaller.isAgentPresent)
    }

    /// The steps remaining after those skipped, and this step's position among them (the "4 / 10" in the bottom bar).
    var visibleSteps: [Step] { Step.allCases.filter { !skips($0) || $0 == step } }
    var position: Int { (visibleSteps.firstIndex(of: step) ?? 0) + 1 }

    func next() {
        var index = step.rawValue + 1
        while let next = Step(rawValue: index), skips(next) { index += 1 }
        if let next = Step(rawValue: index) { step = next }
    }

    func back() {
        var index = step.rawValue - 1
        while let previous = Step(rawValue: index), skips(previous) { index -= 1 }
        if let previous = Step(rawValue: index) { step = previous }
    }

    // MARK: - State

    func refresh() {
        let viewModels = NotchManager.shared.controllers.values.map(\.viewModel)
        var tasks = completedTasks
        if viewModels.contains(where: \.isOpen) { tasks.insert(.open) }
        if viewModels.contains(where: \.isPinned) { tasks.insert(.pin) }
        if viewModels.contains(where: \.showsControls) { tasks.insert(.controls) }
        if tasks.contains(.pin), !viewModels.contains(where: \.isOpen) { tasks.insert(.close) }
        if tasks != completedTasks { withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { completedTasks = tasks } }

        var now: Set<Permission> = []
        if AXIsProcessTrusted() { now.insert(.accessibility) }
        if FocusMonitor.shared.hasAccess || NotificationMirror.shared.hasAccess { now.insert(.fullDisk) }
        if EKEventStore.authorizationStatus(for: .event) == .fullAccess { now.insert(.calendar) }
        if EKEventStore.authorizationStatus(for: .reminder) == .fullAccess { now.insert(.reminders) }
        if [.authorized, .authorizedAlways].contains(location.authorizationStatus) { now.insert(.location) }
        if AVCaptureDevice.authorizationStatus(for: .video) == .authorized { now.insert(.camera) }
        if CGPreflightScreenCaptureAccess() { now.insert(.screen) }
        if now != granted {
            // Services related to the newly granted permission start right away.
            if now.contains(.accessibility) && !granted.contains(.accessibility) { HUDController.shared.refreshInterception() }
            if now.contains(.calendar) && !granted.contains(.calendar) { CalendarService.shared.refresh() }
            if now.contains(.reminders) && !granted.contains(.reminders) { RemindersService.shared.refresh() }
            withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { granted = now }
        }

        var later: Set<LaterPrompt> = []
        if CBCentralManager.authorization == .allowedAlways { later.insert(.bluetooth) }
        let settings = AppSettings.shared
        if (settings.downloadActivity || settings.screenshotActivity)
            && (!settings.downloadActivity || DownloadMonitor.shared.isWatching)
            && (!settings.screenshotActivity || ScreenshotMonitor.shared.isWatching) { later.insert(.folders) }
        if AudioTapPermission.status() == .granted { later.insert(.audio) }
        if AppSettings.shared.claudeKeychainGranted { later.insert(.keychain) }
        if later != grantedLater { withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { grantedLater = later } }
    }

    func request(_ permission: Permission) {
        NSApp.activate(ignoringOtherApps: true)
        switch permission {
        case .accessibility:
            HUDController.shared.requestAccessibility()
        case .fullDisk:
            FocusMonitor.shared.openFullDiskAccessSettings()
        case .calendar:
            if EKEventStore.authorizationStatus(for: .event) == .notDetermined { CalendarService.shared.requestAccess() }
            else { openPrivacy("Privacy_Calendars") }
        case .reminders:
            if RemindersService.shared.status == .notDetermined { RemindersService.shared.requestAccess() }
            else { openPrivacy("Privacy_Reminders") }
        case .location:
            if location.authorizationStatus == .notDetermined { WeatherService.shared.refresh() }
            else { openPrivacy("Privacy_LocationServices") }
        case .camera:
            if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
                AVCaptureDevice.requestAccess(for: .video) { _ in }
            } else {
                openPrivacy("Privacy_Camera")
            }
        case .screen:
            // The first time a system window opens; afterwards it can only be granted from Settings.
            if !CGRequestScreenCaptureAccess() { openPrivacy("Privacy_ScreenCapture") }
        }
    }

    private func openPrivacy(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {}
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    /// Fixed state for the preview.
    func loadPreview(step: Step, scheme: ColorScheme = .light) {
        self.step = step
        previewScheme = scheme
        focusShot = step == .features ? "tab-shelf" : nil
        completedTasks = [.open, .pin]
        granted = [.accessibility, .calendar]
        grantedLater = [.bluetooth]
    }
}

final class OnboardingWindowController: NSObject, NSWindowDelegate {
    static let shared = OnboardingWindowController()
    /// When this version increases, the guide is shown to everyone once more.
    static let version = 1

    let model = OnboardingModel()
    private var window: NSWindow?

    /// Preview renders only: which demo the pet step opens with (`--render-previews … onboarding`).
    static var previewPetDemo: PetDemoScene.Kind = .roam

    static var shouldShowAtLaunch: Bool {
        UserDefaults.standard.integer(forKey: "onboardingVersion") < version
    }

    static let stepKey = "onboardingStep"

    /// `resume`: at launch, continue an unfinished guide from its last step (if it was restarted for a permission).
    func show(resume: Bool = false) {
        if window == nil {
            let window = NSWindow(tracking: OnboardingView(model: model))
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.backgroundColor = .windowBackgroundColor
            window.setContentSize(OnboardingView.size)
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            // Slightly below the middle, to leave room for the notch.
            if let screen = window.screen ?? NSScreen.main {
                var origin = window.frame.origin
                origin.y = min(origin.y, screen.visibleFrame.maxY - window.frame.height - 90)
                window.setFrameOrigin(origin)
            }
            self.window = window
        }
        let saved = UserDefaults.standard.object(forKey: Self.stepKey) as? Int
        model.step = resume ? (saved.flatMap(OnboardingModel.Step.init(rawValue:)) ?? .welcome) : .welcome
        model.start()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func finish() {
        window?.close()
    }

    /// When the app quits, AppKit closes the window too; the guide isn't then counted as finished
    /// (e.g. "Quit & Reopen" for a permission), and at launch it continues from where it left off.
    var isTerminating = false

    func windowWillClose(_ notification: Notification) {
        model.stop()
        guard !isTerminating else { return }
        // Even if closed midway it won't open on its own again; it can be restarted from Settings.
        UserDefaults.standard.set(Self.version, forKey: "onboardingVersion")
        UserDefaults.standard.set(true, forKey: "didShowWelcome")
        UserDefaults.standard.removeObject(forKey: Self.stepKey)
        // Observers held back during the tour (they may ask for permissions) start now.
        PromptingMonitors.startEnabled()
    }
}
