import AppKit
import QuartzCore
import SwiftUI

/// Games played with the pet. None is specific to a particular pet: the object used in each
/// (fetched, chased, reward, collected) can be replaced with an emoji from Settings › Pet › Games.
nonisolated enum PetGameKind: String, CaseIterable, Identifiable {
    case fetch, chase, treat, collect, tag

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .fetch: "arrow.uturn.backward.circle.fill"
        case .chase: "scope"
        case .treat: "gift.fill"
        case .collect: "circle.grid.2x2.fill"
        case .tag: "figure.run"
        }
    }

    /// Ready-made suggestions for games whose object can be changed (tag has no object).
    var suggestions: [String] {
        switch self {
        case .fetch: ["🎾", "⚽", "🧶", "🥏", "🦴", "🧸", "🪀", "🏀", "🍎", "🧦", "🦆", "🎈"]
        case .chase: ["🔴", "🪶", "🦋", "🐭", "🪰", "✨", "🐟", "💡", "🐞", "🍃", "⭐", "🎈"]
        case .treat: ["🦴", "🍎", "🥕", "🐟", "🍪", "🧀", "🍖", "🌰", "🍓", "🥜", "🍌", "🫐"]
        case .collect: ["💎", "⭐", "🍎", "🪙", "🌸", "🍄", "🥚", "🎁", "🍂", "🐚", "🔔", "🧩"]
        case .tag: []
        }
    }
}

extension PetGameKind {
    @MainActor var title: String {
        switch self {
        case .fetch: String(localized: "Fetch")
        case .chase: String(localized: "Chase")
        case .treat: String(localized: "Treat")
        case .collect: String(localized: "Collect")
        case .tag: String(localized: "Tag")
        }
    }

    @MainActor var caption: String {
        switch self {
        case .fetch: String(localized: "It drops in front of your pet, which brings it to your pointer. Grab it and throw it again.")
        case .chase: String(localized: "It follows your pointer and your pet runs after it, pouncing when it slows down.")
        case .treat: String(localized: "It falls from your pointer and your pet walks over to enjoy it.")
        case .collect: String(localized: "A handful scatter along the bottom of the screen and your pet gathers them all.")
        case .tag: String(localized: "Touch your pet with the pointer and it’s it: now it chases your pointer. When it tags you, run after it again.")
        }
    }

    /// The object used in this game ("" = our own drawing).
    @MainActor var item: String {
        get {
            let settings = AppSettings.shared
            switch self {
            case .fetch: return settings.petFetchToy
            case .chase: return settings.petChaseToy
            case .treat: return settings.petTreatToy
            case .collect: return settings.petCollectToy
            case .tag: return ""
            }
        }
        nonmutating set {
            let settings = AppSettings.shared
            switch self {
            case .fetch: settings.petFetchToy = newValue
            case .chase: settings.petChaseToy = newValue
            case .treat: settings.petTreatToy = newValue
            case .collect: settings.petCollectToy = newValue
            case .tag: break
            }
        }
    }

    /// The default shown when no object is chosen (and used in collecting).
    var defaultItem: String {
        switch self {
        case .fetch: "🎾"
        case .chase: "🔴"
        case .treat: "🦴"
        case .collect: "💎"
        case .tag: ""
        }
    }
}

/// Tag: first the user is "it" (the pet runs away from the pointer); when the pointer touches the pet, being "it" passes to the pet
/// and it chases the pointer. When it touches, it switches again.
struct TagGame {
    var petIsIt = false
    var started = Date.now
    var swaps = 0
    var graceUntil = Date.now.addingTimeInterval(0.8)
    var lastPointer = CGPoint.zero
    var lastMoved = Date.now
    var taunt = Date.now.addingTimeInterval(1.5)
}

extension DesktopPet {
    /// Whether a game is running (toy games, tag, collecting).
    var playing: Bool { game != nil || tag != nil || encounter?.kind == .collect }

    func play(_ kind: PetGameKind) {
        switch kind {
        case .fetch: startGame(.ball)
        case .chase: startGame(.laser)
        case .treat: startGame(.treat)
        case .collect: startEncounter(.collect)
        case .tag: startTag()
        }
    }

    // MARK: - Tag

    func startTag() {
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
        tag = TagGame(lastPointer: pointer)
        emit("!", count: 1, color: .yellow)
        busyUntil = .now
        Self.log.debug("game started: tag")
    }

