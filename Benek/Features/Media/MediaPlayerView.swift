import SwiftUI
import AVKit

/// The full player in the open notch.
struct MediaPlayerView: View {
    let vm: NotchViewModel
    let namespace: Namespace.ID
    @State private var media = MediaController.shared

    var body: some View {
        if media.hasMedia {
            player
        } else {
            EmptyMediaView()
        }
    }

    private var player: some View {
        HStack(spacing: 16) {
            LargeArtwork(namespace: namespace)
                .frame(width: 104, height: 104)

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        MarqueeText(text: media.title, font: .system(size: 14.5, weight: .semibold), height: 19)
                            .foregroundStyle(.white)
                        LyricOrArtistLine()
                    }
                    Spacer(minLength: 0)
                    AudioVisualizer(barCount: 5, maxHeight: 16, barWidth: 2.5)
                        .padding(.top, 3)
                }

                Spacer(minLength: 8)

                ProgressScrubber(vm: vm)

                Spacer(minLength: 6)

                HStack(spacing: 0) {
                    if media.prefersSkipButtons {
                        ToggleControl(symbol: "gobackward.15", active: false, available: true, help: String(localized: "Skip back 15 seconds")) {
                            media.skip(seconds: -15)
                        }
                    } else {
                        ToggleControl(symbol: "shuffle", active: media.shuffleOn == true, available: media.shuffleOn != nil,
                                      help: String(localized: "Shuffle")) { media.toggleShuffle() }
                    }
                    Spacer()
                    MediaButton(symbol: "backward.fill", size: 15) { media.previous() }
                    Spacer().frame(width: 12)
                    MediaButton(symbol: media.isPlaying ? "pause.fill" : "play.fill", size: 22, emphasized: true) {
                        media.togglePlayPause()
                    }
                    Spacer().frame(width: 12)
                    MediaButton(symbol: "forward.fill", size: 15) { media.next() }
                    Spacer()
                    if media.prefersSkipButtons {
                        ToggleControl(symbol: "goforward.15", active: false, available: true, help: String(localized: "Skip forward 15 seconds")) {
                            media.skip(seconds: 15)
                        }
                    } else {
                        ToggleControl(symbol: media.repeatMode == 2 ? "repeat.1" : "repeat", active: (media.repeatMode ?? 1) != 1,
                                      available: media.repeatMode != nil, help: String(localized: "Repeat")) { media.toggleRepeat() }
                    }
                    VolumeButton(vm: vm)
                    AirPlayButton()
                        .frame(width: 24, height: 26)
                        .help("Audio output")
                }
            }
            .padding(.vertical, 2)
        }
    }
}

/// The current line if lyrics exist, otherwise the artist.
struct LyricOrArtistLine: View {
    @State private var media = MediaController.shared
    @State private var lyrics = LyricsService.shared

    var body: some View {
        if lyrics.hasLyrics {
            TimelineView(.periodic(from: .now, by: 0.25)) { context in
                let line = lyrics.line(at: media.elapsed(at: context.date))
                Text(line?.current.text ?? (media.artist.isEmpty ? media.album : media.artist))
                    .font(.system(size: 12.5, weight: line == nil ? .medium : .semibold))
                    .foregroundStyle(line == nil ? AnyShapeStyle(.white.opacity(0.55))
                                                 : AnyShapeStyle(AppSettings.shared.tintFromArtwork ? media.accent : .white))
                    .lineLimit(1)
                    .id(line?.index ?? -1)
                    .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity),
                                            removal: .move(edge: .top).combined(with: .opacity)))
                    .animation(.spring(response: 0.35, dampingFraction: 0.85), value: line?.index)
            }
            .frame(height: 16, alignment: .leading)
            .clipped()
        } else {
            Text(media.artist.isEmpty ? media.album : media.artist)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
        }
    }
}

