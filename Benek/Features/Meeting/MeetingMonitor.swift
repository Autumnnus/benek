import AppKit
import ApplicationServices
import CoreAudio
import Observation
import os
import ScreenCaptureKit
import SwiftUI

private let logger = Logger(subsystem: AppIdentity.subsystem, category: "meeting")

/// Detects calls (Zoom, Teams, Slack, FaceTime, Discord, WhatsApp, Telegram, Webex; in the browser Meet, Teams, Zoom…)
/// and screen sharing; for the duration, microphone/camera state and buttons in the notch.
///
/// - Apps: the app (or its helper process) is using the microphone.
/// - Zoom: additionally, the ⇧⌘A / ⇧⌘V / ⇧⌘S items in the menu bar report the state and can be pressed (Zoom's own buttons).
///   Titles change with the language, so the items are found by their shortcut.
/// - Browser: the title of the tab in front of a window belongs to a call site and the browser is using the microphone.
/// - For the others, the app's own buttons cannot be reached from outside, so the microphone is muted Mac-wide.
@Observable
final class MeetingMonitor {
    static let shared = MeetingMonitor()

    enum Platform: String {
        case zoom, meet, teams, slack, facetime, discord, whatsapp, telegram, webex, skype, jitsi, whereby

        var title: String {
            switch self {
            case .zoom: "Zoom"
            case .meet: "Meet"
            case .teams: "Teams"
            case .slack: "Slack"
            case .facetime: "FaceTime"
            case .discord: "Discord"
            case .whatsapp: "WhatsApp"
            case .telegram: "Telegram"
            case .webex: "Webex"
            case .skype: "Skype"
            case .jitsi: "Jitsi"
            case .whereby: "Whereby"
            }
        }
    }

    struct Meeting: Equatable {
        let platform: Platform
        let pid: pid_t
        let bundleID: String
        /// In a browser tab (Meet, Teams web…); if not, its own app.
        let inBrowser: Bool
        let startedAt: Date
    }

    private(set) var meeting: Meeting?
    /// Zoom's own audio/video state (from the menu title); nil if it cannot be read.
    private(set) var zoomMuted: Bool?
    private(set) var zoomVideoOn: Bool?
    /// A screen (or a window) is being shared / recorded; whether or not there is a call.
    private(set) var isSharing = false
    /// The app doing the sharing, if known.
    private(set) var sharingPID: pid_t?
    /// The call tab is in front of a window; we can close the tab to leave.
    private(set) var meetingTabVisible = false
    /// The Zoom menu has a video item (for the others the camera cannot be toggled from outside).
    private(set) var canToggleCamera = false
    /// The sharing browser's "Stop sharing" button is reachable (Chrome yes, Zen no).
    private(set) var canStopSharing = false
    /// In the preview, show the button row even when the pointer is not over it.
    var previewShowsControls = false

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastSeen = Date.distantPast
    @ObservationIgnored private var pollCount = 0
    /// A candidate that has not started yet: if it does not last a few seconds (e.g. an app that opens the microphone for a moment), it does not count as a call.
    @ObservationIgnored private var candidate: (key: String, since: Date)?
    /// We paused the music when the call started; it is resumed when it ends.
    @ObservationIgnored private var pausedMedia = false
    /// We muted the Mac microphone for the call; it is unmuted when the call ends (otherwise it would stay muted in later work).
    @ObservationIgnored private var mutedSystemMic = false
    @ObservationIgnored private var zoomMenu: ZoomMenu?
    @ObservationIgnored private var watcherStreak = 0
    /// The call that just ended: if the same call comes back shortly (e.g. while muted, switched to another tab
    /// and returned), the duration should not reset.
    @ObservationIgnored private var lastEnded: (key: String, startedAt: Date, endedAt: Date)?
    /// Apps using audio in this poll and the known bundle IDs (see `runningApps`).
    @ObservationIgnored private var audible = Set<pid_t>()
    @ObservationIgnored private var bundleIDs: [pid_t: String] = [:]
    @ObservationIgnored private var audioClients: [AudioObjectID: AudioClient] = [:]
    @ObservationIgnored private var launchObserver: NSObjectProtocol?

    static let zoomBundleID = "us.zoom.xos"
    /// Those that hold calls in their own app.
    static let callApps: [String: Platform] = [
        zoomBundleID: .zoom,
        "com.microsoft.teams2": .teams, "com.microsoft.teams": .teams,
        "com.tinyspeck.slackmacgap": .slack,
        "com.apple.FaceTime": .facetime,
        "com.hnc.Discord": .discord, "com.hnc.DiscordPTB": .discord, "com.hnc.DiscordCanary": .discord,
        "net.whatsapp.WhatsApp": .whatsapp, "desktop.WhatsApp": .whatsapp,
        "com.tdesktop.Telegram": .telegram, "ru.keepcoder.Telegram": .telegram,
        "Cisco-Systems.Spark": .webex, "com.cisco.webexmeetingsapp": .webex, "com.webex.meetingmanager": .webex,
        "com.skype.skype": .skype,
    ]
    static let browserBundleIDs: Set<String> = [
        "app.zen-browser.zen", "com.google.Chrome", "com.google.Chrome.canary", "com.apple.Safari",
        "company.thebrowser.Browser", "com.brave.Browser", "com.microsoft.edgemac", "org.mozilla.firefox",
        "com.vivaldi.Vivaldi", "com.operasoftware.Opera", "org.chromium.Chromium",
    ]
    /// Even if the microphone is released briefly (device change etc.), the call should not be considered over immediately.
    private static let grace: TimeInterval = 8
    /// Microphone use shorter than this does not count as a call.
    private static let startDelay: TimeInterval = 3
    /// If the same call returns within this time, its duration resumes where it left off.
    private static let resumeWindow: TimeInterval = 5 * 60

