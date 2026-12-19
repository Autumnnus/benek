import SwiftUI

/// Live activity shown on both sides of the closed notch.
struct CompactNotchView: View {
    let vm: NotchViewModel
    let namespace: Namespace.ID

    var body: some View {
        let geometry = vm.geometry
        let wings = vm.compactWings
        let activity = vm.activities.current
        VStack(spacing: 0) {
        HStack(spacing: 0) {
            ZStack {
                if let activity {
                    leading(activity)
                        .id(activity.kindKey)
                        .transition(.blurFade.combined(with: .scale(scale: 0.6)))
                }
            }
            .frame(width: wings.left, alignment: .leading)

            // Without a physical notch the body is free space: the in-line lyric sits there.
            ZStack {
                if vm.inlineLyricCenterExtra > 0 {
                    CompactLyricLine(inline: true)
                        .padding(.horizontal, 6)
                        .transition(.blurFade)
                }
            }
            .frame(width: geometry.closedBody.width + vm.inlineLyricCenterExtra)

            ZStack {
                if let activity {
                    trailing(activity)
                        .id(activity.kindKey)
                        .transition(.blurFade.combined(with: .scale(scale: 0.6)))
                }
            }
            .frame(width: wings.right, alignment: .trailing)
        }
        .frame(height: geometry.closedBody.height)

            if activity == .notification {
                NotificationBanner()
                    .frame(height: vm.compactExtraHeight)
                    .padding(.horizontal, 16)
                    .transition(.blurFade)
            } else if activity == .disk {
                DiskBanner()
                    .frame(height: vm.compactExtraHeight)
                    .padding(.horizontal, 16)
                    .transition(.blurFade)
            } else if activity == .qr {
                QRBanner()
                    .frame(height: vm.compactExtraHeight)
                    .padding(.horizontal, 16)
                    .transition(.blurFade)
            } else if activity == .pomodoroPhase {
                PomodoroPhaseBanner()
                    .frame(height: vm.compactExtraHeight)
                    .padding(.horizontal, 16)
                    .transition(.blurFade)
            } else if activity == .breakReminder {
                BreakBanner()
                    .frame(height: vm.compactExtraHeight)
                    .padding(.horizontal, 16)
                    .transition(.blurFade)
            } else if activity == .keyboardClean {
                KeyboardCleanBanner()
                    .frame(height: vm.compactExtraHeight)
                    .padding(.horizontal, 16)
                    .transition(.blurFade)
            } else if activity == .agentApproval {
                ApprovalBanner()
                    .frame(height: vm.compactExtraHeight, alignment: .top)
                    .padding(.horizontal, 14)
                    .transition(.blurFade)
            } else if activity == .agentDone {
                AgentDoneBanner()
                    .frame(height: vm.compactExtraHeight)
                    .padding(.horizontal, 16)
                    .transition(.blurFade)
            } else if activity == .aiAlert {
                Text(AIUsageService.shared.alert?.detail ?? "")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 4)
                    .frame(height: vm.compactExtraHeight)
                    .padding(.horizontal, 16)
                    .transition(.blurFade)
            } else if activity == .systemAlert {
                Text(SystemStats.shared.alert?.detail ?? "")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 4)
                    .frame(height: vm.compactExtraHeight)
                    .padding(.horizontal, 16)
                    .transition(.blurFade)
            } else if activity == .downloadDone || activity == .screenshot {
                FileBanner(kind: activity == .screenshot ? .screenshot : .download)
                    .frame(height: vm.compactExtraHeight)
                    .padding(.horizontal, 16)
                    .transition(.blurFade)
            } else if activity == .meeting && vm.primaryExtraHeight > 0 {
                MeetingControlsBanner()
                    .frame(height: vm.compactExtraHeight)
                    .padding(.horizontal, 14)
                    .transition(.blurFade)
            } else if activity == .screenShare && vm.primaryExtraHeight > 0 {
                ScreenShareBanner()
                    .frame(height: vm.compactExtraHeight)
                    .padding(.horizontal, 14)
                    .transition(.blurFade)
            } else if activity == .agentControl {
                AgentControlBanner()
                    .frame(height: vm.compactExtraHeight)
                    .padding(.horizontal, 14)
                    .transition(.blurFade)
            } else if activity == .update {
                UpdateBanner()
                    .frame(height: vm.compactExtraHeight)
                    .padding(.horizontal, 14)
                    .transition(.blurFade)
            } else if activity == .petEvent {
                PetEventBanner()
                    .frame(height: vm.compactExtraHeight)
                    .padding(.horizontal, 14)
                    .transition(.blurFade)
            } else if activity == .petCreated {
                PetCreatedBanner()
                    .frame(height: vm.compactExtraHeight)
                    .padding(.horizontal, 14)
                    .transition(.blurFade)
            } else if activity == .trackChange {
                TrackChangeBanner()
                    .frame(height: vm.compactExtraHeight)
                    .padding(.horizontal, 14)
                    .transition(.blurFade)
            } else if vm.showsLyricRow {
                CompactLyricLine()
                    .frame(height: vm.compactExtraHeight)
                    .padding(.horizontal, 14)
                    .transition(.blurFade)
            }
        }
        .padding(.horizontal, geometry.closedEar)
    }

    private var iconSize: CGFloat { max(vm.geometry.closedBody.height - 9, 14) }

    @ViewBuilder
    private func leading(_ activity: LiveActivity) -> some View {
        Group {
            switch activity {
            case .media where vm.inlineLyricWingExtra > 0:
                // Next to a physical notch: track title on the left, lyric on the right.
                HStack(spacing: 7) {
                    CompactArtwork(size: iconSize, namespace: namespace)
                    Text(MediaController.shared.title)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                }
            case .media, .trackChange:
                CompactArtwork(size: iconSize, namespace: namespace)
            case .hud(let kind, let level, let muted):
                Image(systemName: HUDSymbol.symbol(for: kind, level: level, muted: muted))
                    .font(.system(size: 13, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(.white)
            case .charging(_, let isCharging):
                HStack(spacing: 4) {
                    Image(systemName: isCharging ? "bolt.fill" : "powerplug.portrait.fill")
                        .foregroundStyle(isCharging ? .green : .white)
                    Text(isCharging ? "Power" : "Battery")
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .font(.system(size: 12, weight: .semibold))
            case .lowBattery:
                Image(systemName: "battery.25percent")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.red)
            case .bluetooth(_, let symbol, _, let connected):
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(connected ? .white : .white.opacity(0.5))
            case .timer:
                TimerRing(size: iconSize - 2)
            case .timerFinished:
                Image(systemName: "bell.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.orange)
                    .symbolEffect(.bounce, options: .repeat(3))
            case .shelf:
                Image(systemName: "tray.and.arrow.down.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
            case .event:
                EventGlyph(size: iconSize)
            case .unlocked:
                UnlockGlyph()
            case .notification:
                if let bundle = NotificationMirror.shared.current?.bundleID,
                   let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                        .resizable()
                        .frame(width: iconSize + 2, height: iconSize + 2)
                } else {
                    Image(systemName: "bell.fill").foregroundStyle(.white)
                }
            case .locked:
                Image(systemName: "lock.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
            case .lowPower(let on):
                Image(systemName: on ? "battery.50percent" : "battery.100percent")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(on ? .yellow : .white)
            case .micMute(let muted, _):
                Image(systemName: muted ? "mic.slash.fill" : "mic.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(muted ? .red : .white)
                    .contentTransition(.symbolEffect(.replace))
            case .focus(_, let symbol, let on):
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(on ? Color.indigo.mix(with: .white, by: 0.25) : .white.opacity(0.5))
                    .symbolEffect(.bounce, value: on)
            case .download:
                DownloadRing(size: iconSize - 2)
            case .downloadDone:
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.green)
                    .symbolEffect(.bounce, options: .nonRepeating)
            case .screenshot:
                ScreenshotThumbnail(height: iconSize)
            case .systemStats:
                CompactCPUMeter()
            case .aiUsage:
                CompactAIMeter()
            case .agentApproval:
                ApprovalLeading(iconSize: iconSize)
            case .agentWorking:
                AgentWorkingLeading(iconSize: iconSize)
            case .agentDone:
                AgentDoneLeading(iconSize: iconSize)
            case .keystroke:
                KeystrokeLeading()
            case .keyboardClean:
                KeyboardCleanLeading()
            case .space:
                SpaceLeading()
            case .breakReminder:
                BreakLeading()
            case .stopwatch:
                StopwatchLeading()
            case .pomodoroPhase:
                PomodoroLeading(size: iconSize)
            case .pomodoro:
                PomodoroLeading(size: iconSize)
            case .qr:
                QRLeading()
            case .disk:
                DiskLeading(iconSize: iconSize)
            case .meeting:
                MeetingLeading(iconSize: iconSize)
            case .screenShare:
                ScreenShareGlyph(size: iconSize - 2)
            case .petEvent:
                PetEventLeading(iconSize: iconSize)
            case .petCreating, .petCreated:
                PetCreatorLeading(iconSize: iconSize)
            case .agentControl:
                AgentControlLeading(iconSize: iconSize)
            case .update:
                UpdateLeading()
            case .aiAlert:
                if let provider = AIUsageService.shared.alert?.account.provider {
                    ProviderBadge(provider: provider, size: iconSize - 4)
                }
            case .systemAlert:
                Image(systemName: SystemStats.shared.alert?.symbol ?? "exclamationmark.triangle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.orange)
                    .symbolEffect(.bounce, options: .nonRepeating)
            }
        }
        .padding(.leading, 8)
    }

    @ViewBuilder
    private func trailing(_ activity: LiveActivity) -> some View {
        Group {
            switch activity {
            case .media where vm.inlineLyricWingExtra > 0:
                HStack(spacing: 7) {
                    CompactLyricLine(inline: true, alignment: .leading)
                        .padding(.leading, 8)
                    AudioVisualizer(barCount: 4, maxHeight: iconSize - 4)
                        .frame(width: iconSize, height: iconSize)
                }
            case .media, .trackChange:
                AudioVisualizer(barCount: 4, maxHeight: iconSize - 4)
                    .frame(width: iconSize, height: iconSize)
            case .hud(let kind, let level, let muted):
                HUDIndicator(kind: kind, level: muted ? 0 : level)
            case .charging(let level, let isCharging):
                BatteryLabel(level: level, isCharging: isCharging)
            case .lowBattery(let level):
                Text(String(format: String(localized: "%lld%%"), level))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.red)
            case .bluetooth(_, _, let battery, let connected):
                if let battery, connected {
                    BatteryLabel(level: battery, isCharging: false)
                } else {
                    Text(connected ? "Connected" : "Disconnected")
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .foregroundStyle(.white.opacity(0.85))
                }
            case .timer:
                TimerCountdownText()
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.orange)
            case .timerFinished:
                Text("Done")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.orange)
            case .shelf(let count):
                Text("\(count)")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            case .event:
                EventCountdown()
            case .notification:
                Text(NotificationMirror.shared.current?.appName ?? String(localized: "Notification"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            case .unlocked, .locked:
                EmptyView()
            case .lowPower(let on):
                Text(on ? "Low Power" : "Normal")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(on ? .yellow : .white.opacity(0.85))
            case .micMute(let muted, let unsupported):
                Text(unsupported ? "Can’t mute" : (muted ? "Muted" : "On"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(muted || unsupported ? Color.red.mix(with: .white, by: 0.2) : .white.opacity(0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            case .focus(let name, _, let on):
                Text(on ? name : String(localized: "\(name) off"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(on ? Color.indigo.mix(with: .white, by: 0.35) : .white.opacity(0.6))
                    .lineLimit(1)
            case .download:
                DownloadStatusText()
            case .downloadDone:
                Text("Downloaded")
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)
                    .foregroundStyle(.green.mix(with: .white, by: 0.3))
            case .screenshot:
                Text("Screenshot")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
            case .systemStats:
                CompactNetworkMeter()
            case .aiUsage:
                CompactAIMeterText()
            case .agentApproval:
                ApprovalTrailing()
            case .agentWorking:
                AgentWorkingTrailing()
            case .agentDone:
                AgentDoneTrailing()
            case .keystroke:
                KeystrokeTrailing()
            case .keyboardClean:
                KeyboardCleanTrailing()
            case .space:
                SpaceTrailing()
            case .breakReminder:
                BreakTrailing()
            case .stopwatch:
                StopwatchTrailing()
            case .pomodoroPhase:
                PomodoroTrailing()
            case .pomodoro:
                PomodoroTrailing()
            case .qr:
                QRTrailing()
            case .disk:
                DiskTrailing()
            case .meeting:
                MeetingTrailing()
            case .petEvent:
                PetEventTrailing()
            case .petCreating, .petCreated:
                PetCreatorTrailing()
            case .agentControl:
                AgentControlTrailing()
            case .update:
                UpdateTrailing()
            case .screenShare:
                Text("Sharing")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color.purple.mix(with: .white, by: 0.45))
                    .lineLimit(1)
            case .aiAlert:
                Text(AIUsageService.shared.alert?.title ?? "")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.orange.mix(with: .white, by: 0.3))
                    .lineLimit(1)
            case .systemAlert:
                Text(SystemStats.shared.alert?.title ?? String(localized: "Warning"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.orange.mix(with: .white, by: 0.3))
                    .lineLimit(1)
            }
        }
        .padding(.trailing, 8)
    }
}

/// Bar + percentage on the right wing; orange and glowing at high volume, stretches at the limit.
struct HUDIndicator: View {
    let kind: HUDKind
    let level: Double
    @State private var hud = HUDController.shared

    private var loud: Bool { kind == .volume && level > 0.85 && AppSettings.shared.hudLoudWarning }

    var body: some View {
        HStack(spacing: 7) {
            HUDBar(level: level, tint: loud ? .orange : .white)
                .frame(width: AppSettings.shared.hudShowPercent ? 52 : 62, height: 5)
                .shadow(color: loud ? .orange.opacity(0.8) : .clear, radius: 4)
                .phaseAnimator([0.0, 1.0, 0.0], trigger: hud.overshoot) { view, phase in
                    view.scaleEffect(x: 1 + phase * 0.08, y: 1 - phase * 0.25,
                                     anchor: hud.overshootDirection > 0 ? .leading : .trailing)
                } animation: { _ in .spring(response: 0.18, dampingFraction: 0.5) }
            if AppSettings.shared.hudShowPercent {
                Text("\(Int((level * 100).rounded()))")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(loud ? .orange : .white.opacity(0.85))
                    .frame(width: 22, alignment: .trailing)
                    .contentTransition(.numericText())
            }
        }
        .animation(.easeOut(duration: 0.2), value: loud)
    }
}

struct HUDBar: View {
    var level: Double
    var tint: Color = .white

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.18))
                Capsule().fill(tint)
                    .frame(width: max(proxy.size.height, proxy.size.width * CGFloat(min(max(level, 0), 1))))
                    .opacity(level <= 0 ? 0 : 1)
            }
        }
        .animation(.spring(response: 0.25, dampingFraction: 0.9), value: level)
    }
}

struct BatteryLabel: View {
    var level: Int
    var isCharging: Bool

    private var color: Color {
        if isCharging { return .green }
        return level <= 20 ? .red : .white
    }

    var body: some View {
        HStack(spacing: 4) {
            Text(String(format: String(localized: "%lld%%"), level))
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
            BatteryGlyph(level: level, color: color)
        }
    }
}

struct BatteryGlyph: View {
    var level: Int
    var color: Color

    var body: some View {
        HStack(spacing: 1) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .stroke(.white.opacity(0.45), lineWidth: 1)
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(color)
                    .frame(width: max(2, 17 * CGFloat(level) / 100))
                    .padding(1.5)
            }
            .frame(width: 22, height: 11)
            RoundedRectangle(cornerRadius: 1).fill(.white.opacity(0.45)).frame(width: 1.5, height: 4)
        }
    }
}

