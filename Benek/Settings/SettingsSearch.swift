import ServiceManagement
import SwiftUI

/// A single row searchable in settings. `id` matches the page control's `.settingsAnchor(id)` anchor.
struct SettingsEntry: Identifiable {
    let id: String
    /// Anchor on the page; mostly the same as `id`.
    let anchor: String
    let title: String
    let page: SettingsPage
    let section: String
    let symbol: String
    let detail: String?
    let keywords: [String]
    /// So it can be toggled directly in the result list.
    let toggle: Binding<Bool>?
    /// Current value of choice or number settings.
    let value: (() -> String)?
    /// This row appears on the page only when this setting is on.
    let parent: String?

    /// Texts prepared in advance for search (with Turkish letters simplified).
    fileprivate let foldedTitle: [Character]
    fileprivate let titleWords: [String]
    fileprivate let keywordWords: [String]
    fileprivate let contextWords: [String]
    fileprivate let foldedDetail: String

    fileprivate init(id: String, anchor: String, title: String, page: SettingsPage, section: String, symbol: String, detail: String?,
                     keywords: String, toggle: Binding<Bool>?, value: (() -> String)?, parent: String?) {
        self.id = id
        self.anchor = anchor
        self.title = title
        self.page = page
        self.section = section
        self.symbol = symbol
        self.detail = detail
        self.keywords = keywords.split(separator: " ").map(String.init)
        self.toggle = toggle
        self.value = value
        self.parent = parent
        foldedTitle = SettingsSearch.foldCharacters(title)
        titleWords = SettingsSearch.words(title)
        keywordWords = SettingsSearch.words(keywords)
        contextWords = SettingsSearch.words(section + " " + page.title)
        foldedDetail = String(SettingsSearch.foldCharacters(detail ?? ""))
    }

    var breadcrumb: String { section == page.title ? page.title : "\(page.title) › \(section)" }
}

// MARK: - Index

enum SettingsIndex {
    static let all: [SettingsEntry] = build()

    static func entry(_ id: String) -> SettingsEntry? { all.first { $0.id == id } }

    /// Topics suggested while typing (when the search is empty).
    static let popular = [
        String(localized: "settings.search.popular.battery", defaultValue: "Battery"),
        String(localized: "settings.search.popular.notifications", defaultValue: "Notifications"),
        String(localized: "settings.search.popular.lyrics", defaultValue: "Lyrics"),
        String(localized: "settings.search.popular.shortcuts", defaultValue: "Shortcuts"),
        String(localized: "settings.search.popular.pet", defaultValue: "Pet"),
        String(localized: "settings.search.popular.clipboard", defaultValue: "Clipboard"),
        String(localized: "settings.search.popular.brightness", defaultValue: "Brightness"),
        String(localized: "settings.search.popular.hide", defaultValue: "Hide"),
    ]

    private struct Group {
        let page: SettingsPage
        let section: String
        var entries: [SettingsEntry] = []

        mutating func add(_ id: String, _ title: String, _ symbol: String, _ keywords: String = "", anchor: String? = nil,
                          detail: String? = nil, toggle: ReferenceWritableKeyPath<AppSettings, Bool>? = nil,
                          binding: Binding<Bool>? = nil, value: (() -> String)? = nil, parent: String? = nil) {
            let toggleBinding = binding ?? toggle.map { path in
                Binding(get: { AppSettings.shared[keyPath: path] }, set: { AppSettings.shared[keyPath: path] = $0 })
            }
            entries.append(SettingsEntry(id: id, anchor: anchor ?? id, title: title, page: page, section: section, symbol: symbol, detail: detail,
                                         keywords: keywords, toggle: toggleBinding, value: value, parent: parent))
        }
    }

