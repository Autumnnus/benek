import AppKit
import QuartzCore
import SwiftUI

/// Event types. The ambush is in `PetRaid.swift`; these are the short, calm ones: bug hunt, treasure, star shower.
/// All use the same stage as the ambush (`EventStage`: a single transparent window with layers inside), are only watched, and
/// follow the same rules: off by default; they do not start during video, games, full screen, calls or while typing.
nonisolated enum PetEventKind: String, CaseIterable, Identifiable {
    case raid, bugHunt, treasure, stars, duel, thief, butterfly, fireflies
    /// Not an event but a game: the user starts it, but it plays on the same stage (see PetGames.swift).
    case collect

    var id: String { rawValue }

    /// Events that can happen on their own (games excluded).
    static let events: [PetEventKind] = [.raid, .bugHunt, .treasure, .stars, .duel, .thief, .butterfly, .fireflies]

    var symbol: String {
        switch self {
        case .raid: "shield.lefthalf.filled"
        case .bugHunt: "ladybug.fill"
        case .treasure: "shippingbox.fill"
        case .stars: "sparkles"
        case .duel: "figure.fencing"
        case .thief: "eye.slash.fill"
        case .butterfly: "leaf.fill"
        case .fireflies: "moon.stars.fill"
        case .collect: "circle.grid.2x2.fill"
        }
    }

    /// Calm event: the pet does not run around, only watches.
    var calm: Bool { self == .butterfly || self == .fireflies }
}

extension PetEventKind {
    @MainActor var title: String {
        switch self {
        case .raid: String(localized: "Raid")
        case .bugHunt: String(localized: "Bug Hunt")
        case .treasure: String(localized: "Treasure")
        case .stars: String(localized: "Star Shower")
        case .duel: String(localized: "Duel")
        case .thief: String(localized: "Thief")
        case .butterfly: String(localized: "Butterfly")
        case .fireflies: String(localized: "Fireflies")
        case .collect: String(localized: "Collect")
        }
    }
}

/// Small drawings for events (chest, star): generated from a letter grid, one cell is 2 points on screen.
enum PetEventArt {
    static let cell: CGFloat = 2

    private static let palette: [Character: (CGFloat, CGFloat, CGFloat)] = [
        "o": (0.24, 0.13, 0.06), "b": (0.62, 0.37, 0.16), "d": (0.47, 0.27, 0.11), "g": (0.96, 0.76, 0.22),
        "y": (1.0, 0.86, 0.25), "Y": (1.0, 0.95, 0.62), "W": (1.0, 1.0, 1.0), "k": (0.1, 0.06, 0.04), "s": (0.72, 0.5, 0.08),
    ]

    static let chestClosed = image([
        "................",
        "...oooooooooo...",
        "..obbbbbbbbbbo..",
        ".obbgbbbbbbgbbo.",
        "obbbgbbbbbbgbbbo",
        "obbbgbbbbbbgbbbo",
        "oooooooggooooooo",
        "odddgddgygdgdddo",
        "odddgddgkgdgdddo",
        "odddgdddgddgdddo",
        "odddgddddddgdddo",
        "odddgddddddgdddo",
        "oooooooooooooooo",
    ])

    static let chestOpen = image([
        "..oooooooooooo..",
        ".obbgbbbbbbgbbo.",
        ".obbgbbbbbbgbbo.",
        "..oooooooooooo..",
        "..oyyYYYYYYyyo..",
        ".oyyYYWWWWYYyyo.",
        "oooooooooooooooo",
        "odddgddgygdgdddo",
        "odddgddgkgdgdddo",
        "odddgdddgddgdddo",
        "odddgddddddgdddo",
        "odddgddddddgdddo",
        "oooooooooooooooo",
    ])

    static let stars = [
        image([
            "....s....",
            "...sys...",
            "...sys...",
            ".ssyYyss.",
            "syyYWYyys",
            ".ssyYyss.",
            "...sys...",
            "...sys...",
            "....s....",
        ]),
        image([
            ".........",
            "....s....",
            "...sys...",
            "..syYys..",
            ".syYWYys.",
            "..syYys..",
            "...sys...",
            "....s....",
            ".........",
        ]),
    ].compactMap { $0 }

