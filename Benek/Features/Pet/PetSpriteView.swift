import AppKit
import QuartzCore

/// The pet's window: takes clicks only while they are over the pet (see `DesktopPet.updateMouse`).
final class PetPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    /// When walking upside down under the menu bar the panel spills onto the menu bar; macOS must not push it down.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    /// For experiments (`--unseen`): the windows of the pet, toys and scene stay fully transparent.
    /// The engine and layers run as usual (layer images can be captured), but nothing is visible on the user's screen.
    static var unseen = false

    /// Its opacity when visible (always 0 in an unseen experiment).
    static var shownAlpha: CGFloat { unseen ? 0 : 1 }

    /// Transparent panel for the pet and its toys that does not take focus.
    static func make() -> PetPanel {
        let panel = PetPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        if unseen { panel.alphaValue = 0 }
        return panel
    }
}

/// The pet's current look; `DesktopPet` fills it every frame, the view writes it to the layers.
struct PetLook: Equatable {
    var image: CGImage?
    /// The frame's size on screen (points).
    var imageSize = CGSize.zero
    /// The box the drawing sits in (the largest frame); the feet rest on the bottom of the box.
    var box = CGSize(width: 40, height: 40)
    /// The gap between the bottom of the box and the feet (points).
    var foot: CGFloat = 0
    /// Rotation by posture (degrees, clockwise): sideways on a wall, upside down on the ceiling.
    var rotation: Double = 0
    /// Mirroring: 1 as drawn, −1 flipped; passes through the in-between values while turning.
    var flip: CGFloat = 1
    /// Dangling and swinging when held (degrees, clockwise; around the top of the box).
    var swing: Double = 0
    /// Squash and stretch: positive stretches, negative squashes (around the feet).
    var squash: CGFloat = 0
    /// Lean forward (degrees, toward the direction the drawing faces; around the feet).
    var lean: Double = 0
    /// Height of the feet above the ground (a bouncing pet's jump, a gliding pet's sway).
    var lift: CGFloat = 0
    /// Displacement toward the direction the drawing faces (pulls back and lunges forward when attacking).
    var thrust: CGFloat = 0
    /// Shadow under the feet: 0 none, 1 full.
    var shadow: CGFloat = 0
    /// How far below the feet the shadow is (stays on the ground when jumping).
    var shadowDrop: CGFloat = 0
    /// Pixel art is drawn sharp; scaled-down or thin drawings are smoothed.
    var sharp = true

    static func == (a: PetLook, b: PetLook) -> Bool {
        a.image === b.image && a.imageSize == b.imageSize && a.box == b.box && a.foot == b.foot && a.rotation == b.rotation
            && a.flip == b.flip && a.swing == b.swing && a.squash == b.squash && a.lean == b.lean && a.lift == b.lift && a.thrust == b.thrust
            && a.shadow == b.shadow && a.shadowDrop == b.shadowDrop && a.sharp == b.sharp
    }
}

/// Draws the pet with Core Animation layers. No SwiftUI: a few layer properties are written each frame,
/// hearts and the dust cloud play with their own motion (the app does not wake up for them).
final class PetSpriteView: NSView {
    private let stage = CALayer()
    private let groundShadow = CAGradientLayer()
    /// A gliding pet's bobbing plays on this layer.
    private let hover = CALayer()
    private let swing = CALayer()
    private let pose = CALayer()
    private let body = CALayer()
    private let sprite = CALayer()
    private let effects = CALayer()
    private let hit = CALayer()
    private var link: CADisplayLink?
    private var pressed: NSPoint?
    private var dragging = false
    private var vanished = false
    private var last = PetLook()
    private var appliedSize = CGSize.zero
    private var bobbing: CGFloat = 0

