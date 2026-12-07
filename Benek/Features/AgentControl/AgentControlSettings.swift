import AppKit
import CoreGraphics

/// Settings that AI agents can read and change (via MCP).
/// Privacy and security settings are deliberately left out: hiding during screen recording, apps excluded from the clipboard,
/// agent approval cards (so an agent can't disable its own approval gate) and this feature's own switch.
struct AgentSetting {
    enum Kind {
        case bool
        case number(ClosedRange<Double>, options: [Double]?)
        case integer(ClosedRange<Int>, options: [Int]?)
        case choice([String])
        case text
        case list(allowed: [String]?)
    }

    let key: String
    let kind: Kind
    let get: () -> Any
    /// Writes the validated value; on invalid input, an error with an explanation.
    let set: (Any) throws -> Void

    struct ValueError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Explanation for the agent for settings that have no row in settings search (not shown in the UI).
    private static let descriptions: [String: String] = [
        "eyeBreakMinutes": "Minutes between eye break reminders (when eyeBreaks is on)",
        "standBreakMinutes": "Minutes between stand-up reminders (when standBreaks is on)",
        "waterBreakMinutes": "Minutes between drink-water reminders (when waterBreaks is on)",
        "aiMeterProvider": "Which AI account the usage ring in the closed notch shows",
        "disabledAIProviders": "AI accounts hidden from the AI tab",
        "tabOrder": "Order of the tabs at the top of the open notch (empty = default order)",
        "headerActions": "Quick action buttons pinned to the top bar of the open notch",
    ]

    /// The definition the agent sees: key, title, location, type, value, allowed values.
    var json: [String: Any] {
        var result: [String: Any] = ["key": key, "value": get()]
        if let entry = SettingsIndex.entry(key) {
            result["title"] = entry.title
            result["where"] = entry.breadcrumb
            if let detail = entry.detail { result["detail"] = detail }
            if let parent = entry.parent { result["onlyWhen"] = parent }
        } else if let title = Self.descriptions[key] {
            result["title"] = title
        }
        switch kind {
        case .bool: result["type"] = "boolean"
        case .number(let range, let options):
            result["type"] = "number"
            if let options { result["options"] = options } else { result["min"] = range.lowerBound; result["max"] = range.upperBound }
        case .integer(let range, let options):
            result["type"] = "integer"
            if let options { result["options"] = options } else { result["min"] = range.lowerBound; result["max"] = range.upperBound }
        case .choice(let options):
            result["type"] = "string"
            result["options"] = options
        case .text: result["type"] = "string"
        case .list(let allowed):
            result["type"] = "array of strings"
            if let allowed { result["options"] = allowed }
        }
        return result
    }
}

enum AgentControlSettings {
    static let all: [AgentSetting] = build()

    static func setting(_ key: String) -> AgentSetting? { all.first { $0.key == key } }

