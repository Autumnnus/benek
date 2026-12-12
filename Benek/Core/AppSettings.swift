import SwiftUI
import Observation

enum NotchStyle: String, CaseIterable, Identifiable {
    case notch, island
    var id: String { rawValue }
    var title: String {
        switch self {
        case .notch: String(localized: "Notch")
        case .island: String(localized: "Floating Island")
        }
    }
}

enum NotchMaterial: String, CaseIterable, Identifiable {
    case black, glass, frosted
    var id: String { rawValue }
    var title: String {
        switch self {
        case .black: String(localized: "Black")
        case .glass: String(localized: "Liquid Glass")
        case .frosted: String(localized: "Frosted Glass")
        }
    }
}

enum NotchOutline: String, CaseIterable, Identifiable {
    case none, subtle, accent
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: String(localized: "None")
        case .subtle: String(localized: "Subtle")
        case .accent: String(localized: "Music Color")
        }
    }
}

enum OpenWidth: String, CaseIterable, Identifiable {
    case compact, regular, wide
    var id: String { rawValue }
    var title: String {
        switch self {
        case .compact: String(localized: "Narrow")
        case .regular: String(localized: "Regular")
        case .wide: String(localized: "Wide")
        }
    }
    var points: CGFloat {
        switch self {
        case .compact: 570
        case .regular: 620
        case .wide: 690
        }
    }
}

enum DisplayTarget: String, CaseIterable, Identifiable {
    case main, all, builtIn
    var id: String { rawValue }
    var title: String {
        switch self {
        case .main: String(localized: "Main Display")
        case .all: String(localized: "All Displays")
        case .builtIn: String(localized: "Built-in Display (if available)")
        }
    }
}

/// All user preferences. Every change is written to UserDefaults immediately.
@Observable
final class AppSettings {
    static let shared = AppSettings()

    @ObservationIgnored private let defaults = UserDefaults.standard

    // General
    var openOnHover: Bool { didSet { save(openOnHover, "openOnHover") } }
    var hoverDelay: Double { didSet { save(hoverDelay, "hoverDelay") } }
    var hapticsEnabled: Bool { didSet { save(hapticsEnabled, "hapticsEnabled") } }
    var soundEffects: Bool { didSet { save(soundEffects, "soundEffects") } }
    var notchStyle: NotchStyle { didSet { save(notchStyle.rawValue, "notchStyle") } }
    var displayTarget: DisplayTarget { didSet { save(displayTarget.rawValue, "displayTarget") } }
    var hideIdleOnExternal: Bool { didSet { save(hideIdleOnExternal, "hideIdleOnExternal") } }
    var hideInFullscreen: Bool { didSet { save(hideInFullscreen, "hideInFullscreen") } }
    /// The notch closes completely while a game is frontmost (or Game Focus is on).
    var hideInGameMode: Bool { didSet { save(hideInGameMode, "hideInGameMode") } }
    /// Bundle identifiers of apps that hide the notch while they are frontmost.
    var hiddenApps: [String] { didSet { save(hiddenApps, "hiddenApps") } }
    var showMenuBarIcon: Bool { didSet { save(showMenuBarIcon, "showMenuBarIcon") } }
    /// Let Sparkle check for a new release once a day (UpdateChecker).
    var checkForUpdates: Bool { didSet { save(checkForUpdates, "checkForUpdates") } }
    var swipeGestures: Bool { didSet { save(swipeGestures, "swipeGestures") } }
    var hideFromScreenRecording: Bool { didSet { save(hideFromScreenRecording, "hideFromScreenRecording") } }
    var material: NotchMaterial { didSet { save(material.rawValue, "material") } }
    /// Darkness of glass and frosted glass (0 light, 1 dark); decides legibility on light backgrounds.
    var glassDarkness: Double { didSet { save(glassDarkness, "glassDarkness") } }
    var outline: NotchOutline { didSet { save(outline.rawValue, "outline") } }
    var shadowEnabled: Bool { didSet { save(shadowEnabled, "shadowEnabled") } }
    var animationSpeed: Double { didSet { save(animationSpeed, "animationSpeed") } }
    var closedWidthOffset: Double { didSet { save(closedWidthOffset, "closedWidthOffset") } }
    var closedHeightOffset: Double { didSet { save(closedHeightOffset, "closedHeightOffset") } }
    var openWidth: OpenWidth { didSet { save(openWidth.rawValue, "openWidth") } }

