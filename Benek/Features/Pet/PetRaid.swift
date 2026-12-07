import AppKit
import Observation
import SwiftUI

/// State of the event card in the notch (raid incoming / ongoing / over).
@Observable
final class PetEventCenter {
    static let shared = PetEventCenter()

    enum Phase: Equatable {
        case incoming
        case running
        case result(kills: Int, escaped: Int)
                /// Result of a short event (ready-made text): like "Stars caught: 7".
        case done(String)
    }

    private(set) var phase: Phase = .incoming
        /// Which event the card is for (raid, bug hunt…).
    private(set) var kind: PetEventKind = .raid
        /// While ongoing: enemies destroyed and total.
    private(set) var kills = 0
    private(set) var total = 0

    func show(_ phase: Phase, kind: PetEventKind = .raid, kills: Int = 0, total: Int = 0, for seconds: TimeInterval) {
        self.phase = phase
        self.kind = kind
        self.kills = kills
        self.total = total
        LiveActivityCenter.shared.show(.petEvent, for: seconds)
    }

        /// For drawing the preview: sets the state without showing anything in the notch.
    func preview(_ phase: Phase, kind: PetEventKind = .raid, kills: Int, total: Int) {
        self.phase = phase
        self.kind = kind
        self.kills = kills
        self.total = total
    }

    func progress(kills: Int) {
        if kills != self.kills { self.kills = kills }
    }

        /// Close if the card is still ours.
    func dismiss() {
        if LiveActivityCenter.shared.transient == .petEvent { LiveActivityCenter.shared.dismissTransient() }
    }
}

/// An ongoing raid. A class: nested calls change the state, no copy is kept.
final class Raid {
    struct Enemy {
        let id: Int
        let kind: PetEnemyKind
        let art: PetEnemyArt
        let layer: CALayer
                /// For grounded ones the feet, for flyers the bottom of the body (screen coordinate).
        var x: CGFloat
        var y: CGFloat
                /// Cruising height of the flyer.
        var base: CGFloat
                /// +1 moving right, −1 moving left.
        var direction: CGFloat
        var hitPoints: Int
        var clock: TimeInterval = 0
        var hitUntil = Date.distantPast
        var fleeing = false

        var center: CGPoint { CGPoint(x: x, y: y + art.size.height * 0.4) }
    }

    struct Spawn {
        let at: TimeInterval
        let kind: PetEnemyKind
        let fromLeft: Bool
    }

    var enemies: [Enemy] = []
    var queue: [Spawn]
    let started = Date.now
    let total: Int
    var kills = 0
    var escaped = 0
        /// Where the enemies try to reach: below the notch (the home).
    let goal: CGPoint
    let floor: CGFloat
    let frame: CGRect
        /// The pet waits until this moment (if timid, it gathers its courage).
    var holdUntil: Date
    var attackStart: Date?
        /// Whether a hit has landed in this attack (or leap).
    var struck = false
    var cooldownUntil = Date.distantPast
    var knockedUntil = Date.distantPast
        /// Done: the scene closes shortly.
    var ending: Date?
    var nextID = 0

        /// How far from the home the enemies appear and how far from the home the pet goes out to meet them (points).
    static let approach: CGFloat = 820
    static let defense: CGFloat = 470

    init(queue: [Spawn], goal: CGPoint, floor: CGFloat, frame: CGRect, holdUntil: Date) {
        self.queue = queue
        total = queue.count
        self.goal = goal
        self.floor = floor
        self.frame = frame
        self.holdUntil = holdUntil
    }
}

/// Raid: enemies enter from the screen edges and walk to the notch (the pet's home), the pet fights them.
/// Watch only: the scene does not capture the mouse. The pet does not die; at worst a few enemies flee.
extension DesktopPet {
        /// Whether events are on (off by default).
    var raidsEnabled: Bool { settings.petEventsEnabled && settings.petRaidsEnabled }