    private static func build() -> [SettingsEntry] {
        let s = AppSettings.shared
        var all: [SettingsEntry] = []
        func group(_ page: SettingsPage, _ section: String, _ fill: (inout Group) -> Void) {
            var group = Group(page: page, section: section)
            fill(&group)
            all += group.entries
        }
        func minutes(_ value: Int) -> String { String(localized: "\(value) min") }

        // General
        group(.general, String(localized: "Welcome")) { g in
            g.add("onboarding", String(localized: "Start Welcome Tour"), "sparkles", String(localized: "guide tour welcome onboarding setup help how to use tutorial intro"),
                  detail: String(localized: "Introduces the notch step by step while you set up modules and permissions together."))
        }
        group(.general, String(localized: "Startup")) { g in
            g.add("launchAtLogin", String(localized: "settings.general.launchAtLogin", defaultValue: "Open at login"), "power", String(localized: "open launch start startup login automatically boot"),
                  binding: Binding(get: { SMAppService.mainApp.status == .enabled }, set: { on in
                      if on { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
                  }))
            g.add("showMenuBarIcon", String(localized: "Show icon in menu bar"), "menubar.rectangle", String(localized: "menu bar menubar icon status item top"), toggle: \.showMenuBarIcon)
            g.add("checkForUpdates", String(localized: "Check for updates automatically"), "arrow.down.circle", String(localized: "update updates version new release upgrade check"), toggle: \.checkForUpdates)
        }
        group(.general, String(localized: "Language")) { g in
            g.add("language", String(localized: "Language"), "globe", String(localized: "language languages translation translate english turkish locale region"),
                  value: { AppLanguage.supported.first { $0.code == AppLanguage.chosen }?.name ?? String(localized: "System Language") })
        }
        group(.general, String(localized: "Interaction")) { g in
            g.add("openOnHover", String(localized: "Open on hover"), "cursorarrow.rays", String(localized: "hover mouse pointer cursor open click"),
                  detail: String(localized: "When this is off, the notch opens only when you click it."), toggle: \.openOnHover)
            g.add("hoverDelay", String(localized: "Opening delay"), "timer", String(localized: "delay wait time speed slow"),
                  value: { s.hoverDelay == 0 ? String(localized: "Instant") : String(format: String(localized: "%.2f s"), s.hoverDelay) }, parent: "openOnHover")
            g.add("swipeGestures", String(localized: "Swipe with two fingers to open and close"), "hand.draw", String(localized: "trackpad gesture gestures swipe two fingers scroll"), toggle: \.swipeGestures)
            g.add("hapticsEnabled", String(localized: "Haptic feedback (trackpad)"), "hand.tap", String(localized: "haptic haptics vibration force touch feedback"), toggle: \.hapticsEnabled)
            g.add("soundEffects", String(localized: "Sound effects (connections, charging, Focus)"), "speaker.wave.2", String(localized: "sound sounds effects beep alert chime audio"), toggle: \.soundEffects)
        }

        // Modules
        group(.modules, String(localized: "Tabs")) { g in
            g.add("modules.tabs", String(localized: "Reorder tabs"), "arrow.up.arrow.down", String(localized: "order reorder sort arrange move module modules tab tabs"),
                  detail: String(localized: "Drag to reorder, or right-click to move."))
            for tab in NotchTab.allCases where tab.isRemovable {
                g.add("module.\(tab.rawValue)", String(localized: "\(tab.title) tab"), tab.symbol, String(localized: "module tab show hide enable disable turn on off"),
                      detail: tab.summary, binding: Binding(get: { tab.isEnabled }, set: { tab.setEnabled($0) }))
            }
        }
        group(.modules, String(localized: "Top bar buttons")) { g in
            for action in QuickAction.allCases where action.isAvailable {
                g.add("header.\(action.rawValue)", String(localized: "Top bar: \(action.title)"), action.symbol, String(localized: "button buttons quick action pin shortcut header top bar toolbar"),
                      binding: Binding(get: { action.isPinned }, set: { _ in action.togglePinned() }))
            }
        }

        // Appearance
        group(.appearance, String(localized: "Style on displays without a notch")) { g in
            g.add("notchStyle", String(localized: "Notch style"), "capsule", String(localized: "style notch dynamic island pill floating island look appearance design shape"),
                  value: { s.notchStyle.title })
        }
        group(.appearance, String(localized: "Material")) { g in
            g.add("material", String(localized: "Fill"), "circle.lefthalf.filled", String(localized: "material fill glass blur blurry black color background transparent"),
                  value: { s.material.title })
            g.add("glassDarkness", String(localized: "Glass darkness"), "circle.righthalf.filled", String(localized: "darkness dark glass frosted liquid glass transparency opacity readability"),
                  value: { String(format: String(localized: "%lld%%"), Int((s.glassDarkness * 100).rounded())) }, parent: "material")
            g.add("outline", String(localized: "Outline"), "square.dashed", String(localized: "outline border edge stroke frame line"), value: { s.outline.title })
            g.add("shadowEnabled", String(localized: "Shadow"), "shadow", String(localized: "shadow drop shadow"), toggle: \.shadowEnabled)
        }
        group(.appearance, String(localized: "Size and motion")) { g in
            g.add("openWidth", String(localized: "Open notch width"), "arrow.left.and.right", String(localized: "size width wide narrow large small"), value: { s.openWidth.title })
            g.add("closedWidthOffset", String(localized: "Notch width"), "arrow.left.and.right.square", String(localized: "size closed width wide narrow notch"))
            g.add("closedHeightOffset", String(localized: "Notch height"), "arrow.up.and.down.square", String(localized: "size height tall short notch"))
            g.add("animationSpeed", String(localized: "Animation speed"), "hare", String(localized: "animation animations speed slow fast motion"),
                  value: { s.animationSpeed < 0.9 ? String(localized: "Fast") : (s.animationSpeed > 1.1 ? String(localized: "Slow") : String(localized: "Normal")) })
            g.add("resetSize", String(localized: "Reset to Default Size"), "arrow.counterclockwise", String(localized: "reset default defaults restore revert size"))
        }
        group(.appearance, String(localized: "Display")) { g in
            g.add("displayTarget", String(localized: "Which display to show it on"), "display.2", String(localized: "monitor display screen external multiple second"),
                  value: { s.displayTarget.title })
            g.add("hideIdleOnExternal", String(localized: "Hide on displays without a notch when idle"), "eye.slash", String(localized: "external monitor display hide idle"), toggle: \.hideIdleOnExternal)
            g.add("hideInFullscreen", String(localized: "Hide in full-screen apps"), "arrow.up.left.and.arrow.down.right", String(localized: "fullscreen full screen video movie hide"), toggle: \.hideInFullscreen)
            g.add("hideInGameMode", String(localized: "Turn off in Game Mode"), "gamecontroller", String(localized: "game mode gaming games hide"), toggle: \.hideInGameMode)
            g.add("hideFromScreenRecording", String(localized: "Hide from screen recordings and screen sharing"), "record.circle", String(localized: "zoom meet teams meeting sharing recording screen share hide"),
                  toggle: \.hideFromScreenRecording)
        }
        group(.appearance, String(localized: "Hide when these apps are in front")) { g in
            g.add("hiddenApps", String(localized: "Hide when these apps are in front"), "app.badge", String(localized: "app apps hide presentation keynote exclude list front"),
                  value: { s.hiddenApps.isEmpty ? String(localized: "None") : String(localized: "\(s.hiddenApps.count) apps") })
        }

        // Live activities
        group(.activities, String(localized: "Show in the closed notch")) { g in
            g.add("mediaLiveActivity", String(localized: "Now playing"), "music.note", String(localized: "music song now playing live activity spotify"), toggle: \.mediaLiveActivity)
            g.add("showSongChangeBanner", String(localized: "Brief preview when the song changes"), "music.note.list", String(localized: "song track changed change banner notification"), toggle: \.showSongChangeBanner)
            g.add("eventActivity", String(localized: "Upcoming calendar event"), "calendar.badge.clock", String(localized: "meeting appointment reminder calendar event"), toggle: \.eventActivity)
            g.add("eventLeadMinutes", String(localized: "How early to show calendar events"), "clock", String(localized: "minutes before early advance reminder time"),
                  value: { minutes(s.eventLeadMinutes) }, parent: "eventActivity")
            g.add("batteryAlerts", String(localized: "Charging, low battery, and Low Power Mode"), "battery.75percent", String(localized: "battery charging charger low power mode"), toggle: \.batteryAlerts)
            g.add("bluetoothAlerts", String(localized: "Bluetooth devices (AirPods, keyboards…)"), "airpodspro", String(localized: "headphones earbuds airpods bluetooth connection connected mouse keyboard"), toggle: \.bluetoothAlerts)
            g.add("unlockActivity", String(localized: "Animation when you unlock"), "lock.open", String(localized: "lock unlock touch id password"), toggle: \.unlockActivity)
            g.add("showOnLockScreen", String(localized: "Show on the Lock Screen"), "lock", String(localized: "lock screen lockscreen"), toggle: \.showOnLockScreen)
            g.add("lockScreenMedia", String(localized: "Music player on the Lock Screen"), "play.rectangle", String(localized: "lock screen lockscreen music song player media controls"),
                  toggle: \.lockScreenMedia, parent: "showOnLockScreen")
            g.add("lockScreenWidgets", String(localized: "Weather, calendar, and battery on the Lock Screen"), "cloud.sun", String(localized: "lock screen lockscreen weather calendar battery widget widgets"),
                  toggle: \.lockScreenWidgets, parent: "showOnLockScreen")
            g.add("privacyIndicators", String(localized: "Camera and microphone indicators"), "mic", String(localized: "privacy camera microphone mic dot dots indicator green orange"), toggle: \.privacyIndicators)
        }
        group(.activities, String(localized: "Calls and screen sharing")) { g in
            g.add("meetingActivity", String(localized: "Calls (Zoom, Meet, Teams, Slack, FaceTime…)"), "video",
                  String(localized: "meeting meetings call calls video zoom meet google teams slack huddle facetime discord whatsapp telegram webex skype mute camera leave conference"),
                  toggle: \.meetingActivity)
            g.add("screenShareActivity", String(localized: "Screen sharing"), "rectangle.inset.filled.and.person.filled",
                  String(localized: "screen sharing share recording record presentation purple indicator stop"), toggle: \.screenShareActivity)
            g.add("meetingPausesMedia", String(localized: "Pause music when a call starts"), "pause.circle", String(localized: "music pause meeting call song resume"),
                  toggle: \.meetingPausesMedia, parent: "meetingActivity")
            g.add("meetingHidesNotifications", String(localized: "Hide notifications while sharing your screen"), "rectangle.inset.filled.and.person.filled",
                  String(localized: "screen sharing share presentation privacy notifications hide"), toggle: \.meetingHidesNotifications)
        }
        group(.activities, String(localized: "Multiple activities")) { g in
            g.add("duoMode", String(localized: "Duo: two activities at once"), "rectangle.split.2x1", String(localized: "two activities bubble at once simultaneous duo multiple"),
                  detail: String(localized: "The second activity appears in a small bubble on the right."), toggle: \.duoMode)
        }
        group(.activities, String(localized: "Notifications")) { g in
            g.add("mirrorNotifications", String(localized: "Show notifications in the notch"), "bell.badge", String(localized: "notification notifications message messages whatsapp alert banner"),
                  detail: String(localized: "Requires Full Disk Access. Notifications never leave your Mac."), toggle: \.mirrorNotifications)
            g.add("notificationsDuringFocus", String(localized: "Show even when a Focus is on"), "moon", String(localized: "focus do not disturb dnd notification notifications"),
                  toggle: \.notificationsDuringFocus, parent: "mirrorNotifications")
            g.add("autoCopyCodes", String(localized: "Copy verification codes automatically"), "number", String(localized: "code codes otp sms 2fa verification one-time passcode password"),
                  detail: String(localized: "The code is copied to the clipboard and cleared after 2 minutes."), toggle: \.autoCopyCodes, parent: "mirrorNotifications")
            g.add("notificationDuration", String(localized: "How long notifications stay on screen"), "timer", String(localized: "duration seconds notification time stay length"),
                  value: { String(localized: "\(Int(s.notificationDuration)) s") }, parent: "mirrorNotifications")
            g.add("mutedNotificationApps", String(localized: "Muted apps"), "bell.slash", String(localized: "mute muted silence notification block"), anchor: "notificationDuration",
                  detail: String(localized: "Right-click a notification in the tab to mute its app."), parent: "mirrorNotifications")
        }
        group(.activities, String(localized: "Downloads, screenshots, and disks")) { g in
            g.add("downloadActivity", String(localized: "Download progress"), "arrow.down.circle", String(localized: "download downloads file progress safari chrome"), toggle: \.downloadActivity)
            g.add("downloadsToShelf", String(localized: "Add finished downloads to the Shelf"), "tray.and.arrow.down", String(localized: "download downloads shelf"), toggle: \.downloadsToShelf)
            g.add("screenshotActivity", String(localized: "New screenshots"), "camera.viewfinder", String(localized: "screenshot screenshots screen shot capture ss"), toggle: \.screenshotActivity)
            g.add("screenshotsToShelf", String(localized: "Add screenshots to the Shelf"), "tray.and.arrow.down.fill", String(localized: "screenshot screenshots shelf"), toggle: \.screenshotsToShelf)
            g.add("diskActivity", String(localized: "“Eject” button when a disk is connected"), "externaldrive", String(localized: "usb flash drive disk eject external"), toggle: \.diskActivity)
        }
        group(.activities, String(localized: "Focus")) { g in
            g.add("focusActivity", String(localized: "Show when Focus changes"), "moon.fill", String(localized: "focus do not disturb dnd sleep work"), toggle: \.focusActivity)
        }
        group(.activities, String(localized: "Previews")) { g in
            g.add("activityPreview", String(localized: "Preview Live Activities"), "play.rectangle", String(localized: "try test preview demo show"))
        }

        // Media
        group(.media, String(localized: "Media")) { g in
            g.add("mediaEnabled", String(localized: "Show media player"), "play.circle", String(localized: "music player media spotify youtube"), toggle: \.mediaEnabled)
            g.add("showVisualizer", String(localized: "Audio visualizer"), "waveform", String(localized: "wave waveform equalizer visualizer bars"), toggle: \.showVisualizer)
            g.add("liveVisualizer", String(localized: "Visualizer reacts to the actual audio"), "waveform.path.ecg", String(localized: "real actual audio sound spectrum visualizer live"), toggle: \.liveVisualizer)
            g.add("tintFromArtwork", String(localized: "Use colors from album artwork"), "paintpalette", String(localized: "color colors colour artwork album cover tint"), toggle: \.tintFromArtwork)
            g.add("artworkLookup", String(localized: "Search the iTunes catalog for missing artwork"), "photo", String(localized: "cover album artwork itunes image picture"), toggle: \.artworkLookup)
            g.add("lyricsEnabled", String(localized: "Lyrics (lrclib.net)"), "quote.bubble", String(localized: "lyrics lyric song words karaoke"), toggle: \.lyricsEnabled)
            g.add("compactLyrics", String(localized: "Show lyrics below the closed notch"), "text.quote", String(localized: "lyrics lyric closed below under"), toggle: \.compactLyrics)
            g.add("swipeToSkip", String(localized: "Swipe sideways to change songs"), "forward", String(localized: "next previous song track skip swipe"), toggle: \.swipeToSkip)
            g.add("hideMediaWhenSourceFront", String(localized: "Hide the music activity when its app is in front"), "eye.slash", String(localized: "spotify music app front hide source"), toggle: \.hideMediaWhenSourceFront)
            g.add("showRemainingTime", String(localized: "Show remaining time"), "clock.arrow.circlepath", String(localized: "time remaining left total duration"), toggle: \.showRemainingTime)
            g.add("progressOutline", String(localized: "Show song progress along the edge of the closed notch"), "circle.dotted", String(localized: "progress edge outline border line bar"), toggle: \.progressOutline)
        }

        // Sound and brightness
        group(.hud, String(localized: "Indicator")) { g in
            g.add("hudEnabled", String(localized: "Replace the system indicator with the notch"), "speaker.wave.3", String(localized: "hud volume brightness indicator osd overlay key keys"),
                  detail: String(localized: "Requires Accessibility permission."), toggle: \.hudEnabled)
            g.add("hudVolume", String(localized: "Volume indicator"), "speaker.wave.2.fill", String(localized: "volume sound level"), toggle: \.hudVolume)
            g.add("hudBrightness", String(localized: "Display brightness indicator"), "sun.max", String(localized: "brightness display screen"), toggle: \.hudBrightness)
            g.add("hudShowPercent", String(localized: "Show percentage"), "percent", String(localized: "percent percentage number value"), toggle: \.hudShowPercent)
            g.add("hudLoudWarning", String(localized: "Orange warning at high volume"), "exclamationmark.triangle", String(localized: "loud high volume warning hearing ears"), toggle: \.hudLoudWarning)
        }
        group(.hud, String(localized: "External display")) { g in
            g.add("externalBrightness", String(localized: "External display brightness"), "sun.max.fill", String(localized: "monitor ddc brightness external display dimming dim"),
                  detail: String(localized: "The brightness keys adjust the display the pointer is on."), toggle: \.externalBrightness)
        }
        group(.hud, String(localized: "Status")) { g in
            g.add("hudStatus", String(localized: "Key capture status"), "keyboard", String(localized: "status accessibility working keys capture permission"))
        }

        // Tools
        group(.widgets, String(localized: "Home tab")) { g in
            g.add("calendarEnabled", String(localized: "Calendar"), "calendar", String(localized: "calendar events agenda schedule"), toggle: \.calendarEnabled)
            g.add("mirrorEnabled", String(localized: "Mirror (camera)"), "web.camera", String(localized: "camera mirror selfie webcam video"), toggle: \.mirrorEnabled)
        }
        group(.widgets, String(localized: "Shelf")) { g in
            g.add("shelfEnabled", String(localized: "Shelf"), "tray.full", String(localized: "file files drag drop airdrop shelf"), toggle: \.shelfEnabled)
            g.add("shelfCopiesFiles", String(localized: "Keep a copy of dropped files"), "doc.on.doc", String(localized: "copy copies file files shelf"), toggle: \.shelfCopiesFiles)
        }
        group(.widgets, String(localized: "Clipboard")) { g in
            g.add("clipboardEnabled", String(localized: "Clipboard history"), "doc.on.clipboard", String(localized: "copy paste clipboard history pasteboard"),
                  detail: String(localized: "Anything copied from a password manager isn’t saved."), toggle: \.clipboardEnabled)
            g.add("clipboardHotkey", String(localized: "Open clipboard history with ⌃⌘V"), "command", String(localized: "shortcut hotkey keyboard key"),
                  toggle: \.clipboardHotkey, parent: "clipboardEnabled")
            g.add("clipboardLimit", String(localized: "Number of items to keep"), "number.square", String(localized: "limit number items count how many"),
                  value: { "\(s.clipboardLimit)" }, parent: "clipboardEnabled")
            g.add("clipboardExcludedApps", String(localized: "Apps excluded from clipboard history"), "hand.raised", String(localized: "exclude excluded private app apps ignore"), anchor: "clipboardClear",
                  parent: "clipboardEnabled")
            g.add("clipboardClear", String(localized: "Clear clipboard history"), "trash", String(localized: "clear delete erase"), parent: "clipboardEnabled")
        }
        group(.widgets, String(localized: "Notes and Reminders")) { g in
            g.add("notesEnabled", String(localized: "Notes tab"), "note.text", String(localized: "reminder reminders todo to-do note notes quick note"), toggle: \.notesEnabled)
        }
        group(.widgets, String(localized: "AI usage limits")) { g in
            g.add("aiEnabled", String(localized: "AI tab"), "sparkles", String(localized: "ai claude codex gemini antigravity usage limit limits quota"),
                  detail: String(localized: "Sign-in details are sent only to the provider they belong to."), toggle: \.aiEnabled)
            g.add("aiProviders", String(localized: "AI accounts and API keys"), "key", String(localized: "api key keys account accounts provider"), parent: "aiEnabled")
            g.add("aiMeterInNotch", String(localized: "Usage limit ring in the closed notch"), "circle.circle", String(localized: "usage limit ring meter percent quota"), toggle: \.aiMeterInNotch, parent: "aiEnabled")
            g.add("aiAlerts", String(localized: "AI usage limit alerts"), "bell", String(localized: "alert alerts warning 80% 95% reset limit"), toggle: \.aiAlerts, parent: "aiEnabled")
        }
        group(.agents, String(localized: "Coding agents")) { g in
            g.add("agentApprovalsEnabled", String(localized: "Show agent approval requests in the notch"), "checkmark.shield", String(localized: "claude code codex opencode agent agents approval permission approve allow deny hook"),
                  detail: String(localized: "Allow and Deny appear in the notch."), toggle: \.agentApprovalsEnabled)
            g.add("agentActivity", String(localized: "Show in the notch while an agent is working"), "hourglass", String(localized: "claude code codex opencode working running status time agent"),
                  toggle: \.agentActivity, parent: "agentApprovalsEnabled")
            g.add("agentDoneAlert", String(localized: "Let me know when an agent finishes"), "checkmark.seal", String(localized: "done finished complete notification claude code codex opencode agent subagent background"),
                  toggle: \.agentDoneAlert, parent: "agentApprovalsEnabled")
        }
        group(.agents, String(localized: "MCP server")) { g in
            g.add("agentControlEnabled", String(localized: "Let AI tools control Benek"), "wand.and.stars",
                  String(localized: "mcp claude code codex opencode antigravity gemini cursor ai agent control automate settings tools connect server"),
                  toggle: \.agentControlEnabled)
            g.add("agentPersonalData", String(localized: "Let them read my calendar, clipboard history, and notifications"), "person.badge.key",
                  String(localized: "mcp personal data privacy calendar clipboard notifications read access"),
                  toggle: \.agentPersonalData, parent: "agentControlEnabled")
        }
        group(.widgets, String(localized: "Timer")) { g in
            g.add("timerEnabled", String(localized: "Timer tab"), "timer", String(localized: "pomodoro timer stopwatch countdown"), toggle: \.timerEnabled)
            g.add("pomodoroFocusMinutes", String(localized: "Pomodoro focus length"), "brain.head.profile", String(localized: "pomodoro focus work duration length"), value: { minutes(s.pomodoroFocusMinutes) })
            g.add("pomodoroBreakMinutes", String(localized: "Pomodoro short break"), "cup.and.saucer", String(localized: "pomodoro break short duration"), value: { minutes(s.pomodoroBreakMinutes) })
            g.add("pomodoroLongBreakMinutes", String(localized: "Pomodoro long break"), "sofa", String(localized: "pomodoro long break duration"), value: { minutes(s.pomodoroLongBreakMinutes) })
            g.add("pomodoroLongBreakEvery", String(localized: "Long break frequency"), "repeat", String(localized: "pomodoro how often every sessions"), value: { String(localized: "Every \(s.pomodoroLongBreakEvery) focus sessions") })
        }
        group(.widgets, String(localized: "Break reminders")) { g in
            g.add("eyeBreaks", String(localized: "Eye breaks (20-20-20)"), "eye", String(localized: "eye eyes break rest health reminder"), toggle: \.eyeBreaks)
            g.add("standBreaks", String(localized: "Stand-up reminder"), "figure.stand", String(localized: "stand walk break health move movement"), toggle: \.standBreaks)
            g.add("waterBreaks", String(localized: "Drink water reminder"), "drop", String(localized: "water drink hydrate break health"), toggle: \.waterBreaks)
        }
        group(.widgets, String(localized: "Desktops and keyboard")) { g in
            g.add("spaceIndicator", String(localized: "Show the desktop’s name when you switch desktops"), "rectangle.3.group", String(localized: "space spaces desktop name changed switch"), toggle: \.spaceIndicator)
            g.add("desktopNames", String(localized: "Desktop names"), "character.cursor.ibeam", String(localized: "desktop desktops name names space spaces"), parent: "spaceIndicator")
            g.add("showKeystrokes", String(localized: "Show the shortcuts you press in the notch"), "keyboard", String(localized: "key keys shortcut shortcuts presentation keystroke keystrokes recording video"),
                  detail: String(localized: "Only keys pressed with ⌘, ⌃ or ⌥. Plain typing is never shown."), toggle: \.showKeystrokes)
            g.add("keyboardCleanInfo", String(localized: "Keyboard cleaning"), "keyboard.badge.ellipsis", String(localized: "clean cleaning keyboard lock wipe"), anchor: "showKeystrokes",
                  detail: String(localized: "Start it from the quick actions panel. It locks the keys for 60 seconds."))
        }
        group(.pets, String(localized: "Pet")) { g in
            g.add("petEnabled", String(localized: "Pet on the desktop"), "pawprint", String(localized: "cat dog rabbit bunny penguin bird sparrow budgie parakeet pet mascot animal dock"), toggle: \.petEnabled)
            g.add("petPicker", String(localized: "Choose a pet"), "pawprint.circle", String(localized: "cat dog rabbit bunny penguin sparrow budgie parakeet spider bug insect change choose pick kind"), parent: "petEnabled")
            g.add("petSize", String(localized: "Pet size"), "arrow.up.left.and.arrow.down.right", String(localized: "size small big large scale"),
                  value: { String(format: "%.1f×", s.petSize) }, parent: "petEnabled")
            g.add("petClimbsWindows", String(localized: "Pet climbs windows and edges"), "macwindow", String(localized: "window windows climb jump edge wall corner hang ceiling menu bar"), toggle: \.petClimbsWindows, parent: "petEnabled")
            g.add("petSeesLines", String(localized: "Pet sees lines on the screen"), "eye", String(localized: "line lines border text box field input music bar website web site screen recording vision"), toggle: \.petSeesLines, parent: "petEnabled")
            g.add("petUsesAppLines", String(localized: "Pet lands on lines inside apps"), "rectangle.split.1x2", String(localized: "line lines border toolbar web page accessibility"), toggle: \.petUsesAppLines, parent: "petEnabled")
            g.add("petChasesCursor", String(localized: "Pet chases the pointer"), "cursorarrow.motionlines", String(localized: "mouse pointer cursor chase play game"), toggle: \.petChasesCursor, parent: "petEnabled")
            g.add("petAvoidsSpots", String(localized: "Pet stays away from spots you move it out of"), "hand.draw", String(localized: "drag move carry pick up drop throw avoid spot place remember learn forget"), toggle: \.petAvoidsSpots, parent: "petEnabled")
            g.add("petSleepsInNotch", String(localized: "Pet sleeps in the notch"), "bed.double", String(localized: "sleep nap home house hide meeting call screen sharing peek tired rest"), toggle: \.petSleepsInNotch, parent: "petEnabled")
            g.add("petEventsEnabled", String(localized: "Pet events"), "sparkles.rectangle.stack", String(localized: "event events raid enemy enemies fight battle attack defend scene game"), toggle: \.petEventsEnabled, parent: "petEnabled")
            g.add("petRaidsEnabled", String(localized: "Pet raids"), "shield.lefthalf.filled", String(localized: "raid enemy enemies fight battle attack defend slime skeleton bat boss"), toggle: \.petRaidsEnabled, parent: "petEventsEnabled")
            g.add("petBugHuntEnabled", String(localized: "Pet bug hunts"), "ladybug.fill", String(localized: "bug hunt insect chase pounce catch event"), toggle: \.petBugHuntEnabled, parent: "petEventsEnabled")
            g.add("petTreasureEnabled", String(localized: "Pet treasure chests"), "shippingbox.fill", String(localized: "treasure chest loot toy reward fetch event"), toggle: \.petTreasureEnabled, parent: "petEventsEnabled")
            g.add("petStarsEnabled", String(localized: "Pet star showers"), "sparkles", String(localized: "star shower stars falling catch calm event"), toggle: \.petStarsEnabled, parent: "petEventsEnabled")
            g.add("petDuelEnabled", String(localized: "Pet duels"), "figure.fencing", String(localized: "duel rival fight spar match opponent event"), toggle: \.petDuelEnabled, parent: "petEventsEnabled")
            g.add("petThiefEnabled", String(localized: "Pet thieves"), "eye.slash.fill", String(localized: "thief steal toy chase rescue robber event"), toggle: \.petThiefEnabled, parent: "petEventsEnabled")
            g.add("petButterflyEnabled", String(localized: "Pet butterflies"), "leaf.fill", String(localized: "butterfly calm quiet visit gentle event"), toggle: \.petButterflyEnabled, parent: "petEventsEnabled")
            g.add("petFirefliesEnabled", String(localized: "Pet fireflies"), "moon.stars.fill", String(localized: "firefly fireflies glow night calm quiet event"), toggle: \.petFirefliesEnabled, parent: "petEventsEnabled")
            g.add("petGames", String(localized: "Pet games"), "gamecontroller.fill", String(localized: "game games play fetch chase treat collect tag toy ball laser emoji customize"), parent: "petEnabled")
            g.add("petRules", String(localized: "Pet reactions"), "arrow.triangle.branch", String(localized: "reaction reactions rule rules when trigger agent timer download notification music automation"), parent: "petEnabled")
            g.add("petPacks", String(localized: "Add a pet (drag in drawings)"), "square.and.arrow.down.on.square", String(localized: "pack packs download new pet add girlypixels sprite sprites png gif zip drawing drawings import edit delete"), parent: "petEnabled")
            g.add("petAI", String(localized: "Create a pet with AI"), "sparkles", String(localized: "ai artificial intelligence chatgpt gemini generate create make draw design prompt sprite new pet"), parent: "petEnabled")
        }
        group(.widgets, String(localized: "System")) { g in
            g.add("systemStatsEnabled", String(localized: "System tab"), "gauge.with.dots.needle.50percent", String(localized: "cpu processor ram memory gpu network disk temperature"), toggle: \.systemStatsEnabled)
            g.add("systemStatsInNotch", String(localized: "CPU and network meter in the closed notch"), "cpu", String(localized: "cpu network internet speed meter"), toggle: \.systemStatsInNotch)
            g.add("systemAlerts", String(localized: "System alerts"), "exclamationmark.octagon", String(localized: "alert alerts warning memory disk full slow app"), toggle: \.systemAlerts)
        }
        group(.widgets, String(localized: "Weather")) { g in
            g.add("weatherEnabled", String(localized: "Weather"), "cloud.sun", String(localized: "weather temperature degrees rain forecast"), toggle: \.weatherEnabled)
            g.add("weatherCity", String(localized: "Weather city"), "building.2", String(localized: "city location place town"),
                  value: { s.weatherCity.isEmpty ? String(localized: "Automatic") : s.weatherCity })
        }

        // Permissions
        group(.permissions, String(localized: "Permissions")) { g in
            g.add("perm.accessibility", String(localized: "Accessibility permission"), "accessibility", String(localized: "permission access accessibility volume brightness"))
            g.add("perm.calendar", String(localized: "Calendar permission"), "calendar", String(localized: "permission access calendar"))
            g.add("perm.reminders", String(localized: "Reminders permission"), "checklist", String(localized: "permission access reminders reminder"))
            g.add("perm.location", String(localized: "Location permission"), "location", String(localized: "permission access location weather"))
            g.add("perm.fullDisk", String(localized: "Full Disk Access"), "externaldrive.badge.checkmark", String(localized: "permission access disk notifications focus full disk"))
            g.add("perm.camera", String(localized: "Camera permission"), "web.camera", String(localized: "permission access camera mirror"))
            g.add("perm.bluetooth", String(localized: "Bluetooth permission"), "dot.radiowaves.left.and.right", String(localized: "permission access bluetooth airpods"))
        }

        // About
        group(.about, String(localized: "What’s New")) { g in
            g.add("about.whatsNew", String(localized: "What’s New"), "sparkles", String(localized: "whats new changelog changes release notes version history updates"))
        }
        group(.about, String(localized: "Shortcuts")) { g in
            let shortcuts: [(String, String, String, String)] = [
                ("open", String(localized: "Open the notch"), String(localized: "Hover, click, or swipe down with two fingers"), "rectangle.expand.vertical"),
                ("close", String(localized: "Close the notch"), String(localized: "Move the pointer away, or swipe up"), "rectangle.compress.vertical"),
                ("skip", String(localized: "Next / previous song"), String(localized: "Swipe left or right with two fingers on the notch"), "forward.end"),
                ("cycle", String(localized: "Cycle through activities"), String(localized: "Middle-click, or click the bubble on the right"), "arrow.triangle.2.circlepath"),
                ("time", String(localized: "Remaining / total time"), String(localized: "Click the time in the player"), "clock"),
                ("forecast", String(localized: "Weather forecast"), String(localized: "Click the temperature on Home"), "cloud.sun.rain"),
                ("fineVolume", String(localized: "Fine volume control"), String(localized: "⌥⇧ + volume keys"), "speaker.plus"),
                ("menu", String(localized: "Notch menu"), String(localized: "Right-click the notch"), "contextualmenu.and.cursorarrow"),
                ("clipboard", String(localized: "Clipboard history shortcut"), "⌃⌘V", "command"),
            ]
            for (id, title, how, symbol) in shortcuts {
                g.add("shortcut.\(id)", title, symbol, String(localized: "shortcut shortcuts how to gesture keyboard key"), detail: how)
            }
        }
        return all
    }
}

// MARK: - Search

struct SettingsSearchResult: Identifiable {
    let entry: SettingsEntry
    let score: Int
    /// Character ranges to highlight in the title (in character order).
    let highlights: [Range<Int>]
    /// Only if found with typo tolerance.
    let isFuzzy: Bool
    var id: String { entry.id }
}

enum SettingsSearch {
    /// "Şarkı" → "sarki": case, Turkish letters and accents don't matter. The character count is preserved.
    static func foldCharacters(_ text: String) -> [Character] {
        text.map { character in
            switch character {
            case "ı", "I", "İ", "î", "Î": return "i"
            case "ş", "Ş": return "s"
            case "ğ", "Ğ": return "g"
            case "ç", "Ç": return "c"
            case "ö", "Ö": return "o"
            case "ü", "Ü", "û": return "u"
            case "â", "Â": return "a"
            default:
                // Japanese: hiragana is converted to katakana ("つうち" = "ツウチ"); full-width letters become normal width.
                if let scalar = character.unicodeScalars.first, character.unicodeScalars.count == 1,
                   (0x3041...0x3096).contains(scalar.value), let katakana = Unicode.Scalar(scalar.value + 0x60) {
                    return Character(katakana)
                }
                let folded = String(character).folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
                return folded.first ?? character
            }
        }
    }

