import SwiftUI

/// Card under the clock on the lock screen: the playing music and, below it, weather / calendar / battery capsules.
struct LockScreenOverlay: View {
    @State private var media = MediaController.shared
    @State private var settings = AppSettings.shared

    var body: some View {
        VStack(spacing: 12) {
            if settings.lockScreenMedia && media.hasMedia {
                LockScreenMediaCard()
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
            }
            if settings.lockScreenWidgets {
                LockScreenInfoRow()
            }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.82), value: media.hasMedia)
        .frame(width: LockScreenController.cardWidth)
        .padding(LockScreenController.cardMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
        .allowedDynamicRange(.standard)
    }
}

/// Cover, title, progress and playback buttons; the background is a blurred version of the cover.
struct LockScreenMediaCard: View {
    @State private var media = MediaController.shared

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 14) {
                ArtworkImage(image: media.artwork, cornerRadius: 12)
                    .frame(width: 60, height: 60)
                    .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
                    .overlay(alignment: .bottomTrailing) {
                        if let icon = media.appIcon {
                            Image(nsImage: icon)
                                .resizable()
                                .frame(width: 22, height: 22)
                                .shadow(color: .black.opacity(0.5), radius: 2, y: 1)
                                .offset(x: 5, y: 5)
                        }
                    }
                VStack(alignment: .leading, spacing: 3) {
                    MarqueeText(text: media.title, font: .system(size: 15, weight: .semibold), height: 20)
                        .foregroundStyle(.white)
                    LyricOrArtistLine()
                }
                Spacer(minLength: 0)
                AudioVisualizer(barCount: 4, maxHeight: 18, barWidth: 3)
            }

            LockScreenProgress()

            HStack(spacing: 30) {
                MediaButton(symbol: "backward.fill", size: 17) { media.previous() }
                MediaButton(symbol: media.isPlaying ? "pause.fill" : "play.fill", size: 24, emphasized: true) {
                    media.togglePlayPause()
                }
                MediaButton(symbol: "forward.fill", size: 17) { media.next() }
            }
        }
        .padding(16)
        .background { LockScreenCardBackground(artwork: media.artwork) }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(.white.opacity(0.12))
        }
        .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
    }
}

/// The wallpaper behind the lock screen cannot be blurred; instead the cover itself is spread out blurred.
private struct LockScreenCardBackground: View {
    let artwork: NSImage?

    var body: some View {
        ZStack {
            Color(white: 0.08).opacity(0.78)
            if let artwork {
                Image(nsImage: artwork)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .blur(radius: 38)
                    .saturation(1.3)
                    .opacity(0.75)
                Color.black.opacity(0.38)
            } else {
                LinearGradient(colors: [MediaController.shared.accent.opacity(0.35), .clear],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
    }
}

/// Display-only progress bar; no scrubbing on the lock screen.
private struct LockScreenProgress: View {
    @State private var media = MediaController.shared

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.5, paused: !media.isPlaying)) { context in
            let duration = max(media.duration, 0)
            let elapsed = media.elapsed(at: context.date)
            let progress = duration > 0 ? min(max(elapsed / duration, 0), 1) : 0
            VStack(spacing: 5) {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.2))
                        Capsule()
                            .fill(AppSettings.shared.tintFromArtwork ? media.accent : .white)
                            .frame(width: max(5, proxy.size.width * progress))
                    }
                }
                .frame(height: 5)
                HStack {
                    Text(elapsed.timeString)
                    Spacer()
                    if media.isLive {
                        Text("LIVE")
                            .font(.system(size: 9, weight: .heavy))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(.red))
                    } else {
                        Text("-" + max(duration - elapsed, 0).timeString)
                    }
                }
                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.55))
            }
        }
    }
}

/// Weather, next event and battery; missing ones are not shown.
struct LockScreenInfoRow: View {
    @State private var weather = WeatherService.shared
    @State private var calendar = CalendarService.shared
    @State private var battery = BatteryMonitor.shared

    var body: some View {
        HStack(spacing: 8) {
            if AppSettings.shared.weatherEnabled, let snapshot = weather.snapshot {
                let colors = WeatherCode.colors(snapshot.code, isDay: snapshot.isDay)
                InfoCapsule {
                    Image(systemName: WeatherCode.symbol(snapshot.code, isDay: snapshot.isDay))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(colors[0], colors[1])
                    Text(verbatim: "\(Int(snapshot.temperature.rounded()))°")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                    Text(WeatherCode.description(snapshot.code))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                        .layoutPriority(-1)
                }
            }
            if let event = nextEvent {
                InfoCapsule {
                    Circle().fill(event.color).frame(width: 7, height: 7)
                    Text(event.title)
                        .lineLimit(1)
                        .frame(maxWidth: 150, alignment: .leading)
                    Text(event.isOngoing ? String(localized: "Now") : event.start.formatted(date: .omitted, time: .shortened))
                        .foregroundStyle(.white.opacity(0.6))
                        .monospacedDigit()
                        .fixedSize()
                }
            }
            if let state = battery.state {
                InfoCapsule {
                    Image(systemName: state.isCharging ? "battery.100percent.bolt" : Self.batterySymbol(state.level))
                        .foregroundStyle(state.level <= 20 && !state.isCharging ? .red : .white)
                    Text(String(format: String(localized: "%lld%%"), state.level))
                        .monospacedDigit()
                        .fixedSize()
                }
            }
        }
    }

        /// Today's next (or ongoing) timed event.
    private var nextEvent: CalendarEvent? {
        calendar.events.first { !$0.isAllDay && $0.end > .now && Calendar.current.isDateInToday($0.start) }
    }

    private static func batterySymbol(_ level: Int) -> String {
        switch level {
        case ..<13: "battery.0percent"
        case ..<38: "battery.25percent"
        case ..<63: "battery.50percent"
        case ..<88: "battery.75percent"
        default: "battery.100percent"
        }
    }
}

private struct InfoCapsule<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 6) { content }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(Capsule().fill(Color(white: 0.08).opacity(0.6)))
            .overlay(Capsule().strokeBorder(.white.opacity(0.1)))
    }
}