        /// Enemies that can come in this raid (except those turned off in settings).
    var raidRoster: [PetEnemyKind] {
        PetEnemyKind.allCases.filter { !settings.petRaidEnemiesOff.contains($0.rawValue) && PetEnemyLibrary.art($0) != nil }
    }

        // MARK: - Announcement and timing

        /// Whether an event can be suggested on its own right now: a moment that will not interrupt the user or strain the system.
    func canOfferEvent(_ now: Date) -> Bool {
        guard panel != nil, !eventRunning, game == nil, tag == nil, !hiding, !dragging, !hiddenForFullscreen else { return false }
        let state = situation(now)
        guard !state.userAway, !state.userBusy, !state.quiet else { return false }
                // Never while watching video or playing a game.
        guard !userIsWatching, seenFullscreen.isEmpty, fullscreenDisplays.isEmpty else { return false }
                // Even if the video pauses for a moment or full screen was just exited, do not step in right away (in real use
                // playback state can flip back and forth within seconds): wait a minute and a half after the last watching.
        guard now.timeIntervalSince(lastWatching) > 90 else { return false }
        guard !ProcessInfo.processInfo.isLowPowerModeEnabled else { return false }
                // If the computer is hot or the processor is already busy, do not add load.
        let thermal = ProcessInfo.processInfo.thermalState
        guard thermal == .nominal || thermal == .fair else { return false }
        return !Self.systemIsBusy()
    }

        /// Most cores were busy in the last minute (build, export…): the event waits for another time.
        /// Load average is divided by the core count; measuring is one system call, it does not scan processes.
    static func systemIsBusy(threshold: Double = 0.7) -> Bool {
        var load = [Double](repeating: 0, count: 1)
        guard getloadavg(&load, 1) == 1 else { return false }
        return load[0] / Double(max(ProcessInfo.processInfo.activeProcessorCount, 1)) > threshold
    }

        /// Every half second (`sense`): if the next event is due, picks one of the enabled ones.
        /// Since a raid is long and active, the notch asks first; short events start on their own.
    func scheduleEvents(_ now: Date) {
        let kinds = enabledEvents
        guard settings.petEventFrequency != "manual", !kinds.isEmpty else {
            nextRaidAt = nil
            return
        }
        guard let due = nextRaidAt else {
            let range: ClosedRange<Double> = settings.petEventFrequency == "often" ? 15...30 : 50...100
            nextRaidAt = now.addingTimeInterval(.random(in: range) * 60)
            return
        }
        guard now >= due, !eventRunning, LiveActivityCenter.shared.transient != .petEvent else { return }
        if canOfferEvent(now) {
            nextRaidAt = nil
            let kind = forcedEventKind.flatMap { kinds.contains($0) ? $0 : nil } ?? kinds.randomElement() ?? .raid
            if kind == .raid { announceRaid() } else { startEncounter(kind) }
        } else {
                        // Not suitable: tries again in a few minutes.
            nextRaidAt = now.addingTimeInterval(180)
        }
    }

        /// "Raid incoming" card in the notch: does not start until the user says Defend.
    func announceRaid() {
        guard !eventRunning else { return }
        PetEventCenter.shared.show(.incoming, for: 14)
        if !atHome, !napping { emit("!", count: 1, color: .yellow) }
    }

    func declineRaid() {
        PetEventCenter.shared.dismiss()
        nextRaidAt = nil
    }

        // MARK: - Start / finish