    /// If tag is running, it controls the pet (returns true).
    func tagThink(_ now: Date) -> Bool {
        guard var state = tag else { return false }
        let mouse = pointer
        if hypot(mouse.x - state.lastPointer.x, mouse.y - state.lastPointer.y) > 3 {
            state.lastPointer = mouse
            state.lastMoved = now
        }
        // Played enough, the pet got tired or the user isn't interested: the game ends on its own.
        if now.timeIntervalSince(state.started) > 55 || state.swaps >= 6 || now.timeIntervalSince(state.lastMoved) > 12 || needs.tired > 0.92 {
            endGame()
            return false
        }
        tag = state
        // If the pet is "it" and touched the pointer, roles switch (checked every frame too: it can touch while jumping).
        if tagStep(now) { return true }
        let body = bodyRect
        let dx = mouse.x - x
        if !crawls { guard leap == nil, !airborne, pose == .upright else { tag = state; return true } }
        if now < state.graceUntil {
            walkTarget = nil
            crawlTarget = nil
            if topDown { heading = atan2(mouse.y - y, mouse.x - x) } else if abs(dx) > 8 { face(dx > 0) }
            tag = state
            return true
        }
        if !state.petIsIt {
            if body.insetBy(dx: -6, dy: -6).contains(mouse) {
                // Caught: it is startled for a moment, then it chases.
                state.petIsIt = true
                state.swaps += 1
                state.graceUntil = now.addingTimeInterval(1.1)
                walkTarget = nil
                crawlTarget = nil
                emit("!", count: 1, color: .yellow)
                squashVelocity -= 1.2
                setAction(.idle)
                PetBrain.played(&needs, amount: 0.06)
            } else if crawls {
                if hypot(mouse.x - x, mouse.y - y) < 300 {
                    let angle = atan2(y - mouse.y, x - mouse.x)
                    crawlTarget = clamped(CGPoint(x: x + cos(angle) * 220, y: y + sin(angle) * 220), to: crawlArea(around: CGPoint(x: x, y: y)))
                    running = true
                    pauseUntil = .distantPast
                    arrival = .fight
                } else {
                    crawlTarget = nil
                    if topDown { heading = atan2(mouse.y - y, mouse.x - x) }
                }
            } else if abs(dx) < 300, mouse.y > y - 80, mouse.y < y + 360 {
                let area = groundSpan()
                let away: CGFloat = dx >= 0 ? -1 : 1
                let target = x + away * 220
                if target < area.lowerBound + 10 || target > area.upperBound - 10 {
                    if abs(dx) < 160 {
                        // Cornered: jumps over the pointer to the other side.
                        let landing = min(max(mouse.x - away * 240, area.lowerBound), area.upperBound)
                        hopTo(CGPoint(x: landing, y: y), height: 72, duration: 0.6)
                    } else {
                        walkTarget = nil
                        face(dx > 0)
                    }
                } else {
                    walkTarget = target
                    running = true
                    arrival = .fight
                }
            } else {
                // Pointer far away: looks, and now and then jumps to call it.
                walkTarget = nil
                if abs(dx) > 8 { face(dx > 0) }
                if now >= state.taunt {
                    state.taunt = now.addingTimeInterval(.random(in: 1.6...2.6))
                    hopTo(CGPoint(x: x, y: y), height: 16, duration: 0.3)
                } else if action != .idle {
                    setAction(.idle)
                }
            }
        } else if crawls {
            crawlTarget = mouse
            running = true
            pauseUntil = .distantPast
            arrival = .fight
        } else {
            let area = groundSpan()
            let target = min(max(mouse.x, area.lowerBound), area.upperBound)
            let above = mouse.y - (y + size.height * 0.5)
            if abs(target - x) < 44, above > 30, above < 320 {
                // Pointer right on top of it: jumps and touches it.
                hopTo(CGPoint(x: target, y: y), height: above + 8, duration: 0.45)
            } else if abs(target - x) > 14 {
                walkTarget = target
                running = abs(target - x) > 120
                arrival = .fight
            } else {
                walkTarget = nil
                if action != .idle { setAction(.idle) }
            }
        }
        tag = state
        return true
    }