    // MARK: - State

    /// Whether the microphone is muted; nil if unknown.
    var micMuted: Bool? {
        guard let meeting else { return nil }
        return meeting.platform == .zoom && !meeting.inBrowser && zoomMenu != nil ? zoomMuted : MicrophoneMute.shared.isMuted
    }

    /// Whether the camera is on; nil if unknown. Any app other than Zoom that uses the camera.
    var cameraOn: Bool? {
        guard meeting != nil else { return nil }
        if canToggleCamera { return zoomVideoOn }
        return AppSettings.shared.privacyIndicators ? PrivacyMonitor.shared.cameraInUse : nil
    }

    /// Whether the microphone button is the call app's own button (otherwise the Mac microphone).
    var controlsAppMicrophone: Bool { meeting?.platform == .zoom && meeting?.inBrowser == false && zoomMenu != nil }

    var canLeave: Bool {
        guard let meeting else { return false }
        return meeting.inBrowser ? meetingTabVisible : meeting.platform == .zoom
    }

    // MARK: - Lifecycle

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        // A newly launched app may be the owner of audio processes whose owner was not found; let them be reclassified.
        launchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.audioClients = self.audioClients.filter { $0.value.owner != nil }
            }
        }
        poll()
    }

    private func poll() {
        pollCount &+= 1
        let settings = AppSettings.shared
        if settings.meetingActivity {
            let audio = trackedAudioUse()
            audible = audio.input.union(audio.output)
            bundleIDs = bundleIDs.filter { audible.contains($0.key) }
            let detected = detectZoom(audio: audio) ?? detectApps(audio: audio) ?? detectBrowser(audio: audio)
            handle(detected)
        } else if meeting != nil {
            end()
        }
        if settings.meetingActivity || settings.screenShareActivity || settings.meetingHidesNotifications {
            updateSharing()
        } else if isSharing {
            setSharing(false, pid: nil)
        }
        // If the user started the music themselves during the call, we should not touch it when it ends.
        if pausedMedia && MediaController.shared.isPlaying { pausedMedia = false }
    }

    private func handle(_ detected: Detection?) {
        guard let detected else {
            candidate = nil
            if meeting != nil, Date.now.timeIntervalSince(lastSeen) > Self.grace { end() }
            return
        }
        lastSeen = .now
        if let meeting, meeting.pid == detected.pid, meeting.platform == detected.platform { return }
        // Start if the ongoing call moved to another app or the new call has lasted a few seconds.
        let key = "\(detected.platform.rawValue)-\(detected.pid)"
        if candidate?.key != key { candidate = (key, .now) }
        guard let candidate, meeting != nil || Date.now.timeIntervalSince(candidate.since) >= Self.startDelay else { return }
        begin(detected)
    }

    private func begin(_ detected: Detection) {
        logger.notice("meeting started: \(detected.platform.rawValue, privacy: .public) browser: \(detected.inBrowser)")
        candidate = nil
        var startedAt = meeting?.startedAt ?? .now
        if meeting == nil, let lastEnded, lastEnded.key == "\(detected.platform.rawValue)-\(detected.pid)",
           Date.now.timeIntervalSince(lastEnded.endedAt) < Self.resumeWindow {
            startedAt = lastEnded.startedAt
        }
        withAnimation(.notchActivity) {
            meeting = Meeting(platform: detected.platform, pid: detected.pid, bundleID: detected.bundleID,
                              inBrowser: detected.inBrowser, startedAt: startedAt)
            LiveActivityCenter.shared.meetingActive = true
        }
        if AppSettings.shared.meetingPausesMedia { pauseMediaIfNeeded() }
    }

    private func end() {
        logger.notice("meeting ended")
        if let meeting {
            lastEnded = ("\(meeting.platform.rawValue)-\(meeting.pid)", meeting.startedAt, .now)
        }
        withAnimation(.notchActivity) {
            meeting = nil
            LiveActivityCenter.shared.meetingActive = false
        }
        zoomMuted = nil
        zoomVideoOn = nil
        meetingTabVisible = false
        zoomMenu = nil
        canToggleCamera = false
        if mutedSystemMic {
            mutedSystemMic = false
            if MicrophoneMute.shared.isMuted { MicrophoneMute.shared.toggle() }
        }
        if pausedMedia {
            pausedMedia = false
            // The audio device can be reconfigured while the call closes; wait a bit.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                if !MediaController.shared.isPlaying { MediaController.shared.play() }
            }
        }
    }

    private func pauseMediaIfNeeded() {
        let media = MediaController.shared
        guard media.isPlaying, !pausedMedia, let meeting else { return }
        // If the call's own audio appears as "now playing" media, do not pause it.
        if !meeting.inBrowser && media.bundleIdentifier == meeting.bundleID { return }
        if let platform = Self.webPlatform(forTitle: media.title), platform == meeting.platform { return }
        media.pause()
        pausedMedia = true
    }

    // MARK: - Detection

    private struct Detection {
        let platform: Platform
        let pid: pid_t
        let bundleID: String
        var inBrowser = false
    }

    private func isCurrent(_ pid: pid_t, browser: Bool) -> Bool {
        meeting?.pid == pid && meeting?.inBrowser == browser
    }

    // MARK: Zoom

    private struct ZoomMenu {
        let mute: AXUIElement
        let video: AXUIElement?
        let share: AXUIElement?
    }

    private func detectZoom(audio: AudioUse) -> Detection? {
        guard let zoom = NSRunningApplication.runningApplications(withBundleIdentifier: Self.zoomBundleID).first else {
            zoomMenu = nil
            if canToggleCamera { canToggleCamera = false }
            return nil
        }
        let pid = zoom.processIdentifier
        let usesMic = audio.input.contains(pid)
        // No need to scan the menu every time while Zoom is idle.
        if isCurrent(pid, browser: false) || usesMic || pollCount % 3 == 0 {
            zoomMenu = Self.findZoomMenu(pid: pid)
        }
        let hasVideo = zoomMenu?.video != nil
        if canToggleCamera != hasVideo { canToggleCamera = hasVideo }
        if let menu = zoomMenu {
            zoomMuted = Self.state(of: menu.mute, on: Self.unmuteWords, off: Self.muteWords)
            zoomVideoOn = menu.video.flatMap { Self.state(of: $0, on: Self.stopWords, off: Self.startWords) }
            return Detection(platform: .zoom, pid: pid, bundleID: Self.zoomBundleID)
        }
        // If the menu could not be read (e.g. no Accessibility permission), infer from the microphone like other apps.
        zoomMuted = nil
        zoomVideoOn = nil
        return nil
    }

    /// The menu containing the ⇧⌘A item (in Zoom "Meeting"); active only during a call.
    private static func findZoomMenu(pid: pid_t) -> ZoomMenu? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        guard let bar = app.ax(kAXMenuBarAttribute) else { return nil }
        let menuBar = bar as! AXUIElement
        for barItem in children(menuBar) {
            for menu in children(barItem) {
                var found: [String: AXUIElement] = [:]
                for item in children(menu) {
                    guard let char = item.ax(kAXMenuItemCmdCharAttribute) as? String,
                          let modifiers = item.ax(kAXMenuItemCmdModifiersAttribute) as? Int,
                          modifiers == 1 else { continue } // kAXMenuItemModifierShift: only ⇧ together with ⌘
                    let key = char.uppercased()
                    if ["A", "V", "S"].contains(key) { found[key] = item }
                }
                if let mute = found["A"], (mute.ax(kAXEnabledAttribute) as? Bool) ?? false {
                    return ZoomMenu(mute: mute, video: found["V"], share: found["S"])
                }
            }
        }
        return nil
    }

    private static func children(_ element: AXUIElement) -> [AXUIElement] {
        (element.ax(kAXChildrenAttribute) as? [AXUIElement]) ?? []
    }

    // A menu item states an action: "Unmute" = currently muted, "Stop Video" = video is on.
    // Longer/more specific patterns are tried first ("mute" also appears inside "unmute").
    // Japanese and Chinese words could not be verified without Zoom installed; generic verbs were chosen (解除 = remove, 停止 = stop).
    private static let unmuteWords = ["unmute", "sesi aç", "sesini aç", "mikrofonu aç", "aufheben", "réactiver", "activar audio",
                                      "activar sonido", "reativar", "ミュート解除", "ミュートを解除", "解除静音", "取消静音"]
    private static let muteWords = ["mute", "sessize al", "sesi kapat", "sesini kapat", "mikrofonu kapat", "stumm", "couper",
                                    "silenciar", "desativar", "ミュート", "静音"]
    private static let stopWords = ["stop", "durdur", "kapat", "sonlandır", "beenden", "arrêter", "detener", "parar", "停止", "关闭"]
    private static let startWords = ["start", "başlat", "aç", "starten", "démarrer", "iniciar", "開始", "开启", "开始", "启动"]

    /// Two lowercased forms: with Turkish rules "I" → "ı" ("Sharing Indicator" does not match),
    /// with general rules "I" → "i"; the patterns are searched in both.
    static func folded(_ text: String) -> [String] {
        [text.lowercased(), text.lowercased(with: Locale(identifier: "tr"))]
    }

    static func contains(_ text: String, any words: [String]) -> Bool {
        folded(text).contains { variant in words.contains(where: variant.contains) }
    }

    /// true if the title has the `on` pattern, false if it has the `off` pattern; nil if neither.
    private static func state(of item: AXUIElement, on: [String], off: [String]) -> Bool? {
        guard let title = item.ax(kAXTitleAttribute) as? String else { return nil }
        if contains(title, any: on) { return true }
        if contains(title, any: off) { return false }
        return nil
    }

    // MARK: Apps

    /// A call app is using the microphone. For apps that release the microphone when muted during an ongoing call,
    /// the call's audio (audio output) also counts as a sign of continuation.
    private func detectApps(audio: AudioUse) -> Detection? {
        var pids = audio.input
        if let meeting, !meeting.inBrowser, audio.output.contains(meeting.pid) { pids.insert(meeting.pid) }
        var detected: Detection?
        for (pid, bundle) in runningApps(pids) {
            guard let platform = Self.callApps[bundle] else { continue }
            detected = Detection(platform: platform, pid: pid, bundleID: bundle)
            if isCurrent(pid, browser: false) { break }
        }
        return detected
    }

    /// The apps of the given processes, in launch order. A call candidate can only be an app that uses audio (or the ongoing
    /// call's app), so not all running apps are scanned: `bundleIdentifier` is queried from LaunchServices for each
    /// app, and that was the most expensive step of the poll. The identities of those using audio are kept
    /// between polls (they were just seen running); the others are queried every time.
    private func runningApps(_ pids: Set<pid_t>) -> [(pid: pid_t, bundle: String)] {
        var found: [(pid: pid_t, bundle: String)] = []
        for pid in pids {
            if audible.contains(pid), let bundle = bundleIDs[pid] {
                found.append((pid, bundle))
            } else if let bundle = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier {
                if audible.contains(pid) { bundleIDs[pid] = bundle }
                found.append((pid, bundle))
            }
        }
        guard found.count > 1 else { return found }
        let order = NSWorkspace.shared.runningApplications.map(\.processIdentifier)
        return found.sorted { (order.firstIndex(of: $0.pid) ?? .max) < (order.firstIndex(of: $1.pid) ?? .max) }
    }

    // MARK: Browser

    private struct WebService {
        let platform: Platform
        /// The title is a definite call page (Meet's "Meet - code" tab); starts only with the call's audio too.
        let strong: Bool
        let matches: (String) -> Bool
    }

    private static let webServices: [WebService] = [
        WebService(platform: .meet, strong: true) { title in
            ["Meet - ", "Meet – ", "Meet — "].contains(where: title.hasPrefix) || title.contains("meet.google.com")
        },
        WebService(platform: .teams, strong: false) { $0.contains("Microsoft Teams") || $0.contains("teams.microsoft.com") || $0.contains("teams.live.com") },
        WebService(platform: .zoom, strong: false) { $0.contains("app.zoom.us") || $0.contains("Zoom Meeting") || $0.contains("Zoom Toplantı") || $0.contains("Réunion Zoom")
            || $0.contains("Reunión de Zoom") || $0.contains("Zoom ミーティング") || $0.contains("Zoom 会议") || $0.hasPrefix("Zoom Workplace") },
        WebService(platform: .webex, strong: false) { $0.contains("Webex") },
        WebService(platform: .jitsi, strong: false) { $0.contains("Jitsi Meet") || $0.contains("meet.jit.si") },
        WebService(platform: .whereby, strong: false) { $0.contains("Whereby") },
        WebService(platform: .discord, strong: false) { $0.hasSuffix("Discord") || $0.contains("| Discord") },
        WebService(platform: .slack, strong: false) { $0.contains("Slack") && ($0.contains("Huddle") || $0.contains("huddle")) },
        WebService(platform: .whatsapp, strong: false) { $0.hasPrefix("WhatsApp") || $0.contains("(WhatsApp)") },
        WebService(platform: .telegram, strong: false) { $0.hasPrefix("Telegram") },
    ]

    static func webPlatform(forTitle title: String?) -> Platform? {
        guard let title = title?.trimmingCharacters(in: .whitespaces), !title.isEmpty else { return nil }
        return webServices.first { $0.matches(title) }?.platform
    }

    private static func isStrong(_ platform: Platform) -> Bool {
        webServices.first { $0.platform == platform }?.strong ?? false
    }

    /// Zen/Firefox fully releases the microphone within a few seconds when muted in the tab (the camera too).
    /// So during an ongoing call, the call's audio (the browser's audio output) and the camera also count as a "continuing" sign.
    private func detectBrowser(audio: AudioUse) -> Detection? {
        var detected: Detection?
        var tabVisible = false
        let camera = PrivacyMonitor.shared.cameraInUse
        // When the camera is on, a browser that is not using audio is also a candidate; only then are all apps examined.
        let apps: [(pid: pid_t, bundle: String)]
        if camera {
            apps = NSWorkspace.shared.runningApplications.compactMap { app in
                app.bundleIdentifier.map { (app.processIdentifier, $0) }
            }
        } else {
            var pids = audible
            if let meeting, meeting.inBrowser { pids.insert(meeting.pid) }
            apps = runningApps(pids)
        }
        for (pid, bundle) in apps where Self.browserBundleIDs.contains(bundle) {
            let current = isCurrent(pid, browser: true)
            let usesMic = audio.input.contains(pid)
            let playing = audio.output.contains(pid)
            // Read window titles only when needed.
            guard usesMic || playing || camera || current else { continue }
            let tabs = Self.callWindows(pid: pid).map(\.platform)
            if current, let meeting {
                let visible = tabs.contains(meeting.platform)
                tabVisible = visible
                // The browser's audio counts only while the call tab is in front: when the tab closes or
                // goes to the background, the audio may come from another tab (music, video) or from the page of a call that ended.
                if usesMic || camera || (playing && visible) {
                    detected = Detection(platform: meeting.platform, pid: pid, bundleID: bundle, inBrowser: true)
                    break
                }
                continue
            }
            // To start, the call tab must be in front of a window.
            if let platform = tabs.first(where: { usesMic || camera || (playing && Self.isStrong($0)) }) {
                detected = Detection(platform: platform, pid: pid, bundleID: bundle, inBrowser: true)
            }
        }
        meetingTabVisible = tabVisible
        return detected
    }

    /// Windows whose front tab is a call site.
    private static func callWindows(pid: pid_t) -> [(window: AXUIElement, platform: Platform)] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        let windows = (app.ax(kAXWindowsAttribute) as? [AXUIElement]) ?? []
        return windows.compactMap { window in
            webPlatform(forTitle: window.ax(kAXTitleAttribute) as? String).map { (window, $0) }
        }
    }

    // MARK: Audio-using apps

    private struct AudioUse {
        var input = Set<pid_t>()
        var output = Set<pid_t>()
    }

    /// The app an audio process (CoreAudio client) belongs to, and whether it matters for detection.
    private struct AudioClient {
        /// The visible owner app; nil for system processes and apps that are still launching.
        var owner: pid_t?
        /// The owner is a call app or a browser.
        var tracked = false
        /// Those that cannot be classified definitively (no owner or bundle ID) are asked again at this time.
        var recheckAt: TimeInterval?
    }

    /// Call apps and browsers that take audio from the microphone / play audio (helper processes → app).
    /// Detection looks only at these. It used to query the state of all audio processes on every poll
    /// (two calls to the audio server for each, over a hundred processes); now each process is classified once and only
    /// the state of the relevant ones is queried.
    private func trackedAudioUse() -> AudioUse {
        let now = ProcessInfo.processInfo.systemUptime
        let processes = HAL.processObjects()
        let alive = Set(processes)
        audioClients = audioClients.filter { alive.contains($0.key) }
        var use = AudioUse()
        for process in processes {
            var client = audioClients[process]
            if client == nil || client?.recheckAt.map({ now >= $0 }) == true {
                client = Self.classify(process, now: now)
                audioClients[process] = client
            }
            guard let client, client.tracked, let owner = client.owner else { continue }
            if HAL.isRunningInput(process) { use.input.insert(owner) }
            if HAL.isRunningOutput(process) { use.output.insert(owner) }
        }
        return use
    }

    private static func classify(_ process: AudioObjectID, now: TimeInterval) -> AudioClient {
        // App launch is also caught via notification (see `start`); this fallback is for those that become visible later.
        guard let app = AppAudioMixer.owner(of: HAL.pid(of: process)) else { return AudioClient(recheckAt: now + 60) }
        guard let bundle = app.bundleIdentifier else {
            return AudioClient(owner: app.processIdentifier, recheckAt: now + 60)
        }
        return AudioClient(owner: app.processIdentifier,
                           tracked: callApps[bundle] != nil || browserBundleIDs.contains(bundle))
    }

    /// All apps using audio (for diagnostic output only; expensive).
    private static func audioUse() -> AudioUse {
        var use = AudioUse()
        for process in HAL.processObjects() {
            let input = HAL.isRunningInput(process), output = HAL.isRunningOutput(process)
            guard input || output, let app = AppAudioMixer.owner(of: HAL.pid(of: process)) else { continue }
            if input { use.input.insert(app.processIdentifier) }
            if output { use.output.insert(app.processIdentifier) }
        }
        return use
    }

    // MARK: - Screen sharing

    /// Windows opened during sharing: the Zen/Firefox indicator, Chrome's bottom bar, the Zoom toolbar.
    /// Chrome strings were taken from Chrome's own translation files (de, fr, es, ja, zh_CN).
    private static let shareWindowMarkers = [
        "sharing indicator", "paylaşım göstergesi", "is sharing your screen", "ekranınızı paylaşıyor",
        "is sharing a window", "bir pencereyi paylaşıyor", "is sharing this tab", "share toolbar", "share statusbar",
        "hat deinen bildschirm freigegeben", "hat ein fenster geteilt", "tab wird mit",
        "votre écran est partagé", "partage une fenêtre", "partage de l'onglet",
        "está compartiendo tu pantalla", "está compartiendo una ventana", "compartiendo esta pestaña",
        "画面を共有しています", "ウィンドウを共有しています", "このタブを",
        "正在共享您的屏幕", "正在分享窗口", "共享此标签页",
    ]

    private typealias WatcherPresent = @convention(c) () -> Bool
    /// SkyLight: is there a process capturing the screen (sharing/recording). The source of the purple indicator in the menu bar.
    private static let watcherPresent: WatcherPresent? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "SLSIsScreenWatcherPresent") else { return nil }
        return unsafeBitCast(symbol, to: WatcherPresent.self)
    }()

    static func screenWatcherPresent() -> Bool { watcherPresent?() ?? false }

    private func updateSharing() {
        var pid: pid_t?
        var sharing = false
        if let meeting, meeting.platform == .zoom, !meeting.inBrowser, let share = zoomMenu?.share,
           Self.state(of: share, on: Self.stopWords, off: Self.startWords) == true {
            sharing = true
            pid = meeting.pid
        }
        if !sharing, let indicator = Self.shareIndicatorOwner() {
            sharing = true
            pid = indicator
        }
        // Even if we don't know who is sharing, count it as sharing if the screen is captured continuously. It must be seen in two consecutive polls
        // so one-off screenshots (QR scanning, pet) do not count.
        watcherStreak = Self.screenWatcherPresent() ? watcherStreak + 1 : 0
        if !sharing, watcherStreak >= 2 {
            sharing = true
            pid = meeting?.pid
        }
        setSharing(sharing, pid: pid)
        let stoppable = sharing && pid.map { Self.stopSharingButton(pid: $0) != nil } == true
        if canStopSharing != stoppable { canStopSharing = stoppable }
    }

    private func setSharing(_ sharing: Bool, pid: pid_t?) {
        if sharingPID != pid { sharingPID = pid }
        if !sharing && canStopSharing { canStopSharing = false }
        guard sharing != isSharing else { return }
        logger.notice("screen sharing: \(sharing) pid: \(pid ?? 0)")
        withAnimation(.notchActivity) {
            isSharing = sharing
            LiveActivityCenter.shared.screenShareActive = sharing
        }
        // The notification on screen when sharing starts should disappear too.
        if sharing, AppSettings.shared.meetingHidesNotifications, LiveActivityCenter.shared.transient == .notification {
            LiveActivityCenter.shared.dismissTransient()
        }
    }

    /// The owner of a sharing-indicator window visible on screen.
    private static func shareIndicatorOwner() -> pid_t? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return nil }
        for info in list {
            guard let name = info[kCGWindowName as String] as? String, contains(name, any: shareWindowMarkers),
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t else { continue }
            return pid
        }
        return nil
    }

    /// Whether notification bubbles should be hidden right now (the screen is being shared).
    var hidesNotifications: Bool { isSharing && AppSettings.shared.meetingHidesNotifications }

    var sharingAppName: String? {
        guard let sharingPID else { return nil }
        if let meeting, meeting.pid == sharingPID { return meeting.platform.title }
        return NSRunningApplication(processIdentifier: sharingPID)?.localizedName
    }

    // MARK: - Actions

    func toggleMicrophone() {
        guard meeting != nil else { return }
        Haptics.tap()
        if controlsAppMicrophone, let mute = zoomMenu?.mute {
            AXUIElementPerformAction(mute, kAXPressAction as CFString)
            refreshSoon()
        } else {
            MicrophoneMute.shared.toggle()
            mutedSystemMic = MicrophoneMute.shared.isMuted
        }
    }

    func toggleCamera() {
        guard canToggleCamera, let video = zoomMenu?.video else { return }
        Haptics.tap()
        AXUIElementPerformAction(video, kAXPressAction as CFString)
        refreshSoon()
    }

    /// Bring the call window to the front.
    func show() {
        guard let meeting else { return }
        if meeting.inBrowser, let window = Self.callWindows(pid: meeting.pid).first(where: { $0.platform == meeting.platform })?.window {
            AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        } else if meeting.platform == .zoom, let window = Self.zoomMeetingWindow(pid: meeting.pid) {
            AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        }
        NSRunningApplication(processIdentifier: meeting.pid)?.activate()
    }

    /// Zoom: closes the meeting window; Zoom asks for "Leave meeting" confirmation.
    /// Browser: closes the call tab (first verifies that focus is really on that tab).
    func leave() {
        guard let meeting, canLeave else { return }
        Haptics.tap()
        show()
        if meeting.inBrowser {
            let pid = meeting.pid, platform = meeting.platform
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
                let app = AXUIElementCreateApplication(pid)
                guard let focused = app.ax(kAXFocusedWindowAttribute),
                      Self.webPlatform(forTitle: (focused as! AXUIElement).ax(kAXTitleAttribute) as? String) == platform else {
                    logger.notice("leave: focused window is not the call tab, not closing")
                    return
                }
                Self.pressCommandW()
            }
        } else if let window = Self.zoomMeetingWindow(pid: meeting.pid), let close = window.ax(kAXCloseButtonAttribute) {
            AXUIElementPerformAction(close as! AXUIElement, kAXPressAction as CFString)
        }
    }

    /// Bring the sharing app to the front.
    func showSharingApp() {
        guard let sharingPID else { return }
        NSRunningApplication(processIdentifier: sharingPID)?.activate()
    }

    /// Chrome's "Stop sharing" button, with Chrome's own translations.
    private static let stopSharingWords = ["paylaşmayı durdur", "paylaşımı durdur", "stop sharing", "freigabe beenden",
                                           "arrêter le partage", "dejar de compartir", "共有を停止", "停止分享", "停止共享"]

    func stopSharing() {
        guard let sharingPID else { return }
        Haptics.tap()
        if let button = Self.stopSharingButton(pid: sharingPID) {
            AXUIElementPerformAction(button, kAXPressAction as CFString)
            refreshSoon()
        } else {
            logger.notice("stop sharing: button not found")
            showSharingApp()
        }
    }

    /// The "Stop sharing" button in the browser's sharing bar. Only small windows are examined
    /// (to avoid scanning the page tree). The inside of the Zen/Firefox indicator is empty to accessibility, so it cannot be found there.
    private static func stopSharingButton(pid: pid_t) -> AXUIElement? {
        guard let bundle = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier, browserBundleIDs.contains(bundle) else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        for window in (app.ax(kAXWindowsAttribute) as? [AXUIElement]) ?? [] {
            guard let value = window.ax(kAXSizeAttribute) else { continue }
            var size = CGSize.zero
            AXValueGetValue(value as! AXValue, .cgSize, &size)
            guard size.height < 120 else { continue }
            if let button = findButton(in: window, depth: 0, where: { title in stopSharingWords.contains(where: title.contains) }) {
                return button
            }
        }
        return nil
    }

    private static func findButton(in element: AXUIElement, depth: Int, where match: (String) -> Bool) -> AXUIElement? {
        if (element.ax(kAXRoleAttribute) as? String) == kAXButtonRole {
            let label = [(element.ax(kAXTitleAttribute) as? String), (element.ax(kAXDescriptionAttribute) as? String)]
                .compactMap { $0 }.flatMap(folded)
            if label.contains(where: match) { return element }
        }
        guard depth < 8 else { return nil }
        for child in children(element) {
            if let found = findButton(in: child, depth: depth + 1, where: match) { return found }
        }
        return nil
    }

    /// Zoom's meeting window: the window whose title says meeting/webinar, otherwise the largest window.
    private static func zoomMeetingWindow(pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        let windows = (app.ax(kAXWindowsAttribute) as? [AXUIElement]) ?? []
        let keywords = ["meeting", "toplantı", "webinar", "besprechung", "réunion", "webinaire", "reunión", "seminario web",
                        "ミーティング", "ウェビナー", "会议", "网络研讨会"]
        if let titled = windows.first(where: { window in
            contains((window.ax(kAXTitleAttribute) as? String) ?? "", any: keywords)
        }) { return titled }
        return windows.max { area(of: $0) < area(of: $1) }
    }

    private static func area(of window: AXUIElement) -> CGFloat {
        guard let value = window.ax(kAXSizeAttribute) else { return 0 }
        var size = CGSize.zero
        AXValueGetValue(value as! AXValue, .cgSize, &size)
        return size.width * size.height
    }

    private static func pressCommandW() {
        let source = CGEventSource(stateID: .hidSystemState)
        let keyW: CGKeyCode = 13
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: keyW, keyDown: down)
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }
    }

    private func refreshSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.poll() }
    }

    // MARK: - Diagnostics

    /// `--screen-watch-test <file>`: starts a short screen-capture stream and writes whether
    /// SLSIsScreenWatcherPresent actually reports the sharing.
    static func screenWatchTest(to path: String) {
        var out = "before: \(screenWatcherPresent())\n"
        Task {
            do {
                let content = try await SCShareableContent.current
                guard let display = content.displays.first else { throw CocoaError(.featureUnsupported) }
                let config = SCStreamConfiguration()
                config.width = 320
                config.height = 200
                let stream = SCStream(filter: SCContentFilter(display: display, excludingWindows: []), configuration: config, delegate: nil)
                try stream.addStreamOutput(WatchTestOutput.shared, type: .screen, sampleHandlerQueue: .global())
                try await stream.startCapture()
                try await Task.sleep(for: .seconds(1.5))
                out += "during stream: \(screenWatcherPresent())\n"
                try await stream.stopCapture()
                try await Task.sleep(for: .seconds(1.5))
                out += "after stop: \(screenWatcherPresent())\n"
                let filter = SCContentFilter(display: display, excludingWindows: [])
                _ = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                out += "right after screenshot: \(screenWatcherPresent())\n"
            } catch {
                out += "error: \(error)\n"
            }
            try? out.write(toFile: path, atomically: true, encoding: .utf8)
            exit(0)
        }
        RunLoop.main.run(until: .now.addingTimeInterval(20))
    }

    /// `--dump-meeting <file>`: apps using audio, call/browser windows, Zoom menu, screen capture.
    /// Launched with `open -n … --args --dump-meeting` so that it runs with the app's own permissions.
    static func debugDump() -> String {
        var out = "AX trusted: \(AXIsProcessTrusted())\nscreen watcher: \(screenWatcherPresent())\n"
        out += "share indicator owner: \(shareIndicatorOwner().map(String.init) ?? "-")\n"
        let audio = audioUse()
        func names(_ pids: Set<pid_t>) -> [String] {
            pids.map { "\($0) \(NSRunningApplication(processIdentifier: $0)?.bundleIdentifier ?? "?")" }
        }
        out += "mic apps: \(names(audio.input))\noutput apps: \(names(audio.output))\n"
        let tracked = shared.trackedAudioUse()
        out += "tracked mic apps: \(names(tracked.input))\ntracked output apps: \(names(tracked.output))\n"
        out += "audio clients: \(shared.audioClients.count) tracked: \(shared.audioClients.values.filter(\.tracked).count)\n"
        let cgWindows = (CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]]) ?? []
        for app in NSWorkspace.shared.runningApplications {
            guard let bundle = app.bundleIdentifier, browserBundleIDs.contains(bundle) || callApps[bundle] != nil else { continue }
            let pid = app.processIdentifier
            out += "\n== \(bundle) pid \(pid) mic \(audio.input.contains(pid)) out \(audio.output.contains(pid))\n"
            let ax = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(ax, 0.5)
            for window in (ax.ax(kAXWindowsAttribute) as? [AXUIElement]) ?? [] {
                let title = window.ax(kAXTitleAttribute) as? String
                out += "  AX window: \(title ?? "-") → \(webPlatform(forTitle: title)?.rawValue ?? "-")\n"
                if let title, contains(title, any: shareWindowMarkers) {
                    var buttons: [String] = []
                    _ = findButton(in: window, depth: 0) { label in buttons.append(label); return false }
                    out += "    buttons: \(buttons)\n"
                    func tree(_ element: AXUIElement, _ depth: Int) {
                        let role = (element.ax(kAXRoleAttribute) as? String) ?? "?"
                        let label = [(element.ax(kAXTitleAttribute) as? String), (element.ax(kAXDescriptionAttribute) as? String)]
                            .compactMap { $0 }.joined(separator: " / ")
                        out += String(repeating: "  ", count: depth + 2) + "\(role) \(label)\n"
                        guard depth < 10 else { return }
                        for child in children(element) { tree(child, depth + 1) }
                    }
                    tree(window, 0)
                    out += "    stop button found: \(findButton(in: window, depth: 0, where: { stopSharingWords.contains(where: $0.contains) }) != nil)\n"
                }
            }
            for info in cgWindows where (info[kCGWindowOwnerPID as String] as? pid_t) == pid {
                let name = (info[kCGWindowName as String] as? String) ?? "-"
                let onscreen = (info[kCGWindowIsOnscreen as String] as? Bool) ?? false
                let bounds = (info[kCGWindowBounds as String] as? [String: Any]) ?? [:]
                out += "  CG window: \(name) onscreen=\(onscreen) \(bounds["Width"] ?? 0)x\(bounds["Height"] ?? 0)\n"
            }
            if bundle == zoomBundleID, let menu = findZoomMenu(pid: pid) {
                for (key, item) in [("A", menu.mute as AXUIElement?), ("V", menu.video), ("S", menu.share)] {
                    out += "  Zoom ⇧⌘\(key): \((item?.ax(kAXTitleAttribute) as? String) ?? "-")\n"
                }
            }
        }
        return out
    }

    // MARK: - Preview

    func loadPreview(platform: Platform = .zoom, inBrowser: Bool = false, muted: Bool = false, sharing: Bool = false,
                     controls: Bool = false) {
        meeting = Meeting(platform: platform, pid: 0, bundleID: "", inBrowser: inBrowser, startedAt: .now.addingTimeInterval(-754))
        let zoomApp = platform == .zoom && !inBrowser
        zoomMuted = zoomApp ? muted : nil
        zoomVideoOn = zoomApp ? true : nil
        isSharing = sharing
        meetingTabVisible = true
        canToggleCamera = zoomApp
        previewShowsControls = controls
        LiveActivityCenter.shared.meetingActive = true
        LiveActivityCenter.shared.screenShareActive = sharing
    }

    /// Screen sharing only, without a call.
    func loadSharingPreview(controls: Bool = false) {
        meeting = nil
        isSharing = true
        previewShowsControls = controls
        LiveActivityCenter.shared.meetingActive = false
        LiveActivityCenter.shared.screenShareActive = true
    }

    func clearPreview() {
        meeting = nil
        isSharing = false
        sharingPID = nil
        canToggleCamera = false
        previewShowsControls = false
        LiveActivityCenter.shared.meetingActive = false
        LiveActivityCenter.shared.screenShareActive = false
    }
}

nonisolated private final class WatchTestOutput: NSObject, SCStreamOutput, @unchecked Sendable {
    static let shared = WatchTestOutput()
    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {}
}