    /// On-screen size of the drawing (points).
    static func size(of image: CGImage) -> CGSize {
        CGSize(width: CGFloat(image.width) * cell, height: CGFloat(image.height) * cell)
    }

    private static func image(_ rows: [String]) -> CGImage? {
        let width = rows.map(\.count).max() ?? 0, height = rows.count
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        for (row, line) in rows.enumerated() {
            for (column, character) in line.enumerated() {
                guard let color = palette[character] else { continue }
                context.setFillColor(CGColor(srgbRed: color.0, green: color.1, blue: color.2, alpha: 1))
                context.fill(CGRect(x: column, y: height - 1 - row, width: 1, height: 1))
            }
        }
        return context.makeImage()
    }
}

/// Toys that come out of the chest: found ones are stored in settings, and can be used in place of the ball in the fetch game.
enum PetTreasure {
    static let toys = ["🧶", "⚽", "🎈", "🧸", "🪀", "🥏", "🏀", "🦆", "🦴", "🍎", "🧦", "👟", "🪙", "🏐", "🥎", "🎾"]

    /// A toy not yet found; nil if all have been found.
    static func nextNew() -> String? {
        let found = Set(AppSettings.shared.petFoundToys)
        return toys.filter { !found.contains($0) }.randomElement()
    }

    /// Adds the toy to the collection and makes it the fetch toy.
    static func collect(_ toy: String) {
        let settings = AppSettings.shared
        if !settings.petFoundToys.contains(toy) { settings.petFoundToys.append(toy) }
        settings.petFetchToy = toy
    }
}

/// Short ongoing event (bug hunt, treasure or star shower). Class: nested calls change its state.
final class PetEncounter {
    struct Bug {
        let layer: CALayer
        let art: PetEnemyArt
        var x: CGFloat
        var direction: CGFloat
        var speed: CGFloat = 150
        var moving = true
        var stateUntil: Date
        /// How many times it was missed: catching gets easier as it increases (so the event does not drag on).
        var misses = 0
        var clock: TimeInterval = 0
        var fleeing = false
    }

    struct Chest {
        let layer: CALayer
        let x: CGFloat
        var digStart: Date?
        var digs = 0
        var opened = false
    }

    struct Star {
        let layer: CALayer
        var x: CGFloat
        var y: CGFloat
        let vx: CGFloat
        let vy: CGFloat
        var clock: TimeInterval = 0
    }

    let kind: PetEventKind
    let started = Date.now
    let frame: CGRect
    let floor: CGFloat
    /// Where the event revolves: the point the pet started from.
    let center: CGFloat
    var holdUntil: Date
    var cooldown = Date.distantPast
    var caught = 0
    var total = 0

    var bug: Bug?
    var bugsLeft = 0
    var nextSpawn = Date.now
    /// The pet jumped onto the bug; on landing, it is checked whether it caught it.
    var pounced = false

    var chest: Chest?

    var stars: [Star] = []
    /// Upcoming stars: how many seconds after the start, at which x.
    var starQueue: [(at: TimeInterval, x: CGFloat)] = []

    /// The other character on stage: the opponent in a duel, the thief, the butterfly (see PetEventsMore.swift).
    struct Actor {
        let layer: CALayer
        var x: CGFloat
        var y: CGFloat
        /// +1 facing right, −1 facing left.
        var direction: CGFloat
        let size: CGSize
        /// Whether its drawing faces right.
        var facesRight = true
        var clock: TimeInterval = 0
        /// Knockback speed and start of the leap.
        var knock: CGFloat = 0
        var hopStart: Date?
        var moving = false
    }

    /// An object on the ground: the toy the thief stole, things to collect.
    struct Item {
        let layer: CALayer
        var x: CGFloat
        var y: CGFloat
        var carried = false
    }