    static func fold(_ text: String) -> String { String(foldCharacters(text)) }

    static func words(_ text: String) -> [String] {
        fold(text).split { !$0.isLetter && !$0.isNumber && $0 != "%" }.map(String.init)
    }

    /// Action and filler words that carry no meaning in search (simplified).
    private static let fillers: Set<String> = [
        "ac", "acmak", "kapat", "kapatmak", "goster", "gizle", "gizlemek", "degistir", "ayarla", "ayar", "ayari", "ayarlar",
        "nasil", "nerede", "nereden", "yap", "yapmak", "olsun", "istiyorum", "icin", "ile", "ve", "bir", "yok", "var", "mi", "mu",
    ]

    static func search(_ query: String, in entries: [SettingsEntry] = SettingsIndex.all) -> [SettingsSearchResult] {
        let tokens = words(query)
        guard !tokens.isEmpty else { return [] }
        let whole = fold(query.trimmingCharacters(in: .whitespaces))
        var results = collect(tokens, whole: whole, in: entries, required: tokens.count)
        // "müziği kapat", "bildirimleri nasıl gizlerim": try without action and filler words,
        // and failing that, those matching most of the words.
        let content = tokens.filter { !fillers.contains($0) }
        if results.isEmpty, !content.isEmpty, content.count < tokens.count {
            results = collect(content, whole: whole, in: entries, required: content.count).map {
                SettingsSearchResult(entry: $0.entry, score: $0.score, highlights: $0.highlights, isFuzzy: true)
            }
        }
        if results.isEmpty, content.count > 1 {
            results = collect(content, whole: whole, in: entries, required: (content.count + 1) / 2)
        }
        // If there are enough direct results, typo guesses are noise.
        if results.filter({ !$0.isFuzzy }).count >= 3 { results.removeAll(where: \.isFuzzy) }
        return results.sorted { $0.score != $1.score ? $0.score > $1.score : $0.entry.title < $1.entry.title }
    }