    /// Every time the display refreshes (on only while the pet is moving).
    var onFrame: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        for item in [stage, groundShadow, hover, swing, pose, body, sprite, effects, hit] {
            item.actions = ["position": NSNull(), "bounds": NSNull(), "transform": NSNull(), "contents": NSNull(),
                            "opacity": NSNull(), "anchorPoint": NSNull(), "sublayers": NSNull(), "hidden": NSNull()]
        }
        // Oval with soft edges: dark in the middle, fading toward the edge.
        groundShadow.type = .radial
        groundShadow.colors = [CGColor(gray: 0, alpha: 1), CGColor(gray: 0, alpha: 0.55), CGColor(gray: 0, alpha: 0)]
        groundShadow.locations = [0, 0.45, 1]
        groundShadow.startPoint = CGPoint(x: 0.5, y: 0.5)
        groundShadow.endPoint = CGPoint(x: 1, y: 1)
        groundShadow.opacity = 0
        // An invisible fill (1/255): insurance so clicks on empty parts of the drawing also reach the pet
        // (the window server can pass fully transparent regions through to the window below).
        hit.backgroundColor = CGColor(gray: 0.5, alpha: 0.005)
        sprite.contentsGravity = .resize
        layer?.addSublayer(hit)
        layer?.addSublayer(stage)
        stage.addSublayer(groundShadow)
        stage.addSublayer(hover)
        hover.addSublayer(swing)
        swing.addSublayer(pose)
        pose.addSublayer(body)
        body.addSublayer(sprite)
        layer?.addSublayer(effects)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    // MARK: - Drawing

    func apply(_ look: PetLook) {
        // If nothing changed, do not keep the render server busy (most frames are identical when walking slowly).
        if look == last, bounds.size == appliedSize { return }
        appliedSize = bounds.size
        last = look
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let box = look.box
        stage.bounds = bounds
        stage.position = center
        hover.bounds = bounds
        hover.position = center
        effects.frame = bounds
        let reach = max(box.width, box.height) + 8
        hit.frame = CGRect(x: center.x - reach / 2, y: center.y - reach / 2, width: reach, height: reach)

        // Dangles from the top when held.
        swing.bounds = CGRect(origin: .zero, size: box)
        swing.anchorPoint = CGPoint(x: 0.5, y: 1)
        swing.position = CGPoint(x: center.x, y: center.y + box.height / 2)
        swing.transform = CATransform3DMakeRotation(-look.swing * .pi / 180, 0, 0, 1)

        // Posture: mirrored first, then rotated.
        pose.bounds = CGRect(origin: .zero, size: box)
        pose.position = CGPoint(x: box.width / 2, y: box.height / 2)
        pose.transform = CATransform3DConcat(CATransform3DMakeScale(look.flip, 1, 1),
                                             CATransform3DMakeRotation(-look.rotation * .pi / 180, 0, 0, 1))

        // Squash and lean happen around the feet.
        body.bounds = CGRect(origin: .zero, size: box)
        body.anchorPoint = CGPoint(x: 0.5, y: box.height > 0 ? look.foot / box.height : 0)
        body.position = CGPoint(x: box.width / 2 + look.thrust, y: look.foot + look.lift)
        body.transform = CATransform3DConcat(CATransform3DMakeScale(1 - look.squash * 0.6, 1 + look.squash, 1),
                                             CATransform3DMakeRotation(-look.lean * .pi / 180, 0, 0, 1))

        if let image = look.image, sprite.contents as AnyObject? !== image { sprite.contents = image }
        let filter: CALayerContentsFilter = look.sharp ? .nearest : .linear
        if sprite.magnificationFilter != filter {
            sprite.magnificationFilter = filter
            sprite.minificationFilter = look.sharp ? .nearest : .trilinear
        }
        sprite.frame = CGRect(x: ((box.width - look.imageSize.width) / 2).rounded(), y: 0,
                              width: look.imageSize.width, height: look.imageSize.height)

        // Shadow under the feet: shrinks and fades as it rises off the ground.
        let width = max(look.imageSize.width * 0.62, 12) * (1 - min(look.lift / 60, 0.5))
        let height = max(5, look.imageSize.width * 0.13)
        groundShadow.bounds = CGRect(x: 0, y: 0, width: width, height: height)
        groundShadow.position = CGPoint(x: center.x, y: center.y - box.height / 2 + look.foot - look.shadowDrop)
        groundShadow.opacity = Float(look.shadow * 0.3 * (1 - min(look.lift / 90, 0.6)))
        CATransaction.commit()
    }

    /// A gliding pet bobs gently up and down in the air. The render server plays the motion; the app does not wake up for it.
    func setBobbing(_ amplitude: CGFloat) {
        guard amplitude != bobbing else { return }
        bobbing = amplitude
        hover.removeAnimation(forKey: "bob")
        guard amplitude > 0 else { return }
        let animation = CABasicAnimation(keyPath: "transform.translation.y")
        animation.fromValue = -amplitude
        animation.toValue = amplitude
        animation.duration = 1.35
        animation.autoreverses = true
        animation.repeatCount = .infinity
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        animation.isRemovedOnCompletion = false
        hover.add(animation, forKey: "bob")
    }

