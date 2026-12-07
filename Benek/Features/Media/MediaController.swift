import AppKit
import SwiftUI
import Observation
import OSLog

/// System-wide "now playing" info and controls (Music, Spotify, browsers…).
@Observable
final class MediaController {
    static let shared = MediaController()

    private(set) var title = ""
    private(set) var artist = ""
    private(set) var album = ""
    private(set) var duration: Double = 0
    private(set) var isPlaying = false
    private(set) var bundleIdentifier: String?
    private(set) var artwork: NSImage?
    private(set) var accent: Color = .white
    private(set) var appIcon: NSImage?
    private(set) var hasMedia = false
    /// nil: the source does not report shuffle/repeat.
    private(set) var shuffleOn: Bool?
    private(set) var repeatMode: Int?

    // Observed: so the UI also updates when the source is seeked while paused.
    private var elapsedAnchor: Double = 0
    private var anchorDate = Date.now
    private var rate: Double = 1
    /// Last artwork the source sent, by its identifier. The bridge sends the image only once when the identifier changes,
    /// so even if the artwork is cleared for a moment it can be restored from here.
    @ObservationIgnored private var artworkCache: [String: NSImage] = [:]
    @ObservationIgnored private var artworkCacheOrder: [String] = []
    /// Artwork that could not be opened: so it is not requested again and again.
    @ObservationIgnored private var undecodableArtworkIds: Set<String> = []
    /// Artwork identifier that was requested in full but has not arrived yet.
    @ObservationIgnored private var requestedArtworkId: String?
    /// So artwork is not cleared right away when a browser briefly empties the info.
    @ObservationIgnored private var artworkClearTask: Task<Void, Never>?
    /// The track the currently displayed artwork belongs to.
    @ObservationIgnored private var artworkTrackKey: String?
    @ObservationIgnored private var pendingArtworkKey: String?
    @ObservationIgnored private var pendingArtworkTask: Task<Void, Never>?
    @ObservationIgnored private let logger = Logger(subsystem: AppIdentity.subsystem, category: "media")
    @ObservationIgnored private var bridge: NowPlayingBridgeProcess?
    @ObservationIgnored private var pauseGraceTask: Task<Void, Never>?
    /// Position expected after a seek until the source confirms the new position.
    /// Mismatched positions arriving in the meantime are not discarded but kept; if no confirmation comes, the latest real info is applied.
    @ObservationIgnored private var pendingSeek: (target: Double, date: Date)?
    @ObservationIgnored private var deferredPosition: (elapsed: Double, date: Date)?
    @ObservationIgnored private var seekSettleTask: Task<Void, Never>?
    /// Did the source send a position in its last report? (When paused, Kaset sends only title/artist.)
    @ObservationIgnored private var sourceReportsPosition = true
    @ObservationIgnored private var positionSyncTask: Task<Void, Never>?

    var trackKey: String { "\(title)|\(artist)|\(album)" }

