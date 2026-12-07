import AppKit
import SwiftUI

/// Continuously changes the content's opacity (a "pulse"); the animation runs in Core Animation.
///
/// SwiftUI's continuous animations (`symbolEffect(.pulse)`, `phaseAnimator`) make the app redraw and lay out
/// the whole window on every frame. Measured: the 7 pt orange dot in the closed notch
/// alone used ~10% of one core. Here the content is drawn once and the window server
/// changes its opacity; the app stays idle.
struct LayerPulse<Content: View>: View {
    let pulse: Pulse
    @ViewBuilder let content: Content
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if PreviewRenderer.isRendering {
            // A fixed frame, since ImageRenderer cannot draw AppKit views.
            content
        } else {
            // The hidden copy keeps the layout the same in SwiftUI; the visible copy is inside the layer.
            content.hidden().overlay {
                PulseHost(pulse: pulse, content: AnyView(content.environment(\.colorScheme, colorScheme)))
                    .allowsHitTesting(false)
            }
        }
    }
}

struct Pulse: Equatable {
    /// Opacity values for one full cycle (evenly spaced, the last value wraps to the first).
    let values: [Float]
    let duration: TimeInterval

    /// Same as `symbolEffect(.pulse, options: .repeating)`: 1 → 0.3 → 1, every two seconds, cosine curve.
    /// The system's effect was matched by measuring it frame by frame.
    static let symbol = Pulse(steps: 48, duration: 2) { phase in
        0.65 + 0.35 * cos(2 * .pi * phase)
    }

    /// Same as `phaseAnimator([1, low])` + `.easeInOut(duration:)`: 1 → low → 1, each direction takes `duration` seconds.
    static func easeInOut(low: Double, duration: TimeInterval) -> Pulse {
        Pulse(steps: 64, duration: duration * 2) { phase in
            let half = phase < 0.5 ? phase * 2 : (1 - phase) * 2
            return 1 - (1 - low) * cubicEaseInOut(half)
        }
    }

    private init(steps: Int, duration: TimeInterval, _ opacity: (Double) -> Double) {
        values = (0...steps).map { Float(opacity(Double($0) / Double(steps))) }
        self.duration = duration
    }

    /// SwiftUI's `.easeInOut` curve: (0.42, 0) – (0.58, 1) cubic Bézier.
    private static func cubicEaseInOut(_ x: Double) -> Double {
        func bezier(_ t: Double, _ p1: Double, _ p2: Double) -> Double {
            let u = 1 - t
            return 3 * u * u * t * p1 + 3 * u * t * t * p2 + t * t * t
        }
        var low = 0.0, high = 1.0
        for _ in 0..<24 {
            let mid = (low + high) / 2
            if bezier(mid, 0.42, 0.58) < x { low = mid } else { high = mid }
        }
        return bezier((low + high) / 2, 0, 1)
    }
}

private struct PulseHost: NSViewRepresentable {
    let pulse: Pulse
    let content: AnyView

    func makeNSView(context: Context) -> PulseView { PulseView(content: content, pulse: pulse) }

    func updateNSView(_ view: PulseView, context: Context) { view.update(content: content, pulse: pulse) }
}

final class PulseView: NSView {
    private let hosting: NSHostingView<AnyView>
    private var pulse: Pulse
    private var occlusionObserver: NSObjectProtocol?
    private static let animationKey = "pulse"

    init(content: AnyView, pulse: Pulse) {
        hosting = NSHostingView(rootView: content)
        self.pulse = pulse
        super.init(frame: .zero)
        wantsLayer = true
        hosting.sizingOptions = []
        hosting.autoresizingMask = [.width, .height]
        addSubview(hosting)
    }

    required init?(coder: NSCoder) { fatalError() }

    func update(content: AnyView, pulse: Pulse) {
        hosting.rootView = content
        guard pulse != self.pulse else { return }
        self.pulse = pulse
        layer?.removeAnimation(forKey: Self.animationKey)
        startIfNeeded()
    }

    override func layout() {
        super.layout()
        hosting.frame = bounds
    }

    /// Let clicks pass through to the SwiftUI content underneath (the notch).
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    // The animation can be dropped when the layer leaves and re-enters the tree; it is set up again if missing
    // when it enters a window and when the window reappears (screen wake, space change).
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let occlusionObserver { NotificationCenter.default.removeObserver(occlusionObserver) }
        occlusionObserver = window.map { window in
            NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window,
                                                   queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.startIfNeeded() }
            }
        }
        startIfNeeded()
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        startIfNeeded()
    }

    private func startIfNeeded() {
        guard window != nil, let layer, layer.animation(forKey: Self.animationKey) == nil else { return }
        let animation = CAKeyframeAnimation(keyPath: "opacity")
        animation.values = pulse.values
        animation.duration = pulse.duration
        animation.calculationMode = .linear
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        layer.add(animation, forKey: Self.animationKey)
    }
}