/// Icon of the upcoming event in the calendar's color.
struct EventGlyph: View {
    var size: CGFloat
    @State private var calendar = CalendarService.shared

    var body: some View {
        let color = calendar.upcoming?.color ?? .red
        ZStack {
            Circle().fill(color.opacity(0.25))
            Image(systemName: calendar.upcoming?.joinURL != nil ? "video.fill" : "calendar")
                .font(.system(size: size * 0.48, weight: .semibold))
                .foregroundStyle(color.mix(with: .white, by: 0.2))
        }
        .frame(width: size, height: size)
    }
}

/// "12 min" / "Now" countdown.
struct EventCountdown: View {
    @State private var calendar = CalendarService.shared

    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { context in
            if let event = calendar.upcoming {
                let minutes = Int((event.start.timeIntervalSince(context.date) / 60).rounded(.up))
                Text(minutes > 0 ? "\(minutes) min" : "Now")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(event.color.mix(with: .white, by: 0.3))
                    .contentTransition(.numericText(countsDown: true))
            }
        }
    }
}

/// The lock icon changes by opening.
struct UnlockGlyph: View {
    @State private var unlocked = false

    var body: some View {
        Image(systemName: unlocked ? "lock.open.fill" : "lock.fill")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .contentTransition(.symbolEffect(.replace.byLayer))
            .task {
                try? await Task.sleep(for: .milliseconds(280))
                unlocked = true
            }
    }
}