    private static func build() -> [AgentSetting] {
        let bools: [(String, ReferenceWritableKeyPath<AppSettings, Bool>)] = [
            ("openOnHover", \.openOnHover), ("hapticsEnabled", \.hapticsEnabled), ("soundEffects", \.soundEffects),
            ("hideIdleOnExternal", \.hideIdleOnExternal), ("hideInFullscreen", \.hideInFullscreen), ("hideInGameMode", \.hideInGameMode),
            ("showMenuBarIcon", \.showMenuBarIcon), ("swipeGestures", \.swipeGestures), ("shadowEnabled", \.shadowEnabled),
            ("mediaEnabled", \.mediaEnabled), ("mediaLiveActivity", \.mediaLiveActivity), ("showVisualizer", \.showVisualizer),
            ("liveVisualizer", \.liveVisualizer), ("tintFromArtwork", \.tintFromArtwork), ("showSongChangeBanner", \.showSongChangeBanner),
            ("artworkLookup", \.artworkLookup), ("lyricsEnabled", \.lyricsEnabled), ("compactLyrics", \.compactLyrics),
            ("swipeToSkip", \.swipeToSkip), ("hideMediaWhenSourceFront", \.hideMediaWhenSourceFront),
            ("showRemainingTime", \.showRemainingTime), ("progressOutline", \.progressOutline),
            ("batteryAlerts", \.batteryAlerts), ("bluetoothAlerts", \.bluetoothAlerts), ("hudEnabled", \.hudEnabled),
            ("hudVolume", \.hudVolume), ("hudBrightness", \.hudBrightness), ("hudShowPercent", \.hudShowPercent),
            ("hudLoudWarning", \.hudLoudWarning), ("calendarEnabled", \.calendarEnabled), ("shelfEnabled", \.shelfEnabled),
            ("mirrorEnabled", \.mirrorEnabled), ("timerEnabled", \.timerEnabled), ("shelfCopiesFiles", \.shelfCopiesFiles),
            ("weatherEnabled", \.weatherEnabled), ("eventActivity", \.eventActivity), ("duoMode", \.duoMode),
            ("unlockActivity", \.unlockActivity), ("showOnLockScreen", \.showOnLockScreen), ("lockScreenMedia", \.lockScreenMedia),
            ("lockScreenWidgets", \.lockScreenWidgets), ("mirrorNotifications", \.mirrorNotifications),
            ("notificationsDuringFocus", \.notificationsDuringFocus), ("focusActivity", \.focusActivity),
            ("privacyIndicators", \.privacyIndicators), ("meetingActivity", \.meetingActivity),
            ("meetingPausesMedia", \.meetingPausesMedia), ("meetingHidesNotifications", \.meetingHidesNotifications),
            ("screenShareActivity", \.screenShareActivity), ("clipboardEnabled", \.clipboardEnabled),
            ("clipboardHotkey", \.clipboardHotkey), ("notesEnabled", \.notesEnabled), ("systemStatsEnabled", \.systemStatsEnabled),
            ("systemStatsInNotch", \.systemStatsInNotch), ("systemAlerts", \.systemAlerts), ("aiEnabled", \.aiEnabled),
            ("aiMeterInNotch", \.aiMeterInNotch), ("aiAlerts", \.aiAlerts), ("externalBrightness", \.externalBrightness),
            ("diskActivity", \.diskActivity), ("eyeBreaks", \.eyeBreaks), ("standBreaks", \.standBreaks),
            ("waterBreaks", \.waterBreaks), ("autoCopyCodes", \.autoCopyCodes), ("spaceIndicator", \.spaceIndicator),
            ("showKeystrokes", \.showKeystrokes), ("petEnabled", \.petEnabled), ("petChasesCursor", \.petChasesCursor),
            ("petClimbsWindows", \.petClimbsWindows), ("petAvoidsSpots", \.petAvoidsSpots), ("petUsesAppLines", \.petUsesAppLines),
            ("petSeesLines", \.petSeesLines), ("petSleepsInNotch", \.petSleepsInNotch), ("petEventsEnabled", \.petEventsEnabled), ("petRaidsEnabled", \.petRaidsEnabled), ("petBugHuntEnabled", \.petBugHuntEnabled), ("petTreasureEnabled", \.petTreasureEnabled), ("petStarsEnabled", \.petStarsEnabled), ("petDuelEnabled", \.petDuelEnabled), ("petThiefEnabled", \.petThiefEnabled), ("petButterflyEnabled", \.petButterflyEnabled), ("petFirefliesEnabled", \.petFirefliesEnabled), ("agentActivity", \.agentActivity), ("agentDoneAlert", \.agentDoneAlert),
            ("downloadActivity", \.downloadActivity), ("downloadsToShelf", \.downloadsToShelf),
            ("screenshotActivity", \.screenshotActivity), ("screenshotsToShelf", \.screenshotsToShelf),
        ]
        var list = bools.map { bool($0.0, $0.1) }
        list += [
            choice("notchStyle", \.notchStyle),
            choice("displayTarget", \.displayTarget),
            choice("material", \.material),
            choice("outline", \.outline),
            choice("openWidth", \.openWidth),
            number("hoverDelay", \.hoverDelay, 0...0.8),
            number("glassDarkness", \.glassDarkness, 0...1),
            number("animationSpeed", \.animationSpeed, 0.75...1.3, options: [0.75, 1.0, 1.3]),
            number("closedWidthOffset", \.closedWidthOffset, -50...80),
            number("closedHeightOffset", \.closedHeightOffset, -6...10),
            number("notificationDuration", \.notificationDuration, 3...12, options: [3, 5, 8, 12]),
            number("petSize", \.petSize, 0.6...1.6),
            integer("clipboardLimit", \.clipboardLimit, 25...200, options: [25, 50, 100, 200]),
            integer("pomodoroFocusMinutes", \.pomodoroFocusMinutes, 5...90),
            integer("pomodoroBreakMinutes", \.pomodoroBreakMinutes, 1...30),
            integer("pomodoroLongBreakMinutes", \.pomodoroLongBreakMinutes, 5...60),
            integer("pomodoroLongBreakEvery", \.pomodoroLongBreakEvery, 2...8),
            integer("eyeBreakMinutes", \.eyeBreakMinutes, 10...60),
            integer("standBreakMinutes", \.standBreakMinutes, 15...120),
            integer("waterBreakMinutes", \.waterBreakMinutes, 30...180),
            integer("eventLeadMinutes", \.eventLeadMinutes, 5...30, options: [5, 10, 15, 30]),
            AgentSetting(key: "aiMeterProvider", kind: .choice(AIProvider.allCases.map(\.rawValue)),
                         get: { AppSettings.shared.aiMeterProvider },
                         set: { AppSettings.shared.aiMeterProvider = try validChoice($0, AIProvider.allCases.map(\.rawValue)) }),
            text("weatherCity", \.weatherCity),
            stringList("hiddenApps", \.hiddenApps, allowed: nil),
            stringList("mutedNotificationApps", \.mutedNotificationApps, allowed: nil),
            stringList("disabledAIProviders", \.disabledAIProviders, allowed: AIProvider.allCases.map(\.rawValue)),
            stringList("tabOrder", \.tabOrder, allowed: NotchTab.allCases.map(\.rawValue)),
            stringList("headerActions", \.headerActions, allowed: QuickAction.allCases.map(\.rawValue)),
        ]
        return list
    }

