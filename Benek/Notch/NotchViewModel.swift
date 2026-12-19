import AppKit
import SwiftUI
import Observation

enum NotchTab: String, CaseIterable, Identifiable {
    case home, notifications, clipboard, notes, shelf, calendar, timer, system, ai
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .home: "house.fill"
        case .notifications: "bell.fill"
        case .clipboard: "doc.on.clipboard.fill"
        case .notes: "note.text"
        case .shelf: "tray.full.fill"
        case .calendar: "calendar"
        case .timer: "timer"
        case .system: "gauge.with.dots.needle.50percent"
        case .ai: "sparkles"
        }
    }
    var title: String {
        switch self {
        case .home: String(localized: "Home")
        case .notifications: String(localized: "Notifications")
        case .clipboard: String(localized: "Clipboard")
        case .notes: String(localized: "Notes")
        case .shelf: String(localized: "Shelf")
        case .calendar: String(localized: "Calendar")
        case .timer: String(localized: "Timer")
        case .system: String(localized: "System")
        case .ai: String(localized: "AI")
        }
    }
}

/// State machine of the notch on a single screen: closed ⇄ open, hover, drag and drop.
@Observable
final class NotchViewModel {
    enum Status { case closed, open }

    private(set) var geometry: NotchGeometry
    private(set) var status: Status = .closed
    var tab: NotchTab = .home {
        didSet { if tab != oldValue { showsControls = false; showsPetCreator = false } }
    }
    /// A pinned open notch doesn't close when the pointer moves away or on an outside click.
    private(set) var isPinned = false
    /// Quick actions / modules panel opened with the grid button in the top bar.
    var showsControls = false
    /// Page for creating a pet with AI (prompt field or progress of the running job).
    var showsPetCreator = false
    private(set) var isHovering = false
    private(set) var isDraggingFiles = false
    var isDropTargeted = false
    private(set) var isHiddenForFullscreen = false
    /// On the lock screen: doesn't open, doesn't react to the pointer.
    var isScreenLocked = false
    /// Prevents closing while interactions such as dragging a slider are in progress.
    var interactionLocks = 0

    let settings = AppSettings.shared
    let activities = LiveActivityCenter.shared

    @ObservationIgnored private var openTask: Task<Void, Never>?
    @ObservationIgnored private var closeTask: Task<Void, Never>?
    @ObservationIgnored private var scrollAccumulator: CGFloat = 0
    @ObservationIgnored private var horizontalAccumulator: CGFloat = 0
    @ObservationIgnored private var swipeHandled = false
    @ObservationIgnored private var lastDragChangeCount = NSPasteboard(name: .drag).changeCount
    /// Whether the window should capture the mouse; the controller applies this to the panel.
    @ObservationIgnored var onWantsMouseChange: ((Bool) -> Void)?
    @ObservationIgnored private(set) var wantsMouse = false

    init(geometry: NotchGeometry) {
        self.geometry = geometry
    }

    func updateGeometry(_ geometry: NotchGeometry) {
        guard geometry != self.geometry else { return }
        self.geometry = geometry
    }

    var isOpen: Bool { status == .open }

    // MARK: - Dimensions