    func startRaid() {
                // Does not start even manually while there is full-screen content on any display.
        guard let panel, raid == nil, !hiding, !hiddenForFullscreen, seenFullscreen.isEmpty, fullscreenDisplays.isEmpty else { return }
        let roster = raidRoster
        let regular = roster.filter { $0 != .boss }
        guard !roster.isEmpty else { return }
        endEncounter()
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
                // Wave: a few seconds apart, from both sides. Occasionally a boss at the end.
        var queue: [Raid.Spawn] = []
        var time = 1.0
        let count = regular.isEmpty ? 0 : Int.random(in: 5...7)
        for _ in 0..<count {
            queue.append(Raid.Spawn(at: time, kind: regular.randomElement()!, fromLeft: Bool.random()))
            time += .random(in: 2.2...3.6)
        }
        if roster.contains(.boss), regular.isEmpty || Int.random(in: 0..<10) < 3 {
            queue.append(Raid.Spawn(at: time + 1, kind: .boss, fromLeft: Bool.random()))
        }
        let brave = definition.personality.courage >= 0.35
        let goal = CGPoint(x: homeNotch?.midX ?? frame.midX, y: frame.minY)
        raid = Raid(queue: queue, goal: goal, floor: frame.minY, frame: frame, holdUntil: .now.addingTimeInterval(brave ? 0.6 : 1.8))
        stage = EventStage(screen: screen)
                // The pet stays in front of the scene.
        panel.orderFrontRegardless()
        emit("!", count: brave ? 1 : 2, color: .yellow)
        if !brave, !crawls, !airborne {
                        // Timid: first startles, then gathers its courage.
            set(.scared, for: 1.4)
        }
        PetEventCenter.shared.show(.running, kills: 0, total: queue.count, for: 70)
        Self.log.debug("raid started: \(queue.count) enemies")
    }

        /// Ends the raid immediately (user closed it, pet hid…).
    func endRaid(quietly: Bool = true) {
        guard let raid else { return }
        for enemy in raid.enemies { stage?.poof(enemy.layer) }
        self.raid = nil
        nextRaidAt = nil
        closeStage(after: 0.35)
        if arrival == .fight { arrival = .sit }
        if PetEventCenter.shared.phase == .running { PetEventCenter.shared.dismiss() }
        Self.log.debug("raid closed")
    }

    func closeStage(after seconds: TimeInterval) {
        guard let closing = stage else { return }
        stage = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { closing.close() }
    }

    private func finishRaid(_ raid: Raid) {
        raid.ending = .now
        let won = raid.kills >= raid.escaped
        Self.log.debug("raid finished: \(raid.kills) destroyed, \(raid.escaped) escaped")
        PetEventCenter.shared.show(.result(kills: raid.kills, escaped: raid.escaped), kills: raid.kills, total: raid.total, for: 5)
        PetBrain.played(&needs, amount: 0.8)
        walkTarget = nil
        crawlTarget = nil
        if arrival == .fight { arrival = .sit }
        activity = nil
        if won {
            emit("✦", count: 3, color: .yellow)
            if isFree, !crawls { hopTo(CGPoint(x: x, y: y), height: 44, duration: 0.5) }
            forcedActivity = definition.has(.dance) ? .dance : (definition.has(.trick) ? .trick : nil)
        } else {
            emit("?", count: 1, color: .white)
            if isFree, !crawls { set(.sit, for: 2.5) }
        }
        busyUntil = .now.addingTimeInterval(0.6)
        self.raid = nil
        nextRaidAt = nil
        closeStage(after: 0.6)
    }

        // MARK: - Enemies