    private static func collect(_ tokens: [String], whole: String, in entries: [SettingsEntry], required: Int) -> [SettingsSearchResult] {
        var results: [SettingsSearchResult] = []
        for entry in entries {
            var total = 0
            var highlights: [Range<Int>] = []
            var fuzzy = required < tokens.count
            var matched = 0
            for (index, token) in tokens.enumerated() {
                // The last word may still be being typed: let it match as a prefix too.
                let isLast = index == tokens.count - 1
                guard let match = score(token, in: entry, prefixOK: isLast) else { continue }
                matched += 1
                total += match.score
                highlights += match.ranges
                fuzzy = fuzzy || match.fuzzy
            }
            guard matched >= required else { continue }
            let title = String(entry.foldedTitle)
            if title == whole { total += 60 } else if title.hasPrefix(whole) { total += 30 }
            // A short title is usually the thing being searched for.
            total += max(0, 12 - entry.title.count / 4)
            results.append(SettingsSearchResult(entry: entry, score: total, highlights: merge(highlights), isFuzzy: fuzzy))
        }
        return results
    }

    private struct Match {
        var score: Int
        var ranges: [Range<Int>] = []
        var fuzzy = false
    }

    private static func score(_ token: String, in entry: SettingsEntry, prefixOK: Bool) -> Match? {
        let title = entry.foldedTitle
        let tokenChars = Array(token)
        // 1) Start of a word in the title. Turkish consonant softening: "parlaklik" → "parlaklığı".
        for (variant, penalty) in [(tokenChars, 0)] + softened(tokenChars).map { ($0, 6) } {
            var wordStart = true
            for index in title.indices {
                let isBoundary = wordStart
                wordStart = !(title[index].isLetter || title[index].isNumber)
                guard isBoundary, title[index...].starts(with: variant) else { continue }
                let range = index..<(index + variant.count)
                return Match(score: (index == 0 ? 100 : 80) - penalty, ranges: [range])
            }
        }
        // 1b) Turkish suffixes: "boyutu", "bildirimleri" → the stem "boyut", "bildirim" in the title.
        if tokenChars.count >= 4, let word = entry.titleWords.first(where: { $0.count >= 3 && token.hasPrefix($0) }),
           let start = firstIndex(of: Array(word), in: title) {
            return Match(score: 70, ranges: [start..<(start + word.count)])
        }
        // In Japanese and Chinese words aren't separated by spaces and two characters make a whole word ("通知", "電池"):
        // search from a single character within the title, keywords and description.
        let ideographic = isIdeographic(token)
        let minimumInside = ideographic ? 1 : 3
        // 2) Inside the title (at least 3 letters).
        if tokenChars.count >= minimumInside, let start = firstIndex(of: tokenChars, in: title) {
            return Match(score: 50, ranges: [start..<(start + tokenChars.count)])
        }
        // 3) Synonyms, English equivalents.
        if entry.keywordWords.contains(where: { $0 == token }) { return Match(score: 60) }
        if entry.keywordWords.contains(where: { $0.hasPrefix(token) }) { return Match(score: prefixOK ? 45 : 35) }
        if tokenChars.count >= 4, entry.keywordWords.contains(where: { $0.count >= 3 && token.hasPrefix($0) }) { return Match(score: 40) }
        if ideographic, entry.keywordWords.contains(where: { $0.contains(token) }) { return Match(score: 40) }
        // 4) Section and page name.
        if entry.contextWords.contains(where: { $0.hasPrefix(token) }) { return Match(score: 28) }
        // 5) Description.
        if tokenChars.count >= minimumInside, entry.foldedDetail.contains(token) { return Match(score: 15) }
        // 6) Typo: "bildrim", "sakri". The first letter is assumed correct; otherwise irrelevant matches multiply.
        if tokenChars.count >= 5, !ideographic {
            let allowed = tokenChars.count >= 8 ? 2 : 1
            func close(_ word: String) -> Bool { word.first == token.first && typoDistance(token, word, prefix: prefixOK) <= allowed }
            if let word = entry.titleWords.first(where: close) {
                var match = Match(score: 40, fuzzy: true)
                if let start = firstIndex(of: Array(word), in: title) { match.ranges = [start..<(start + word.count)] }
                return match
            }
            if entry.keywordWords.contains(where: close) { return Match(score: 20, fuzzy: true) }
        }
        return nil
    }

