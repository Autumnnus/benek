import SwiftUI

extension MeetingMonitor.Platform {
    var tint: Color {
        switch self {
        case .zoom: Color(red: 0.18, green: 0.55, blue: 1.0)
        case .meet: Color(red: 0.12, green: 0.66, blue: 0.42)
        case .teams: Color(red: 0.38, green: 0.39, blue: 0.80)
        case .slack: Color(red: 0.36, green: 0.13, blue: 0.36)
        case .facetime: Color(red: 0.2, green: 0.78, blue: 0.35)
        case .discord: Color(red: 0.35, green: 0.40, blue: 0.95)
        case .whatsapp: Color(red: 0.15, green: 0.75, blue: 0.4)
        case .telegram: Color(red: 0.16, green: 0.63, blue: 0.9)
        case .webex: Color(red: 0.0, green: 0.55, blue: 0.6)
        case .skype: Color(red: 0.0, green: 0.6, blue: 0.9)
        case .jitsi: Color(red: 0.1, green: 0.4, blue: 0.8)
        case .whereby: Color(red: 0.4, green: 0.3, blue: 0.9)
        }
    }

    var symbol: String {
        switch self {
        case .slack, .discord: "headphones"
        case .whatsapp, .telegram, .skype: "phone.fill"
        default: "video.fill"
        }
    }
}

/// The meeting's icon: the app icon if it has its own app, otherwise a badge in the meeting's color for browsers.
struct MeetingBadge: View {
    let meeting: MeetingMonitor.Meeting
    let size: CGFloat

    var body: some View {
        if !meeting.inBrowser, meeting.pid > 0, let icon = NSRunningApplication(processIdentifier: meeting.pid)?.icon {
            Image(nsImage: icon)
                .resizable()
                .frame(width: size + 2, height: size + 2)
        } else {
            RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                .fill(meeting.platform.tint)
                .frame(width: size, height: size)
                .overlay {
                    Image(systemName: meeting.platform.symbol)
                        .font(.system(size: size * 0.46, weight: .semibold))
                        .foregroundStyle(.white)
                }
        }
    }
}

/// Left wing: badge and elapsed time.
struct MeetingLeading: View {
    let iconSize: CGFloat
    @State private var monitor = MeetingMonitor.shared

    var body: some View {
        if let meeting = monitor.meeting {
            HStack(spacing: 5) {
                MeetingBadge(meeting: meeting, size: iconSize - 2)
                TimelineView(.periodic(from: meeting.startedAt, by: 1)) { context in
                    Text(Self.format(context.date.timeIntervalSince(meeting.startedAt)))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(1)
                        .fixedSize()
                }
            }
        }
    }

    static func format(_ seconds: TimeInterval) -> String {
        let total = max(Int(seconds), 0)
        let h = total / 3600, m = total / 60 % 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

/// Right wing: microphone, camera and (if any) sharing status.
struct MeetingTrailing: View {
    @State private var monitor = MeetingMonitor.shared

    var body: some View {
        HStack(spacing: 7) {
            if monitor.isSharing {
                Image(systemName: "rectangle.inset.filled.and.person.filled")
                    .foregroundStyle(Color.purple.mix(with: .white, by: 0.3))
                    .transition(.scale.combined(with: .opacity))
            }
            micIcon
            cameraIcon
        }
        .font(.system(size: 12.5, weight: .semibold))
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: monitor.isSharing)
    }

    private var micIcon: some View {
        let muted = monitor.micMuted
        return Image(systemName: muted == true ? "mic.slash.fill" : "mic.fill")
            .foregroundStyle(muted == true ? Color.red.mix(with: .white, by: 0.15) : .white.opacity(muted == nil ? 0.45 : 0.9))
            .contentTransition(.symbolEffect(.replace))
            .frame(width: 15)
    }

    private var cameraIcon: some View {
        let on = monitor.cameraOn
        return Image(systemName: on == false ? "video.slash.fill" : "video.fill")
            .foregroundStyle(on == true ? .white.opacity(0.9) : .white.opacity(0.4))
            .contentTransition(.symbolEffect(.replace))
            .frame(width: 18)
    }
}

/// Row of buttons shown while the pointer is over the notch.
struct MeetingControlsBanner: View {
    @State private var monitor = MeetingMonitor.shared