        /// Every frame: moves the enemies, handles hits and the end.
    func raidStep(_ dt: TimeInterval, _ now: Date) {
        guard let raid, let stage else { return }
        let elapsed = now.timeIntervalSince(raid.started)
        while let next = raid.queue.first, elapsed >= next.at {
            raid.queue.removeFirst()
            spawn(next, in: raid, on: stage)
        }
                // Time is up: the rest flee.
        if elapsed > 50 {
            raid.queue = []
            for index in raid.enemies.indices { raid.enemies[index].fleeing = true }
        }
        let step = CGFloat(dt)
        let body = bodyRect
        let me = CGPoint(x: body.midX, y: body.midY)
        var gone: [Int] = []
        for index in raid.enemies.indices {
            var enemy = raid.enemies[index]
            enemy.clock += dt
            var image = enemy.art.move[Int(enemy.clock * 7) % 4]
            if now < enemy.hitUntil {
                image = enemy.art.hit
            } else {
                if enemy.fleeing {
                    enemy.direction = enemy.x < raid.frame.midX ? -1 : 1
                } else {
                    enemy.direction = raid.goal.x >= enemy.x ? 1 : -1
                }
                let speed = enemy.kind.speed * (enemy.fleeing ? 3.2 : 1)
                if enemy.kind.flies {
                    enemy.x += enemy.direction * speed * step
                    enemy.y = enemy.base + CGFloat(sin(enemy.clock * 2.6)) * 16
                } else if enemy.kind.hops {
                                        // Slime: crouches, leaps, lands. Only moves while in the air.
                    let period = enemy.kind == .boss ? 0.86 : 0.64
                    let phase = enemy.clock.truncatingRemainder(dividingBy: period) / period
                    if phase > 0.2, phase < 0.8 {
                        enemy.x += enemy.direction * speed / 0.6 * step
                        enemy.y = raid.floor + (enemy.kind == .boss ? 26 : 20) * CGFloat(sin(.pi * (phase - 0.2) / 0.6))
                    } else {
                        enemy.y = raid.floor
                    }
                    image = enemy.art.move[phase < 0.12 ? 0 : phase < 0.2 ? 1 : phase < 0.8 ? 2 : phase < 0.9 ? 3 : 0]
                } else {
                    enemy.x += enemy.direction * speed * step
                    enemy.y = raid.floor
                }
            }
                        // Reached the home: counts as escaped. If it left the screen, it is gone.
            if !enemy.fleeing, abs(enemy.x - raid.goal.x) < 12 {
                raid.escaped += 1
                stage.spark(at: enemy.center, color: .systemYellow, count: 4)
                stage.poof(enemy.layer)
                gone.append(index)
                continue
            }
            if enemy.x < raid.frame.minX - 80 || enemy.x > raid.frame.maxX + 80 {
                raid.escaped += 1
                enemy.layer.removeFromSuperlayer()
                gone.append(index)
                continue
            }
            if enemy.layer.contents as AnyObject? !== image { enemy.layer.contents = image }
            enemy.layer.position = stage.local(CGPoint(x: enemy.x.rounded(), y: (enemy.y - enemy.kind.footInset).rounded()))
            enemy.layer.transform = CATransform3DMakeScale(enemy.direction, 1, 1)
            raid.enemies[index] = enemy
        }
        for index in gone.reversed() { raid.enemies.remove(at: index) }

                // If it touches an enemy while leaping (or flying), it strikes.
        if leap != nil, !raid.struck, now >= raid.holdUntil,
           let index = raid.enemies.firstIndex(where: { now >= $0.hitUntil && hypot($0.center.x - me.x, $0.center.y - me.y) < 26 + $0.art.size.width * 0.3 }) {
            raid.struck = true
            strike(index, in: raid)
        }
                // The boss occasionally knocks the pet back (does no damage).
        if let boss = raid.enemies.first(where: { $0.kind == .boss }), raid.attackStart == nil, now >= raid.knockedUntil, now >= boss.hitUntil,
           !crawls, pose == .upright, leap == nil, !airborne, !dragging, hypot(boss.center.x - me.x, boss.center.y - me.y) < 46 {
            raid.knockedUntil = now.addingTimeInterval(3.2)
            raid.holdUntil = now.addingTimeInterval(0.8)
            emit("!", count: 1, color: .yellow)
            let away: CGFloat = x < boss.x ? -1 : 1
            let area = groundSpan()
            hopTo(CGPoint(x: min(max(x + away * 110, area.lowerBound), area.upperBound), y: y), height: 36, duration: 0.42)
            setAction(.scared)
        }
        PetEventCenter.shared.progress(kills: raid.kills)
        if raid.queue.isEmpty, raid.enemies.isEmpty { finishRaid(raid) }
    }

