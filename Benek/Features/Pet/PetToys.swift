import AppKit
import QuartzCore
import SwiftUI

/// A toy played with the pet: ball (fetch), laser dot or treat. Lives in its own small window.
final class PetToy {
    enum Kind { case ball, laser, treat }

    let kind: Kind
    let panel: PetPanel
    let view: PetToyView
    /// Its center (screen coordinates, bottom-left origin).
    var position: CGPoint
    var velocity = CGVector.zero
    /// On the ground, still.
    var resting = false
    /// In the user's hand (held with the mouse).
    var held = false
    /// In the pet's mouth.
    var carried = false
    var spin: CGFloat = 0
    var grabOffset = CGSize.zero
    var samples: [(time: TimeInterval, point: CGPoint)] = []
    let radius: CGFloat

    init(kind: Kind, at position: CGPoint) {
        self.kind = kind
        self.position = position
        radius = kind == .ball ? 8 : (kind == .treat ? 6 : 5)
        panel = PetPanel.make()
        view = PetToyView(kind: kind)
        panel.contentView = view
        layout()
        panel.orderFrontRegardless()
    }

    func layout() {
        let side: CGFloat = 44
        let frame = NSRect(x: (position.x - side / 2).rounded(), y: (position.y - side / 2).rounded(), width: side, height: side)
        if frame != panel.frame { panel.setFrame(frame, display: false) }
        view.setSpin(spin)
    }

    func remove() {
        panel.orderOut(nil)
    }
}

final class PetToyView: NSView {
    private let shape = CALayer()