    /// Every frame: whether the pet, while "it", touched the pointer. If it did, being "it" passes to the user (returns true).
    @discardableResult
    func tagStep(_ now: Date) -> Bool {
        guard var state = tag, state.petIsIt, now >= state.graceUntil else { return false }
        let mouse = pointer, body = bodyRect
        guard hypot(mouse.x - body.midX, mouse.y - body.midY) < 30 + size.width * 0.2 else { return false }
        state.petIsIt = false
        state.swaps += 1
        state.graceUntil = now.addingTimeInterval(0.9)
        tag = state
        emit("♥", count: 1, color: .pink)
        PetBrain.played(&needs, amount: 0.08)
        walkTarget = nil
        crawlTarget = nil
        if !crawls, leap == nil, !airborne, pose == .upright { hopTo(CGPoint(x: x, y: y), height: 26, duration: 0.36) }
        return true
    }

    // MARK: - Collecting

    /// Objects scattered on the ground; the pet starts from the nearest and collects them all.
    func setUpCollect(_ event: PetEncounter, on stage: EventStage) -> Bool {
        let emoji = settings.petCollectToy.isEmpty ? PetGameKind.collect.defaultItem : settings.petCollectToy
        guard let image = PetEnemyLibrary.emojiImage(emoji) else { return false }
        let low = max(event.frame.minX + 30, event.center - 400), high = min(event.frame.maxX - 30, event.center + 400)
        var spots: [CGFloat] = []
        var attempts = 0
        while spots.count < 6, attempts < 200 {
            attempts += 1
            let candidate = CGFloat.random(in: low...max(high, low + 1))
            if abs(candidate - event.center) > 50, spots.allSatisfy({ abs($0 - candidate) > 54 }) { spots.append(candidate) }
        }
        guard !spots.isEmpty else { return false }
        for (index, spot) in spots.enumerated() {
            let layer = stage.addSprite(size: CGSize(width: 20, height: 20), smooth: true)
            layer.contentsGravity = .resizeAspect
            layer.contents = image
            layer.position = stage.local(CGPoint(x: spot.rounded(), y: event.floor))
            let y = layer.position.y
            let fall = CAKeyframeAnimation(keyPath: "position.y")
            fall.values = [y + 220, y, y + 10, y]
            fall.keyTimes = [0, 0.6, 0.8, 1]
            fall.duration = 0.55
            fall.beginTime = CACurrentMediaTime() + Double(index) * 0.12
            fall.fillMode = .backwards
            layer.add(fall, forKey: "drop")
            event.items.append(PetEncounter.Item(layer: layer, x: spot, y: event.floor))
        }
        event.total = spots.count
        event.holdUntil = .now.addingTimeInterval(1.1)
        return true
    }

    func collectStep(_ event: PetEncounter, _ stage: EventStage, _ now: Date) {
        if event.items.isEmpty {
            finishEncounter(event, message: String(localized: "Collected: \(event.caught)"), happy: true)
        } else if now.timeIntervalSince(event.started) > 45 {
            for item in event.items { stage.poof(item.layer) }
            event.items = []
            finishEncounter(event, message: String(localized: "Collected: \(event.caught)"), happy: event.caught > 0)
        }
    }

    func collectThink(_ event: PetEncounter, _ now: Date) {
        let height = event.floor + size.height * 0.4
        guard let index = event.items.indices.min(by: { abs(event.items[$0].x - x) < abs(event.items[$1].x - x) }) else { return }
        let item = event.items[index]
        let distance = crawls ? hypot(item.x - x, height - y) : abs(item.x - x)
        if distance < (crawls ? 28 : 14) {
            stage?.spark(at: CGPoint(x: item.x, y: event.floor + 10), color: .systemYellow, count: 4)
            stage?.poof(item.layer)
            event.items.remove(at: index)
            event.caught += 1
            event.holdUntil = now.addingTimeInterval(0.22)
            walkTarget = nil
            crawlTarget = nil
            squashVelocity += 1.4
            PetBrain.played(&needs, amount: 0.04)
        } else if crawls {
            crawlTarget = CGPoint(x: item.x, y: height)
            running = true
            pauseUntil = .distantPast
            arrival = .fight
        } else if definition.flies, distance > 220, now >= event.cooldown {
            event.cooldown = now.addingTimeInterval(1.2)
            hopTo(CGPoint(x: inside(item.x, event), y: event.floor), height: 50, duration: min(max(Double(distance) / 340, 0.5), 1.1))
        } else {
            walkTarget = inside(item.x, event)
            running = distance > 90
            arrival = .fight
        }
    }
}