    func start() {
        guard bridge == nil else { return }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateLiveActivity() }
        }
        let bridge = NowPlayingBridgeProcess()
        bridge.onUpdate = { [weak self] update in self?.apply(update) }
        bridge.start()
        self.bridge = bridge
        startPositionSync()
    }

    func elapsed(at date: Date = .now) -> Double {
        guard isPlaying else { return min(elapsedAnchor, duration > 0 ? duration : .infinity) }
        let value = elapsedAnchor + date.timeIntervalSince(anchorDate) * rate
        return duration > 0 ? min(max(value, 0), duration) : max(value, 0)
    }

    // MARK: - Commands

    func togglePlayPause() {
        // Optimistic update: so the UI reacts instantly.
        elapsedAnchor = elapsed()
        anchorDate = .now
        isPlaying.toggle()
        updateLiveActivity()
        bridge?.send("cmd 2")
    }

    /// When a call starts/ends: only pauses or only resumes (not a toggle).
    func pause() {
        guard isPlaying else { return }
        elapsedAnchor = elapsed()
        anchorDate = .now
        isPlaying = false
        updateLiveActivity()
        bridge?.send("cmd 1")
    }

    func play() {
        guard !isPlaying, hasMedia else { return }
        anchorDate = .now
        isPlaying = true
        updateLiveActivity()
        bridge?.send("cmd 0")
    }

    func next() {
        bridge?.send("cmd 4")
    }

    func previous() {
        // After a few seconds, players restart the track on "previous"; not every source reports this.
        if elapsed() > 3 { beginSeek(to: 0) }
        bridge?.send("cmd 5")
    }

    func skip(seconds: Int) {
        bridge?.send(seconds < 0 ? "cmd 12" : "cmd 13")
        let target = min(max(elapsed() + Double(seconds), 0), duration > 0 ? duration : .infinity)
        beginSeek(to: target)
    }

    /// Live stream: duration unknown.
    var isLive: Bool { hasMedia && duration <= 0 }

    /// For long content like podcasts/audiobooks, the ±15 s buttons are more useful.
    var prefersSkipButtons: Bool {
        bundleIdentifier == "com.apple.podcasts" || bundleIdentifier == "com.apple.iBooksX"
            || (shuffleOn == nil && repeatMode == nil && duration > 20 * 60)
    }

    func toggleShuffle() {
        if let shuffleOn { self.shuffleOn = !shuffleOn }
        bridge?.send("cmd 6")
    }

    func toggleRepeat() {
        if let repeatMode { self.repeatMode = repeatMode == 1 ? 3 : (repeatMode == 3 ? 2 : 1) }
        bridge?.send("cmd 7")
    }

    func seek(to seconds: Double) {
        beginSeek(to: seconds)
        bridge?.send("seek \(seconds)")
    }

    /// Optimistic position: the UI stays at the target until the source confirms (or time runs out).
    private func beginSeek(to target: Double) {
        elapsedAnchor = target
        anchorDate = .now
        pendingSeek = (target, .now)
        deferredPosition = nil
        seekSettleTask?.cancel()
        seekSettleTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled, let self else { return }
            self.pendingSeek = nil
            // If confirmation never came, return to the last position the source reported (the same info will not be sent again).
            if let deferred = self.deferredPosition {
                self.elapsedAnchor = deferred.elapsed
                self.anchorDate = deferred.date
                self.deferredPosition = nil
            }
        }
    }

    /// Apply the position from the source; if a seek confirmation is awaited and it does not match, save it for later.
    private func acceptReportedPosition(_ elapsed: Double, at date: Date) {
        if confirmsPendingSeek(elapsed: elapsed, at: date, playing: isPlaying) {
            if pendingSeek != nil {
                pendingSeek = nil
                deferredPosition = nil
                seekSettleTask?.cancel()
            }
            elapsedAnchor = elapsed
            anchorDate = date
        } else {
            deferredPosition = (elapsed, date)
        }
    }

    // MARK: - Position sync (Kaset)

    private nonisolated static let kasetBundle = "com.sertacozercan.Kaset"

    /// When Kaset is paused and resumed it publishes position-less info to the system and stays that way until the track ends;
    /// during this time changes such as restarting or seeking inside Kaset are not visible. Ask Kaset itself for the position.
    private func startPositionSync() {
        positionSyncTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, self.hasMedia, !self.sourceReportsPosition,
                      self.bundleIdentifier == Self.kasetBundle else { continue }
                guard let info = await Self.fetchKasetPlayerInfo() else { continue }
                guard self.hasMedia, !self.sourceReportsPosition, self.bundleIdentifier == Self.kasetBundle,
                      info.title == self.title else { continue }
                if self.duration <= 0, info.duration > 0 { self.duration = info.duration }
                self.acceptReportedPosition(info.position, at: .now)
            }
        }
    }

    private struct KasetPlayerInfo: Sendable {
        let title: String
        let position: Double
        let duration: Double
    }

    private nonisolated static let appleScriptQueue = DispatchQueue(label: "\(AppIdentity.bundleID).kaset-sync")

    private nonisolated static func fetchKasetPlayerInfo() async -> KasetPlayerInfo? {
        await withCheckedContinuation { continuation in
            appleScriptQueue.async {
                let script = NSAppleScript(source: "tell application id \"\(kasetBundle)\" to get player info")
                var error: NSDictionary?
                let json = script?.executeAndReturnError(&error).stringValue
                guard let data = json?.data(using: .utf8),
                      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let position = object["position"] as? Double else {
                    continuation.resume(returning: nil)
                    return
                }
                let track = object["currentTrack"] as? [String: Any]
                continuation.resume(returning: KasetPlayerInfo(title: track?["name"] as? String ?? "",
                                                               position: position,
                                                               duration: object["duration"] as? Double ?? 0))
            }
        }
    }

    /// Does the position reported by the source match the seek target?
    private func confirmsPendingSeek(elapsed: Double, at date: Date, playing: Bool) -> Bool {
        guard let pendingSeek else { return true }
        let now = Date.now
        let reported = elapsed + (playing ? now.timeIntervalSince(date) * rate : 0)
        let expected = pendingSeek.target + (playing ? now.timeIntervalSince(pendingSeek.date) * rate : 0)
        return abs(reported - expected) < 2
    }

    /// Brings the source to the front; if it is in a browser, tries to find the playing tab.
    func openSourceApp() {
        guard let bundleIdentifier,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else { return }
        let open = { NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) }
        guard BrowserTabs.isBrowser(bundleIdentifier) else { open(); return }
        BrowserTabs.focus(bundle: bundleIdentifier, title: title, artist: artist) { open() }
    }

    // MARK: - Preview

    func loadPreviewSample() {
        // Made-up track: so no real work or artist name appears in promotional images.
        title = "Halcyon Road"
        artist = "Mira Solen"
        album = "Slow Tides"
        duration = 200
        elapsedAnchor = 74
        anchorDate = .now
        isPlaying = true
        hasMedia = true
        bundleIdentifier = "com.apple.Music"
        appIcon = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Music")
            .map { NSWorkspace.shared.icon(forFile: $0.path) }
        let image = NSImage(size: NSSize(width: 300, height: 300), flipped: false) { rect in
            let gradient = NSGradient(colors: [NSColor(red: 0.95, green: 0.2, blue: 0.25, alpha: 1),
                                               NSColor(red: 0.35, green: 0.05, blue: 0.2, alpha: 1)])
            gradient?.draw(in: rect, angle: -60)
            NSColor.white.withAlphaComponent(0.85).setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 95, dy: 95)).fill()
            return true
        }
        artwork = image
        accent = ArtworkColor.accent(from: image).map { Color(nsColor: $0) } ?? .white
    }

    func clearPreviewSample() {
        title = ""; artist = ""; album = ""
        hasMedia = false
        isPlaying = false
        artwork = nil
        appIcon = nil
    }

    // MARK: - Updates

    private func apply(_ update: NowPlayingUpdate) {
        let oldKey = trackKey
        let wasPlaying = isPlaying
        // If no position info arrives, the counter keeps counting on its own; pin the position from before the state change.
        let positionBefore = elapsed()

        let newTitle = update.title ?? ""
        let newArtist = Self.cleanArtist(update.artist)
        // Some apps (Kaset when paused) publish incomplete info with only title/artist for the same track.
        // In that case do not count the track as changed; keep the known album and duration.
        let isSparseRepeat = hasMedia && !newTitle.isEmpty && newTitle == title && newArtist == artist
            && update.duration == nil && update.elapsed == nil

        hasMedia = update.hasInfo && !newTitle.isEmpty
        title = newTitle
        artist = newArtist
        if !isSparseRepeat {
            album = update.album ?? ""
            duration = update.duration ?? 0
        }
        isPlaying = update.playing && hasMedia
        let trackChanged = trackKey != oldKey

        if trackChanged {
            pendingSeek = nil
            deferredPosition = nil
            seekSettleTask?.cancel()
        }
        if let elapsed = update.elapsed {
            acceptReportedPosition(elapsed, at: update.timestamp.map { Date(timeIntervalSince1970: $0) } ?? .now)
        } else if trackChanged {
            elapsedAnchor = 0
            anchorDate = .now
        } else if isPlaying != wasPlaying {
            elapsedAnchor = positionBefore
            anchorDate = .now
        }
        sourceReportsPosition = update.elapsed != nil
        rate = (update.rate ?? 1) > 0 ? (update.rate ?? 1) : 1
        shuffleOn = update.shuffle.flatMap { $0 == 0 ? nil : $0 != 1 }
        repeatMode = update.repeatMode.flatMap { $0 == 0 ? nil : $0 }

        if hasMedia {
            LyricsService.shared.load(title: title, artist: artist, album: album, duration: duration, key: trackKey)
        } else {
            LyricsService.shared.clear()
        }

        let source = update.parentBundle ?? update.bundle
        if source != bundleIdentifier {
            bundleIdentifier = source
            appIcon = source.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
                .map { NSWorkspace.shared.icon(forFile: $0.path) }
        }

        updateArtwork(with: update, trackChanged: trackChanged)

        logger.info("""
            update title=\(self.title, privacy: .public) playing=\(self.isPlaying) \
            elapsed=\(update.elapsed ?? -1) art=\(update.artworkId, privacy: .public) \
            data=\(update.artworkData?.count ?? 0) source=\(source ?? "-", privacy: .public)
            """)

        if trackChanged, hasMedia, isPlaying {
            LiveActivityCenter.shared.pulseMedia()
            if AppSettings.shared.showSongChangeBanner && wasPlaying {
                LiveActivityCenter.shared.show(.trackChange, for: 3.2)
            }
        }
        updateLiveActivity()
    }

    /// Artwork source: first the image the app sent, otherwise an iTunes search.
    /// Once artwork has arrived for a track, it is kept even if the source later sends an update without artwork
    /// (Zen/Firefox send the artwork and immediately follow with an empty notification).
    private func updateArtwork(with update: NowPlayingUpdate, trackChanged: Bool) {
        let key = trackKey
        guard hasMedia else {
            pendingArtworkTask?.cancel()
            pendingArtworkKey = nil
            // Browsers briefly empty the info on song/tab transitions; do not clear the artwork right away.
            guard artwork != nil || artworkTrackKey != nil, artworkClearTask == nil else { return }
            artworkClearTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(3))
                guard !Task.isCancelled, let self, !self.hasMedia else { return }
                self.artworkClearTask = nil
                self.artworkTrackKey = nil
                if self.artwork != nil { self.setArtwork(nil) }
            }
            return
        }
        artworkClearTask?.cancel()
        artworkClearTask = nil

        let id = update.artworkId
        if !id.isEmpty, !undecodableArtworkIds.contains(id) {
            if let data = update.artworkData {
                if let image = NSImage(data: data) {
                    cacheArtwork(image, id: id)
                } else {
                    undecodableArtworkIds.insert(id)
                }
            }
            if let image = artworkCache[id] {
                // The source's own artwork always takes priority (it also replaces one found via iTunes).
                if requestedArtworkId == id { requestedArtworkId = nil }
                claimArtwork(for: key)
                TrackArtworkMemory.store(image, for: key)
                if artwork !== image { setArtwork(image) }
                return
            }
            if !undecodableArtworkIds.contains(id), requestedArtworkId != id {
                // The identifier is known but we do not have the image: request the full one from the bridge.
                requestedArtworkId = id
                bridge?.send("full")
                return
            }
        }
        // No usable artwork in this update.
        guard artworkTrackKey != key, pendingArtworkKey != key else { return }
        // If this track's artwork was seen before (also after the app is reopened), use it.
        if let remembered = TrackArtworkMemory.image(for: key) {
            claimArtwork(for: key)
            if artwork !== remembered { setArtwork(remembered) }
            return
        }
        pendingArtworkKey = key
        pendingArtworkTask?.cancel()
        let title = self.title, artist = self.artist
        pendingArtworkTask = Task { [weak self] in
            // Artwork usually arrives right after the title; wait briefly so it does not flicker.
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled, let self, self.trackKey == key, self.artworkTrackKey != key else { return }
            self.setArtwork(nil)
            guard AppSettings.shared.artworkLookup,
                  let image = await ArtworkLookup.artwork(title: title, artist: artist),
                  !Task.isCancelled, self.trackKey == key, self.artworkTrackKey != key else { return }
            self.claimArtwork(for: key)
            self.setArtwork(image)
        }
    }

    private func cacheArtwork(_ image: NSImage, id: String) {
        if artworkCache[id] == nil { artworkCacheOrder.append(id) }
        artworkCache[id] = image
        while artworkCacheOrder.count > 12 {
            artworkCache[artworkCacheOrder.removeFirst()] = nil
        }
    }

    private func claimArtwork(for key: String) {
        artworkTrackKey = key
        if pendingArtworkKey == key {
            pendingArtworkTask?.cancel()
            pendingArtworkKey = nil
        }
    }

    private func setArtwork(_ image: NSImage?) {
        withAnimation(.easeInOut(duration: 0.35)) {
            artwork = image
            if let image, let color = ArtworkColor.accent(from: image) {
                accent = Color(nsColor: color)
            } else if let appIcon, let color = ArtworkColor.accent(from: appIcon) {
                // If there is no artwork, take the color from the source app.
                accent = Color(nsColor: color)
            } else {
                accent = .white
            }
        }
    }

    private func updateLiveActivity() {
        let center = LiveActivityCenter.shared
        pauseGraceTask?.cancel()
        guard AppSettings.shared.mediaEnabled else {
            setMediaActive(false)
            return
        }
        if isPlaying { updateSpectrum() }
        if isPlaying, AppSettings.shared.hideMediaWhenSourceFront,
           let source = bundleIdentifier, NSWorkspace.shared.frontmostApplication?.bundleIdentifier == source {
            setMediaActive(false)
        } else if isPlaying {
            setMediaActive(true)
        } else if center.mediaActive {
            // So the activity does not flicker on short pauses.
            pauseGraceTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled, let self, !self.isPlaying else { return }
                self.setMediaActive(false)
                self.updateSpectrum()
            }
        }
    }

    /// Real audio analysis runs only while music is playing.
    func updateSpectrum() {
        let settings = AppSettings.shared
        if isPlaying && settings.liveVisualizer && settings.showVisualizer && settings.mediaEnabled {
            AudioSpectrumService.shared.start()
        } else if !isPlaying {
            AudioSpectrumService.shared.stop()
        } else {
            AudioSpectrumService.shared.stop()
        }
    }

    private func setMediaActive(_ active: Bool) {
        guard LiveActivityCenter.shared.mediaActive != active else { return }
        withAnimation(.notchActivity) { LiveActivityCenter.shared.mediaActive = active }
    }

    private static func cleanArtist(_ artist: String?) -> String {
        guard let artist else { return "" }
        // Some browsers put an error message in the artist field.
        if artist.hasPrefix("[") && artist.contains("error") { return "" }
        return artist.trimmingCharacters(in: .whitespaces)
    }
}