    var body: some View {
        if let meeting = monitor.meeting {
            HStack(spacing: 6) {
                let muted = monitor.micMuted == true
                MeetingIconButton(symbol: muted ? "mic.slash.fill" : "mic.fill", alert: muted) { monitor.toggleMicrophone() }
                    .help(monitor.controlsAppMicrophone
                          ? (muted ? String(localized: "Unmute in Zoom") : String(localized: "Mute in Zoom"))
                          : String(localized: "Mutes or unmutes your Mac’s microphone. \(meeting.platform.title) still shows your mic as on."))
                if monitor.canToggleCamera {
                    let off = monitor.cameraOn == false
                    MeetingIconButton(symbol: off ? "video.slash.fill" : "video.fill", alert: off) { monitor.toggleCamera() }
                        .help(off ? String(localized: "Turn on camera") : String(localized: "Turn off camera"))
                }
                Spacer(minLength: 4)
                PillButton(title: String(localized: "Show"), tint: .white.opacity(0.14), text: .white) { monitor.show() }
                    .help("Bring the \(meeting.platform.title) window to the front")
                if monitor.canLeave {
                    PillButton(title: String(localized: "Leave"), tint: .red, text: .white, symbol: "phone.down.fill") { monitor.leave() }
                        .help(meeting.inBrowser ? String(localized: "Closes the \(meeting.platform.title) tab")
                              : String(localized: "Zoom asks you to confirm before leaving"))
                }
            }
            .padding(.bottom, 5)
        }
    }
}

/// Round button without text for microphone / camera; red when off.
struct MeetingIconButton: View {
    let symbol: String
    let alert: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(.white)
                .frame(width: 34, height: 20)
                .background(Capsule().fill(alert ? Color.red.opacity(hovering ? 1 : 0.88)
                                                 : Color.white.opacity(hovering ? 0.22 : 0.14)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// Screen sharing indicator (purple).
struct ScreenShareGlyph: View {
    let size: CGFloat

    var body: some View {
        // Lasts for the whole share; animated in a layer rather than in SwiftUI (see `LayerPulse`).
        // The background and icon fade separately (like SwiftUI's `opacity`; as a single group the icon would stay dimmer).
        LayerPulse(pulse: Self.pulse) {
            RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                .fill(Color.purple.mix(with: .indigo, by: 0.3))
                .frame(width: size, height: size)
        }
        .overlay {
            LayerPulse(pulse: Self.pulse) {
                Image(systemName: "rectangle.inset.filled.and.person.filled")
                    .font(.system(size: size * 0.44, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
    }

    private static let pulse = Pulse.easeInOut(low: 0.55, duration: 1.2)
}

/// When hovering over the sharing island: notifications are hidden, the sharing app and a stop button.
struct ScreenShareBanner: View {
    @State private var monitor = MeetingMonitor.shared

    var body: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 0) {
                Text(monitor.sharingAppName.map { String(localized: "\($0) is sharing") } ?? String(localized: "Sharing your screen"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)
                if monitor.hidesNotifications {
                    Text("Notifications hidden")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                }
            }
            .lineLimit(1)
            Spacer(minLength: 4)
            if monitor.sharingPID != nil {
                PillButton(title: String(localized: "Show"), tint: .white.opacity(0.14), text: .white) { monitor.showSharingApp() }
            }
            if monitor.canStopSharing {
                PillButton(title: String(localized: "Stop"), tint: .red, text: .white, symbol: "stop.fill") { monitor.stopSharing() }
                    .help("Clicks “Stop sharing” in the browser’s sharing indicator")
            }
        }
        .padding(.bottom, 5)
    }
}