    /// Whether it contains kana, kanji or Chinese characters.
    private static func isIdeographic(_ token: String) -> Bool {
        token.unicodeScalars.contains {
            (0x3040...0x30FF).contains($0.value) || (0x3400...0x4DBF).contains($0.value)
                || (0x4E00...0x9FFF).contains($0.value) || (0xF900...0xFAFF).contains($0.value)
        }
    }

    /// The softened form of a hard consonant at the end of a word (k→g, ç→c, p→b, t→d).
    private static func softened(_ token: [Character]) -> [[Character]] {
        guard token.count >= 4, let last = token.last else { return [] }
        let soft: [Character: Character] = ["k": "g", "c": "c", "p": "b", "t": "d"]
        guard let replacement = soft[last], replacement != last else { return [] }
        return [token.dropLast() + [replacement]]
    }

    private static func firstIndex(of needle: [Character], in haystack: [Character]) -> Int? {
        guard needle.count <= haystack.count else { return nil }
        for start in 0...(haystack.count - needle.count) where haystack[start..<(start + needle.count)].elementsEqual(needle) {
            return start
        }
        return nil
    }

    /// Damerau-Levenshtein (two swapped letters count as one error). `prefix`: compare with the start of the word.
    static func typoDistance(_ a: String, _ b: String, prefix: Bool = false) -> Int {
        let a = Array(a)
        var b = Array(b)
        if prefix, b.count > a.count + 1 { b = Array(b.prefix(a.count + 1)) }
        if abs(a.count - b.count) > 2 { return 99 }
        var previous2 = [Int](repeating: 0, count: b.count + 1)
        var previous = Array(0...b.count)
        for i in 1...max(a.count, 1) where !a.isEmpty {
            var current = [i] + [Int](repeating: 0, count: b.count)
            for j in 1...max(b.count, 1) where !b.isEmpty {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] {
                    current[j] = min(current[j], previous2[j - 2] + 1)
                }
            }
            previous2 = previous
            previous = current
        }
        var result = previous[b.count]
        // Don't count the last extra letter in the prefix comparison.
        if prefix, b.count == a.count + 1 { result = min(result, typoDistance(String(a), String(b.dropLast()))) }
        return result
    }