/// Small state buttons such as shuffle / repeat.
private struct ToggleControl: View {
    let symbol: String
    let active: Bool
    let available: Bool
    var help = ""
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(active ? AnyShapeStyle(MediaController.shared.accent) : AnyShapeStyle(.white.opacity(hovering ? 0.9 : 0.5)))
                .frame(width: 26, height: 26)
                .background(Circle().fill(.white.opacity(hovering ? 0.1 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .opacity(available ? 1 : 0)
        .allowsHitTesting(available)
        .help(help)
        .onHover { hovering = $0 }
    }
}

/// Volume: clicking opens a small slider.
private struct VolumeButton: View {
    let vm: NotchViewModel
    @State private var showing = false
    @State private var volume: Double = Double(SystemAudio.volume(of: SystemAudio.defaultOutputDevice()) ?? 0.5)
    @State private var hovering = false

    var body: some View {
        Button {
            volume = Double(SystemAudio.volume(of: SystemAudio.defaultOutputDevice()) ?? Float(volume))
            showing.toggle()
        } label: {
            Image(systemName: HUDSymbol.symbol(for: .volume, level: volume, muted: false))
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(.white.opacity(hovering || showing ? 0.95 : 0.55))
                .frame(width: 26, height: 26)
                .background(Circle().fill(.white.opacity(hovering ? 0.1 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Volume")
        .popover(isPresented: $showing, arrowEdge: .bottom) {
            HStack(spacing: 10) {
                Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                Slider(value: $volume, in: 0...1)
                    .frame(width: 150)
                    .onChange(of: volume) { _, value in
                        SystemAudio.setVolume(Float(value), of: SystemAudio.defaultOutputDevice())
                    }
                Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
            }
            .padding(12)
        }
        .onChange(of: showing) { _, open in
            // The popover extends beyond the notch, so keep it from closing while open.
            vm.interactionLocks = max(0, vm.interactionLocks + (open ? 1 : -1))
        }
        .disabled(!SystemAudio.canSetVolume(of: SystemAudio.defaultOutputDevice()))
        .opacity(SystemAudio.canSetVolume(of: SystemAudio.defaultOutputDevice()) ? 1 : 0.3)
    }
}

/// System audio output picker (AirPlay, speakers, headphones).
private struct AirPlayButton: View {
    var body: some View {
        if PreviewRenderer.isRendering {
            Image(systemName: "airplay.audio")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
        } else {
            RoutePicker()
        }
    }
}

private struct RoutePicker: NSViewRepresentable {
    func makeNSView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.isRoutePickerButtonBordered = false
        picker.setRoutePickerButtonColor(NSColor.white.withAlphaComponent(0.6), for: .normal)
        picker.setRoutePickerButtonColor(.white, for: .normalHighlighted)
        picker.setRoutePickerButtonColor(.controlAccentColor, for: .active)
        return picker
    }

    func updateNSView(_ nsView: AVRoutePickerView, context: Context) {}
}

private struct LargeArtwork: View {
    let namespace: Namespace.ID
    @State private var media = MediaController.shared
    @State private var hovering = false
    /// Clicking the cover toggles between showing all of it (fit) and filling; the choice is remembered.
    @AppStorage("artworkFit") private var artworkFit = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            // Soft colored glow behind the cover.
            if let artwork = media.artwork {
                Image(nsImage: artwork)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 104, height: 104)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .scaleEffect(1.08)
                    .blur(radius: 16)
                    .opacity(media.isPlaying ? 0.4 : 0.15)
                    .allowsHitTesting(false)
            }

            ArtworkImage(image: media.artwork, cornerRadius: 18, contentMode: artworkFit ? .fit : .fill)
                .matchedGeometryEffect(id: "artwork", in: namespace)
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { artworkFit.toggle() }
                }
                .help(artworkFit ? String(localized: "Fill artwork") : String(localized: "Show full artwork"))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(.black.opacity(media.isPlaying ? 0 : 0.3))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(.white.opacity(0.08))
                }
                .scaleEffect(media.isPlaying ? 1 : 0.9)
                .shadow(color: .black.opacity(0.4), radius: 8, y: 4)

            if let icon = media.appIcon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 30, height: 30)
                    .shadow(color: .black.opacity(0.5), radius: 3, y: 1)
                    .offset(x: 6, y: 6)
                    .scaleEffect(hovering ? 1.12 : 1, anchor: .bottomTrailing)
                    .onHover { hovering = $0 }
                    .onTapGesture { media.openSourceApp() }
                    .help("Open the app that’s playing")
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.7), value: media.isPlaying)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: hovering)
    }
}

struct MediaButton: View {
    let symbol: String
    var size: CGFloat
    var emphasized = false
    let action: () -> Void
    @State private var hovering = false
    @State private var bounce = 0