    /// Shrinks and disappears when hiding, arrives with a spring when appearing.
    func setVanished(_ vanished: Bool) {
        guard vanished != self.vanished else { return }
        self.vanished = vanished
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let scale = CASpringAnimation(keyPath: "transform.scale")
        let fade = CABasicAnimation(keyPath: "opacity")
        let current = stage.presentation() ?? stage
        scale.fromValue = current.value(forKeyPath: "transform.scale")
        fade.fromValue = current.opacity
        if vanished {
            scale.toValue = 0.05
            scale.damping = 30
            scale.stiffness = 400
            fade.duration = 0.2
        } else {
            scale.toValue = 1
            scale.damping = 12
            scale.stiffness = 270
            fade.duration = 0.15
        }
        scale.duration = vanished ? 0.2 : scale.settlingDuration
        fade.toValue = vanished ? 0 : 1
        stage.setValue(vanished ? 0.05 : 1, forKeyPath: "transform.scale")
        stage.opacity = vanished ? 0 : 1
        stage.add(scale, forKey: "vanishScale")
        stage.add(fade, forKey: "vanishFade")
        CATransaction.commit()
    }

    /// Hide/show without animation (at first launch, before appearing).
    func setVanishedImmediately(_ vanished: Bool) {
        self.vanished = vanished
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stage.removeAllAnimations()
        stage.setValue(vanished ? 0.05 : 1, forKeyPath: "transform.scale")
        stage.opacity = vanished ? 0 : 1
        CATransaction.commit()
    }

    // MARK: - Effects

    private static let particleFont: NSFont = {
        let base = NSFont.systemFont(ofSize: 13, weight: .heavy)
        return base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 13) } ?? base
    }()

    /// A small mark that rises and fades (♥, !, z, ♪…). `dx`: horizontal distance from the middle of the body.
    func emit(_ text: String, color: NSColor, dx: CGFloat, delay: TimeInterval, lifetime: TimeInterval, rise: CGFloat = 34) {
        let start = CGPoint(x: bounds.midX + dx, y: bounds.midY + last.box.height * 0.2)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            let layer = CATextLayer()
            layer.string = NSAttributedString(string: text, attributes: [.font: Self.particleFont, .foregroundColor: color])
            layer.contentsScale = self.window?.backingScaleFactor ?? 2
            layer.alignmentMode = .center
            layer.bounds = CGRect(x: 0, y: 0, width: 26, height: 20)
            layer.position = start
            layer.shadowColor = .black
            layer.shadowOpacity = 0.5
            layer.shadowRadius = 1
            layer.shadowOffset = .zero
            layer.opacity = 0
            self.effects.addSublayer(layer)

            let speed = rise
            let rise = CABasicAnimation(keyPath: "position.y")
            rise.fromValue = start.y
            rise.toValue = start.y + CGFloat(lifetime) * speed
            let sway = CAKeyframeAnimation(keyPath: "position.x")
            sway.values = stride(from: 0.0, through: lifetime, by: 0.1).map { start.x + CGFloat(sin($0 * 5)) * 3 }
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.toValue = 0
            let group = CAAnimationGroup()
            group.animations = [rise, sway, fade]
            group.duration = lifetime
            layer.add(group, forKey: "float")
            DispatchQueue.main.asyncAfter(deadline: .now() + lifetime) { layer.removeFromSuperlayer() }
        }
    }

    /// A small dust cloud at the feet (landing, sudden takeoff).
    func puff(strength: CGFloat) {
        let base = CGPoint(x: bounds.midX, y: bounds.midY - last.box.height / 2 + last.foot + 2)
        let count = strength > 0.6 ? 4 : 2
        for index in 0..<count {
            let side: CGFloat = index.isMultiple(of: 2) ? -1 : 1
            let size = CGFloat.random(in: 4...7) * (0.7 + strength * 0.5)
            let dot = CALayer()
            dot.backgroundColor = CGColor(gray: 0.82, alpha: 1)
            dot.bounds = CGRect(x: 0, y: 0, width: size, height: size)
            dot.cornerRadius = size / 2
            dot.position = base
            dot.opacity = 0
            effects.addSublayer(dot)
            let reach = (last.imageSize.width * 0.3 + CGFloat.random(in: 2...10) * (1 + strength)) * side
            let move = CABasicAnimation(keyPath: "position")
            move.fromValue = NSValue(point: base)
            move.toValue = NSValue(point: CGPoint(x: base.x + reach, y: base.y + CGFloat.random(in: 2...7)))
            move.timingFunction = CAMediaTimingFunction(name: .easeOut)
            let grow = CABasicAnimation(keyPath: "transform.scale")
            grow.fromValue = 0.5
            grow.toValue = 1.5
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0.55
            fade.toValue = 0
            let group = CAAnimationGroup()
            group.animations = [move, grow, fade]
            group.duration = 0.38 + Double(index) * 0.04
            dot.add(group, forKey: "puff")
            DispatchQueue.main.asyncAfter(deadline: .now() + group.duration) { dot.removeFromSuperlayer() }
        }
    }

    /// The layers' current image (motion included). Does not need to capture the screen:
    /// works even while the screen is locked and without screen recording permission; experiments are inspected visually with it.
    func snapshot(scale: CGFloat = 2, background: CGColor? = nil) -> CGImage? {
        guard let layer else { return nil }
        let width = Int(bounds.width * scale), height = Int(bounds.height * scale)
        guard width > 0, height > 0,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        if let background {
            context.setFillColor(background)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        context.scaleBy(x: scale, y: scale)
        context.interpolationQuality = last.sharp ? .none : .high
        (layer.presentation() ?? layer).render(in: context)
        return context.makeImage()
    }

    // MARK: - Display-synced loop

    /// At the display's refresh rate while moving, off while still.
    func setFrameUpdates(_ on: Bool) {
        if on, link == nil {
            let link = displayLink(target: self, selector: #selector(step(_:)))
            // Synced to the display but at most 60 frames/s: the pet moves at most ~100 points per second, anything finer
            // is invisible; halves the load on 100–120 Hz displays (measurement: walking 7% → 4%).
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            link.add(to: .main, forMode: .common)
            self.link = link
        }
        link?.isPaused = !on
    }

    func stopFrameUpdates() {
        link?.invalidate()
        link = nil
    }

    @objc private func step(_ link: CADisplayLink) {
        onFrame?()
    }

    // MARK: - Mouse

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        pressed = DesktopPet.shared.pointer
        dragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let pressed else { return }
        let mouse = DesktopPet.shared.pointer
        let translation = CGSize(width: mouse.x - pressed.x, height: pressed.y - mouse.y)
        if !dragging, hypot(translation.width, translation.height) < 3 { return }
        dragging = true
        DesktopPet.shared.dragChanged(translation: translation)
    }

    override func mouseUp(with event: NSEvent) {
        defer { pressed = nil; dragging = false }
        guard pressed != nil else { return }
        if dragging { DesktopPet.shared.dragEnded() } else { DesktopPet.shared.tapped() }
    }

    override func rightMouseDown(with event: NSEvent) {
        NSMenu.popUpContextMenu(PetMenu.shared.menu, with: event, for: self)
    }
}