    var actor: Actor?
    var items: [Item] = []
    /// The other character's frame loops (run, stand) and speeds.
    var loops: [[CGImage]] = []
    var loopSpeeds: [Double] = []
    /// Where the character is going / its direction and speed (depending on the event).
    var goalX: CGFloat = 0
    var speed: CGFloat = 0
    /// The event's own phase (each event gives it its own meaning) and the moment that phase started.
    var phase = 0
    var phaseStart = Date.now
    var rivalScore = 0
    /// The pet's move: pulling back and lunging that needs no drawing (`attackThrust`).
    var attackStart: Date?
    var struck = false
    /// A calm closing instead of the pet's joy at the end of the event.
    var note = ""
    /// Is a step needed every frame (no for self-playing ones like fireflies).
    var needsFrames = true

    func enter(_ phase: Int) {
        self.phase = phase
        phaseStart = .now
    }

    init(kind: PetEventKind, frame: CGRect, center: CGFloat, holdUntil: Date) {
        self.kind = kind
        self.frame = frame
        floor = frame.minY
        self.center = center
        self.holdUntil = holdUntil
    }

    /// Horizontal range the event plays in.
    var span: ClosedRange<CGFloat> {
        let low = max(frame.minX + 24, center - 520), high = min(frame.maxX - 24, center + 520)
        return low...max(high, low + 1)
    }
}

extension DesktopPet {
    // MARK: - Which events are on

    func eventEnabled(_ kind: PetEventKind) -> Bool {
        guard settings.petEventsEnabled else { return false }
        switch kind {
        case .raid: return settings.petRaidsEnabled && !raidRoster.isEmpty
        case .bugHunt: return settings.petBugHuntEnabled && PetEnemyLibrary.art(.bug) != nil
        case .treasure: return settings.petTreasureEnabled && PetEventArt.chestClosed != nil
        case .stars: return settings.petStarsEnabled && !PetEventArt.stars.isEmpty
        case .duel: return settings.petDuelEnabled && duelRival() != nil
        case .thief: return settings.petThiefEnabled && PetEnemyLibrary.art(.shade) != nil
        case .butterfly: return settings.petButterflyEnabled
        case .fireflies: return settings.petFirefliesEnabled
        case .collect: return false
        }
    }

    var enabledEvents: [PetEventKind] { PetEventKind.events.filter(eventEnabled) }

    /// Is an event ongoing (ambush included).
    var eventRunning: Bool { raid != nil || encounter != nil }

    /// Manual start (Settings, right-click menu).
    func startEvent(_ kind: PetEventKind) {
        if kind == .raid { startRaid() } else { startEncounter(kind) }
    }

    /// Immediately ends the ongoing event (whichever it is).
    func endEvent() {
        endEncounter()
        endRaid()
    }

    // MARK: - Start / end

