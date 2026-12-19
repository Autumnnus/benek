import SwiftUI

/// Small album cover in the compact view.
struct CompactArtwork: View {
    let size: CGFloat
    let namespace: Namespace.ID
    private let media = MediaController.shared
    private let activities = LiveActivityCenter.shared

    var body: some View {
        ArtworkImage(image: media.artwork, cornerRadius: size * 0.24)
            .matchedGeometryEffect(id: "artwork", in: namespace)
            .frame(width: size, height: size)
            .keyframeAnimator(initialValue: ArtworkFlip(), trigger: activities.mediaPulse) { view, value in
                view
                    .scaleEffect(value.scale)
                    .rotation3DEffect(.degrees(value.angle), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
            } keyframes: { _ in
                KeyframeTrack(\.scale) {
                    SpringKeyframe(1.2, duration: 0.18)
                    SpringKeyframe(1.0, duration: 0.35, spring: .bouncy)
                }
                KeyframeTrack(\.angle) {
                    CubicKeyframe(0, duration: 0.05)
                    CubicKeyframe(360, duration: 0.5)
                }
            }
    }
}

private struct ArtworkFlip {
    var scale: Double = 1
    var angle: Double = 0
}

struct ArtworkImage: View {
    let image: NSImage?
    var cornerRadius: CGFloat
    /// .fit: the whole cover is visible, gaps are filled with a blurred version of the same cover.
    var contentMode: ContentMode = .fill