    // MARK: - Types

    private static func bool(_ key: String, _ path: ReferenceWritableKeyPath<AppSettings, Bool>) -> AgentSetting {
        AgentSetting(key: key, kind: .bool, get: { AppSettings.shared[keyPath: path] }, set: { value in
            if let flag = value as? Bool {
                AppSettings.shared[keyPath: path] = flag
            } else if let text = value as? String, ["true", "on", "yes"].contains(text.lowercased()) {
                AppSettings.shared[keyPath: path] = true
            } else if let text = value as? String, ["false", "off", "no"].contains(text.lowercased()) {
                AppSettings.shared[keyPath: path] = false
            } else {
                throw AgentSetting.ValueError(message: "\(key) needs true or false.")
            }
        })
    }

    private static func number(_ key: String, _ path: ReferenceWritableKeyPath<AppSettings, Double>, _ range: ClosedRange<Double>,
                               options: [Double]? = nil) -> AgentSetting {
        AgentSetting(key: key, kind: .number(range, options: options), get: { AppSettings.shared[keyPath: path] }, set: { value in
            guard let number = (value as? NSNumber)?.doubleValue ?? (value as? String).flatMap(Double.init), number.isFinite else {
                throw AgentSetting.ValueError(message: "\(key) needs a number.")
            }
            if let options {
                guard let match = options.first(where: { abs($0 - number) < 0.001 }) else {
                    throw AgentSetting.ValueError(message: "\(key) must be one of \(options).")
                }
                AppSettings.shared[keyPath: path] = match
            } else {
                guard range.contains(number) else {
                    throw AgentSetting.ValueError(message: "\(key) must be between \(range.lowerBound) and \(range.upperBound).")
                }
                AppSettings.shared[keyPath: path] = number
            }
        })
    }

    private static func integer(_ key: String, _ path: ReferenceWritableKeyPath<AppSettings, Int>, _ range: ClosedRange<Int>,
                                options: [Int]? = nil) -> AgentSetting {
        AgentSetting(key: key, kind: .integer(range, options: options), get: { AppSettings.shared[keyPath: path] }, set: { value in
            guard let number = (value as? NSNumber)?.doubleValue ?? (value as? String).flatMap(Double.init),
                  number.isFinite, number.rounded() == number else {
                throw AgentSetting.ValueError(message: "\(key) needs a whole number.")
            }
            let whole = Int(number)
            if let options, !options.contains(whole) {
                throw AgentSetting.ValueError(message: "\(key) must be one of \(options).")
            }
            guard range.contains(whole) else {
                throw AgentSetting.ValueError(message: "\(key) must be between \(range.lowerBound) and \(range.upperBound).")
            }
            AppSettings.shared[keyPath: path] = whole
        })
    }

    private static func choice<Value: RawRepresentable & CaseIterable>(_ key: String, _ path: ReferenceWritableKeyPath<AppSettings, Value>)
        -> AgentSetting where Value.RawValue == String {
        let options = Value.allCases.map(\.rawValue)
        return AgentSetting(key: key, kind: .choice(options), get: { AppSettings.shared[keyPath: path].rawValue }, set: { value in
            let raw = try validChoice(value, options)
            if let parsed = Value(rawValue: raw) { AppSettings.shared[keyPath: path] = parsed }
        })
    }