    private func spawn(_ entry: Raid.Spawn, in raid: Raid, on stage: EventStage) {
        guard let art = PetEnemyLibrary.art(entry.kind) else { return }
        let layer = stage.addSprite(size: art.size, smooth: art.smooth)
                // Appears at a set distance from the home: on a wide screen the raid plays in the same time, the fight happens in front of the notch.
        let x = entry.fromLeft ? max(raid.frame.minX - 30, raid.goal.x - Raid.approach) : min(raid.frame.maxX + 30, raid.goal.x + Raid.approach)
        let base = raid.floor + .random(in: 110...270)
        if x > raid.frame.minX, x < raid.frame.maxX {
                        // If it appears in the middle of the screen, it arrives with a sparkle.
            stage.spark(at: CGPoint(x: x, y: (entry.kind.flies ? base : raid.floor) + art.size.height * 0.4), color: .systemPurple, count: 6)
            let appear = CABasicAnimation(keyPath: "opacity")
            appear.fromValue = 0
            appear.toValue = 1
            appear.duration = 0.3
            layer.add(appear, forKey: "appear")
        }
        raid.nextID += 1
        raid.enemies.append(Raid.Enemy(id: raid.nextID, kind: entry.kind, art: art, layer: layer, x: x, y: entry.kind.flies ? base : raid.floor,
                                       base: base, direction: entry.fromLeft ? 1 : -1, hitPoints: entry.kind.hitPoints))
    }

        /// A hit on an enemy: it is knocked back, and vanishes if its health runs out.
    private func strike(_ index: Int, in raid: Raid) {
        guard raid.enemies.indices.contains(index) else { return }
        var enemy = raid.enemies[index]
        enemy.hitPoints -= 1
        enemy.hitUntil = .now.addingTimeInterval(0.26)
        enemy.x += (enemy.x >= x ? 1 : -1) * 26
        enemy.layer.contents = enemy.art.hit
        stage?.spark(at: enemy.center)
        if enemy.hitPoints <= 0 {
            stage?.poof(enemy.layer)
            raid.kills += 1
            raid.enemies.remove(at: index)
        } else {
            raid.enemies[index] = enemy
        }
    }

        // MARK: - The pet's fight