/// Right-click menu. Items are bound to a separate target: the view shows actions it does not recognize as disabled.
final class PetMenu: NSObject, NSMenuDelegate {
    static let shared = PetMenu()

    private(set) lazy var menu: NSMenu = {
        let menu = NSMenu()
        menu.delegate = self
        return menu
    }()

    /// Rebuilt on every open: the pet's current state and the games that can be played change.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        fill(menu, with: DesktopPet.shared.menuEntries())
    }

    private func fill(_ menu: NSMenu, with entries: [PetMenuEntry]) {
        for entry in entries {
            switch entry {
            case .separator:
                menu.addItem(.separator())
            case .info(let title):
                let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                item.isEnabled = false
                menu.addItem(item)
            case .action(let title, let symbol, let run):
                let item = NSMenuItem(title: title, action: #selector(runEntry(_:)), keyEquivalent: "")
                item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
                item.target = self
                item.representedObject = MenuAction(run)
                menu.addItem(item)
            case .submenu(let title, let symbol, let entries):
                let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
                let submenu = NSMenu(title: title)
                fill(submenu, with: entries)
                item.submenu = submenu
                menu.addItem(item)
            }
        }
    }

    @objc private func runEntry(_ sender: NSMenuItem) {
        (sender.representedObject as? MenuAction)?.run()
    }

    private final class MenuAction {
        let run: () -> Void
        init(_ run: @escaping () -> Void) { self.run = run }
    }
}

enum PetMenuEntry {
    case separator
    case info(String)
    case action(title: String, symbol: String, run: () -> Void)
    indirect case submenu(title: String, symbol: String, entries: [PetMenuEntry])
}