    private static func merge(_ ranges: [Range<Int>]) -> [Range<Int>] {
        var merged: [Range<Int>] = []
        for range in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let last = merged.last, range.lowerBound <= last.upperBound {
                merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
            } else {
                merged.append(range)
            }
        }
        return merged
    }

    /// With no results: the title words closest to the query ("Did you mean this?").
    static func suggestions(for query: String, limit: Int = 3) -> [String] {
        let token = fold(query.trimmingCharacters(in: .whitespaces))
        guard token.count >= 3 else { return [] }
        var best: [(word: String, display: String, distance: Int)] = []
        var seen = Set<String>()
        for entry in SettingsIndex.all {
            for (folded, display) in zip(entry.titleWords, displayWords(entry.title)) where folded.count >= 3 && !seen.contains(folded) {
                seen.insert(folded)
                let distance = typoDistance(token, folded, prefix: true)
                if distance <= max(1, token.count / 3), folded.first == token.first { best.append((folded, display, distance)) }
            }
        }
        return best.sorted { $0.distance != $1.distance ? $0.distance < $1.distance : $0.display.count < $1.display.count }
            .prefix(limit).map(\.display)
    }

    private static func displayWords(_ text: String) -> [String] {
        text.split { !$0.isLetter && !$0.isNumber && $0 != "%" }.map(String.init)
    }
}

// MARK: - Recently opened

enum SettingsRecents {
    private static let key = "settingsRecentSearches"

    static var ids: [String] { UserDefaults.standard.stringArray(forKey: key) ?? [] }

    static func record(_ id: String) {
        var list = ids.filter { $0 != id }
        list.insert(id, at: 0)
        UserDefaults.standard.set(Array(list.prefix(6)), forKey: key)
    }

    static func clear() { UserDefaults.standard.removeObject(forKey: key) }
}