        /// While a raid is on, it controls the pet (returns true).
    func raidThink(_ now: Date) -> Bool {
        guard let raid, raid.ending == nil else { return false }
        if !crawls { guard leap == nil, !airborne, pose == .upright else { return true } }
        if now < raid.holdUntil {
            walkTarget = nil
            crawlTarget = nil
            return true
        }
                // In the middle of an attack: the hit lands at the moment of the throw.
        if let start = raid.attackStart {
            let elapsed = now.timeIntervalSince(start)
            walkTarget = nil
            crawlTarget = nil
            if elapsed >= 0.18, !raid.struck {
                raid.struck = true
                let reach = size.width * 0.6 + 34
                if let index = raid.enemies.indices.filter({ hypot(raid.enemies[$0].center.x - x, raid.enemies[$0].center.y - (y + size.height * 0.4)) < reach + raid.enemies[$0].art.size.width * 0.3 })
                    .min(by: { abs(raid.enemies[$0].x - x) < abs(raid.enemies[$1].x - x) }) {
                    strike(index, in: raid)
                }
            }
            if elapsed >= 0.46 {
                raid.attackStart = nil
                raid.cooldownUntil = now.addingTimeInterval(0.14)
                setAction(.idle)
            }
            return true
        }
        guard now >= raid.cooldownUntil else { return true }
                // Target: the enemy that has come closest to the home. It does not stray far from the home; it meets an enemy once it enters the defense zone.
        let inZone = raid.enemies.filter { !$0.fleeing && abs($0.x - raid.goal.x) < Raid.defense }
        guard let enemy = inZone.min(by: { abs($0.x - raid.goal.x) < abs($1.x - raid.goal.x) }) else {
                    // Nobody approaching yet: turns to the front of the home, waits looking toward the incoming side.
            let coming = raid.enemies.filter { !$0.fleeing }.min { abs($0.x - raid.goal.x) < abs($1.x - raid.goal.x) }
            if crawls {
                let post = CGPoint(x: raid.goal.x, y: raid.floor + 90)
                if hypot(post.x - x, post.y - y) > 140 {
                    crawlTarget = post
                    running = true
                    pauseUntil = .distantPast
                    arrival = .fight
                } else if let coming {
                    crawlTarget = nil
                    if topDown { heading = atan2(coming.center.y - y, coming.center.x - x) } else { face(coming.x > x) }
                    setAction(.idle)
                }
            } else if abs(y - raid.floor) > 3 {
                hopTo(CGPoint(x: min(max(x, raid.frame.minX + size.width), raid.frame.maxX - size.width), y: raid.floor), height: 28, duration: 0.5)
            } else if abs(x - raid.goal.x) > 150 {
                let area = groundSpan()
                let side: CGFloat = (coming?.x ?? x) < raid.goal.x ? -1 : 1
                walkTarget = min(max(raid.goal.x + side * 70, area.lowerBound), area.upperBound)
                running = abs(x - raid.goal.x) > 320
                arrival = .fight
            } else if walkTarget == nil {
                if let coming { face(coming.x > x) }
                if action != .idle { setAction(.idle) }
            }
            return true
        }
        let center = enemy.center
        if crawls {
            if hypot(center.x - x, center.y - y) < 30 + enemy.art.size.width * 0.3 {
                crawlTarget = nil
                beginAttack(toward: center, raid)
            } else {
                crawlTarget = center
                running = true
                pauseUntil = .distantPast
                arrival = .fight
            }
            return true
        }
        let frame = raid.frame
        func inside(_ value: CGFloat) -> CGFloat { min(max(value, frame.minX + size.width / 2), frame.maxX - size.width / 2) }
        let dx = enemy.x - x
        let lead = enemy.x + enemy.direction * enemy.kind.speed * 0.45
        if definition.flies {
                        // Bird: dives onto it.
            raid.struck = false
            raid.cooldownUntil = now.addingTimeInterval(0.5)
            let distance = hypot(lead - x, center.y - y)
            hopTo(CGPoint(x: inside(lead), y: groundBelow(x: inside(lead), y: raid.floor + 2)), height: max(center.y - y, 6) + 16,
                  duration: min(max(Double(distance) / 480, 0.38), 0.95))
            return true
        }
        if abs(y - raid.floor) > 3 {
                        // If on top of a window, it comes down to fight.
            let landing = inside(x + min(max(dx, -320), 320))
            hopTo(CGPoint(x: landing, y: raid.floor), height: 28, duration: 0.5)
            return true
        }
        let reach = size.width * 0.42 + enemy.art.size.width * 0.3
        if center.y - y > size.height * 0.9 {
                        // Airborne enemy: runs beneath it, leaps and strikes.
            if abs(lead - x) < 190 {
                raid.struck = false
                raid.cooldownUntil = now.addingTimeInterval(0.65)
                walkTarget = nil
                hopTo(CGPoint(x: inside(lead), y: raid.floor), height: max(center.y - y, 20) + 14, duration: 0.5)
            } else {
                walkTarget = inside(lead)
                running = true
                arrival = .fight
            }
            return true
        }
        if abs(dx) > reach {
            walkTarget = inside(enemy.x - (dx > 0 ? 1 : -1) * reach * 0.7)
            running = true
            arrival = .fight
        } else {
            walkTarget = nil
            beginAttack(toward: center, raid)
        }
        return true
    }

        /// Attack: uses its special motion if it has artwork; all pull back and lunge forward (needs no artwork).
    private func beginAttack(toward point: CGPoint, _ raid: Raid) {
        if topDown { heading = atan2(point.y - y, point.x - x) } else if abs(point.x - x) > 2 { face(point.x > x) }
        raid.attackStart = .now
        raid.struck = false
        speed = 0
        setAction(definition.has(.trick) ? .trick : (definition.has(.run) ? .run : .idle))
        squashVelocity -= 0.9
    }

