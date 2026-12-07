import AppKit
import SwiftUI
import Observation

enum HUDKind: Equatable {
    case volume, brightness, keyboard
}

/// Compact activities shown on both sides of the notch while it is closed.
enum LiveActivity: Equatable {
    case media
    /// Track name shown briefly under the notch when the song changes.
    case trackChange
    case hud(HUDKind, level: Double, muted: Bool)
    case charging(level: Int, isCharging: Bool)
    case lowBattery(level: Int)
    case bluetooth(name: String, symbol: String, battery: Int?, connected: Bool)
    case timer
    case timerFinished
    case shelf(count: Int)
    /// Upcoming/started calendar event.
    case event
    /// Screen unlocked.
    case unlocked
    case lowPower(on: Bool)
    /// While the screen is locked (if showing on the lock screen is enabled).
    case locked
    /// Mirrored notification (NotificationMirror.current).
    case notification
    case focus(name: String, symbol: String, on: Bool)
    /// Microphone muted/unmuted from the notch.
    case micMute(muted: Bool, unsupported: Bool)
    /// Ongoing download(s); details in DownloadMonitor.
    case download
    case downloadDone
    case screenshot
    /// Live CPU and network indicator on the closed notch (optional).
    case systemStats
    /// High CPU, full memory or disk warning; details in SystemStats.alert.
    case systemAlert
    /// AI usage-limit ring on the closed notch (optional).
    case aiUsage
    /// Usage-limit threshold crossed or reset; details in AIUsageService.alert.
    case aiAlert
    /// Claude Code / Codex is asking for permission; details in AgentApprovals.current.
    case agentApproval
    /// Coding agent is working (persistent) / finished its job (temporary).
    case agentWorking
    case agentDone
    /// Shortcut that was pressed.
    case keystroke
    /// Keyboard cleaning mode: keys are locked.
    case keyboardClean
    /// Desktop (Space) changed.
    case space
    /// Eye / stand up / water break.
    case breakReminder
    /// Stopwatch is running (persistent).
    case stopwatch
    /// Pomodoro phase changed.
    case pomodoroPhase
    /// Pomodoro is running (persistent).
    case pomodoro
    /// QR / barcode scanned from the screen; details in QRScanner.
    case qr
    /// Zoom / Meet call in progress (persistent); details in MeetingMonitor.
    case meeting
    /// Screen is being shared / recorded outside a call (persistent).
    case screenShare
    /// Disk mounted / ejected; details in DiskMonitor.
    case disk
    /// AI is drawing a new pet (persistent) / done or failed (temporary, with a button); details in PetCreator.
    case petCreating
    case petCreated
    /// An AI tool changed settings / the pet or is asking for permission; details in AgentControl.
    case agentControl
    /// A new version was released (temporary, with a button); details in UpdateChecker.
    case update
    /// Pet event (ambush incoming / ongoing / over); details in PetEventCenter.
    case petEvent

    /// So that consecutive updates of the same kind (e.g. volume) do not trigger the transition animation again.
    var kindKey: String {
        switch self {
        case .media: "media"
        case .trackChange: "trackChange"
        case .hud(let kind, _, _): "hud-\(kind)"
        case .charging: "charging"
        case .lowBattery: "lowBattery"
        case .bluetooth(let name, _, _, _): "bt-\(name)"
        case .timer: "timer"
        case .timerFinished: "timerFinished"
        case .shelf: "shelf"
        case .event: "event"
        case .unlocked: "unlocked"
        case .lowPower: "lowPower"
        case .locked: "locked"
        case .notification: "notification"
        case .focus: "focus"
        case .micMute: "micMute"
        case .download: "download"
        case .downloadDone: "downloadDone"
        case .screenshot: "screenshot"
        case .systemStats: "systemStats"
        case .systemAlert: "systemAlert"
        case .aiUsage: "aiUsage"
        case .aiAlert: "aiAlert"
        case .agentApproval: "agentApproval"
        case .agentWorking: "agentWorking"
        case .agentDone: "agentDone"
        case .keystroke: "keystroke"
        case .keyboardClean: "keyboardClean"
        case .space: "space"
        case .breakReminder: "breakReminder"
        case .stopwatch: "stopwatch"
        case .pomodoroPhase: "pomodoroPhase"
        case .pomodoro: "pomodoro"
        case .qr: "qr"
        case .meeting: "meeting"
        case .screenShare: "screenShare"
        case .disk: "disk"
        case .petCreating: "petCreating"
        case .petCreated: "petCreated"
        case .agentControl: "agentControl"
        case .update: "update"
        case .petEvent: "petEvent"
        }
    }
}

extension LiveActivity {
    /// Activities with a button row underneath: hovering over them does not open the notch (so the buttons do not disappear),
    /// and the timer of temporary ones also pauses while the pointer is over them.
    var hasActions: Bool {
        switch self {
        case .notification, .disk, .qr, .pomodoroPhase, .breakReminder, .keyboardClean, .agentApproval,
             .downloadDone, .screenshot, .meeting, .screenShare, .petCreated, .agentControl, .update, .petEvent: true
        default: false
        }
    }
}

@Observable
final class LiveActivityCenter {
    static let shared = LiveActivityCenter()