/// Duo: the second activity in a small bubble on the right.
struct SecondaryBubbleContent: View {
    let activity: LiveActivity
    let size: CGFloat
    let namespace: Namespace.ID

    var body: some View {
        Group {
            switch activity {
            case .media, .trackChange:
                ArtworkImage(image: MediaController.shared.artwork, cornerRadius: size * 0.3)
                    .frame(width: size, height: size)
            case .timer:
                TimerRing(size: size - 2)
            case .event:
                EventGlyph(size: size)
            case .meeting:
                if let meeting = MeetingMonitor.shared.meeting {
                    MeetingBadge(meeting: meeting, size: size - 4)
                }
            case .screenShare:
                ScreenShareGlyph(size: size - 4)
            default:
                EmptyView()
            }
        }
    }
}

/// Title and text of the mirrored notification.
struct NotificationBanner: View {
    private let mirror = NotificationMirror.shared

    var body: some View {
        if let item = mirror.current {
            let code = CodeDetector.code(for: item)
            let action = code == nil ? NotificationAction.actions(for: item).first : nil
            let hasButton = code != nil || action != nil
            HStack(spacing: 8) {
                VStack(alignment: hasButton ? .leading : .center, spacing: 1) {
                    Text(item.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(item.body)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.65))
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: hasButton ? .leading : .center)
                if let code {
                    CodeCopyButton(code: code, copied: mirror.autoCopiedID == item.id)
                } else if action != nil {
                    NotificationActionChips(item: item)
                }
            }
            .padding(.bottom, 5)
        }
    }
}