    init(kind: PetToy.Kind) {
        super.init(frame: NSRect(x: 0, y: 0, width: 44, height: 44))
        wantsLayer = true
        shape.actions = ["transform": NSNull(), "position": NSNull(), "bounds": NSNull()]
        shape.bounds = CGRect(x: 0, y: 0, width: 44, height: 44)
        shape.position = CGPoint(x: 22, y: 22)
        shape.contentsScale = 2
        shape.contents = Self.image(kind)
        layer?.addSublayer(shape)
        if kind == .laser {
            // The laser dot flickers slightly.
            let pulse = CABasicAnimation(keyPath: "transform.scale")
            pulse.fromValue = 0.85
            pulse.toValue = 1.15
            pulse.duration = 0.35
            pulse.autoreverses = true
            pulse.repeatCount = .infinity
            shape.add(pulse, forKey: "pulse")
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setSpin(_ angle: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shape.transform = CATransform3DMakeRotation(-angle, 0, 0, 1)
        CATransaction.commit()
    }

    /// The toy's drawing (88×88 pixels, centered).
    static func image(_ kind: PetToy.Kind) -> CGImage? {
        let size = 88
        guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let center = CGPoint(x: 44, y: 44)
        // If the game's object was changed (Settings › Games or a toy from the chest), that is drawn instead of our own drawing.
        let chosen: String = switch kind {
        case .ball: AppSettings.shared.petFetchToy
        case .laser: AppSettings.shared.petChaseToy
        case .treat: AppSettings.shared.petTreatToy
        }
        if !chosen.isEmpty, let emoji = PetEnemyLibrary.emojiImage(chosen) {
            let side: CGFloat = 38
            let fit = min(side / CGFloat(emoji.width), side / CGFloat(emoji.height))
            let drawn = CGSize(width: CGFloat(emoji.width) * fit, height: CGFloat(emoji.height) * fit)
            context.interpolationQuality = .high
            context.draw(emoji, in: CGRect(x: center.x - drawn.width / 2, y: center.y - drawn.height / 2, width: drawn.width, height: drawn.height))
            return context.makeImage()
        }
        switch kind {
        case .ball:
            // Tennis ball: yellow-green, dark outline, two white seams.
            let rect = CGRect(x: center.x - 16, y: center.y - 16, width: 32, height: 32)
            context.setFillColor(CGColor(srgbRed: 0.80, green: 0.90, blue: 0.22, alpha: 1))
            context.fillEllipse(in: rect)
            context.saveGState()
            context.addEllipse(in: rect)
            context.clip()
            context.setFillColor(CGColor(srgbRed: 0.62, green: 0.74, blue: 0.12, alpha: 1))
            context.fillEllipse(in: rect.offsetBy(dx: 9, dy: -11))
            context.setStrokeColor(CGColor(gray: 1, alpha: 0.95))
            context.setLineWidth(3)
            context.strokeEllipse(in: CGRect(x: center.x - 40, y: center.y - 14, width: 28, height: 28))
            context.strokeEllipse(in: CGRect(x: center.x + 12, y: center.y - 14, width: 28, height: 28))
            context.restoreGState()
            context.setStrokeColor(CGColor(srgbRed: 0.25, green: 0.3, blue: 0.05, alpha: 1))
            context.setLineWidth(2.5)
            context.strokeEllipse(in: rect.insetBy(dx: 1.2, dy: 1.2))
        case .treat:
            // A small bone.
            context.setFillColor(CGColor(srgbRed: 0.96, green: 0.90, blue: 0.78, alpha: 1))
            context.setStrokeColor(CGColor(srgbRed: 0.45, green: 0.36, blue: 0.24, alpha: 1))
            context.setLineWidth(2.5)
            let path = CGMutablePath()
            path.addRoundedRect(in: CGRect(x: center.x - 15, y: center.y - 5, width: 30, height: 10), cornerWidth: 4, cornerHeight: 4)
            for (dx, dy) in [(-16.0, 6.0), (-16.0, -6.0), (16.0, 6.0), (16.0, -6.0)] {
                path.addEllipse(in: CGRect(x: center.x + dx - 7, y: center.y + dy - 7, width: 14, height: 14))
            }
            context.addPath(path)
            context.strokePath()
            context.addPath(path)
            context.fillPath()
        case .laser:
            // Red dot with a glow around it.
            let colors = [CGColor(srgbRed: 1, green: 0.15, blue: 0.1, alpha: 0.55), CGColor(srgbRed: 1, green: 0.1, blue: 0.1, alpha: 0)] as CFArray
            if let glow = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 1]) {
                context.drawRadialGradient(glow, startCenter: center, startRadius: 0, endCenter: center, endRadius: 30, options: [])
            }
            context.setFillColor(CGColor(srgbRed: 1, green: 0.12, blue: 0.1, alpha: 1))
            context.fillEllipse(in: CGRect(x: center.x - 9, y: center.y - 9, width: 18, height: 18))
            context.setFillColor(CGColor(srgbRed: 1, green: 0.75, blue: 0.7, alpha: 1))
            context.fillEllipse(in: CGRect(x: center.x - 4, y: center.y - 2, width: 7, height: 7))
        }
        return context.makeImage()
    }

    // The ball is held and thrown with the mouse.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { DesktopPet.shared.toyGrabbed() }
    override func mouseDragged(with event: NSEvent) { DesktopPet.shared.toyDragged() }
    override func mouseUp(with event: NSEvent) { DesktopPet.shared.toyReleased() }
}

/// Games: the user starts them from the right-click menu; they end by themselves when the pet gets tired or the user loses interest.
extension DesktopPet {
    struct Game {
        enum Phase { case watch, chase, carry, wait, eat }
        var kind: PetToy.Kind
        var started = Date.now
        /// The user's last touch of the toy: if untouched for a long time the game ends.
        var touched = Date.now
        var phase = Phase.watch
        var fetches = 0
        var pounceReady = Date.distantPast
        var stuckSince: Date?
    }

    /// Whether the loop stays in sync with the screen while a game runs.
    var toyActive: Bool {
        guard let toy else { return false }
        return toy.kind == .laser || toy.held || toy.carried || !toy.resting
    }

    // MARK: - Start / end

