import AppKit
import QuartzCore
import SwiftUI

/// Second group of events: duel, thief and two calm events (butterfly, fireflies).
/// All use the shared flow in `PetEvents.swift`: `startEncounter` → `setUp` → `…Step` every frame, `…Think` at decision time.
extension DesktopPet {
        // MARK: - Shared helpers

        /// Plays the frames on the render server (the app does not wake every frame).
    func loop(_ frames: [CGImage], fps: Double, on layer: CALayer) {
        layer.removeAnimation(forKey: "frames")
        layer.contents = frames.first
        guard frames.count > 1, fps > 0 else { return }
        let animation = CAKeyframeAnimation(keyPath: "contents")
        animation.values = frames
        animation.calculationMode = .discrete
        animation.duration = Double(frames.count) / fps
        animation.repeatCount = .infinity
        layer.add(animation, forKey: "frames")
    }

    private func place(_ actor: PetEncounter.Actor, on stage: EventStage, lift: CGFloat = 0) {
        actor.layer.position = stage.local(CGPoint(x: actor.x.rounded(), y: (actor.y + lift).rounded()))
        actor.layer.transform = CATransform3DMakeScale(actor.direction * (actor.facesRight ? 1 : -1), 1, 1)
    }

    private func appear(_ layer: CALayer) {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = 0.3
        layer.add(fade, forKey: "appear")
    }

        /// An object that falls from above and bounces slightly in place.
    private func drop(_ layer: CALayer, after delay: TimeInterval = 0) {
        let y = layer.position.y
        let fall = CAKeyframeAnimation(keyPath: "position.y")
        fall.values = [y + 60, y, y + 8, y]
        fall.keyTimes = [0, 0.55, 0.78, 1]
        fall.duration = 0.5
        fall.beginTime = CACurrentMediaTime() + delay
        fall.fillMode = .backwards
        layer.add(fall, forKey: "drop")
        if delay > 0 {
            let hidden = CABasicAnimation(keyPath: "opacity")
            hidden.fromValue = 0
            hidden.toValue = 0
            hidden.duration = delay
            layer.add(hidden, forKey: "wait")
        }
    }

        /// The wide side of the event: +1 right, −1 left.
    private func roomySide(_ event: PetEncounter) -> CGFloat {
        let span = event.span
        return (span.upperBound - event.center) >= (event.center - span.lowerBound) ? 1 : -1
    }

        /// The pet to face in the duel: a built-in one, not itself, and a walking one.
    func duelRival() -> PetDefinition? {
        BuiltinPets.all.filter { $0.id != definition.id && !$0.roams && !$0.flies }.randomElement()
    }

        // MARK: - Setup