    private static func validChoice(_ value: Any, _ options: [String]) throws -> String {
        guard let text = value as? String, options.contains(text) else {
            throw AgentSetting.ValueError(message: "Use one of: \(options.joined(separator: ", ")).")
        }
        return text
    }

    private static func text(_ key: String, _ path: ReferenceWritableKeyPath<AppSettings, String>) -> AgentSetting {
        AgentSetting(key: key, kind: .text, get: { AppSettings.shared[keyPath: path] }, set: { value in
            guard let text = value as? String, text.count <= 200 else { throw AgentSetting.ValueError(message: "\(key) needs a short text.") }
            AppSettings.shared[keyPath: path] = text.trimmingCharacters(in: .whitespacesAndNewlines)
        })
    }

    private static func stringList(_ key: String, _ path: ReferenceWritableKeyPath<AppSettings, [String]>, allowed: [String]?) -> AgentSetting {
        AgentSetting(key: key, kind: .list(allowed: allowed), get: { AppSettings.shared[keyPath: path] }, set: { value in
            guard let items = value as? [Any], items.count <= 100 else { throw AgentSetting.ValueError(message: "\(key) needs a list of strings.") }
            let strings = items.compactMap { $0 as? String }
            guard strings.count == items.count else { throw AgentSetting.ValueError(message: "\(key) needs a list of strings.") }
            if let allowed, let wrong = strings.first(where: { !allowed.contains($0) }) {
                throw AgentSetting.ValueError(message: "“\(wrong)” isn’t allowed in \(key). Use: \(allowed.joined(separator: ", ")).")
            }
            var seen = Set<String>()
            AppSettings.shared[keyPath: path] = strings.filter { seen.insert($0).inserted }
        })
    }

    // MARK: - Side effects

    /// What the buttons in the Settings window do when changed (see the onChange handlers in SettingsView).
    /// Also here so they apply when the agent changes a setting while the window is closed; running them twice is harmless.
    static func applyEffects(of keys: Set<String>) {
        let settings = AppSettings.shared
        if keys.contains("petEnabled") { DesktopPet.shared.setEnabled(settings.petEnabled) }
        if keys.contains("petSize") { DesktopPet.shared.reload() }
        if keys.contains("petSeesLines"), settings.petSeesLines, !CGPreflightScreenCaptureAccess() { CGRequestScreenCaptureAccess() }
        if keys.contains("petUsesAppLines"), settings.petUsesAppLines, !AXIsProcessTrusted() { HUDController.shared.requestAccessibility() }
        if keys.contains("bluetoothAlerts"), settings.bluetoothAlerts { BluetoothMonitor.shared.start() }
        if keys.contains("liveVisualizer") { MediaController.shared.updateSpectrum() }
        if keys.contains("hudEnabled") {
            if settings.hudEnabled && !HUDController.shared.accessibilityGranted { HUDController.shared.requestAccessibility() }
            HUDController.shared.refreshInterception()
        }
        if keys.contains("clipboardEnabled") || keys.contains("clipboardHotkey") { ClipboardHistory.shared.updateHotKey() }
        if keys.contains("aiEnabled"), settings.aiEnabled { AIUsageService.shared.start() }
        if keys.contains("aiMeterInNotch") { AIUsageService.shared.reschedule() }
        if keys.contains("externalBrightness") {
            if settings.externalBrightness { ExternalBrightness.shared.start() } else { ExternalBrightness.shared.restore() }
        }
        if keys.contains("showKeystrokes") {
            if settings.showKeystrokes && !AXIsProcessTrusted() { HUDController.shared.requestAccessibility() }
            KeystrokeOverlay.shared.refresh()
        }
        if keys.contains("agentActivity") { AgentSessions.shared.refresh() }
        if keys.contains("systemStatsInNotch") || keys.contains("systemAlerts") { SystemStats.shared.reschedule() }
        if keys.contains("systemStatsEnabled") { AppUsageHistory.shared.reschedule() }
        if keys.contains("weatherEnabled"), settings.weatherEnabled { WeatherService.shared.start() }
        if keys.contains("weatherCity") { WeatherService.shared.refresh() }
        if !keys.isDisjoint(with: ["eyeBreakMinutes", "standBreakMinutes", "waterBreakMinutes"]) { BreakReminders.shared.resetAll() }
    }
}