    func startGame(_ kind: PetToy.Kind) {
        guard panel != nil, !hiding else { return }
        endEvent()
        endGame(quietly: true)
        homeTask?.cancel()
        if atHome { leaveHome() }
        endHiding()
        wake()
        activity = nil
        walkTarget = nil
        crawlTarget = nil
        if pose != .upright { letGo() }
        let body = bodyRect
        let frame = screenFrame
        switch kind {
        case .ball:
            // The ball drops in front of the pet; it fetches the first round itself, then the user throws.
            let side: CGFloat = facingRight ? 1 : -1
            let toy = PetToy(kind: .ball, at: CGPoint(x: min(max(body.midX + side * 60, frame.minX + 30), frame.maxX - 30), y: body.maxY + 50))
            toy.velocity = CGVector(dx: side * 160, dy: 260)
            self.toy = toy
        case .treat:
            // The treat drops from the pointer (if near the pet) or a bit ahead of the pet.
            let mouse = pointer
            let near = abs(mouse.x - body.midX) < 700 && mouse.y > body.minY
            let start = near ? CGPoint(x: mouse.x, y: mouse.y - 8) : CGPoint(x: body.midX + (facingRight ? 90 : -90), y: body.maxY + 120)
            toy = PetToy(kind: .treat, at: CGPoint(x: min(max(start.x, frame.minX + 30), frame.maxX - 30), y: start.y))
        case .laser:
            toy = PetToy(kind: .laser, at: pointer)
        }
        game = Game(kind: kind)
        emit("!", count: 1, color: .yellow)
        busyUntil = .now
        Self.log.debug("game started: \(String(describing: kind), privacy: .public)")
    }

    /// Ends the game: the toy vanishes with a sparkle.
    func endGame(quietly: Bool = false) {
        if tag != nil {
            // Tag (no toy).
            tag = nil
            guard !quietly, panel != nil else { return }
            PetBrain.played(&needs, amount: 0.35)
            emit("♥", count: 2, color: .pink)
            activity = nil
            if arrival == .fight { arrival = .sit }
            if !crawls, pose == .upright, !airborne, leap == nil { walkTarget = nil; set(.sit, for: 2.5) }
            Self.log.debug("game ended")
            return
        }
        guard let toy else { game = nil; return }
        toy.remove()
        self.toy = nil
        let finished = game
        game = nil
        guard !quietly, panel != nil else { return }
        if let finished, finished.kind != .treat {
            PetBrain.played(&needs, amount: 0.35)
            emit("♥", count: 2, color: .pink)
        }
        activity = nil
        if arrival == .toy { arrival = .sit }
        if !crawls, pose == .upright, !airborne, leap == nil { walkTarget = nil; set(.sit, for: 2.5) }
        Self.log.debug("game ended")
    }

    // MARK: - The toy's physics

    func toyStep(_ dt: TimeInterval, _ now: Date) {
        guard let toy else { return }
        let mouse = pointer
        switch toy.kind {
        case .laser:
            let previous = toy.position
            toy.position = mouse
            if dt > 0 {
                // The dot's speed: when it slows down the pet pounces on it.
                let blend = min(1, dt * 8)
                toy.velocity.dx += ((mouse.x - previous.x) / CGFloat(dt) - toy.velocity.dx) * blend
                toy.velocity.dy += ((mouse.y - previous.y) / CGFloat(dt) - toy.velocity.dy) * blend
            }
        case .ball, .treat:
            if toy.held {
                toy.position = CGPoint(x: mouse.x - toy.grabOffset.width, y: mouse.y - toy.grabOffset.height)
                let time = ProcessInfo.processInfo.systemUptime
                toy.samples.append((time, mouse))
                toy.samples.removeAll { time - $0.time > 0.12 }
            } else if toy.carried {
                // In the pet's mouth.
                let body = bodyRect
                let side: CGFloat = crawls && topDown ? cos(heading) : (facingRight ? 1 : -1)
                toy.position = CGPoint(x: body.midX + side * body.width * 0.36,
                                       y: crawls ? body.midY + (topDown ? sin(heading) * body.height * 0.36 : -body.height * 0.1) : body.minY + body.height * 0.34 + lift)
            } else if !toy.resting {
                fall(toy, dt)
            }
            // The ball only catches clicks while the pointer is over it.
            let over = toy.kind == .ball && !toy.carried && hypot(mouse.x - toy.position.x, mouse.y - toy.position.y) < toy.radius + 9
            if toy.panel.ignoresMouseEvents == (over || toy.held) { toy.panel.ignoresMouseEvents = !(over || toy.held) }
        }
        toy.layout()
    }

