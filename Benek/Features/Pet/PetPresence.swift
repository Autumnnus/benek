import AppKit
import CoreAudio

/// When the pet and its events should leave the user alone: full-screen content, games, watching video.
extension DesktopPet {
    /// Displays completely covered by a window: whichever app it is and even without a desktop change
    /// (full-screen video in a browser or borderless full-screen games do not open a new desktop; the check that watched
    /// app changes missed them).
    static func coveredDisplays() -> Set<CGDirectDisplayID> {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
              let primaryHeight = NSScreen.screens.first?.frame.height else { return [] }
        // The CoreGraphics coordinate origin is top left.
        let screens = NSScreen.screens.map { screen in
            (id: screen.displayID, frame: CGRect(x: screen.frame.minX, y: primaryHeight - screen.frame.maxY, width: screen.frame.width, height: screen.frame.height))
        }
        return covered(windows: list, screens: screens, own: ProcessInfo.processInfo.processIdentifier)
    }

    /// The computation behind `coveredDisplays` (the window list and displays are passed in; separate so it can be tested).
    static func covered(windows: [[String: Any]], screens: [(id: CGDirectDisplayID, frame: CGRect)], own: pid_t) -> Set<CGDirectDisplayID> {
        var bounds: [CGRect] = []
        for info in windows {
            // Ordinary windows (0) and full-screen games / lock layers that lock the screen (very high).
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0 || layer >= 1000,
                  (info[kCGWindowOwnerPID as String] as? pid_t) != own,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.5,
                  let dictionary = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: dictionary), rect.width > 400 else { continue }
            bounds.append(rect)
        }
        var covered: Set<CGDirectDisplayID> = []
        for screen in screens {
            let frame = screen.frame
            if bounds.contains(where: { $0.minX <= frame.minX + 2 && $0.minY <= frame.minY + 2 && $0.maxX >= frame.maxX - 2 && $0.maxY >= frame.maxY - 2 }) {
                covered.insert(screen.id)
            }
        }
        return covered
    }

    /// `--pet-presence`: tests the full-screen computation with made-up windows; each line is "expected / found".
    static func coveredSelfTest() -> String {
        let screen = (id: CGDirectDisplayID(1), frame: CGRect(x: 0, y: 0, width: 3440, height: 1440))
        let second = (id: CGDirectDisplayID(2), frame: CGRect(x: 3440, y: 0, width: 1920, height: 1080))
        func window(_ rect: CGRect, layer: Int = 0, pid: pid_t = 500, alpha: Double = 1) -> [String: Any] {
            [kCGWindowLayer as String: layer, kCGWindowOwnerPID as String: pid, kCGWindowAlpha as String: alpha,
             kCGWindowBounds as String: rect.dictionaryRepresentation as NSDictionary]
        }
        let cases: [(String, [[String: Any]], Set<CGDirectDisplayID>)] = [
            ("full-screen video (window covering the whole screen)", [window(screen.frame)], [1]),
            ("zoomed window (menu bar visible)", [window(CGRect(x: 0, y: 30, width: 3440, height: 1410))], []),
            ("ordinary window", [window(CGRect(x: 200, y: 100, width: 1400, height: 900))], []),
            ("full screen on the second display", [window(second.frame)], [2]),
            ("borderless full-screen game (high layer)", [window(screen.frame, layer: 1000)], [1]),
            ("menu bar / Dock layer (does not count)", [window(screen.frame, layer: 25)], []),
            ("invisible overlay window (does not count)", [window(screen.frame, alpha: 0)], []),
            ("our own stage window (does not count)", [window(screen.frame, pid: 77)], []),
        ]
        var text = ""
        for (name, windows, expected) in cases {
            let found = covered(windows: windows, screens: [screen, second], own: 77)
            text += "  \(found == expected ? "✓" : "✗") \(name): beklenen \(expected.sorted()), bulunan \(found.sorted())\n"
        }
        return text
    }

    /// macOS Game Mode's criterion: the app is in the "Games" category.
    static func isGame(_ app: NSRunningApplication?) -> Bool {
        guard let app else { return false }
        // Game stores and the games they launch often do not declare a category: recognized by path and identifier.
        let bundle = app.bundleIdentifier ?? ""
        let path = (app.bundleURL ?? app.executableURL)?.path ?? ""
        let launchers = ["com.valvesoftware.", "com.epicgames.", "com.gog.", "com.heroicgameslauncher.", "com.codeweavers.CrossOver",
                         "com.isaacmarovitz.Whisky", "net.battle.", "com.blizzard."]
        if launchers.contains(where: bundle.hasPrefix) { return true }
        if ["/steamapps/", "/Epic Games/", "/GOG Games/", "/Heroic/"].contains(where: path.contains) { return true }
        guard let url = app.bundleURL,
              let category = Bundle(url: url)?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String else { return false }
        return category == "public.app-category.games" || category.hasSuffix("-games")
    }

    static let videoApps: Set<String> = [
        "com.colliderli.iina", "org.videolan.vlc", "com.apple.QuickTimePlayerX", "com.apple.TV", "com.firecore.infuse", "io.mpv",
        "com.netflix.Netflix", "tv.plex.desktop", "tv.plex.plexamp", "com.amazon.aiv.AIVApp", "com.disney.disneyplus", "com.movist.MovistPro",
    ]

    /// The user is watching something or playing a game: the frontmost app is a game, or something is playing in a browser / video
    /// app. Counts even if that app is not frontmost (a video may be open at the side while another window was
    /// clicked). Music apps do not count. In this case no event is suggested and an ongoing event ends.
    var userIsWatching: Bool {
        if Self.isGame(NSWorkspace.shared.frontmostApplication) || FocusMonitor.shared.active?.isGaming == true { return true }
        guard MediaController.shared.isPlaying, let source = MediaController.shared.bundleIdentifier else { return false }
        return Self.videoApps.contains(source) || BrowserTabs.isBrowser(source)
    }

    /// Also checks full screen with its own eyes (every 2.5 seconds): so that the pet is pulled away when content goes
    /// full screen without an app or desktop change, and comes back when the content ends.
    func watchFullscreen(_ on: Bool) {
        fullscreenWatch?.invalidate()
        fullscreenWatch = nil
        seenFullscreen = []
        guard on else { return }
        fullscreenWatch = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { _ in
            MainActor.assumeIsolated {
                let pet = DesktopPet.shared
                let covered = Self.coveredDisplays()
                if covered != pet.seenFullscreen {
                    // A rare transition: written to the persistent log so it can be verified later.
                    Self.log.notice("full screen: \(covered.count) displays covered")
                    pet.seenFullscreen = covered
                    pet.updateFullscreenHiding()
                }
            }
        }
        fullscreenWatch?.tolerance = 0.5
    }

    // MARK: - Experiments

    /// Whether sound is currently coming out of the speaker (or headphones).
    static func audioIsPlaying() -> Bool {
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr else { return false }
        var running = UInt32(0)
        size = UInt32(MemoryLayout<UInt32>.size)
        address.mSelector = kAudioDevicePropertyDeviceIsRunningSomewhere
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &running) == noErr else { return false }
        return running != 0
    }

    /// Whether experiments that play something on screen (`--pet-sim`, `--pet-bench`, `--pet-lab`) would disturb the user right now:
    /// something is full screen, the frontmost app is a game, or audio is playing (video / music). Returns the reason.
    static func doNotDisturbReason() -> String? {
        if !coveredDisplays().isEmpty { return "a full-screen window is open" }
        if isGame(NSWorkspace.shared.frontmostApplication) { return "the frontmost app is a game" }
        if audioIsPlaying() { return "audio is playing (video or music)" }
        return nil
    }
}