    var body: some View {
        // Non-square covers (e.g. 16:9 thumbnails from the browser) must not exceed the given frame:
        // Color.clear determines the size; the image fills and is cropped inside it.
        Color.clear.overlay {
            if let image {
                // Each layer in its own Color.clear frame: so a filled background doesn't enlarge the frame and
                // widen the fitted image too.
                Color.clear
                    .overlay {
                        Image(nsImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    }
                    .overlay {
                        if contentMode == .fit {
                            Rectangle().fill(.black.opacity(0.25))
                                .background(.ultraThinMaterial)
                                .transition(.opacity)
                        }
                    }
                    .overlay {
                        if contentMode == .fit {
                            Image(nsImage: image)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .transition(.scale(scale: 1.15).combined(with: .opacity))
                        }
                    }
                    .transition(.opacity)
            } else {
                // With no cover, a soft gradient in the source app's color.
                LinearGradient(colors: [MediaController.shared.accent.opacity(0.65), MediaController.shared.accent.opacity(0.22)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .background(Color(white: 0.12))
                    .overlay {
                        Image(systemName: "music.note")
                            .font(.system(size: 100, weight: .semibold))
                            .minimumScaleFactor(0.01)
                            .padding(cornerRadius * 1.1)
                            .foregroundStyle(.white.opacity(0.85))
                    }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

/// Bars accompanying the playing music; in the cover's color.
/// The animation runs in Core Animation, so the app doesn't redraw every frame.
struct AudioVisualizer: View {
    var barCount = 4
    var maxHeight: CGFloat
    var barWidth: CGFloat = 3
    private let media = MediaController.shared

    private var spacing: CGFloat { barWidth * 0.75 }

    var body: some View {
        let tint = AppSettings.shared.tintFromArtwork ? media.accent : .white
        Group {
            if PreviewRenderer.isRendering {
                // A fixed frame because ImageRenderer can't draw AppKit views.
                HStack(spacing: spacing) {
                    ForEach(0..<barCount, id: \.self) { index in
                        Capsule().fill(tint)
                            .frame(width: barWidth, height: maxHeight * [0.55, 0.9, 0.65, 1, 0.5][index % 5])
                    }
                }
            } else {
                VisualizerBars(barCount: barCount, barWidth: barWidth, spacing: spacing,
                               color: NSColor(tint), playing: media.isPlaying)
            }
        }
        .frame(width: CGFloat(barCount) * barWidth + CGFloat(barCount - 1) * spacing, height: maxHeight)
        .opacity(AppSettings.shared.showVisualizer ? 1 : 0)
    }
}

private struct VisualizerBars: NSViewRepresentable {
    let barCount: Int
    let barWidth: CGFloat
    let spacing: CGFloat
    let color: NSColor
    let playing: Bool

    func makeNSView(context: Context) -> VisualizerBarsView {
        VisualizerBarsView(barCount: barCount, barWidth: barWidth, spacing: spacing)
    }

    func updateNSView(_ view: VisualizerBarsView, context: Context) {
        view.update(color: color, playing: playing)
    }
}

final class VisualizerBarsView: NSView {
    private let bars: [CALayer]
    private let barWidth: CGFloat
    private let spacing: CGFloat
    private var isPlaying = false
    private var color: NSColor = .white

    init(barCount: Int, barWidth: CGFloat, spacing: CGFloat) {
        self.barWidth = barWidth
        self.spacing = spacing
        bars = (0..<barCount).map { _ in CALayer() }
        super.init(frame: .zero)
        wantsLayer = true
        for bar in bars {
            bar.cornerRadius = barWidth / 2
            bar.cornerCurve = .continuous
            layer?.addSublayer(bar)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, bar) in bars.enumerated() {
            bar.bounds = CGRect(x: 0, y: 0, width: barWidth, height: bounds.height)
            bar.position = CGPoint(x: CGFloat(index) * (barWidth + spacing) + barWidth / 2, y: bounds.midY)
            if !isPlaying { bar.transform = CATransform3DMakeScale(1, restingScale, 1) }
        }
        CATransaction.commit()
    }

    private var restingScale: CGFloat {
        bounds.height > 0 ? min(1, barWidth / bounds.height) : 0.2
    }

    func update(color: NSColor, playing: Bool) {
        if color != self.color {
            self.color = color
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.35)
            bars.forEach { $0.backgroundColor = color.cgColor }
            CATransaction.commit()
        }
        if bars.first?.backgroundColor == nil { bars.forEach { $0.backgroundColor = color.cgColor } }
        guard playing != isPlaying else { return }
        isPlaying = playing
        playing ? startAnimating() : stopAnimating()
    }

    // MARK: - Real audio

    private var observingSpectrum = false
    private var usingSpectrum = false

    /// If audio analysis is running, the bars follow real levels; SwiftUI doesn't redraw, only the layers do.
    private func observeSpectrum() {
        guard !observingSpectrum else { return }
        observingSpectrum = true
        withObservationTracking {
            let service = AudioSpectrumService.shared
            _ = service.levels
            _ = service.isRunning
            _ = service.unavailable
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.observingSpectrum = false
                guard self.window != nil else { return }
                self.applySpectrum()
                self.observeSpectrum()
            }
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            observeSpectrum()
            applySpectrum()
        }
    }

    private func applySpectrum() {
        let service = AudioSpectrumService.shared
        let live = isPlaying && service.isRunning && !service.unavailable && AppSettings.shared.liveVisualizer
        if live != usingSpectrum {
            usingSpectrum = live
            if live {
                bars.forEach { $0.removeAnimation(forKey: "bounce") }
            } else if isPlaying {
                startAnimating()
            }
        }
        guard live else { return }
        let levels = service.levels
        guard !levels.isEmpty else { return }
        let resting = restingScale
        CATransaction.begin()
        CATransaction.setAnimationDuration(1.0 / 24)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        for (index, bar) in bars.enumerated() {
            // Spread the bands across the bars at even intervals; the order is slightly shuffled so the bass stays in the middle.
            let order = Self.barOrder(count: bars.count)
            let band = bars.count > 1 ? Int((Double(order[index]) / Double(bars.count - 1) * Double(levels.count - 1)).rounded()) : 0
            let level = CGFloat(levels[min(band, levels.count - 1)])
            bar.transform = CATransform3DMakeScale(1, max(resting, min(1, level)), 1)
        }
        CATransaction.commit()
    }

    /// Like on iOS: the liveliest (bass) bar is near the center.
    private static func barOrder(count: Int) -> [Int] {
        switch count {
        case 4: [1, 0, 2, 3]
        case 5: [2, 0, 1, 3, 4]
        default: Array(0..<count)
        }
    }

    private func startAnimating() {
        guard !usingSpectrum else { return }
        let resting = restingScale
        for (index, bar) in bars.enumerated() {
            let steps = 8
            var values: [CGFloat] = (0..<steps).map { _ in CGFloat.random(in: 0.25...1) }
            values[0] = resting
            values.append(resting)
            let animation = CAKeyframeAnimation(keyPath: "transform.scale.y")
            animation.values = values
            animation.calculationMode = .cubic
            animation.duration = 1.9 + Double(index) * 0.23 + Double.random(in: 0...0.3)
            animation.repeatCount = .infinity
            animation.timeOffset = Double.random(in: 0...animation.duration)
            bar.add(animation, forKey: "bounce")
        }
    }

    private func stopAnimating() {
        let resting = restingScale
        for bar in bars {
            let current = bar.presentation()?.value(forKeyPath: "transform.scale.y") as? CGFloat ?? 1
            bar.removeAnimation(forKey: "bounce")
            let settle = CABasicAnimation(keyPath: "transform.scale.y")
            settle.fromValue = current
            settle.toValue = resting
            settle.duration = 0.3
            settle.timingFunction = CAMediaTimingFunction(name: .easeOut)
            bar.transform = CATransform3DMakeScale(1, resting, 1)
            bar.add(settle, forKey: "settle")
        }
    }
}

/// Track name that appears under the notch when the song changes.
struct TrackChangeBanner: View {
    private let media = MediaController.shared

    var body: some View {
        HStack(spacing: 6) {
            Text(media.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
            if !media.artist.isEmpty {
                Text(media.artist)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .lineLimit(1)
        .truncationMode(.tail)
        .frame(maxWidth: .infinity)
        .padding(.bottom, 4)
    }
}

/// Current lyric line in the closed notch: under it, or in the menu bar strip (`inline`) when a window is below.
struct CompactLyricLine: View {
    var inline = false
    var alignment: Alignment = .center
    private let media = MediaController.shared
    private let lyrics = LyricsService.shared

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            let line = lyrics.line(at: media.elapsed(at: context.date))
            Text(line?.current.text ?? "♪")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppSettings.shared.tintFromArtwork ? media.accent : .white)
                .lineLimit(1)
                .minimumScaleFactor(inline ? 0.85 : 1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: alignment)
                .id(line?.index ?? -1)
                .transition(.blurFade)
                .animation(.easeInOut(duration: 0.25), value: line?.index)
        }
        .padding(.bottom, inline ? 0 : 4)
    }
}