    private func fall(_ toy: PetToy, _ dt: TimeInterval) {
        let step = CGFloat(dt)
        let previous = toy.position
        toy.velocity.dy -= Self.gravity * step
        toy.velocity.dx *= CGFloat(pow(0.55, dt))
        toy.position.x += toy.velocity.dx * step
        toy.position.y += toy.velocity.dy * step
        toy.spin += toy.velocity.dx * step / toy.radius
        let frame = screenFrame
        if toy.position.x < frame.minX + toy.radius { toy.position.x = frame.minX + toy.radius; toy.velocity.dx = abs(toy.velocity.dx) * 0.6 }
        if toy.position.x > frame.maxX - toy.radius { toy.position.x = frame.maxX - toy.radius; toy.velocity.dx = -abs(toy.velocity.dx) * 0.6 }
        if toy.position.y > frame.maxY - toy.radius, toy.velocity.dy > 0 { toy.position.y = frame.maxY - toy.radius; toy.velocity.dy *= -0.4 }
        let ground = groundBelow(x: toy.position.x, y: previous.y - toy.radius + 1) + toy.radius
        guard toy.position.y <= ground else { return }
        toy.position.y = ground
        let bounce: CGFloat = toy.kind == .ball ? 0.55 : 0.25
        if abs(toy.velocity.dy) > 160 {
            toy.velocity.dy = -toy.velocity.dy * bounce
            toy.velocity.dx *= 0.8
        } else {
            // Rolls on the ground and stops.
            toy.velocity.dy = 0
            toy.velocity.dx *= CGFloat(pow(0.12, dt))
            if abs(toy.velocity.dx) < 14 {
                toy.velocity = .zero
                toy.resting = true
            }
        }
    }

    // MARK: - Holding with the mouse

    func toyGrabbed() {
        guard let toy, toy.kind == .ball, !toy.carried else { return }
        let mouse = pointer
        toy.held = true
        toy.resting = false
        toy.velocity = .zero
        toy.grabOffset = CGSize(width: mouse.x - toy.position.x, height: mouse.y - toy.position.y)
        toy.samples = []
        game?.touched = .now
        game?.phase = .watch
        if arrival == .toy { arrival = .sit; walkTarget = nil; crawlTarget = nil }
    }

    func toyDragged() {
        guard let toy, toy.held else { return }
        toyStep(0, .now)
    }

    func toyReleased() {
        guard let toy, toy.held else { return }
        toy.held = false
        var velocity = CGVector.zero
        if let first = toy.samples.first, let last = toy.samples.last, last.time - first.time > 0.015 {
            let dt = CGFloat(last.time - first.time)
            velocity = CGVector(dx: (last.point.x - first.point.x) / dt, dy: (last.point.y - first.point.y) / dt)
            let speed = hypot(velocity.dx, velocity.dy)
            if speed > 2600 { velocity = CGVector(dx: velocity.dx / speed * 2600, dy: velocity.dy / speed * 2600) }
        }
        toy.velocity = velocity
        toy.samples = []
        game?.touched = .now
        game?.phase = .watch
    }

    // MARK: - The pet's game