        /// Displacement in the facing direction while attacking (points): pulls back, lunges, recovers.
    var attackThrust: CGFloat {
        guard let start = raid?.attackStart ?? encounter?.attackStart else { return 0 }
        let t = CGFloat(Date.now.timeIntervalSince(start))
        let reach = max(size.width * 0.34, 12)
        if t < 0.1 { return -reach * 0.4 * (t / 0.1) }
        if t < 0.2 { return -reach * 0.4 + reach * 1.4 * ((t - 0.1) / 0.1) }
        if t < 0.46 { return reach * (1 - (t - 0.2) / 0.26) }
        return 0
    }
}

// MARK: - The notch card

struct PetEventLeading: View {
    let iconSize: CGFloat
    @State private var events = PetEventCenter.shared

    private var image: CGImage? {
        switch events.kind {
        case .raid: PetEnemyLibrary.thumbnail(.slime)
        case .bugHunt: PetEnemyLibrary.thumbnail(.bug)
        case .treasure: PetEventArt.chestClosed
        case .stars: PetEventArt.stars.first
        case .duel: nil
        case .thief: PetEnemyLibrary.thumbnail(.shade)
        case .butterfly, .fireflies: nil
        case .collect: PetEnemyLibrary.emojiImage(PetGameKind.collect.item.isEmpty ? PetGameKind.collect.defaultItem : PetGameKind.collect.item)
        }
    }

    var body: some View {
        if let image {
            Image(decorative: image, scale: 1)
                .interpolation(events.kind == .collect ? .high : .none)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: iconSize + 2, height: iconSize + 2)
        } else {
            Image(systemName: events.kind.symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
        }
    }
}

struct PetEventTrailing: View {
    @State private var events = PetEventCenter.shared

    var body: some View {
        switch events.phase {
        case .incoming:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.yellow)
        case .running:
            if events.kind == .treasure || events.kind == .thief || events.kind.calm {
                Image(systemName: "sparkles")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.yellow)
            } else {
                Text(verbatim: events.kind == .stars ? "×\(events.kills)" : "\(events.kills)/\(events.total)")
                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.85))
            }
        case .result(let kills, _):
            Text(verbatim: "×\(kills)")
                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(.green)
        case .done:
            Image(systemName: "sparkles")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.yellow)
        }
    }
}

struct PetEventBanner: View {
    @State private var events = PetEventCenter.shared

    var body: some View {
        HStack(spacing: 8) {
            switch events.phase {
            case .incoming:
                label(String(localized: "A raid is coming!"))
                Spacer(minLength: 4)
                PillButton(title: String(localized: "Later"), tint: .white.opacity(0.12), text: .white) { DesktopPet.shared.declineRaid() }
                PillButton(title: String(localized: "Defend"), tint: .accentColor.opacity(0.85), text: .white) {
                    LiveActivityCenter.shared.dismissTransient()
                    DesktopPet.shared.startRaid()
                }
            case .running:
                label(runningTitle)
                Spacer(minLength: 4)
                PillButton(title: String(localized: "End"), tint: .white.opacity(0.12), text: .white) { DesktopPet.shared.endEvent() }
            case .result(let kills, let escaped):
                label(kills >= escaped ? String(localized: "Raid fought off!") : String(localized: "They got away this time"))
                Spacer(minLength: 4)
            case .done(let message):
                label(message)
                Spacer(minLength: 4)
            }
        }
        .padding(.bottom, 4)
    }

    private var runningTitle: String {
        switch events.kind {
        case .raid: String(localized: "Raid in progress")
        case .bugHunt: String(localized: "Bug hunt!")
        case .treasure: String(localized: "A treasure chest!")
        case .stars: String(localized: "Star shower")
        case .duel: String(localized: "A duel!")
        case .thief: String(localized: "A thief!")
        case .butterfly: String(localized: "A butterfly")
        case .fireflies: String(localized: "Fireflies")
        case .collect: String(localized: "Collecting")
        }
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
    }
}