    // Media
    var mediaEnabled: Bool { didSet { save(mediaEnabled, "mediaEnabled") } }
    var mediaLiveActivity: Bool { didSet { save(mediaLiveActivity, "mediaLiveActivity") } }
    var showVisualizer: Bool { didSet { save(showVisualizer, "showVisualizer") } }
    /// Let the visualizer react to real system audio (System Audio Recording permission).
    var liveVisualizer: Bool { didSet { save(liveVisualizer, "liveVisualizer") } }
    var tintFromArtwork: Bool { didSet { save(tintFromArtwork, "tintFromArtwork") } }
    var showSongChangeBanner: Bool { didSet { save(showSongChangeBanner, "showSongChangeBanner") } }
    var artworkLookup: Bool { didSet { save(artworkLookup, "artworkLookup") } }
    var lyricsEnabled: Bool { didSet { save(lyricsEnabled, "lyricsEnabled") } }
    var compactLyrics: Bool { didSet { save(compactLyrics, "compactLyrics") } }
    var swipeToSkip: Bool { didSet { save(swipeToSkip, "swipeToSkip") } }
    var hideMediaWhenSourceFront: Bool { didSet { save(hideMediaWhenSourceFront, "hideMediaWhenSourceFront") } }
    var showRemainingTime: Bool { didSet { save(showRemainingTime, "showRemainingTime") } }
    var progressOutline: Bool { didSet { save(progressOutline, "progressOutline") } }

    // Live activities
    var batteryAlerts: Bool { didSet { save(batteryAlerts, "batteryAlerts") } }
    var bluetoothAlerts: Bool { didSet { save(bluetoothAlerts, "bluetoothAlerts") } }
    var hudEnabled: Bool { didSet { save(hudEnabled, "hudEnabled") } }
    var hudVolume: Bool { didSet { save(hudVolume, "hudVolume") } }
    var hudBrightness: Bool { didSet { save(hudBrightness, "hudBrightness") } }
    var hudShowPercent: Bool { didSet { save(hudShowPercent, "hudShowPercent") } }
    var hudLoudWarning: Bool { didSet { save(hudLoudWarning, "hudLoudWarning") } }