    private(set) var transient: LiveActivity?
    /// True while media is playing; managed by MediaController.
    var mediaActive = false
    /// True while a timer is running; managed by TimerController.
    var timerActive = false
    /// True while a download is in progress; managed by DownloadMonitor.
    var downloadActive = false
    /// True when the closed-notch indicator is on; managed by SystemStats.
    var systemStatsActive = false
    /// True when the AI usage-limit indicator is on; managed by AIUsageService.
    var aiUsageActive = false
    /// True while an agent permission request is awaiting an answer; managed by AgentApprovals.
    var approvalActive = false
    /// True while Claude Code / Codex is working on a task; managed by AgentSessions.
    var agentWorkingActive = false
    /// True while Pomodoro and stopwatch are running.
    var pomodoroActive = false
    var stopwatchActive = false
    /// In front of everything while keyboard cleaning mode is on.
    var keyboardCleanActive = false
    /// True while an upcoming calendar event exists; managed by CalendarService.
    var eventActive = false
    /// True while the screen is locked.
    var lockedActive = false
    /// True while a Zoom / Meet call is in progress; managed by MeetingMonitor.
    var meetingActive = false
    /// True while the screen is being shared; managed by MeetingMonitor.
    var screenShareActive = false
    /// True while the AI is drawing a pet; managed by PetCreator.
    var petCreatingActive = false
    /// An AI tool is showing its progress over MCP (show_progress); details in AgentControl.progress.
    var agentProgressActive = false
    /// Increments when the song changes; the compact view does a short "bounce".
    private(set) var mediaPulse = 0
    /// The user cycling through activities (middle click / click on the bubble).
    private(set) var rotation = 0

    @ObservationIgnored private var dismissTask: Task<Void, Never>?
    /// Closing is postponed while the pointer is over an activity with a button.
    @ObservationIgnored private var isHeld = false
    @ObservationIgnored private var heldDuration: TimeInterval = 0

    /// Activities that show continuity, in priority order.
    var persistent: [LiveActivity] {
        var list: [LiveActivity] = []
        if lockedActive { list.append(.locked) }
        if meetingActive && AppSettings.shared.meetingActivity {
            list.append(.meeting)
        } else if screenShareActive && AppSettings.shared.screenShareActivity {
            // If a call is in progress, sharing shows up in its island.
            list.append(.screenShare)
        }
        if timerActive { list.append(.timer) }
        if pomodoroActive { list.append(.pomodoro) }
        if stopwatchActive { list.append(.stopwatch) }
        if downloadActive { list.append(.download) }
        if agentWorkingActive { list.append(.agentWorking) }
        if petCreatingActive { list.append(.petCreating) }
        if agentProgressActive { list.append(.agentControl) }
        if eventActive { list.append(.event) }
        if mediaActive && AppSettings.shared.mediaLiveActivity { list.append(.media) }
        if aiUsageActive { list.append(.aiUsage) }
        if systemStatsActive { list.append(.systemStats) }
        guard !list.isEmpty else { return list }
        let offset = rotation % list.count
        return Array(list[offset...] + list[..<offset])
    }

    var current: LiveActivity? {
        // A permission question keeps the agent waiting, so it also takes precedence over temporary activities.
        if approvalActive { return .agentApproval }
        if keyboardCleanActive { return .keyboardClean }
        return transient ?? persistent.first
    }

    /// Second activity (Duo): small bubble to the right of the main activity.
    var secondary: LiveActivity? {
        guard AppSettings.shared.duoMode else { return nil }
        let list = persistent
        if transient != nil { return list.first }
        return list.count > 1 ? list[1] : nil
    }

    func cycle() {
        guard persistent.count > 1 else { return }
        Haptics.tap()
        withAnimation(.notchActivity) { rotation &+= 1 }
    }

    /// Make the bubble's activity the main one.
    func promoteSecondary() {
        guard transient == nil else { dismissTransient(); return }
        cycle()
    }

    func show(_ activity: LiveActivity, for duration: TimeInterval = 2.2) {
        if transient?.kindKey == activity.kindKey {
            transient = activity
        } else {
            withAnimation(.notchActivity) { transient = activity }
            playSound(for: activity)
        }
        heldDuration = duration
        scheduleDismiss(after: duration)
    }

    private func scheduleDismiss(after duration: TimeInterval) {
        dismissTask?.cancel()
        guard !isHeld else { return }
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            self?.dismissTransient()
        }
    }

    /// When the pointer enters/leaves the closed notch. A temporary activity with a button does not disappear while hovered;
    /// after the pointer leaves, it stays long enough to be read.
    func setHeld(_ held: Bool) {
        guard held != isHeld else { return }
        if held {
            guard transient?.hasActions == true else { return }
            isHeld = true
            dismissTask?.cancel()
        } else {
            isHeld = false
            if transient != nil { scheduleDismiss(after: min(max(heldDuration / 2, 2.5), 6)) }
        }
    }

    private func playSound(for activity: LiveActivity) {
        guard AppSettings.shared.soundEffects else { return }
        let name: String? = switch activity {
        case .bluetooth(_, _, _, let connected): connected ? "Pop" : "Bottle"
        case .charging(_, let charging): charging ? "Tink" : nil
        case .lowBattery: "Basso"
        case .focus(_, _, let on): on ? "Purr" : nil
        case .unlocked: "Tink"
        case .downloadDone: "Glass"
        case .systemAlert: "Funk"
        default: nil
        }
        if let name { NSSound(named: name)?.play() }
    }

    func dismissTransient() {
        dismissTask?.cancel()
        isHeld = false
        withAnimation(.notchActivity) { transient = nil }
    }

    func pulseMedia() {
        mediaPulse &+= 1
    }
}