    /// If a game is running the pet drives it (returns true). The game's state always changes through `self.game`:
    /// working on a local copy made nested calls (arriving at the toy) overwrite each other's writes.
    func playStep(_ now: Date) -> Bool {
        guard let toy, let game else { return false }
        // If the user is not interested or the pet is very tired the game ends by itself.
        let limit: TimeInterval = game.kind == .laser ? 45 : (game.kind == .treat ? 25 : 40)
        if now.timeIntervalSince(game.kind == .laser ? game.started : game.touched) > limit || game.fetches >= 6 || needs.tired > 0.92 {
            endGame()
            return false
        }
        guard leap == nil, !airborne, pose == .upright else { return true }
        switch game.kind {
        case .laser: chaseLaser(toy, now)
        case .ball, .treat: fetch(toy, now)
        }
        return true
    }

    private func fetch(_ toy: PetToy, _ now: Date) {
        guard let phase = game?.phase else { return }
        switch phase {
        case .watch:
            // The toy is in the air or in the user's hand: it follows with its eyes.
            walkTarget = nil
            crawlTarget = nil
            watch(toy.position)
            if toy.resting, !toy.held {
                game?.phase = .chase
                game?.stuckSince = nil
            }
        case .chase:
            if toy.held || !toy.resting {
                game?.phase = .watch
                walkTarget = nil
                crawlTarget = nil
                return
            }
            if crawls {
                if crawlTarget == nil {
                    crawlTarget = toy.position
                    running = true
                    pauseUntil = .distantPast
                    arrival = .toy
                }
                return
            }
            guard walkTarget == nil else { return }
            let floor = toy.position.y - toy.radius
            if abs(floor - y) < 6 {
                // On the same ground: runs and takes it.
                let reach = size.width * 0.3
                let target = toy.position.x + (x < toy.position.x ? -reach : reach)
                if abs(target - x) < 6 { reachedToy(); return }
                walkTarget = target
                running = true
                arrival = .toy
            } else if abs(toy.position.x - x) < (definition.flies ? 900 : 440), floor - y < (definition.flies ? 900 : 480), y - floor < 560 {
                // At another height but reachable: jumps (or flies).
                let up = floor >= y
                hopTo(CGPoint(x: toy.position.x, y: floor), height: max(floor - y, 0) + (up ? 60 : 36), duration: definition.flies ? 1.0 : (up ? 0.7 : 0.55))
            } else {
                // Cannot reach: goes under it, looks for a while; if that fails the game ends.
                let area = groundSpan()
                let under = min(max(toy.position.x, area.lowerBound), area.upperBound)
                if abs(under - x) > 30 {
                    walkTarget = under
                    running = true
                    arrival = .sit
                } else {
                    watch(toy.position)
                    if game?.stuckSince == nil {
                        game?.stuckSince = now
                        emit("?", count: 1, color: .white)
                    }
                    if let since = game?.stuckSince, now.timeIntervalSince(since) > 5 { game?.touched = .distantPast }
                }
            }
        case .carry:
            // In its mouth, bringing it to the user; drops it when the walk is over.
            if walkTarget == nil, crawlTarget == nil { reachedToy() }
        case .wait:
            // Brought it: waits for a new throw.
            // (The ball it dropped bounces on the ground; do not mistake that for a new throw and fetch it on its own: it waits until the user picks it up.)
            watch(pointer)
            if definition.has(.love), action != .love { setAction(.love) }
            if toy.held { game?.phase = .watch }
        case .eat:
            // Eating: the game closes by itself when done.
            walkTarget = nil
            crawlTarget = nil
        }
    }