    // Widgets
    var calendarEnabled: Bool { didSet { save(calendarEnabled, "calendarEnabled") } }
    var shelfEnabled: Bool { didSet { save(shelfEnabled, "shelfEnabled") } }
    var mirrorEnabled: Bool { didSet { save(mirrorEnabled, "mirrorEnabled") } }
    var timerEnabled: Bool { didSet { save(timerEnabled, "timerEnabled") } }
    var shelfCopiesFiles: Bool { didSet { save(shelfCopiesFiles, "shelfCopiesFiles") } }
    var weatherEnabled: Bool { didSet { save(weatherEnabled, "weatherEnabled") } }
    var eventActivity: Bool { didSet { save(eventActivity, "eventActivity") } }
    var duoMode: Bool { didSet { save(duoMode, "duoMode") } }
    var unlockActivity: Bool { didSet { save(unlockActivity, "unlockActivity") } }
    var showOnLockScreen: Bool { didSet { save(showOnLockScreen, "showOnLockScreen") } }
    var lockScreenMedia: Bool { didSet { save(lockScreenMedia, "lockScreenMedia") } }
    var lockScreenWidgets: Bool { didSet { save(lockScreenWidgets, "lockScreenWidgets") } }
    var mirrorNotifications: Bool { didSet { save(mirrorNotifications, "mirrorNotifications") } }
    /// Show notifications in the notch even while Focus is on (they are always collected in the Notifications tab).
    var notificationsDuringFocus: Bool { didSet { save(notificationsDuringFocus, "notificationsDuringFocus") } }
    var notificationDuration: Double { didSet { save(notificationDuration, "notificationDuration") } }
    var mutedNotificationApps: [String] { didSet { save(mutedNotificationApps, "mutedNotificationApps") } }
    var focusActivity: Bool { didSet { save(focusActivity, "focusActivity") } }
    var privacyIndicators: Bool { didSet { save(privacyIndicators, "privacyIndicators") } }
    /// Zoom / Google Meet call in the notch (duration, microphone, camera, buttons).
    var meetingActivity: Bool { didSet { save(meetingActivity, "meetingActivity") } }
    /// Pause music playing when a call starts, resume it when it ends.
    var meetingPausesMedia: Bool { didSet { save(meetingPausesMedia, "meetingPausesMedia") } }
    /// Hide notification banners while the screen is shared during a call.
    var meetingHidesNotifications: Bool { didSet { save(meetingHidesNotifications, "meetingHidesNotifications") } }
    /// Show in the notch while the screen is shared / recorded (outside calls too).
    var screenShareActivity: Bool { didSet { save(screenShareActivity, "screenShareActivity") } }
    var clipboardEnabled: Bool { didSet { save(clipboardEnabled, "clipboardEnabled") } }
    var clipboardHotkey: Bool { didSet { save(clipboardHotkey, "clipboardHotkey") } }
    /// Limit for unpinned items.
    var clipboardLimit: Int { didSet { save(clipboardLimit, "clipboardLimit") } }
    var clipboardExcludedApps: [String] { didSet { save(clipboardExcludedApps, "clipboardExcludedApps") } }
    var notesEnabled: Bool { didSet { save(notesEnabled, "notesEnabled") } }
    var systemStatsEnabled: Bool { didSet { save(systemStatsEnabled, "systemStatsEnabled") } }
    var systemStatsInNotch: Bool { didSet { save(systemStatsInNotch, "systemStatsInNotch") } }
    var systemAlerts: Bool { didSet { save(systemAlerts, "systemAlerts") } }
    var aiEnabled: Bool { didSet { save(aiEnabled, "aiEnabled") } }
    /// Disabled providers; newly added ones come enabled by default.
    var disabledAIProviders: [String] { didSet { save(disabledAIProviders, "disabledAIProviders") } }
    var aiMeterInNotch: Bool { didSet { save(aiMeterInNotch, "aiMeterInNotch") } }
    var aiMeterProvider: String { didSet { save(aiMeterProvider, "aiMeterProvider") } }
    var aiAlerts: Bool { didSet { save(aiAlerts, "aiAlerts") } }
    /// Once the Claude keychain read has been approved, it is also refreshed in the background.
    /// Show Claude Code / Codex permission questions in the notch (hooks are installed from Settings).
    /// Brightness keys also adjust the external display (DDC or software dimming).
    var externalBrightness: Bool { didSet { save(externalBrightness, "externalBrightness") } }
    /// "Eject" island when a disk is mounted.
    var diskActivity: Bool { didSet { save(diskActivity, "diskActivity") } }
    /// QR scan-from-screen button in the notch header.
    /// Pomodoro focus duration (min).
    var pomodoroFocusMinutes: Int { didSet { save(pomodoroFocusMinutes, "pomodoroFocusMinutes") } }
    /// Pomodoro short break (min).
    var pomodoroBreakMinutes: Int { didSet { save(pomodoroBreakMinutes, "pomodoroBreakMinutes") } }
    /// Pomodoro long break (min).
    var pomodoroLongBreakMinutes: Int { didSet { save(pomodoroLongBreakMinutes, "pomodoroLongBreakMinutes") } }
    /// Number of focus sessions before a long break.
    var pomodoroLongBreakEvery: Int { didSet { save(pomodoroLongBreakEvery, "pomodoroLongBreakEvery") } }
    /// Eye break reminder (20-20-20).
    var eyeBreaks: Bool { didSet { save(eyeBreaks, "eyeBreaks") } }
    /// Eye break interval (min).
    var eyeBreakMinutes: Int { didSet { save(eyeBreakMinutes, "eyeBreakMinutes") } }
    /// Stand-up reminder.
    var standBreaks: Bool { didSet { save(standBreaks, "standBreaks") } }
    /// Stand-up interval (min).
    var standBreakMinutes: Int { didSet { save(standBreakMinutes, "standBreakMinutes") } }
    /// Drink-water reminder.
    var waterBreaks: Bool { didSet { save(waterBreaks, "waterBreaks") } }
    /// Drink-water interval (min).
    var waterBreakMinutes: Int { didSet { save(waterBreakMinutes, "waterBreakMinutes") } }
    /// Copy a verification code from a notification to the clipboard as soon as it arrives.
    var autoCopyCodes: Bool { didSet { save(autoCopyCodes, "autoCopyCodes") } }
    /// Show the desktop (Space) name in the notch when it changes.
    var spaceIndicator: Bool { didSet { save(spaceIndicator, "spaceIndicator") } }
    /// User order of the tabs (excluding home; NotchTab.rawValue).
    var tabOrder: [String] { didSet { save(tabOrder, "tabOrder") } }
    /// Quick actions shown directly in the open notch's top bar (QuickAction.rawValue); the rest go in the control panel.
    var headerActions: [String] { didSet { save(headerActions, "headerActions") } }
    /// Show pressed shortcuts as keys in the notch (for presentations and screen recordings).
    var showKeystrokes: Bool { didSet { save(showKeystrokes, "showKeystrokes") } }
    /// Pixel cat roaming along the bottom of the screen.
    var petEnabled: Bool { didSet { save(petEnabled, "petEnabled") } }
    /// Selected pet (PetDefinition.id): built-in or a bundle from the Pets folder.
    var petID: String { didSet { save(petID, "petID") } }
    /// Multiplier for the drawing scale.
    var petSize: Double { didSet { save(petSize, "petSize") } }
    var petChasesCursor: Bool { didSet { save(petChasesCursor, "petChasesCursor") } }
    var petClimbsWindows: Bool { didSet { save(petClimbsWindows, "petClimbsWindows") } }
    /// Stay away for a while from spots where the user has repeatedly removed the pet.
    var petAvoidsSpots: Bool { didSet { save(petAvoidsSpots, "petAvoidsSpots") } }
    /// Also perch on the frontmost app's edges (toolbar…); asks for Accessibility permission.
    var petUsesAppLines: Bool { didSet { save(petUsesAppLines, "petUsesAppLines") } }
    /// Look at the surrounding screen and perch on visible edges (borders, text field…); asks for screen recording permission.
    var petSeesLines: Bool { didSet { save(petSeesLines, "petSeesLines") } }
    /// When tired or in a meeting, go into the notch and sleep there.
    var petSleepsInNotch: Bool { didSet { save(petSleepsInNotch, "petSleepsInNotch") } }
    /// Events (short scenes such as a raid): master switch, off by default.
    var petEventsEnabled: Bool { didSet { save(petEventsEnabled, "petEventsEnabled") } }
    var petRaidsEnabled: Bool { didSet { save(petRaidsEnabled, "petRaidsEnabled") } }
    /// Short events: bug hunt, treasure chest, star shower (apply when the master switch is on).
    var petBugHuntEnabled: Bool { didSet { save(petBugHuntEnabled, "petBugHuntEnabled") } }
    var petTreasureEnabled: Bool { didSet { save(petTreasureEnabled, "petTreasureEnabled") } }
    var petStarsEnabled: Bool { didSet { save(petStarsEnabled, "petStarsEnabled") } }
    var petDuelEnabled: Bool { didSet { save(petDuelEnabled, "petDuelEnabled") } }
    var petThiefEnabled: Bool { didSet { save(petThiefEnabled, "petThiefEnabled") } }
    var petButterflyEnabled: Bool { didSet { save(petButterflyEnabled, "petButterflyEnabled") } }
    var petFirefliesEnabled: Bool { didSet { save(petFirefliesEnabled, "petFirefliesEnabled") } }
    /// Objects used in games (emoji; "" = our own drawing): chased, reward, collected.
    var petChaseToy: String { didSet { save(petChaseToy, "petChaseToy") } }
    var petTreatToy: String { didSet { save(petTreatToy, "petTreatToy") } }
    var petCollectToy: String { didSet { save(petCollectToy, "petCollectToy") } }
    /// Rules: "trigger>reaction" (see PetRules.swift).
    var petRules: [String] { didSet { save(petRules, "petRules") } }
    /// Toys that come out of chests (emoji) and the one used in fetch ("" = tennis ball).
    var petFoundToys: [String] { didSet { save(petFoundToys, "petFoundToys") } }
    var petFetchToy: String { didSet { save(petFetchToy, "petFetchToy") } }
    /// How often it suggests things on its own: "manual" (only when I start it), "sometimes", "often".
    var petEventFrequency: String { didSet { save(petEventFrequency, "petEventFrequency") } }
    /// Enemies excluded from raids (PetEnemyKind.rawValue).
    var petRaidEnemiesOff: [String] { didSet { save(petRaidEnemiesOff, "petRaidEnemiesOff") } }
    /// Enemies with a changed look: PetEnemyKind.rawValue → "emoji:👾" or "image:<file>" (see PetEnemyLook).
    var petRaidEnemyLooks: [String: String] { didSet { save(petRaidEnemyLooks, "petRaidEnemyLooks") } }
    var agentApprovalsEnabled: Bool { didSet { save(agentApprovalsEnabled, "agentApprovalsEnabled") } }
    /// Show in the closed notch while an agent is working.
    var agentActivity: Bool { didSet { save(agentActivity, "agentActivity") } }
    /// Notify when a long-running job finishes.
    var agentDoneAlert: Bool { didSet { save(agentDoneAlert, "agentDoneAlert") } }
    /// Whether Claude Code / Codex / Antigravity may manage the app (settings, pet) via MCP.
    var agentControlEnabled: Bool { didSet { save(agentControlEnabled, "agentControlEnabled") } }
    /// Whether AI tools connected over MCP may also read personal data: calendar, clipboard history, notifications.
    var agentPersonalData: Bool { didSet { save(agentPersonalData, "agentPersonalData") } }
    var claudeKeychainGranted: Bool { didSet { save(claudeKeychainGranted, "claudeKeychainGranted") } }
    var downloadActivity: Bool {
        didSet {
            save(downloadActivity, "downloadActivity")
            if downloadActivity { DownloadMonitor.shared.start() }
        }
    }
    var downloadsToShelf: Bool { didSet { save(downloadsToShelf, "downloadsToShelf") } }
    var screenshotActivity: Bool {
        didSet {
            save(screenshotActivity, "screenshotActivity")
            if screenshotActivity { ScreenshotMonitor.shared.start() }
        }
    }
    var screenshotsToShelf: Bool { didSet { save(screenshotsToShelf, "screenshotsToShelf") } }
    var eventLeadMinutes: Int { didSet { save(eventLeadMinutes, "eventLeadMinutes") } }
    var weatherCity: String { didSet { save(weatherCity, "weatherCity") } }