    var body: some View {
        Button {
            bounce += 1
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .bold))
                .contentTransition(.symbolEffect(.replace.downUp))
                .symbolEffect(.bounce.down, value: bounce)
                .foregroundStyle(.white.opacity(hovering || emphasized ? 1 : 0.85))
                .frame(width: size * 2, height: size * 1.8)
                .background(
                    Circle().fill(.white.opacity(hovering ? 0.12 : 0))
                        .frame(width: size * 2.1, height: size * 2.1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

private struct ProgressScrubber: View {
    let vm: NotchViewModel
    @State private var media = MediaController.shared
    @State private var dragValue: Double?
    @State private var hovering = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.25, paused: !media.isPlaying || dragValue != nil)) { context in
            let duration = max(media.duration, 0)
            let elapsed = dragValue ?? media.elapsed(at: context.date)
            let progress = duration > 0 ? min(max(elapsed / duration, 0), 1) : 0
            VStack(spacing: 4) {
                GeometryReader { proxy in
                    let height: CGFloat = hovering || dragValue != nil ? 7 : 5
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.16))
                        Capsule()
                            .fill(AppSettings.shared.tintFromArtwork ? media.accent : .white)
                            .frame(width: max(height, proxy.size.width * progress))
                    }
                    .frame(height: height)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                guard duration > 0 else { return }
                                if dragValue == nil { vm.interactionLocks += 1 }
                                let fraction = min(max(value.location.x / proxy.size.width, 0), 1)
                                dragValue = fraction * duration
                            }
                            .onEnded { _ in
                                if let dragValue { media.seek(to: dragValue) }
                                dragValue = nil
                                vm.interactionLocks = max(0, vm.interactionLocks - 1)
                            }
                    )
                }
                .frame(height: 12)
                .onHover { hovering = $0 }
                .animation(.spring(response: 0.25, dampingFraction: 0.8), value: hovering)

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
                        Text(AppSettings.shared.showRemainingTime ? "-" + max(duration - elapsed, 0).timeString : duration.timeString)
                            .contentShape(Rectangle())
                            .onTapGesture { AppSettings.shared.showRemainingTime.toggle() }
                            .help("Remaining / total time")
                    }
                }
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.45))
            }
        }
    }
}

private struct EmptyMediaView: View {
    private let players: [(name: String, bundle: String)] = [
        (String(localized: "Music"), "com.apple.Music"),
        ("Spotify", "com.spotify.client"),
        (String(localized: "Podcasts"), "com.apple.podcasts"),
    ]

    var body: some View {
        HStack(spacing: 16) {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.2), Color(white: 0.1)], startPoint: .top, endPoint: .bottom))
                .overlay {
                    Image(systemName: "music.note")
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.35))
                }
                .frame(width: 104, height: 104)

            VStack(alignment: .leading, spacing: 8) {
                Text("Nothing is playing")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                Text("Start something in Music, Spotify, YouTube, or any other player.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.5))
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    ForEach(installed, id: \.bundle) { player in
                        Button {
                            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: player.bundle) {
                                NSWorkspace.shared.openApplication(at: url, configuration: .init())
                            }
                        } label: {
                            HStack(spacing: 5) {
                                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: player.bundle) {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                        .resizable().frame(width: 16, height: 16)
                                }
                                Text(player.name).font(.system(size: 11, weight: .semibold))
                            }
                            .padding(.horizontal, 9)
                            .frame(height: 24)
                            .background(Capsule().fill(.white.opacity(0.1)))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.white.opacity(0.85))
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var installed: [(name: String, bundle: String)] {
        players.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.bundle) != nil }
    }
}

/// Slowly scrolls titles that do not fit (iOS style).
struct MarqueeText: View {
    let text: String
    let font: Font
    let height: CGFloat
    @State private var textWidth: CGFloat = 0

    private let gap: CGFloat = 36
    private let speed: Double = 28
    private let pause: Double = 2.2

    var body: some View {
        GeometryReader { proxy in
            let overflow = textWidth > proxy.size.width + 1
            TimelineView(.animation(paused: !overflow)) { context in
                let offset = overflow ? self.offset(at: context.date) : 0
                HStack(spacing: gap) {
                    Text(text)
                    if overflow { Text(text) }
                }
                .font(font)
                .lineLimit(1)
                .fixedSize()
                .offset(x: -offset)
            }
            .frame(width: proxy.size.width, alignment: .leading)
            .clipped()
            .mask {
                if overflow {
                    LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.04),
                                           .init(color: .black, location: 0.9), .init(color: .clear, location: 1)],
                                   startPoint: .leading, endPoint: .trailing)
                } else {
                    Rectangle()
                }
            }
        }
        .frame(height: height)
        .background {
            Text(text).font(font).lineLimit(1).fixedSize().hidden()
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { textWidth = $0 }
        }
        .id(text)
    }

    private func offset(at date: Date) -> CGFloat {
        let cycleLength = Double(textWidth + gap)
        let period = pause + cycleLength / speed
        let phase = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period)
        return CGFloat(max(0, phase - pause) * speed)
    }
}
