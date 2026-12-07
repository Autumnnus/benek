import AppKit
import SwiftUI

/// Loops a motion's frames with Core Animation. The render server changes the frames; the app does not wake on every frame
/// and the SwiftUI layout is not recomputed (in the TimelineView version each small preview woke the main thread
/// 10–20 times per second). The drawing is fitted inside the area, keeping its aspect ratio.
struct SpriteLoopView: NSViewRepresentable {
    let frames: [CGImage]
    let fps: Double
    var flipped = false
    /// Keep pixel art sharp; high-resolution drawings are smoothed.
    var sharp = true

    func makeNSView(context: Context) -> SpriteLoopNSView { SpriteLoopNSView() }

    func updateNSView(_ view: SpriteLoopNSView, context: Context) {
        view.show(frames, fps: fps, flipped: flipped, sharp: sharp)
    }
}

final class SpriteLoopNSView: NSView {
    private let sprite = CALayer()
    private var shown: [ObjectIdentifier] = []
    private var frames: [CGImage] = []
    private var fps = 8.0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        sprite.contentsGravity = .resizeAspect
        sprite.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "transform": NSNull()]
        layer?.addSublayer(sprite)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(_ frames: [CGImage], fps: Double, flipped: Bool, sharp: Bool) {
        sprite.magnificationFilter = sharp ? .nearest : .linear
        sprite.minificationFilter = sharp ? .nearest : .trilinear
        sprite.transform = flipped ? CATransform3DMakeScale(-1, 1, 1) : CATransform3DIdentity
        let identity = frames.map { ObjectIdentifier($0) }
        guard identity != shown || fps != self.fps else { return }
        shown = identity
        self.frames = frames
        self.fps = fps
        restart()
    }

    private func restart() {
        sprite.removeAnimation(forKey: "loop")
        sprite.contents = frames.first
        guard frames.count > 1, fps.isFinite, fps > 0, window != nil else { return }
        let animation = CAKeyframeAnimation(keyPath: "contents")
        animation.values = frames
        animation.calculationMode = .discrete
        animation.duration = Double(frames.count) / fps
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        sprite.add(animation, forKey: "loop")
    }

    /// Let clicks pass through to the SwiftUI button underneath.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// When it leaves the window, Core Animation drops the animation; when it comes back, it is rebuilt.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        restart()
    }

    override func layout() {
        super.layout()
        sprite.frame = bounds
    }
}