    private init() {
        let d = UserDefaults.standard
        d.register(defaults: [
            "openOnHover": true,
            "hoverDelay": 0.12,
            "hapticsEnabled": true,
            "soundEffects": false,
            "notchStyle": NotchStyle.notch.rawValue,
            "displayTarget": DisplayTarget.main.rawValue,
            "hideIdleOnExternal": false,
            "hideInFullscreen": true,
            "hideInGameMode": true,
            "hiddenApps": [String](),
            "showMenuBarIcon": true,
            "checkForUpdates": true,
            "swipeGestures": true,
            "hideFromScreenRecording": false,
            "material": NotchMaterial.black.rawValue,
            "glassDarkness": 0.5,
            "outline": NotchOutline.none.rawValue,
            "shadowEnabled": true,
            "animationSpeed": 1.0,
            "closedWidthOffset": 0.0,
            "closedHeightOffset": 0.0,
            "openWidth": OpenWidth.regular.rawValue,
            "mediaEnabled": true,
            "mediaLiveActivity": true,
            "showVisualizer": true,
            "liveVisualizer": true,
            "tintFromArtwork": true,
            "showSongChangeBanner": true,
            "artworkLookup": true,
            "lyricsEnabled": true,
            "compactLyrics": false,
            "swipeToSkip": true,
            "hideMediaWhenSourceFront": false,
            "showRemainingTime": true,
            "progressOutline": false,
            "batteryAlerts": true,
            "bluetoothAlerts": true,
            "hudEnabled": false,
            "hudVolume": true,
            "hudBrightness": true,
            "hudShowPercent": true,
            "hudLoudWarning": true,
            "calendarEnabled": true,
            "shelfEnabled": true,
            "mirrorEnabled": true,
            "timerEnabled": true,
            "shelfCopiesFiles": false,
            "weatherEnabled": true,
            "eventActivity": true,
            "duoMode": true,
            "unlockActivity": true,
            "showOnLockScreen": true,
            "lockScreenMedia": true,
            "lockScreenWidgets": true,
            "mirrorNotifications": true,
            "notificationsDuringFocus": false,
            "notificationDuration": 5.0,
            "mutedNotificationApps": [String](),
            "focusActivity": true,
            "privacyIndicators": true,
            "meetingActivity": true,
            "meetingPausesMedia": true,
            "meetingHidesNotifications": true,
            "screenShareActivity": true,
            "clipboardEnabled": true,
            "clipboardHotkey": true,
            "clipboardLimit": 50,
            "clipboardExcludedApps": ClipboardHistory.defaultExcludedApps,
            "notesEnabled": true,
            "systemStatsEnabled": true,
            "systemStatsInNotch": false,
            "systemAlerts": true,
            "aiEnabled": true,
            "disabledAIProviders": [String](),
            "aiMeterInNotch": false,
            "aiMeterProvider": AIProvider.claude.rawValue,
            "aiAlerts": true,
            "claudeKeychainGranted": false,
            "agentApprovalsEnabled": false,
            "agentActivity": true,
            "agentDoneAlert": true,
            "agentControlEnabled": false,
            "agentPersonalData": false,
            "petEnabled": false,
            "petID": "builtin.cat",
            "petSize": 1.0,
            "petChasesCursor": false,
            "petClimbsWindows": true,
            "petAvoidsSpots": true,
            "petUsesAppLines": true,
            "petSeesLines": false,
            "petSleepsInNotch": true,
            "petEventsEnabled": false,
            "petRaidsEnabled": true,
            "petBugHuntEnabled": true,
            "petTreasureEnabled": true,
            "petStarsEnabled": true,
            "petDuelEnabled": true,
            "petThiefEnabled": true,
            "petButterflyEnabled": true,
            "petFirefliesEnabled": true,
            "petEventFrequency": "sometimes",
            "showKeystrokes": false,
            "tabOrder": [String](),
            "spaceIndicator": true,
            "autoCopyCodes": false,
            "waterBreakMinutes": 90,
            "waterBreaks": false,
            "standBreakMinutes": 50,
            "standBreaks": false,
            "eyeBreakMinutes": 20,
            "eyeBreaks": false,
            "pomodoroLongBreakEvery": 4,
            "pomodoroLongBreakMinutes": 15,
            "pomodoroBreakMinutes": 5,
            "pomodoroFocusMinutes": 25,
            "diskActivity": true,
            "externalBrightness": true,
            "downloadActivity": true,
            "downloadsToShelf": false,
            "screenshotActivity": true,
            "screenshotsToShelf": true,
            "eventLeadMinutes": 10,
            "weatherCity": "",
        ])
        openOnHover = d.bool(forKey: "openOnHover")
        hoverDelay = d.double(forKey: "hoverDelay")
        hapticsEnabled = d.bool(forKey: "hapticsEnabled")
        soundEffects = d.bool(forKey: "soundEffects")
        notchStyle = NotchStyle(rawValue: d.string(forKey: "notchStyle") ?? "") ?? .notch
        displayTarget = DisplayTarget(rawValue: d.string(forKey: "displayTarget") ?? "") ?? .main
        hideIdleOnExternal = d.bool(forKey: "hideIdleOnExternal")
        hideInFullscreen = d.bool(forKey: "hideInFullscreen")
        hideInGameMode = d.bool(forKey: "hideInGameMode")
        hiddenApps = d.stringArray(forKey: "hiddenApps") ?? []
        showMenuBarIcon = d.bool(forKey: "showMenuBarIcon")
        checkForUpdates = d.bool(forKey: "checkForUpdates")
        swipeGestures = d.bool(forKey: "swipeGestures")
        hideFromScreenRecording = d.bool(forKey: "hideFromScreenRecording")
        material = NotchMaterial(rawValue: d.string(forKey: "material") ?? "") ?? .black
        glassDarkness = d.double(forKey: "glassDarkness")
        outline = NotchOutline(rawValue: d.string(forKey: "outline") ?? "") ?? .none
        shadowEnabled = d.bool(forKey: "shadowEnabled")
        animationSpeed = d.double(forKey: "animationSpeed")
        closedWidthOffset = d.double(forKey: "closedWidthOffset")
        closedHeightOffset = d.double(forKey: "closedHeightOffset")
        openWidth = OpenWidth(rawValue: d.string(forKey: "openWidth") ?? "") ?? .regular
        mediaEnabled = d.bool(forKey: "mediaEnabled")
        mediaLiveActivity = d.bool(forKey: "mediaLiveActivity")
        showVisualizer = d.bool(forKey: "showVisualizer")
        liveVisualizer = d.bool(forKey: "liveVisualizer")
        tintFromArtwork = d.bool(forKey: "tintFromArtwork")
        showSongChangeBanner = d.bool(forKey: "showSongChangeBanner")
        artworkLookup = d.bool(forKey: "artworkLookup")
        lyricsEnabled = d.bool(forKey: "lyricsEnabled")
        compactLyrics = d.bool(forKey: "compactLyrics")
        swipeToSkip = d.bool(forKey: "swipeToSkip")
        hideMediaWhenSourceFront = d.bool(forKey: "hideMediaWhenSourceFront")
        showRemainingTime = d.bool(forKey: "showRemainingTime")
        progressOutline = d.bool(forKey: "progressOutline")
        batteryAlerts = d.bool(forKey: "batteryAlerts")
        bluetoothAlerts = d.bool(forKey: "bluetoothAlerts")
        hudEnabled = d.bool(forKey: "hudEnabled")
        hudVolume = d.bool(forKey: "hudVolume")
        hudBrightness = d.bool(forKey: "hudBrightness")
        hudShowPercent = d.bool(forKey: "hudShowPercent")
        hudLoudWarning = d.bool(forKey: "hudLoudWarning")
        calendarEnabled = d.bool(forKey: "calendarEnabled")
        shelfEnabled = d.bool(forKey: "shelfEnabled")
        mirrorEnabled = d.bool(forKey: "mirrorEnabled")
        timerEnabled = d.bool(forKey: "timerEnabled")
        shelfCopiesFiles = d.bool(forKey: "shelfCopiesFiles")
        weatherEnabled = d.bool(forKey: "weatherEnabled")
        eventActivity = d.bool(forKey: "eventActivity")
        duoMode = d.bool(forKey: "duoMode")
        unlockActivity = d.bool(forKey: "unlockActivity")
        showOnLockScreen = d.bool(forKey: "showOnLockScreen")
        lockScreenMedia = d.bool(forKey: "lockScreenMedia")
        lockScreenWidgets = d.bool(forKey: "lockScreenWidgets")
        mirrorNotifications = d.bool(forKey: "mirrorNotifications")
        notificationsDuringFocus = d.bool(forKey: "notificationsDuringFocus")
        notificationDuration = d.double(forKey: "notificationDuration")
        mutedNotificationApps = d.stringArray(forKey: "mutedNotificationApps") ?? []
        focusActivity = d.bool(forKey: "focusActivity")
        privacyIndicators = d.bool(forKey: "privacyIndicators")
        meetingActivity = d.bool(forKey: "meetingActivity")
        meetingPausesMedia = d.bool(forKey: "meetingPausesMedia")
        meetingHidesNotifications = d.bool(forKey: "meetingHidesNotifications")
        screenShareActivity = d.bool(forKey: "screenShareActivity")
        clipboardEnabled = d.bool(forKey: "clipboardEnabled")
        clipboardHotkey = d.bool(forKey: "clipboardHotkey")
        clipboardLimit = d.integer(forKey: "clipboardLimit")
        clipboardExcludedApps = d.stringArray(forKey: "clipboardExcludedApps") ?? ClipboardHistory.defaultExcludedApps
        notesEnabled = d.bool(forKey: "notesEnabled")
        systemStatsEnabled = d.bool(forKey: "systemStatsEnabled")
        systemStatsInNotch = d.bool(forKey: "systemStatsInNotch")
        systemAlerts = d.bool(forKey: "systemAlerts")
        aiEnabled = d.bool(forKey: "aiEnabled")
        disabledAIProviders = d.stringArray(forKey: "disabledAIProviders") ?? []
        aiMeterInNotch = d.bool(forKey: "aiMeterInNotch")
        aiMeterProvider = d.string(forKey: "aiMeterProvider") ?? AIProvider.claude.rawValue
        aiAlerts = d.bool(forKey: "aiAlerts")
        claudeKeychainGranted = d.bool(forKey: "claudeKeychainGranted")
        agentApprovalsEnabled = d.bool(forKey: "agentApprovalsEnabled")
        agentActivity = d.bool(forKey: "agentActivity")
        agentDoneAlert = d.bool(forKey: "agentDoneAlert")
        agentControlEnabled = d.bool(forKey: "agentControlEnabled")
        agentPersonalData = d.bool(forKey: "agentPersonalData")
        petEnabled = d.bool(forKey: "petEnabled")
        petID = d.string(forKey: "petID") ?? "builtin.cat"
        petSize = d.double(forKey: "petSize")
        petChasesCursor = d.bool(forKey: "petChasesCursor")
        petClimbsWindows = d.bool(forKey: "petClimbsWindows")
        petAvoidsSpots = d.bool(forKey: "petAvoidsSpots")
        petUsesAppLines = d.bool(forKey: "petUsesAppLines")
        petSeesLines = d.bool(forKey: "petSeesLines")
        petSleepsInNotch = d.bool(forKey: "petSleepsInNotch")
        petEventsEnabled = d.bool(forKey: "petEventsEnabled")
        petRaidsEnabled = d.bool(forKey: "petRaidsEnabled")
        petBugHuntEnabled = d.bool(forKey: "petBugHuntEnabled")
        petTreasureEnabled = d.bool(forKey: "petTreasureEnabled")
        petStarsEnabled = d.bool(forKey: "petStarsEnabled")
        petDuelEnabled = d.bool(forKey: "petDuelEnabled")
        petThiefEnabled = d.bool(forKey: "petThiefEnabled")
        petButterflyEnabled = d.bool(forKey: "petButterflyEnabled")
        petFirefliesEnabled = d.bool(forKey: "petFirefliesEnabled")
        petChaseToy = d.string(forKey: "petChaseToy") ?? ""
        petTreatToy = d.string(forKey: "petTreatToy") ?? ""
        petCollectToy = d.string(forKey: "petCollectToy") ?? ""
        petRules = d.stringArray(forKey: "petRules") ?? PetRule.defaults
        petFoundToys = d.stringArray(forKey: "petFoundToys") ?? []
        petFetchToy = d.string(forKey: "petFetchToy") ?? ""
        petEventFrequency = d.string(forKey: "petEventFrequency") ?? "sometimes"
        petRaidEnemiesOff = d.stringArray(forKey: "petRaidEnemiesOff") ?? []
        petRaidEnemyLooks = d.dictionary(forKey: "petRaidEnemyLooks") as? [String: String] ?? [:]
        showKeystrokes = d.bool(forKey: "showKeystrokes")
        tabOrder = d.stringArray(forKey: "tabOrder") ?? []
        if let actions = d.stringArray(forKey: "headerActions") {
            headerActions = actions
        } else {
            // From the old version's separate "show in header" settings; at most two so it doesn't get crowded.
            var actions = [String]()
            if d.object(forKey: "micMuteButton") as? Bool ?? true { actions.append("microphone") }
            actions.append("keepOnline")
            headerActions = actions
        }
        spaceIndicator = d.bool(forKey: "spaceIndicator")
        autoCopyCodes = d.bool(forKey: "autoCopyCodes")
        waterBreakMinutes = d.integer(forKey: "waterBreakMinutes")
        waterBreaks = d.bool(forKey: "waterBreaks")
        standBreakMinutes = d.integer(forKey: "standBreakMinutes")
        standBreaks = d.bool(forKey: "standBreaks")
        eyeBreakMinutes = d.integer(forKey: "eyeBreakMinutes")
        eyeBreaks = d.bool(forKey: "eyeBreaks")
        pomodoroLongBreakEvery = d.integer(forKey: "pomodoroLongBreakEvery")
        pomodoroLongBreakMinutes = d.integer(forKey: "pomodoroLongBreakMinutes")
        pomodoroBreakMinutes = d.integer(forKey: "pomodoroBreakMinutes")
        pomodoroFocusMinutes = d.integer(forKey: "pomodoroFocusMinutes")
        diskActivity = d.bool(forKey: "diskActivity")
        externalBrightness = d.bool(forKey: "externalBrightness")
        downloadActivity = d.bool(forKey: "downloadActivity")
        downloadsToShelf = d.bool(forKey: "downloadsToShelf")
        screenshotActivity = d.bool(forKey: "screenshotActivity")
        screenshotsToShelf = d.bool(forKey: "screenshotsToShelf")
        eventLeadMinutes = d.integer(forKey: "eventLeadMinutes")
        weatherCity = d.string(forKey: "weatherCity") ?? ""
    }

    private func save(_ value: Any, _ key: String) {
        // Temporary changes made while generating preview images are not written to the user's settings.
        guard !PreviewRenderer.isRendering else { return }
        defaults.set(value, forKey: key)
    }
}