    func startEncounter(_ kind: PetEventKind) {
        // It does not start even manually while there is full-screen content on any screen.
        guard kind != .raid, let panel, !eventRunning, !hiding, !hiddenForFullscreen, seenFullscreen.isEmpty, fullscreenDisplays.isEmpty else { return }
        endGame(quietly: true)
        endHiding()
        homeTask?.cancel()
        if atHome { leaveHome() }
        wake()
        activity = nil
        walkTarget = nil
        crawlTarget = nil
        if pose != .upright { letGo() }

        let body = bodyRect
        let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: body.midX, y: body.midY)) } ?? NSScreen.main ?? NSScreen.screens[0]
        let frame = screen.visibleFrame
        let event = PetEncounter(kind: kind, frame: frame, center: min(max(body.midX, frame.minX + 60), frame.maxX - 60), holdUntil: .now.addingTimeInterval(0.7))
        let stage = EventStage(screen: screen)
        switch kind {
        case .bugHunt:
            event.bugsLeft = 3
            event.total = 3
            event.nextSpawn = .now.addingTimeInterval(0.6)
        case .treasure:
            guard let closed = PetEventArt.chestClosed else { stage.close(); return }
            // The chest appears a bit away from the pet, on the wider side of the screen.
            let span = event.span
            let side: CGFloat = (span.upperBound - event.center) >= (event.center - span.lowerBound) ? 1 : -1
            let x = min(max(event.center + side * .random(in: 260...460), span.lowerBound + 20), span.upperBound - 20)
            let layer = stage.addSprite(size: PetEventArt.size(of: closed))
            layer.contents = closed
            layer.position = stage.local(CGPoint(x: x.rounded(), y: frame.minY))
            // Falls from above and bounces lightly in place.
            let drop = CAKeyframeAnimation(keyPath: "position.y")
            drop.values = [layer.position.y + 46, layer.position.y, layer.position.y + 7, layer.position.y]
            drop.keyTimes = [0, 0.55, 0.78, 1]
            drop.duration = 0.5
            layer.add(drop, forKey: "drop")
            stage.spark(at: CGPoint(x: x, y: frame.minY + 14), color: .systemYellow, count: 7)
            event.chest = PetEncounter.Chest(layer: layer, x: x)
            event.total = 1
            event.holdUntil = .now.addingTimeInterval(1.0)
        case .stars:
            let span = event.span
            var time = 0.5
            for _ in 0..<Int.random(in: 10...13) {
                event.starQueue.append((time, .random(in: span)))
                time += .random(in: 0.75...1.25)
            }
            event.total = event.starQueue.count
        case .duel, .thief, .butterfly, .fireflies, .collect:
            guard setUp(event, on: stage) else { stage.close(); return }
        case .raid:
            break
        }
        encounter = event
        self.stage = stage
        // Keep the pet in front of the stage.
        panel.orderFrontRegardless()
        if !kind.calm { emit("!", count: 1, color: .yellow) }
        PetEventCenter.shared.show(.running, kind: kind, kills: 0, total: event.total, for: 45)
        Self.log.debug("event started: \(kind.rawValue, privacy: .public)")
    }

    /// Immediately ends the event (the user closed it, a video started, the pet was hidden…).
    func endEncounter() {
        guard let event = encounter else { return }
        if let bug = event.bug { stage?.poof(bug.layer) }
        for star in event.stars { stage?.poof(star.layer) }
        if let chest = event.chest { stage?.poof(chest.layer) }
        if let actor = event.actor { stage?.poof(actor.layer) }
        for item in event.items { stage?.poof(item.layer) }
        encounter = nil
        nextRaidAt = nil
        closeStage(after: 0.35)
        if arrival == .fight { arrival = .sit }
        if PetEventCenter.shared.phase == .running { PetEventCenter.shared.dismiss() }
        Self.log.debug("event closed")
    }

    /// The event reached its own end: shows the result in the notch, the stage closes `linger` seconds later.
    func finishEncounter(_ event: PetEncounter, message: String, happy: Bool, linger: TimeInterval = 0.6) {
        Self.log.debug("event ended: \(event.kind.rawValue, privacy: .public), caught \(event.caught)")
        PetEventCenter.shared.show(.done(message), kind: event.kind, kills: event.caught, total: event.total, for: 5)
        PetBrain.played(&needs, amount: happy ? 0.5 : 0.25)
        walkTarget = nil
        crawlTarget = nil
        if arrival == .fight { arrival = .sit }
        activity = nil
        if event.kind.calm {
            emit("♥", count: 1, color: .pink)
        } else if happy {
            emit("✦", count: 3, color: .yellow)
            if isFree, !crawls { hopTo(CGPoint(x: x, y: y), height: 34, duration: 0.45) }
        } else if isFree, !crawls {
            set(.sit, for: 2)
        }
        busyUntil = .now.addingTimeInterval(0.6)
        encounter = nil
        nextRaidAt = nil
        closeStage(after: linger)
    }

    // MARK: - Every frame

    func encounterStep(_ dt: TimeInterval, _ now: Date) {
        guard let event = encounter, let stage else { return }
        switch event.kind {
        case .bugHunt: bugStep(event, stage, dt, now)
        case .stars: starStep(event, stage, dt, now)
        case .treasure:
            // If the pet could not reach it (something got in the way), the chest disappears.
            if event.chest?.opened != true, now.timeIntervalSince(event.started) > 32 { endEncounter() }
        case .duel: duelStep(event, stage, dt, now)
        case .thief: thiefStep(event, stage, dt, now)
        case .butterfly: butterflyStep(event, stage, dt, now)
        case .fireflies: firefliesStep(event, now)
        case .collect: collectStep(event, stage, now)
        case .raid: break
        }
        PetEventCenter.shared.progress(kills: event.caught)
    }

    private func bugStep(_ event: PetEncounter, _ stage: EventStage, _ dt: TimeInterval, _ now: Date) {
        let span = event.span
        if event.bug == nil, event.bugsLeft > 0, now >= event.nextSpawn, let art = PetEnemyLibrary.art(.bug) {
            // Appears a little away from the pet, on the wider side, with a sparkle (so it does not run across the screen from end to end).
            let fromLeft = x - span.lowerBound > span.upperBound - x
            let start = min(max(x + (fromLeft ? -1 : 1) * .random(in: 300...440), span.lowerBound), span.upperBound)
            let layer = stage.addSprite(size: art.size, smooth: art.smooth)
            let appear = CABasicAnimation(keyPath: "opacity")
            appear.fromValue = 0
            appear.toValue = 1
            appear.duration = 0.25
            layer.add(appear, forKey: "appear")
            stage.spark(at: CGPoint(x: start, y: event.floor + art.size.height * 0.4), color: .systemGreen, count: 5)
            event.bug = PetEncounter.Bug(layer: layer, art: art, x: start, direction: fromLeft ? 1 : -1, stateUntil: now.addingTimeInterval(0.9))
        }
        // Time is up: the remaining bugs run away.
        if now.timeIntervalSince(event.started) > 30 {
            event.bugsLeft = 0
            event.bug?.fleeing = true
        }
        if var bug = event.bug {
            bug.clock += dt
            if bug.fleeing {
                bug.moving = true
                bug.direction = bug.x < event.frame.midX ? -1 : 1
                bug.speed = 330
            } else if now >= bug.stateUntil {
                // Runs, stops, runs: away from the pet if it is close.
                bug.moving.toggle()
                bug.stateUntil = now.addingTimeInterval(bug.moving ? .random(in: 0.5...1.2) : .random(in: 0.4...0.9))
                if bug.moving {
                    bug.direction = abs(bug.x - x) < 240 ? (bug.x >= x ? 1 : -1) : (Bool.random() ? 1 : -1)
                    bug.speed = .random(in: 115...175)
                }
            }
            if bug.moving { bug.x += bug.direction * bug.speed * CGFloat(dt) }
            if !bug.fleeing {
                if bug.x < span.lowerBound { bug.x = span.lowerBound; bug.direction = 1 }
                if bug.x > span.upperBound { bug.x = span.upperBound; bug.direction = -1 }
            }
            let image = bug.art.move[bug.moving ? Int(bug.clock * 12) % 4 : 1]
            if bug.layer.contents as AnyObject? !== image { bug.layer.contents = image }
            bug.layer.position = stage.local(CGPoint(x: bug.x.rounded(), y: event.floor - PetEnemyKind.bug.footInset))
            bug.layer.transform = CATransform3DMakeScale(bug.direction, 1, 1)
            if bug.fleeing, bug.x < event.frame.minX - 60 || bug.x > event.frame.maxX + 60 {
                bug.layer.removeFromSuperlayer()
                event.bug = nil
            } else {
                event.bug = bug
            }
        }
        // End of the leap: if it landed on the bug, it catches it; the bug tires as it keeps being missed.
        if event.pounced, leap == nil, !airborne {
            event.pounced = false
            if var bug = event.bug, !bug.fleeing {
                if abs(bug.x - x) < 30 + CGFloat(bug.misses) * 8 {
                    catchBug(event)
                } else {
                    bug.misses += 1
                    bug.direction = bug.x >= x ? 1 : -1
                    if bug.misses >= 2 {
                        // Escaped twice: it tires and stops, the next leap lands right on it (so the event does not drag on).
                        bug.moving = false
                        bug.stateUntil = now.addingTimeInterval(4)
                    } else {
                        bug.moving = true
                        bug.speed = 250
                        bug.stateUntil = now.addingTimeInterval(0.6)
                    }
                    event.bug = bug
                    emit("?", count: 1, color: .white)
                }
            }
        }
        if event.bugsLeft == 0, event.bug == nil {
            let message = event.caught > 0 ? String(localized: "Bugs caught: \(event.caught)") : String(localized: "The bugs got away")
            finishEncounter(event, message: message, happy: event.caught > 0)
        }
    }

    private func catchBug(_ event: PetEncounter) {
        guard let bug = event.bug else { return }
        stage?.spark(at: CGPoint(x: bug.x, y: event.floor + bug.art.size.height * 0.4), color: .white, count: 6)
        stage?.poof(bug.layer)
        event.bug = nil
        event.bugsLeft -= 1
        event.caught += 1
        event.nextSpawn = .now.addingTimeInterval(1.1)
        event.holdUntil = .now.addingTimeInterval(0.7)
        emit("✦", count: 1, color: .yellow)
        squashVelocity += 1.6
        PetBrain.played(&needs, amount: 0.08)
    }

    private func starStep(_ event: PetEncounter, _ stage: EventStage, _ dt: TimeInterval, _ now: Date) {
        let elapsed = now.timeIntervalSince(event.started)
        while let next = event.starQueue.first, elapsed >= next.at {
            event.starQueue.removeFirst()
            guard let image = PetEventArt.stars.first else { continue }
            let layer = stage.addSprite(size: PetEventArt.size(of: image))
            layer.contents = image
            let top = min(event.frame.maxY - 20, event.floor + 640)
            event.stars.append(PetEncounter.Star(layer: layer, x: next.x, y: top, vx: .random(in: -16...16), vy: -.random(in: 120...165)))
        }
        let body = bodyRect
        let reach = 26 + size.width * 0.22
        var index = 0
        while index < event.stars.count {
            var star = event.stars[index]
            star.clock += dt
            star.x += star.vx * CGFloat(dt)
            star.y += star.vy * CGFloat(dt)
            let center = CGPoint(x: star.x, y: star.y + 9)
            if hypot(center.x - body.midX, center.y - body.midY) < reach {
                stage.spark(at: center, color: .systemYellow, count: 6)
                stage.poof(star.layer)
                event.stars.remove(at: index)
                event.caught += 1
                emit("✦", count: 1, color: .yellow)
                PetBrain.played(&needs, amount: 0.03)
                continue
            }
            if star.y <= event.floor {
                // Touched the ground: fades out with a small sparkle.
                stage.spark(at: CGPoint(x: star.x, y: event.floor + 6), color: .white, count: 3)
                stage.poof(star.layer)
                event.stars.remove(at: index)
                continue
            }
            let image = PetEventArt.stars[Int(star.clock * 5) % PetEventArt.stars.count]
            if star.layer.contents as AnyObject? !== image { star.layer.contents = image }
            star.layer.position = stage.local(CGPoint(x: star.x.rounded(), y: star.y.rounded()))
            event.stars[index] = star
            index += 1
        }
        if event.starQueue.isEmpty, event.stars.isEmpty {
            let message = event.caught > 0 ? String(localized: "Stars caught: \(event.caught)") : String(localized: "The stars have passed")
            finishEncounter(event, message: message, happy: event.caught > 0)
        }
    }

    // MARK: - The pet's behavior

    /// It controls the pet while the event is running (returns true).
    func encounterThink(_ now: Date) -> Bool {
        guard let event = encounter else { return false }
        if !crawls { guard leap == nil, !airborne, pose == .upright else { return true } }
        if now < event.holdUntil {
            walkTarget = nil
            crawlTarget = nil
            return true
        }
        if !crawls, abs(y - event.floor) > 3 {
            // If it is on top of a window, it comes down for the event.
            hopTo(CGPoint(x: inside(x, event), y: event.floor), height: 28, duration: 0.5)
            return true
        }
        switch event.kind {
        case .bugHunt: huntThink(event, now)
        case .treasure: treasureThink(event, now)
        case .stars: starThink(event, now)
        case .duel: duelThink(event, now)
        case .thief: thiefThink(event, now)
        case .butterfly, .fireflies: calmThink(event, now)
        case .collect: collectThink(event, now)
        case .raid: break
        }
        return true
    }

    func inside(_ value: CGFloat, _ event: PetEncounter) -> CGFloat {
        min(max(value, event.frame.minX + size.width / 2), event.frame.maxX - size.width / 2)
    }

    /// Stands still and looks at a point.
    func gaze(at point: CGPoint) {
        walkTarget = nil
        crawlTarget = nil
        if topDown { heading = atan2(point.y - y, point.x - x) } else if abs(point.x - x) > 8 { face(point.x > x) }
        if action != .idle, Date.now >= busyUntil { setAction(.idle) }
    }

    private func huntThink(_ event: PetEncounter, _ now: Date) {
        guard let bug = event.bug, !bug.fleeing else {
            gaze(at: CGPoint(x: event.center, y: event.floor))
            return
        }
        if crawls {
            let point = CGPoint(x: bug.x, y: event.floor + size.height * 0.4)
            if hypot(point.x - x, point.y - y) < 36 {
                crawlTarget = nil
                if now >= event.cooldown {
                    event.cooldown = now.addingTimeInterval(0.8)
                    catchBug(event)
                }
            } else {
                crawlTarget = point
                running = true
                pauseUntil = .distantPast
                arrival = .fight
            }
            return
        }
        let dx = bug.x - x
        let range: CGFloat = definition.flies ? 300 : 150
        if abs(dx) < range, now >= event.cooldown {
            // Jumps on top of it: to where the bug will be shortly.
            let time = definition.flies ? 0.55 : 0.4
            let lead = bug.moving ? bug.direction * bug.speed * CGFloat(time) * 0.8 : 0
            event.cooldown = now.addingTimeInterval(time + 0.6)
            event.pounced = true
            hopTo(CGPoint(x: inside(min(max(bug.x + lead, event.span.lowerBound), event.span.upperBound), event), y: event.floor),
                  height: definition.flies ? 46 : 24, duration: time)
        } else if abs(dx) > 50 {
            walkTarget = inside(bug.x - (dx > 0 ? 1 : -1) * 40, event)
            running = true
            arrival = .fight
        } else {
            gaze(at: CGPoint(x: bug.x, y: event.floor))
        }
    }

    private func treasureThink(_ event: PetEncounter, _ now: Date) {
        guard var chest = event.chest else { return }
        let top = CGPoint(x: chest.x, y: event.floor + 16)
        if chest.opened {
            gaze(at: top)
            return
        }
        // The chest stands next to where the pet came from.
        let side: CGFloat = x <= chest.x ? -1 : 1
        let reach = size.width * 0.4 + 18
        let spot = crawls ? CGPoint(x: chest.x + side * reach * 0.8, y: event.floor + size.height * 0.4)
            : CGPoint(x: inside(chest.x + side * reach, event), y: event.floor)
        if let start = chest.digStart {
            walkTarget = nil
            crawlTarget = nil
            if topDown { heading = atan2(top.y - y, top.x - x) } else { face(chest.x > x) }
            let elapsed = now.timeIntervalSince(start)
            // Fiddles with the lid: scratches three or four times, then it opens.
            if Int(elapsed / 0.34) != chest.digs {
                chest.digs = Int(elapsed / 0.34)
                squashVelocity -= 1.1
                stage?.spark(at: top, color: .systemBrown, count: 2)
                event.chest = chest
            }
            if elapsed > 1.5 { openChest(event) }
            return
        }
        let distance = crawls ? hypot(spot.x - x, spot.y - y) : abs(spot.x - x)
        if distance < (crawls ? 26 : 9) {
            chest.digStart = now
            event.chest = chest
            walkTarget = nil
            crawlTarget = nil
            setAction(definition.has(.peck) ? .peck : (definition.has(.trick) ? .trick : .idle))
        } else if crawls {
            crawlTarget = spot
            running = distance > 200
            pauseUntil = .distantPast
            arrival = .fight
        } else if definition.flies, distance > 120, now >= event.cooldown {
            event.cooldown = now.addingTimeInterval(1.4)
            hopTo(spot, height: 56, duration: min(max(Double(distance) / 320, 0.5), 1.2))
        } else if walkTarget == nil || abs((walkTarget ?? spot.x) - spot.x) > 4 {
            walkTarget = spot.x
            running = distance > 240
            arrival = .fight
        }
    }

    private func openChest(_ event: PetEncounter) {
        guard var chest = event.chest, !chest.opened, let stage else { return }
        chest.opened = true
        event.chest = chest
        event.caught = 1
        if let open = PetEventArt.chestOpen { chest.layer.contents = open }
        let top = CGPoint(x: chest.x, y: event.floor + 18)
        stage.spark(at: top, color: .systemYellow, count: 9)
        // The toy that comes out: one not yet found; if all are found, one of the old ones.
        let fresh = PetTreasure.nextNew()
        let toy = fresh ?? PetTreasure.toys.randomElement() ?? "⚽"
        if let image = PetEnemyLibrary.emojiImage(toy) {
            let layer = stage.addSprite(size: CGSize(width: 22, height: 22), smooth: true)
            layer.contents = image
            layer.contentsGravity = .resizeAspect
            let rest = stage.local(CGPoint(x: chest.x, y: event.floor + 30))
            layer.position = rest
            let rise = CAKeyframeAnimation(keyPath: "position.y")
            rise.values = [rest.y - 20, rest.y + 26, rest.y]
            rise.keyTimes = [0, 0.6, 1]
            rise.duration = 0.7
            let grow = CABasicAnimation(keyPath: "transform.scale")
            grow.fromValue = 0.2
            grow.toValue = 1
            grow.duration = 0.4
            layer.add(rise, forKey: "rise")
            layer.add(grow, forKey: "grow")
        }
        PetTreasure.collect(toy)
        let message = fresh != nil ? String(localized: "New toy: \(toy)") : String(localized: "Treasure opened!")
        finishEncounter(event, message: message, happy: true, linger: 3)
    }

    private func starThink(_ event: PetEncounter, _ now: Date) {
        let speed = max(definition.runSpeed * settings.petSize, 40)
        // The star that will land earliest and that it can reach; otherwise the nearest.
        let reachable = event.stars.filter { abs($0.x - x) / speed < Double(($0.y - event.floor) / -$0.vy) + 0.3 }
        guard let star = reachable.min(by: { $0.y < $1.y }) ?? event.stars.min(by: { abs($0.x - x) < abs($1.x - x) }) else {
            gaze(at: CGPoint(x: x, y: event.floor + 300))
            return
        }
        if crawls {
            crawlTarget = CGPoint(x: star.x, y: max(star.y + star.vy * 0.3, event.floor + size.height * 0.4))
            running = true
            pauseUntil = .distantPast
            arrival = .fight
            return
        }
        let dx = star.x - x
        let above = star.y - (y + size.height * 0.6)
        let flier = definition.flies
        if abs(dx) < (flier ? 240 : 54), above < (flier ? 320 : 125), above > -10, now >= event.cooldown {
            // So that the top of the leap meets the star.
            let time = flier ? min(max(Double(hypot(dx, above)) / 420, 0.4), 0.8) : 0.44
            event.cooldown = now.addingTimeInterval(time + 0.3)
            let meetX = star.x + star.vx * CGFloat(time / 2), meetY = star.y + star.vy * CGFloat(time / 2)
            hopTo(CGPoint(x: inside(x + (meetX - x) * 2, event), y: event.floor), height: max(meetY - y - size.height * 0.4, 18), duration: time)
        } else if abs(dx) > 16 {
            walkTarget = inside(star.x, event)
            running = abs(dx) > 110
            arrival = .fight
        } else {
            gaze(at: CGPoint(x: star.x, y: star.y))
        }
    }
}