    /// Widths that extend to both sides according to the activity while closed.
    var compactWings: (left: CGFloat, right: CGFloat) {
        guard let activity = activities.current else { return (0, 0) }
        let h = geometry.closedBody.height
        switch activity {
        case .media:
            let wing = h + 8 + inlineLyricWingExtra
            return (wing, wing)
        case .trackChange: return (h + 70, h + 70)
        case .hud: return (h + 8, settings.hudShowPercent ? 96 : 78)
        case .charging(_, let isCharging):
            // Text grows with the language ("Batterie", "Secteur"): the left wing widens to fit the text.
            let label = isCharging ? String(localized: "Power") : String(localized: "Battery")
            let width = (label as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold)]).width
            return (min(110, max(64, ceil(width) + 32)), 72)
        case .lowBattery: return (h + 8, 64)
        case .bluetooth: return (h + 10, 74)
        case .timer, .timerFinished: return (h + 8, 66)
        case .shelf: return (h + 8, 40)
        case .event: return (h + 10, 70)
        case .unlocked: return (h + 6, h + 6)
        case .lowPower: return (h + 8, 82)
        case .locked: return (h + 6, h + 6)
        case .notification: return (h + 60, h + 60)
        case .focus(let name, _, _): return (h + 10, min(130, CGFloat(name.count) * 7 + 24))
        case .micMute(_, let unsupported): return (h + 8, unsupported ? 118 : 66)
        case .download: return (h + 8, 70)
        case .downloadDone: return (h + 8, 76)
        case .screenshot: return (h * 1.5 + 12, 112)
        case .systemStats: return (62, 92)
        case .systemAlert: return (h + 8, 112)
        case .aiUsage: return (h + 10, 62)
        case .aiAlert: return (h + 8, 100)
        case .agentApproval:
            let request = AgentApprovals.shared.current
            let base = request?.isQuestion == true ? h + 130 : h + 90
            // The title grows with the language ("Autoriser ?", "許可しますか?"): the wing widens to fit the text.
            let title = request?.isQuestion == true ? "" : String(localized: "Approve?")
            let width = (title as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11.5, weight: .semibold)]).width
            let wing = min(h + 150, max(base, h + 44 + ceil(width)))
            return (wing, wing)
        case .agentWorking: return (h + 8, 66)
        case .agentDone: return (h + 56, h + 56)
        case .keystroke: return (h + 8, 130)
        case .keyboardClean: return (h + 40, 80)
        case .space: return (h + 50, 100)
        case .breakReminder: return (h + 70, h + 70)
        case .stopwatch: return (h + 8, 76)
        case .pomodoroPhase: return (h + 8, 66)
        case .pomodoro: return (h + 8, 66)
        case .qr: return (h + 8, 96)
        case .disk: return (h + 8, 84)
        case .meeting: return (h + 50, MeetingMonitor.shared.isSharing ? 74 : 54)
        case .screenShare: return (h + 8, 92)
        case .petCreating: return (h + 8, 66)
        case .petCreated: return (h + 8, 104)
        case .agentControl: return (h + 8, 112)
        case .update: return (h + 8, 60)
        case .petEvent: return (h + 8, 104)
        }
    }

    // MARK: - Duo bubble

    static let bubbleGap: CGFloat = 6

    /// Width of the second activity bubble on the right while closed (0 if none).
    var bubbleWidth: CGFloat {
        guard status == .closed, activities.secondary != nil, !isIdleHidden else { return 0 }
        return geometry.closedBody.height + 2 * geometry.closedEar
    }

    var bubbleRect: CGRect? {
        guard bubbleWidth > 0 else { return nil }
        let main = shapeRect(for: closedSize)
        return CGRect(x: main.maxX + Self.bubbleGap, y: main.maxY - geometry.closedBody.height,
                      width: bubbleWidth, height: geometry.closedBody.height)
    }

    /// Some activities add a second row under the notch; the lyric line uses it when the main activity leaves it free.
    var compactExtraHeight: CGFloat {
        let primary = primaryExtraHeight
        if primary > 0 { return primary }
        return showsLyricRow ? Self.lyricRowHeight : 0
    }

    /// Height of the main activity's own second row (0 if it has none).
    var primaryExtraHeight: CGFloat {
        switch activities.current {
        case .trackChange: 30
        case .notification: 40
        case .downloadDone, .screenshot, .systemAlert, .aiAlert: 30
        case .agentApproval: AgentApprovals.shared.currentQuestion.map(QuestionCard.height) ?? 76
        case .agentDone: 30
        case .keyboardClean: 30
        case .breakReminder: 34
        case .pomodoroPhase: 30
        case .qr: 30
        case .disk: 32
        case .petCreated: 30
        case .agentControl: 30
        case .update: 30
        case .petEvent: 30
        case .meeting where isHovering || MeetingMonitor.shared.previewShowsControls: 34
        case .screenShare where isHovering || MeetingMonitor.shared.previewShowsControls: 34
        default: 0
        }
    }

    // MARK: - Lyrics placement

    static let lyricRowHeight: CGFloat = 26
    /// Extra width per wing for the in-line lyric next to a physical notch.
    private static let inlineWingExtra: CGFloat = 140
    /// Extra width of the notch body for the in-line lyric on screens without a physical notch.
    private static let inlineCenterExtra: CGFloat = 120

    /// A window sits under the lyric row; NotchManager sets this. The line then moves into the menu bar strip.
    private(set) var lyricsWindowBelow = false
    /// The pointer is near the lyric row: the row folds away so it doesn't cover what the user is reaching for.
    private(set) var lyricsYielding = false

    /// Music with synced lyrics is playing, whether it is the main activity or not.
    var lyricsAvailable: Bool {
        status == .closed && !isIdleHidden && settings.compactLyrics
            && LyricsService.shared.hasLyrics && activities.persistent.contains(.media)
    }

    /// Lyrics are free to show: the main activity doesn't use the second row for itself.
    private var lyricsHaveRoom: Bool { lyricsAvailable && primaryExtraHeight == 0 }

    /// Next to a physical notch the in-line lyric needs the media wings; without one it uses the notch body.
    private var canShowLyricsInline: Bool {
        !geometry.hasPhysicalNotch || activities.current == .media
    }

    /// The lyric line is shown in the menu bar strip instead of under the notch.
    var showsInlineLyrics: Bool { lyricsHaveRoom && lyricsWindowBelow && canShowLyricsInline }

    var showsLyricRow: Bool { lyricsHaveRoom && !showsInlineLyrics && !lyricsYielding }

    var inlineLyricWingExtra: CGFloat {
        showsInlineLyrics && geometry.hasPhysicalNotch ? Self.inlineWingExtra : 0
    }

    var inlineLyricCenterExtra: CGFloat {
        showsInlineLyrics && !geometry.hasPhysicalNotch ? Self.inlineCenterExtra : 0
    }

    /// Whether NotchManager should look for windows under the lyric row.
    var wantsLyricPlacementCheck: Bool { lyricsHaveRoom && canShowLyricsInline }

    /// Where the lyric row is (or would be) under the closed notch, in screen coordinates.
    var lyricRowRect: CGRect {
        let width = closedSize.width - inlineLyricCenterExtra - 2 * inlineLyricWingExtra
        let top = geometry.screenFrame.maxY - geometry.topInset - geometry.closedBody.height
        return CGRect(x: geometry.screenFrame.midX - width / 2, y: top - Self.lyricRowHeight,
                      width: width, height: Self.lyricRowHeight)
    }

    func setLyricsWindowBelow(_ below: Bool) {
        guard below != lyricsWindowBelow else { return }
        withAnimation(.notchActivity) { lyricsWindowBelow = below }
    }

    private func updateLyricsYield(at location: NSPoint) {
        // The zone covers the row and the notch above it, so reaching for either folds the row.
        let near = lyricsHaveRoom && !showsInlineLyrics
            && lyricRowRect.insetBy(dx: -30, dy: -40).contains(location)
        guard near != lyricsYielding else { return }
        withAnimation(.notchActivity) { lyricsYielding = near }
    }

    var isIdleHidden: Bool {
        guard status == .closed, activities.current == nil, !isHovering, !isDraggingFiles else { return false }
        if isHiddenForFullscreen { return true }
        return settings.hideIdleOnExternal && !geometry.hasPhysicalNotch
    }

    var closedSize: CGSize {
        let wings = compactWings
        var width = geometry.closedBody.width + inlineLyricCenterExtra + wings.left + wings.right + 2 * geometry.closedEar
        var height = geometry.closedBody.height + compactExtraHeight
        if isHovering && status == .closed && activities.current == nil {
            width += 14
            height += 3
        }
        return CGSize(width: width, height: height)
    }

    var shapeSize: CGSize { isOpen ? geometry.openSize : closedSize }
    var earRadius: CGFloat { isOpen ? geometry.openEar : geometry.closedEar }
    var cornerRadius: CGFloat { isOpen ? geometry.openCorner : geometry.closedCorner }

    // MARK: - Open / close

    func open(tab: NotchTab? = nil) {
        closeTask?.cancel()
        openTask?.cancel()
        guard !isScreenLocked else { return }
        if let tab {
            self.tab = tab
        } else if status == .closed {
            // Smart open: the tab that fits the activity currently shown.
            switch activities.current {
            case .timer, .timerFinished:
                if settings.timerEnabled { TimerController.shared.mode = .countdown; self.tab = .timer }
            case .pomodoro, .pomodoroPhase:
                if settings.timerEnabled { TimerController.shared.mode = .pomodoro; self.tab = .timer }
            case .stopwatch:
                if settings.timerEnabled { TimerController.shared.mode = .stopwatch; self.tab = .timer }
            case .shelf: if settings.shelfEnabled { self.tab = .shelf }
            case .media, .trackChange, .event: self.tab = .home
            case .notification: if settings.mirrorNotifications { self.tab = .notifications }
            case .screenshot: if ScreenshotMonitor.shared.addedToShelf { self.tab = .shelf }
            case .systemStats: if settings.systemStatsEnabled { self.tab = .system }
            case .aiUsage: if settings.aiEnabled { self.tab = .ai }
            case .aiAlert:
                if settings.aiEnabled {
                    AIUsageService.shared.selected = AIUsageService.shared.alert?.account.id
                    self.tab = .ai
                }
            case .systemAlert:
                if settings.systemStatsEnabled, let alert = SystemStats.shared.alert {
                    SystemStats.shared.section = alert.section
                    self.tab = .system
                }
            case .downloadDone: if settings.downloadsToShelf && settings.shelfEnabled { self.tab = .shelf }
            case .petCreating, .petCreated: showsPetCreator = true
            default: break
            }
        }
        activities.setHeld(false)
        guard status != .open else { return }
        Haptics.tap()
        withAnimation(.notchOpen) { status = .open }
    }

    func close() {
        openTask?.cancel()
        closeTask?.cancel()
        guard status != .closed else { return }
        withAnimation(.notchClose) {
            status = .closed
            isDropTargeted = false
            isPinned = false
            showsControls = false
            showsPetCreator = false
        }
        if tab == .shelf && !settings.shelfEnabled { tab = .home }
    }

    func toggle() { isOpen ? close() : open() }

    func togglePin() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { isPinned.toggle() }
        Haptics.tap(.alignment)
        // When pinning is removed, if the mouse is outside, close as usual.
        if !isPinned && !isHovering { scheduleClose() }
    }

    func unpin() {
        isPinned = false
    }

    func pin() {
        isPinned = true
    }

    private func scheduleOpen() {
        guard settings.openOnHover, status == .closed else { return }
        // On an activity with a button, hovering is for pressing the button; clicking opens.
        guard !(activities.current?.hasActions ?? false) else { return }
        openTask?.cancel()
        let delay = settings.hoverDelay
        openTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, self.isHovering else { return }
            self.open()
        }
    }

    private func scheduleClose() {
        closeTask?.cancel()
        closeTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled, let self else { return }
            guard !self.isHovering, !self.isPinned, self.interactionLocks == 0, !self.isDraggingFiles else { return }
            self.close()
        }
    }

    // MARK: - Mouse

    /// The area the shape covers, in screen coordinates.
    func shapeRect(for size: CGSize) -> CGRect {
        let top = geometry.screenFrame.maxY - geometry.topInset
        return CGRect(x: geometry.screenFrame.midX - size.width / 2, y: top - size.height,
                      width: size.width, height: size.height)
    }

    private var hoverRect: CGRect {
        var rect: CGRect
        if isOpen {
            rect = shapeRect(for: geometry.openSize).insetBy(dx: -4, dy: -4)
        } else {
            rect = shapeRect(for: closedSize).insetBy(dx: -10, dy: -5)
            // On the island, the gap above also triggers.
            rect.size.height += geometry.topInset
        }
        rect.size.height += 4 // Include the topmost pixel of the screen too.
        return rect
    }

    func handleMouse(_ type: NSEvent.EventType, location: NSPoint) {
        defer { updateLyricsYield(at: location) }
        switch type {
        case .leftMouseDown:
            lastDragChangeCount = NSPasteboard(name: .drag).changeCount
            // If opened by shortcut or menu (while the mouse isn't over it), close on an outside click.
            if isOpen, !isPinned, interactionLocks == 0, !hoverRect.contains(location) {
                close()
                return
            }
        case .leftMouseDragged:
            detectFileDrag(at: location)
        case .mouseMoved:
            // A mouse move with no button = the drag has ended (the drop event may not have reached us).
            if isDraggingFiles { isDraggingFiles = false }
        case .leftMouseUp:
            if isDraggingFiles {
                // Give the drop a chance to complete.
                Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(350))
                    guard let self else { return }
                    self.isDraggingFiles = false
                    self.updateHover(at: NSEvent.mouseLocation)
                }
                return
            }
        default:
            break
        }
        updateHover(at: location)
    }

    private func detectFileDrag(at location: NSPoint) {
        guard settings.shelfEnabled, !isDraggingFiles else { return }
        let pasteboard = NSPasteboard(name: .drag)
        guard pasteboard.changeCount != lastDragChangeCount else { return }
        let types = pasteboard.types ?? []
        guard types.contains(.fileURL) || types.contains(.URL) || types.contains(.string) || types.contains(.tiff) || types.contains(.png) else { return }
        isDraggingFiles = true
    }

    private func updateHover(at location: NSPoint) {
        if isScreenLocked {
            setWantsMouse(false)
            return
        }
        if !isDraggingFiles, !isOpen, let bubble = bubbleRect?.insetBy(dx: -4, dy: -4), bubble.contains(location) {
            setWantsMouse(true)
            if isHovering { withAnimation(.notchActivity) { isHovering = false } }
            openTask?.cancel()
            return
        }
        var inside = hoverRect.contains(location)
        if isDraggingFiles {
            let dropZone = shapeRect(for: geometry.openSize).insetBy(dx: -30, dy: -30)
            let near = isOpen ? dropZone.contains(location)
                              : shapeRect(for: closedSize).insetBy(dx: -60, dy: -40).contains(location)
            if near && !isOpen { open(tab: .shelf) }
            inside = near
        }
        setWantsMouse(inside)
        guard inside != isHovering else { return }
        withAnimation(.notchActivity) { isHovering = inside }
        if !isOpen { activities.setHeld(inside) }
        if inside {
            closeTask?.cancel()
            scheduleOpen()
        } else {
            openTask?.cancel()
            if isOpen { scheduleClose() }
        }
    }

    /// Release mouse capture (lock etc.); the next movement re-evaluates.
    func resetMouseCapture() {
        wantsMouse = false
        onWantsMouseChange?(false)
        if isHovering { withAnimation(.notchActivity) { isHovering = false } }
    }

    private func setWantsMouse(_ value: Bool) {
        guard value != wantsMouse else { return }
        wantsMouse = value
        onWantsMouseChange?(value)
    }

    func handleScroll(_ event: NSEvent) {
        guard wantsMouse else { return }
        if event.phase == .began {
            scrollAccumulator = 0
            horizontalAccumulator = 0
            swipeHandled = false
        }
        guard event.momentumPhase == [] else { return }
        var dy = event.scrollingDeltaY
        var dx = event.scrollingDeltaX
        if event.isDirectionInvertedFromDevice { dy = -dy; dx = -dx }
        scrollAccumulator += dy
        horizontalAccumulator += dx
        defer {
            if event.phase == .ended || event.phase == .cancelled {
                scrollAccumulator = 0
                horizontalAccumulator = 0
                swipeHandled = false
            }
        }
        guard !swipeHandled else { return }

        // Horizontal: next/previous track in media.
        if settings.swipeToSkip, abs(horizontalAccumulator) > 45, abs(horizontalAccumulator) > abs(scrollAccumulator) * 1.5,
           MediaController.shared.hasMedia, !(isOpen && tab != .home) {
            swipeHandled = true
            Haptics.tap(.generic)
            // Normalized dx > 0: fingers moved left → next track (like on iPhone).
            if horizontalAccumulator > 0 { MediaController.shared.next() } else { MediaController.shared.previous() }
            LiveActivityCenter.shared.pulseMedia()
            return
        }
        // Vertical: open/close (dy < 0: fingers down).
        guard settings.swipeGestures else { return }
        if scrollAccumulator < -22, !isOpen {
            swipeHandled = true
            open()
        } else if scrollAccumulator > 22, isOpen {
            swipeHandled = true
            close()
        }
    }

    /// Middle click: cycle through activities.
    func handleOtherMouseDown() {
        guard wantsMouse, !isOpen else { return }
        activities.cycle()
    }

    func setFullscreenHidden(_ hidden: Bool) {
        guard hidden != isHiddenForFullscreen else { return }
        withAnimation(.notchClose) { isHiddenForFullscreen = hidden }
    }

    func endFileDrag() {
        isDraggingFiles = false
        updateHover(at: NSEvent.mouseLocation)
    }
}