    /// Arrived at the toy it was walking to (or the place it was carrying the toy to).
    func reachedToy() {
        guard let toy, let game else { return }
        switch game.phase {
        case .chase where game.kind == .treat:
            // Eats the treat (once).
            self.game?.phase = .eat
            walkTarget = nil
            crawlTarget = nil
            set(definition.has(.peck) ? .peck : (definition.has(.groom) ? .groom : .sit), for: 1.7)
            emit("•", count: 3, color: .brown)
            needs.lonely -= 0.2
            needs.bored -= 0.12
            needs.tired -= 0.05
            needs.clamp()
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(900))
                let pet = DesktopPet.shared
                guard pet.game?.kind == .treat, pet.game?.phase == .eat else { return }
                pet.endGame(quietly: true)
                pet.emit("♥", count: 2, color: .pink)
            }
        case .chase:
            // Takes the ball in its mouth, brings it to the user.
            toy.carried = true
            toy.resting = false
            self.game?.phase = .carry
            emit("♥", count: 1, color: .pink)
            if crawls {
                let mouse = pointer
                let angle = atan2(y - mouse.y, x - mouse.x)
                crawlTarget = clamped(CGPoint(x: mouse.x + cos(angle) * 80, y: mouse.y + sin(angle) * 80), to: crawlArea(around: CGPoint(x: x, y: y)))
                running = true
                pauseUntil = .distantPast
                arrival = .toy
                return
            }
            let area = groundSpan(), mouse = pointer
            let target = min(max(mouse.x + (x < mouse.x ? -64 : 64), area.lowerBound), area.upperBound)
            if abs(target - x) < 36 {
                dropToy()
            } else {
                // Fetches the ball at a run.
                walkTarget = target
                running = true
                arrival = .toy
            }
        case .carry:
            dropToy()
        default:
            break
        }
    }

    private func dropToy() {
        guard let toy, game != nil else { return }
        toy.carried = false
        toy.resting = false
        let side: CGFloat = facingRight ? 1 : -1
        toy.velocity = CGVector(dx: side * 70, dy: 150)
        game?.fetches += 1
        game?.phase = .wait
        // The time for the user to throw again starts from here.
        game?.touched = .now
        PetBrain.played(&needs, amount: 0.18)
        lookAtPointerIfNear()
        emit("♥", count: 1, color: .pink)
        if !crawls { set(definition.has(.love) ? .love : .sit, for: 30) }
    }

    /// Laser dot: chases it; when the dot slows down it pounces on it.
    private func chaseLaser(_ toy: PetToy, _ now: Date) {
        let dot = toy.position
        let dotSpeed = hypot(toy.velocity.dx, toy.velocity.dy)
        let ready = now >= (game?.pounceReady ?? .distantPast)
        if crawls {
            let distance = hypot(dot.x - x, dot.y - y)
            if distance > 26 {
                crawlTarget = dot
                running = distance > 160
                pauseUntil = .distantPast
                arrival = .sit
            } else if ready {
                game?.pounceReady = now.addingTimeInterval(1.2)
                emit("✦", count: 1, color: .yellow)
                squashVelocity += 2
                PetBrain.played(&needs, amount: 0.05)
            }
            return
        }
        let dx = dot.x - x
        let area = groundSpan()
        let reachable = dot.y > y - 60 && dot.y < y + 420
        if abs(dx) < 170, dot.y - y < 250, dot.y > y - 30, dotSpeed < 240, ready {
            // Pounces from ambush.
            game?.pounceReady = now.addingTimeInterval(.random(in: 1.0...1.6))
            let landX = min(max(dot.x, area.lowerBound - 40), area.upperBound + 40)
            walkTarget = nil
            hopTo(CGPoint(x: landX, y: groundBelow(x: landX, y: y + 1)), height: max(dot.y - y, 14) + 18, duration: 0.42)
            emit("✦", count: 1, color: .yellow)
            PetBrain.played(&needs, amount: 0.05)
        } else if abs(dx) > 70, reachable {
            walkTarget = min(max(dot.x, area.lowerBound), area.upperBound)
            running = abs(dx) > 200
            arrival = .sit
        } else {
            // Got close or the dot is out of reach: does not take its eyes off it.
            walkTarget = nil
            watch(dot)
        }
    }

    /// Follows a point with its eyes (in place, alert).
    private func watch(_ point: CGPoint) {
        if topDown { heading = atan2(point.y - y, point.x - x) } else if abs(point.x - x) > 10 { face(point.x > x) }
        if [.sit, .lie, .sleep, .groom, .peck, .walk, .run].contains(action) || (action == .love && game?.phase != .wait) { setAction(.idle) }
        busyUntil = max(busyUntil, .now.addingTimeInterval(0.4))
    }
}