    func setUp(_ event: PetEncounter, on stage: EventStage) -> Bool {
        let span = event.span
        let side = roomySide(event)
        switch event.kind {
        case .duel:
            guard let rival = duelRival() else { return false }
            let size = CGSize(width: rival.size.width * settings.petSize, height: rival.size.height * settings.petSize)
            let layer = stage.addSprite(size: size)
            layer.contentsGravity = .resizeAspect
            let run = rival.animation(for: rival.has(.run) ? .run : .walk).1, idle = rival.animation(for: .idle).1
            event.loops = [run.frames, idle.frames]
            event.loopSpeeds = [run.fps, idle.fps]
            var actor = PetEncounter.Actor(layer: layer, x: min(max(event.center + side * 470, span.lowerBound), span.upperBound),
                                           y: event.floor - rival.footInset * rival.scale * settings.petSize, direction: -side, size: size)
            actor.facesRight = rival.facesRight
            actor.moving = true
            loop(run.frames, fps: run.fps, on: layer)
            appear(layer)
            place(actor, on: stage)
            event.actor = actor
            event.total = 3
        case .thief:
            guard let art = PetEnemyLibrary.art(.shade) else { return false }
            let toy = settings.petFetchToy.isEmpty ? (settings.petFoundToys.randomElement() ?? "🧸") : settings.petFetchToy
            guard let image = PetEnemyLibrary.emojiImage(toy) else { return false }
                        // The pet's toy stays next to it; the thief glides in from the wide side.
            let itemX = min(max(event.center + side * 66, span.lowerBound), span.upperBound)
            let item = stage.addSprite(size: CGSize(width: 22, height: 22), smooth: true)
            item.contentsGravity = .resizeAspect
            item.contents = image
            item.position = stage.local(CGPoint(x: itemX, y: event.floor))
            drop(item)
            event.items = [PetEncounter.Item(layer: item, x: itemX, y: event.floor)]
            let layer = stage.addSprite(size: art.size, smooth: art.smooth)
            loop(art.move, fps: 7, on: layer)
            appear(layer)
            let start = min(max(event.center + side * 500, span.lowerBound), span.upperBound)
            stage.spark(at: CGPoint(x: start, y: event.floor + 24), color: .systemPurple, count: 6)
            let actor = PetEncounter.Actor(layer: layer, x: start, y: event.floor + 6, direction: -side, size: art.size)
            place(actor, on: stage)
            event.actor = actor
            event.goalX = start + side * 200
            event.speed = max(definition.runSpeed * settings.petSize * 0.72, 60)
            event.note = toy
            event.total = 1
            event.holdUntil = .now.addingTimeInterval(0.4)
        case .butterfly:
            guard let image = PetEnemyLibrary.emojiImage("🦋") else { return false }
            let layer = stage.addSprite(size: CGSize(width: 20, height: 20), smooth: true)
            layer.contentsGravity = .resizeAspect
            layer.contents = image
                        // Wing flapping: on the render server, without dealing with frames.
            let flap = CABasicAnimation(keyPath: "transform.scale.x")
            flap.fromValue = 1
            flap.toValue = 0.3
            flap.duration = 0.15
            flap.autoreverses = true
            flap.repeatCount = .infinity
            layer.add(flap, forKey: "flap")
            appear(layer)
            let actor = PetEncounter.Actor(layer: layer, x: min(max(event.center + side * 420, event.frame.minX + 20), event.frame.maxX - 20),
                                           y: min(event.floor + 380, event.frame.maxY - 40), direction: -side, size: CGSize(width: 20, height: 20))
            layer.position = stage.local(CGPoint(x: actor.x, y: actor.y))
            event.actor = actor
            event.goalX = side
            event.holdUntil = .now
        case .fireflies:
            guard let glow = Self.fireflyImage else { return false }
                        // Each wanders on its own path and blinks; all play on the render server, the app draws no frames.
            for index in 0..<7 {
                let layer = stage.addSprite(size: CGSize(width: 12, height: 12), smooth: true)
                layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
                layer.contents = glow
                let points = (0..<5).map { _ in
                    stage.local(CGPoint(x: min(max(event.center + .random(in: -240...240), event.frame.minX + 12), event.frame.maxX - 12),
                                        y: event.floor + .random(in: 26...210)))
                }
                layer.position = points[0]
                let path = CAKeyframeAnimation(keyPath: "position")
                path.values = (points + [points[0]]).map { NSValue(point: $0) }
                path.calculationMode = .cubic
                path.duration = .random(in: 9...13)
                path.repeatCount = .infinity
                layer.add(path, forKey: "wander")
                let pulse = CAKeyframeAnimation(keyPath: "opacity")
                pulse.values = [0.1, 1, 0.35, 0.95, 0.1]
                pulse.duration = .random(in: 1.7...2.8)
                pulse.repeatCount = .infinity
                pulse.timeOffset = Double(index) * 0.37
                layer.add(pulse, forKey: "pulse")
                event.items.append(PetEncounter.Item(layer: layer, x: 0, y: 0))
            }
            event.needsFrames = false
            event.holdUntil = .now
        case .collect:
            return setUpCollect(event, on: stage)
        default:
            return false
        }
        return true
    }

        /// Firefly light: a yellow-green dot, bright in the middle and dim at the edge.
    private static let fireflyImage: CGImage? = {
        let side = 36
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let colors = [CGColor(srgbRed: 1, green: 1, blue: 0.75, alpha: 1), CGColor(srgbRed: 0.85, green: 1, blue: 0.3, alpha: 0.55),
                      CGColor(srgbRed: 0.7, green: 1, blue: 0.2, alpha: 0)] as CFArray
        guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 0.35, 1]) else { return nil }
        let center = CGPoint(x: side / 2, y: side / 2)
        context.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: CGFloat(side) / 2, options: [])
        return context.makeImage()
    }()

        // MARK: - Duel

        /// Phases: 0 opponent approaches, 1 face-off, 2 move, 3 recovery. First to score three wins; nobody gets hurt.
    func duelStep(_ event: PetEncounter, _ stage: EventStage, _ dt: TimeInterval, _ now: Date) {
        guard var rival = event.actor else { return }
        let side: CGFloat = rival.x >= x ? 1 : -1
        let gap = (size.width + rival.size.width) * 0.42 + 14
        let elapsed = now.timeIntervalSince(event.phaseStart)
        rival.direction = -side
        if abs(rival.knock) > 4 {
            rival.x = min(max(rival.x + rival.knock * CGFloat(dt), event.frame.minX + 20), event.frame.maxX - 20)
            rival.knock *= CGFloat(pow(0.004, dt))
        } else {
            rival.knock = 0
        }
        var lift: CGFloat = 0
        if let hop = rival.hopStart {
            let t = now.timeIntervalSince(hop)
            if t < 0.4 { lift = 20 * CGFloat(sin(.pi * t / 0.4)) } else { rival.hopStart = nil }
        }
        func setMoving(_ moving: Bool) {
            guard moving != rival.moving, event.loops.count == 2 else { return }
            rival.moving = moving
            loop(event.loops[moving ? 0 : 1], fps: event.loopSpeeds[moving ? 0 : 1], on: rival.layer)
        }
        switch event.phase {
        case 0:
            let target = x + side * gap
            if abs(rival.x - target) > 6 {
                setMoving(true)
                rival.x += (target > rival.x ? 1 : -1) * min(130 * CGFloat(dt), abs(target - rival.x))
            } else if leap == nil, !airborne, walkTarget == nil {
                setMoving(false)
                event.enter(1)
            }
        case 1:
            if elapsed > 0.9 {
                                // Both are thrown at once.
                event.attackStart = now
                event.struck = false
                setAction(definition.has(.trick) ? .trick : (definition.has(.run) ? .run : .idle))
                squashVelocity -= 0.9
                let lunge = CAKeyframeAnimation(keyPath: "transform.translation.x")
                lunge.values = [0, side * 7, -side * 17, 0]
                lunge.keyTimes = [0, 0.22, 0.45, 1]
                lunge.duration = 0.46
                rival.layer.add(lunge, forKey: "lunge")
                event.enter(2)
            }
        case 2:
            if elapsed >= 0.2, !event.struck {
                event.struck = true
                stage.spark(at: CGPoint(x: (x + rival.x) / 2, y: event.floor + min(size.height, rival.size.height) * 0.5), color: .white, count: 7)
                                // The brave pet wins a bit more often.
                if Double.random(in: 0..<1) < 0.55 + definition.personality.courage * 0.25 {
                    event.caught += 1
                    rival.knock = side * 260
                    rival.hopStart = now
                    emit("✦", count: 1, color: .yellow)
                } else {
                    event.rivalScore += 1
                    event.note = "hit"
                }
            }
            if elapsed >= 0.46 {
                event.attackStart = nil
                setAction(.idle)
                if event.note == "hit" {
                                    // The opponent scored: the pet is knocked back.
                    event.note = ""
                    emit("!", count: 1, color: .white)
                    if !crawls {
                        hopTo(CGPoint(x: inside(x - side * 70, event), y: event.floor), height: 28, duration: 0.4)
                        setAction(.scared)
                    } else {
                        squashVelocity += 2
                    }
                }
                event.enter(3)
            }
        default:
            if elapsed > 0.9 {
                if event.caught >= 3 || event.rivalScore >= 3 {
                    place(rival, on: stage, lift: lift)
                    event.actor = rival
                    endDuel(event, stage)
                    return
                }
                event.enter(0)
            }
        }
        place(rival, on: stage, lift: lift)
        event.actor = rival
    }

    private func endDuel(_ event: PetEncounter, _ stage: EventStage) {
        guard var rival = event.actor else { return }
        let won = event.caught >= 3
        let side: CGFloat = rival.x >= x ? 1 : -1
                // The opponent leaves the scene: running if it lost, slowly if it won.
        rival.direction = side
        rival.layer.transform = CATransform3DMakeScale(rival.direction * (rival.facesRight ? 1 : -1), 1, 1)
        if event.loops.count == 2 { loop(event.loops[0], fps: event.loopSpeeds[0] * (won ? 1.4 : 0.8), on: rival.layer) }
        let duration = won ? 1.3 : 2.4
        let from = rival.layer.position
        let to = CGPoint(x: from.x + side * (won ? 620 : 360), y: from.y)
        let leave = CABasicAnimation(keyPath: "position")
        leave.fromValue = NSValue(point: from)
        leave.toValue = NSValue(point: to)
        leave.duration = duration
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.beginTime = duration * 0.6
        fade.duration = duration * 0.4
        let group = CAAnimationGroup()
        group.animations = [leave, fade]
        group.duration = duration
        rival.layer.position = to
        rival.layer.opacity = 0
        rival.layer.add(group, forKey: "leave")
        event.actor = nil
        finishEncounter(event, message: won ? String(localized: "Duel won!") : String(localized: "The rival won this time"), happy: won, linger: duration)
    }

    func duelThink(_ event: PetEncounter, _ now: Date) {
        guard let rival = event.actor else { return }
        if event.phase == 2 {
            walkTarget = nil
            crawlTarget = nil
            return
        }
        gaze(at: CGPoint(x: rival.x, y: event.floor + rival.size.height * 0.5))
    }

        // MARK: - Thief

        /// Phases: 0 thief glides toward the toy, 1 grabs it and flees (the pet chases), 2 toy on the ground (the pet goes and gets it).
    func thiefStep(_ event: PetEncounter, _ stage: EventStage, _ dt: TimeInterval, _ now: Date) {
        if now.timeIntervalSince(event.started) > 40 {
            endEncounter()
            return
        }
        guard var thief = event.actor, !event.items.isEmpty else {
            return
        }
        thief.clock += dt
        let bob = CGFloat(sin(thief.clock * 3)) * 4
        var item = event.items[0]
        switch event.phase {
        case 0:
            let dx = item.x - thief.x
            thief.direction = dx >= 0 ? 1 : -1
            if abs(dx) > 6 {
                thief.x += thief.direction * min(85 * CGFloat(dt), abs(dx))
            } else {
                                // Grabbed it: flees in the direction it came from.
                item.carried = true
                thief.direction = event.goalX >= thief.x ? 1 : -1
                emit("!", count: 2, color: .yellow)
                event.enter(1)
            }
        default:
            thief.x += thief.direction * event.speed * CGFloat(dt)
            if (thief.direction > 0 && thief.x >= event.goalX) || (thief.direction < 0 && thief.x <= event.goalX) || thief.x < event.frame.minX - 40 || thief.x > event.frame.maxX + 40 {
                                // Got away (the toy is not really lost; it just belongs to the thief for this round).
                stage.spark(at: CGPoint(x: thief.x, y: thief.y + 20), color: .systemPurple, count: 6)
                stage.poof(thief.layer)
                stage.poof(item.layer)
                event.actor = nil
                event.items = []
                finishEncounter(event, message: String(localized: "The thief got away"), happy: false)
                return
            }
                        // Catches it if it is on top at the end of the leap or caught up while running.
            let landed = event.pounced && leap == nil && !airborne
            if landed { event.pounced = false }
            if (landed && abs(thief.x - x) < 46) || (leap == nil && abs(thief.x - x) < 18 && abs(y - event.floor) < 30) {
                catchThief(event)
                return
            }
        }
        if item.carried {
            item.x = thief.x - thief.direction * 4
            item.y = thief.y + 10 + bob
            item.layer.position = stage.local(CGPoint(x: item.x.rounded(), y: item.y.rounded()))
        }
        event.items[0] = item
        place(thief, on: stage, lift: bob)
        event.actor = thief
    }

    private func catchThief(_ event: PetEncounter) {
        guard let thief = event.actor, !event.items.isEmpty, let stage else { return }
        stage.spark(at: CGPoint(x: thief.x, y: thief.y + thief.size.height * 0.4), color: .white, count: 8)
        stage.poof(thief.layer)
        event.actor = nil
                // The toy falls to the ground.
        var item = event.items[0]
        item.carried = false
        item.x = min(max(thief.x, event.frame.minX + 20), event.frame.maxX - 20)
        item.y = event.floor
        item.layer.position = stage.local(CGPoint(x: item.x.rounded(), y: item.y))
        drop(item.layer)
        event.items[0] = item
        event.caught = 1
        event.pounced = false
        event.holdUntil = .now.addingTimeInterval(0.5)
        emit("✦", count: 2, color: .yellow)
        squashVelocity += 1.6
        event.enter(2)
    }

    func thiefThink(_ event: PetEncounter, _ now: Date) {
        guard let item = event.items.first else { return }
        switch event.phase {
        case 0:
                        // Has not noticed yet; turns to look when the thief gets close.
            if let thief = event.actor, abs(thief.x - item.x) < 150 { gaze(at: CGPoint(x: thief.x, y: thief.y)) } else { gaze(at: CGPoint(x: x + (facingRight ? 40 : -40), y: y)) }
        case 1:
            guard let thief = event.actor else { return }
            if crawls {
                let point = CGPoint(x: thief.x, y: thief.y + thief.size.height * 0.4)
                if hypot(point.x - x, point.y - y) < 38 {
                    catchThief(event)
                } else {
                    crawlTarget = point
                    running = true
                    pauseUntil = .distantPast
                    arrival = .fight
                }
                return
            }
            let dx = thief.x - x
            if abs(dx) < (definition.flies ? 320 : 120), now >= event.cooldown {
                let time = definition.flies ? min(max(Double(abs(dx)) / 380, 0.4), 0.8) : 0.4
                event.cooldown = now.addingTimeInterval(time + 0.5)
                event.pounced = true
                hopTo(CGPoint(x: inside(thief.x + thief.direction * event.speed * CGFloat(time) * 0.9, event), y: event.floor),
                      height: definition.flies ? 44 : 24, duration: time)
            } else {
                walkTarget = inside(thief.x, event)
                running = true
                arrival = .fight
            }
        default:
                        // Goes and picks up its toy.
            let distance = crawls ? hypot(item.x - x, event.floor + size.height * 0.4 - y) : abs(item.x - x)
            if distance < (crawls ? 30 : 16) {
                stage?.poof(item.layer)
                event.items = []
                emit("♥", count: 2, color: .pink)
                finishEncounter(event, message: String(localized: "Toy rescued: \(event.note)"), happy: true)
            } else if crawls {
                crawlTarget = CGPoint(x: item.x, y: event.floor + size.height * 0.4)
                running = false
                pauseUntil = .distantPast
                arrival = .fight
            } else {
                walkTarget = inside(item.x, event)
                running = distance > 200
                arrival = .fight
            }
        }
    }

        // MARK: - Calm events

        /// Butterfly: 0 arrives, 1 circles around the pet, 2 lands on its head, 3 stays on its head, 4 flies away.
    func butterflyStep(_ event: PetEncounter, _ stage: EventStage, _ dt: TimeInterval, _ now: Date) {
        guard var fly = event.actor else { return }
        fly.clock += dt
        let body = bodyRect
        let head = CGPoint(x: body.midX, y: body.maxY + 2)
        let elapsed = now.timeIntervalSince(event.phaseStart)
        let step = CGFloat(dt)
        func approach(_ target: CGPoint, rate: CGFloat) {
            fly.x += (target.x - fly.x) * min(1, step * rate)
            fly.y += (target.y - fly.y) * min(1, step * rate)
        }
        switch event.phase {
        case 0:
            let target = CGPoint(x: head.x + 60 * CGFloat(sin(fly.clock * 1.3)), y: head.y + 70 + 24 * CGFloat(sin(fly.clock * 2.1)))
            let distance = hypot(target.x - fly.x, target.y - fly.y)
            if distance < 16 || elapsed > 7 {
                event.enter(1)
            } else {
                fly.x += (target.x - fly.x) / distance * 120 * step
                fly.y += (target.y - fly.y) / distance * 120 * step + CGFloat(sin(fly.clock * 9)) * 0.6
            }
        case 1:
            approach(CGPoint(x: head.x + 68 * CGFloat(cos(fly.clock * 1.5)), y: head.y + 44 + 24 * CGFloat(sin(fly.clock * 2.6))), rate: 3)
            if elapsed > 5 { event.enter(2) }
        case 2:
            approach(head, rate: 4)
            if hypot(head.x - fly.x, head.y - fly.y) < 4 || elapsed > 3 {
                emit("♥", count: 1, color: .pink)
                event.enter(3)
            }
        case 3:
            fly.x = head.x
            fly.y = head.y
            if elapsed > 4 { event.enter(4) }
        default:
            fly.x += event.goalX * 80 * step + CGFloat(sin(fly.clock * 5)) * 30 * step
            fly.y += 130 * step
            if elapsed > 2.4 {
                stage.poof(fly.layer)
                event.actor = nil
                finishEncounter(event, message: String(localized: "A butterfly stopped by"), happy: true)
                return
            }
        }
        fly.layer.position = stage.local(CGPoint(x: fly.x.rounded(), y: fly.y.rounded()))
        event.actor = fly
    }

        /// Fireflies play on their own; here it is only closed when the time is up.
    func firefliesStep(_ event: PetEncounter, _ now: Date) {
        guard now.timeIntervalSince(event.started) > 16 else { return }
        for item in event.items { stage?.poof(item.layer) }
        event.items = []
        finishEncounter(event, message: String(localized: "The fireflies have gone"), happy: true)
    }

        /// In calm events the pet does not run around: it sits and watches what happens.
    func calmThink(_ event: PetEncounter, _ now: Date) {
        walkTarget = nil
        crawlTarget = nil
        if let fly = event.actor, event.phase < 2 || event.phase == 4 {
            if topDown { heading = atan2(fly.y - y, fly.x - x) } else if abs(fly.x - x) > 12 { face(fly.x > x) }
            if action != .idle, now >= busyUntil { setAction(.idle) }
        } else if !crawls, action != .sit, now >= busyUntil {
                        // Sits still while the butterfly is on its head and while the fireflies roam.
            set(.sit, for: 1.5)
        }
    }
}
