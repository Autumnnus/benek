import AppKit
import SwiftUI

/// The pet's mind: does what `PetBrain` picked according to its body, pays attention to the user, reacts to events
/// in the app (AI agent, timer, music…), remembers favorite spots and sleeps in the notch.
extension DesktopPet {
    /// What to do when the walk ends.
    enum Arrival: Equatable {
        case sit
        case nap
        case beg
        /// Reached the user: turns to the pointer and sits.
        case companion
        /// Rush: laps remaining.
        case zoom
        /// Ran to get attention (agent waiting for permission): jumps.
        case alert
        /// Enters the notch.
        case enterHome
        /// Reached the toy.
        case toy
        /// Reached the edge of the window to hide behind / went behind it / came out.
        case hideEdge, hidePeek, hideOut
        /// Ran to an enemy in a raid: combat logic decides what to do.
        case fight
    }

    /// Hiding behind a window: which window, which edge.
    struct HideSpot {
        let window: Int
        let edge: CGFloat
        /// Whether it's the window's left edge (the pet stands on its left, facing left).
        let left: Bool
        /// The spot where it will stand outside the window.
        let outside: CGFloat
    }

    /// A spot where the user pets the pet: it returns there to rest and sleep.
    struct FavoriteSpot: Codable, Equatable {
        var x: Double
        var y: Double
        var count: Int
        var last: Date

        /// If petted once it remembers for a day, if petted often for two weeks.
        func isActive(at now: Date) -> Bool {
            now.timeIntervalSince(last) < (count >= 3 ? 14 : count == 2 ? 3 : 1) * 24 * 3600
        }

        func contains(_ point: CGPoint) -> Bool { hypot(point.x - x, point.y - y) < 90 }
    }

    /// The state last read from the app: to catch changes (newly started music, a newly arrived question).
    struct Senses {
        var approval = false
        var transient: String?
        var music = false
        var quiet = false
        /// The user is watching a video or playing a game.
        var watching = false
        var read = Date.distantPast
    }

    static let favoritesKey = "petFavoriteSpots"
    static let moodKey = "petMood"

    private struct SavedMood: Codable {
        var needs: PetNeeds
        var date: Date
    }

    // MARK: - State

    func situation(_ now: Date) -> PetSituation {
        let center = LiveActivityCenter.shared
        var situation = PetSituation()
        situation.userAway = isUserIdle
        // If a key was pressed in the last few seconds the user is typing: don't disturb.
        situation.userBusy = !ignoresIdle
            && CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) < 6
        situation.quiet = forcedQuiet ?? (center.meetingActive || center.screenShareActive || ProcessInfo.processInfo.isLowPowerModeEnabled)
        situation.musicPlaying = MediaController.shared.isPlaying
        let hour = Calendar.current.component(.hour, from: now)
        situation.night = hour >= 23 || hour < 7
        situation.canExplore = settings.petClimbsWindows || crawls
        situation.homeAvailable = settings.petSleepsInNotch && homeNotch != nil
        situation.canHide = settings.petClimbsWindows && !crawls && !windows.isEmpty
        situation.has = Set(definition.animations.keys)
        return situation
    }

    /// The notch on the pet's screen (its home).
    var homeNotch: CGRect? {
        let body = bodyRect
        let center = CGPoint(x: body.midX, y: body.midY)
        guard let notch = notchRect(near: center),
              let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? NSScreen.main else { return nil }
        // While the screen layout changes (monitor going to sleep…) the notch's position can briefly stay relative to the old screen:
        // if it isn't really at the top of this screen, the home is considered absent.
        guard notch.width > 20, notch.maxY >= screen.frame.maxY - 80, notch.minX >= screen.frame.minX, notch.maxX <= screen.frame.maxX,
              abs(notch.midX - screen.frame.midX) < screen.frame.width * 0.35 else { return nil }
        return notch
    }

    var mood: PetMood { PetBrain.mood(needs, asleep: action == .sleep || atHome) }

    /// The row at the top of the right-click menu: its name and current state.
    var moodLine: String {
        let text: String = switch mood {
        case .asleep: String(localized: "Asleep")
        case .sleepy: String(localized: "Sleepy")
        case .bored: String(localized: "Bored")
        case .lonely: String(localized: "Wants attention")
        case .playful: String(localized: "Playful")
        case .content: String(localized: "Content")
        }
        return "\(definition.name) · \(text)"
    }

    // MARK: - Needs flow and saving

    /// Once a second: advances the needs, saves now and then.
    func feel(_ now: Date) {
        let elapsed = now.timeIntervalSince(needsAdvanced)
        guard elapsed >= 1 else { return }
        needsAdvanced = now
        PetBrain.advance(&needs, by: min(elapsed, 30) * timeScale, asleep: napping || atHome || action == .sleep,
                         situation: situation(now), personality: definition.personality)
        if now.timeIntervalSince(moodSaved) > 60 { saveMood() }
    }

    func loadMood() {
        guard !keepsSpotsInMemory else { return }
        if let data = UserDefaults.standard.data(forKey: Self.moodKey),
           let saved = try? JSONDecoder().decode(SavedMood.self, from: data) {
            needs = saved.needs
            // Time spent closed: comes back rested, having missed you a little.
            let minutes = max(Date.now.timeIntervalSince(saved.date), 0) / 60
            needs.tired -= 0.125 * minutes
            needs.lonely += min(0.01 * minutes, 0.3)
            needs.playful += min(0.01 * minutes, 0.3)
            if minutes > 30 { needs.bored = 0.3 }
            needs.clamp()
        }
        if let data = UserDefaults.standard.data(forKey: Self.favoritesKey),
           let spots = try? JSONDecoder().decode([FavoriteSpot].self, from: data) {
            let now = Date.now
            favoriteSpots = spots.filter { $0.isActive(at: now) }
        }
    }

    func saveMood() {
        moodSaved = .now
        guard !keepsSpotsInMemory else { return }
        if let data = try? JSONEncoder().encode(SavedMood(needs: needs, date: .now)) {
            UserDefaults.standard.set(data, forKey: Self.moodKey)
        }
    }

    // MARK: - Favorite spots

    /// Petting is over: if petted long enough it remembers the spot.
    func pettingEnded() {
        defer {
            pettedFor = 0
            pettedAt = nil
        }
        guard pettedFor >= 2, pose == .upright, !airborne, leap == nil, !atHome else { return }
        let point = crawls ? CGPoint(x: x, y: y) : standingCenter
        guard !avoided(point) else { return }
        let now = Date.now
        var spots = favoriteSpots.filter { $0.isActive(at: now) }
        if let index = spots.firstIndex(where: { $0.contains(point) }) {
            spots[index].count += 1
            spots[index].last = now
            spots[index].x += (point.x - spots[index].x) * 0.3
            spots[index].y += (point.y - spots[index].y) * 0.3
        } else {
            spots.append(FavoriteSpot(x: point.x, y: point.y, count: 1, last: now))
            if spots.count > 8 { spots.removeFirst(spots.count - 8) }
        }
        favoriteSpots = spots
        saveFavorites()
        Self.log.debug("favorite spots: \(spots.count)")
    }

    func saveFavorites() {
        guard !keepsSpotsInMemory else { return }
        if favoriteSpots.isEmpty {
            UserDefaults.standard.removeObject(forKey: Self.favoritesKey)
        } else if let data = try? JSONEncoder().encode(favoriteSpots) {
            UserDefaults.standard.set(data, forKey: Self.favoritesKey)
        }
    }

    /// The user picked the pet up from here and took it away: this is no longer a favorite spot.
    func forgetFavorite(near point: CGPoint) {
        guard favoriteSpots.contains(where: { $0.contains(point) }) else { return }
        favoriteSpots.removeAll { $0.contains(point) }
        saveFavorites()
    }

    /// A favorite spot it can walk to on the surface it is standing on.
    func reachableFavorite() -> CGFloat? {
        guard !favoriteSpots.isEmpty, !crawls else { return nil }
        let now = Date.now, area = groundSpan(), center = standingCenter
        return favoriteSpots
            .filter { $0.isActive(at: now) && abs($0.y - center.y) < 30 && area.contains(CGFloat($0.x)) && !avoided(CGPoint(x: $0.x, y: $0.y)) }
            .max { $0.count < $1.count }
            .map { CGFloat($0.x) }
    }

    // MARK: - Decision

    /// Picks the next job and starts it.
    func decide(_ now: Date) {
        endHiding()
        if let activity { PetBrain.finish(activity, &needs) }
        var generator = SystemRandomNumberGenerator()
        let choice = forcedActivity ?? PetBrain.choose(needs: needs, situation: situation(now), personality: definition.personality,
                                                       previous: activity, using: &generator)
        forcedActivity = nil
        activity = choice
        arrival = .sit
        decisions.append(choice)
        if decisions.count > 400 { decisions.removeFirst(200) }
        Self.log.debug("decision: \(choice.rawValue, privacy: .public) (tired \(self.needs.tired, format: .fixed(precision: 2)) bored \(self.needs.bored, format: .fixed(precision: 2)) lonely \(self.needs.lonely, format: .fixed(precision: 2)) playful \(self.needs.playful, format: .fixed(precision: 2)))")
        if crawls { performRoaming(choice, now) } else { perform(choice, now) }
    }

    /// Walking, hopping and flying bodies.
    private func perform(_ choice: PetActivity, _ now: Date) {
        switch choice {
        case .nap:
            if Int.random(in: 0..<10) < 6, let favorite = reachableFavorite(), abs(favorite - x) > 30 {
                // Goes to its favorite spot and sleeps there.
                walkTarget = favorite
                running = false
                arrival = .nap
            } else {
                startNap()
            }
        case .rest:
            if Int.random(in: 0..<10) < 4, let favorite = reachableFavorite(), abs(favorite - x) > 40 {
                walkTarget = favorite
                running = false
            } else {
                lookAtPointerIfNear()
                switch Int.random(in: 0..<10) {
                case 0..<2: set(.idle, for: .random(in: 2...4))
                case 2..<4 where definition.has(.lie) && needs.tired > 0.35: set(.lie, for: .random(in: 5...10))
                default: set(.sit, for: .random(in: 4...9))
                }
            }
        case .groom: set(definition.has(.groom) ? .groom : .sit, for: .random(in: 2...4))
        case .snack: set(definition.has(.peck) ? .peck : .sit, for: .random(in: 3...6))
        case .stretch: set(.stretch, for: 1.5)
        case .wander: wander()
        case .explore:
            if visionEnabled, !seenLinesFresh(now) {
                // Looks around before jumping; where to jump is chosen when the look ends.
                climbAfterLook = true
                set(.idle, for: 1)
                look(now)
            } else if Int.random(in: 0..<10) < 7 {
                if !climb() { wander() }
            } else if !approachWall(), !climb() {
                wander()
            }
        case .visit: visit()
        case .beg: beg()
        case .zoomies: startZoomies()
        case .trick: performTrick()
        case .dance:
            set(.dance, for: .random(in: 4...7))
            emit("♪", count: 1, color: .cyan)
        case .home: goHome()
        case .hide: if !startHiding() { wander() }
        }
    }

    /// Crawling and gliding bodies: no gravity, they head toward the target.
    private func performRoaming(_ choice: PetActivity, _ now: Date) {
        let here = CGPoint(x: x, y: y)
        let area = crawlArea(around: here)
        running = false
        var choice = choice
        // If the pointer isn't on this screen it can't go next to it: wanders.
        if choice == .visit || choice == .beg, !area.insetBy(dx: -60, dy: -60).contains(pointer) { choice = .wander }
        func nearby(_ range: ClosedRange<CGFloat>) -> CGPoint {
            pick {
                let angle = CGFloat.random(in: 0..<(2 * .pi)), distance = CGFloat.random(in: range)
                return self.clamped(CGPoint(x: self.x + cos(angle) * distance, y: self.y + sin(angle) * distance), to: area)
            } avoiding: { $0 }
        }
        switch choice {
        case .nap: startNap()
        case .rest:
            lookAtPointerIfNear()
            if topDown, Bool.random() {
                // Spider: turns in place and looks around.
                heading += CGFloat.random(in: -1.6...1.6)
                set(.sit, for: .random(in: 1...3))
            } else {
                set(floats && definition.has(.sit) && Bool.random() ? .sit : .idle, for: .random(in: 2...6))
            }
        case .groom: set(.groom, for: .random(in: 1.5...3))
        case .snack: set(definition.has(.peck) ? .peck : .idle, for: .random(in: 2...4))
        case .stretch: set(.stretch, for: 1.5)
        case .wander: crawlTarget = nearby(120...420)
        case .explore:
            // A spider likes edges and corners; a glider goes elsewhere on the screen.
            crawlTarget = topDown && Bool.random()
                ? pick { self.edgeTarget(in: area) } avoiding: { $0 }
                : pick { CGPoint(x: .random(in: area.minX...area.maxX), y: .random(in: area.minY...area.maxY)) } avoiding: { $0 }
        case .visit:
            crawlTarget = besidePointer(distance: .random(in: 130...210), in: area)
            running = hypot(pointer.x - x, pointer.y - y) > 420
            arrival = .companion
        case .beg:
            crawlTarget = besidePointer(distance: 70, in: area)
            running = hypot(pointer.x - x, pointer.y - y) > 400
            arrival = .beg
        case .zoomies:
            zoomLegs = Int.random(in: 2...3)
            running = true
            pauseUntil = .distantPast
            crawlTarget = pick { CGPoint(x: .random(in: area.minX...area.maxX), y: .random(in: area.minY...area.maxY)) } avoiding: { $0 }
            arrival = .zoom
        case .trick: performTrick()
        case .dance:
            set(.dance, for: .random(in: 3...6))
            emit("♪", count: 1, color: .cyan)
        case .home: goHome()
        case .hide: crawlTarget = nearby(120...420)
        }
    }

    /// A point next to the pointer, inside the screen (never right on top of the pointer).
    private func besidePointer(distance: CGFloat, in area: CGRect) -> CGPoint {
        let mouse = pointer
        // Approaches from the direction it came; a gliding pet likes to stay slightly above the pointer.
        var angle = atan2(y - mouse.y, x - mouse.x) + .random(in: -0.6...0.6)
        if floats { angle = .random(in: 0.3...(CGFloat.pi - 0.3)) }
        return clamped(CGPoint(x: mouse.x + cos(angle) * distance, y: mouse.y + sin(angle) * distance), to: area)
    }

    /// If the pointer is near, it turns to it: so it's clear the pet is aware of the user.
    func lookAtPointerIfNear() {
        let mouse = pointer
        guard hypot(mouse.x - x, mouse.y - y) < 500, abs(mouse.x - x) > 12 else { return }
        if topDown { heading = atan2(mouse.y - y, mouse.x - x) } else { face(mouse.x > x) }
    }

    // MARK: - Arrival

    /// Arrived where it was walking (or crawling).
    func arrived() {
        let reason = arrival
        arrival = .sit
        switch reason {
        case .sit:
            if crawls { set(.idle, for: .random(in: 0.6...3.5)) } else { set(.sit, for: .random(in: 1.5...4)) }
        case .nap:
            startNap()
        case .companion:
            lookAtPointerIfNear()
            PetBrain.petted(&needs, seconds: 0.4)
            set(crawls ? .idle : .sit, for: .random(in: 7...14))
        case .beg:
            lookAtPointerIfNear()
            emit("♥", count: 2, color: .pink)
            if !crawls { squashVelocity += 1.6 }
            set(definition.has(.love) ? .love : .sit, for: .random(in: 4...6))
        case .zoom:
            zoomLegs -= 1
            if zoomLegs > 0 { zoomLeg() } else {
                running = false
                emit("✦", count: 1, color: .yellow)
                set(crawls ? .idle : .sit, for: .random(in: 1.5...3))
            }
        case .alert:
            lookAtPointerIfNear()
            emit("!", count: 2, color: .yellow)
            if !crawls { hopTo(CGPoint(x: x, y: y), height: 34, duration: 0.42) }
            busyUntil = .now.addingTimeInterval(2.5)
        case .enterHome:
            enterHome()
        case .toy:
            reachedToy()
        case .hideEdge:
            slipBehind()
        case .hidePeek:
            // Peeking out from the edge.
            if let hideSpot { face(!hideSpot.left) }
            set(.sit, for: .random(in: 7...13))
            hidePeeking = true
        case .hideOut:
            endHiding()
            set(.sit, for: .random(in: 1.5...3))
        case .fight:
            setAction(.idle)
        }
    }

    // MARK: - Behaviors

    /// Sleeps on its own initiative: until rested (or until someone wakes it).
    func startNap() {
        walkTarget = nil
        crawlTarget = nil
        napping = true
        set(definition.has(.lie) ? .lie : .sleep, for: 2.5)
    }

    func wake() {
        napping = false
    }

    /// While sleeping: lies down, sleeps, z's appear; wakes up stretching when rested. True if sleep continues.
    func napStep(_ now: Date) -> Bool {
        guard napping else { return false }
        if needs.tired < 0.08, now >= busyUntil {
            napping = false
            activity = nil
            set(definition.has(.stretch) ? .stretch : .sit, for: 1.6)
            return true
        }
        if action != .sleep && action != .lie { set(.lie, for: 2.5) }
        if action == .lie && now >= busyUntil { setAction(.sleep) }
        if action == .sleep && now.timeIntervalSince(lastParticle) > 2.6 { emit(["z", "z", "Z"].randomElement()!, count: 1, color: .white) }
        return true
    }

    /// Goes to the user: perches on the window they're working in, otherwise walks near the pointer.
    func visit() {
        freshenSurfaces()
        let mouse = pointer
        // If the pointer isn't on this screen there's nowhere to go: wanders.
        guard screenFrame.insetBy(dx: -40, dy: -200).contains(mouse) else { wander(); return }
        if settings.petClimbsWindows, let front = frontLedge() {
            let onIt = abs(front.y - y) < 2 && front.minX - 4 <= x && x <= front.maxX + 4
            if !onIt, let target = landing(on: front, near: mouse.x) {
                let up = target.y >= y
                hopTo(target, height: max(target.y - y, 0) + (up ? 70 : 40), duration: definition.flies ? 1.1 : (up ? 0.75 : 0.6))
                return
            }
        }
        // On the same ground, slightly beside the pointer (not right under it).
        let area = groundSpan()
        guard area.upperBound - area.lowerBound > 60 else { set(.sit, for: 4); return }
        let side: CGFloat = x < mouse.x ? -1 : 1
        let offset = CGFloat.random(in: 120...220)
        var target = min(max(mouse.x + side * offset, area.lowerBound), area.upperBound)
        if avoided(CGPoint(x: target, y: y + size.height / 2)) {
            target = min(max(mouse.x - side * offset, area.lowerBound), area.upperBound)
        }
        if abs(target - x) < 24 {
            arrival = .companion
            arrived()
            return
        }
        walkTarget = target
        running = abs(target - x) > 380
        arrival = .companion
    }

    /// The top edge of the window the user is working in (the frontmost one).
    private func frontLedge() -> Ledge? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let index = windows.firstIndex(where: { $0.pid == app.processIdentifier }) else { return nil }
        let top = windows[index].rect.maxY
        return baseLedges.first { $0.owner == index && abs($0.y - top) < 1 }
    }

    /// A point on a line, near the desired spot and reachable by jumping.
    private func landing(on ledge: Ledge, near wanted: CGFloat) -> CGPoint? {
        let reachX: CGFloat = definition.flies ? 900 : 420
        let rise = ledge.y - y
        guard rise < (definition.flies ? 900 : 480), -rise < (definition.flies ? 900 : 520) else { return nil }
        let low = max(ledge.minX + 20, x - reachX), high = min(ledge.maxX - 20, x + reachX)
        guard low <= high else { return nil }
        // Lands beside the pointer, not on top of it.
        for offset in [CGFloat(90), -90, 150, -150, 40, -40, 0] {
            let px = min(max(wanted + offset, low), high)
            if isVisible(x: px, ledge: ledge), !avoided(CGPoint(x: px, y: ledge.y + size.height / 2)) {
                return CGPoint(x: px, y: ledge.y)
            }
        }
        return nil
    }

    /// Comes next to the pointer and asks for attention.
    func beg() {
        let mouse = pointer
        let area = groundSpan()
        // If the pointer is at the same level and reachable on foot it goes next to it; otherwise it settles for coming near.
        guard mouse.y < y + 280, mouse.y > y - 60, mouse.x > area.lowerBound - 80, mouse.x < area.upperBound + 80 else {
            visit()
            return
        }
        let side: CGFloat = x < mouse.x ? -1 : 1
        let target = min(max(mouse.x + side * 46, area.lowerBound), area.upperBound)
        guard !avoided(CGPoint(x: target, y: y + size.height / 2)) else { visit(); return }
        if abs(target - x) < 10 {
            arrival = .beg
            arrived()
            return
        }
        walkTarget = target
        running = abs(target - x) > 260
        arrival = .beg
    }

    /// Rush: a few laps from one end to the other.
    func startZoomies() {
        zoomLegs = Int.random(in: 2...3)
        emit("✦", count: 1, color: .yellow)
        zoomLeg()
    }

    private func zoomLeg() {
        if crawls {
            let area = crawlArea(around: CGPoint(x: x, y: y))
            crawlTarget = pick { CGPoint(x: .random(in: area.minX...area.maxX), y: .random(in: area.minY...area.maxY)) } avoiding: { $0 }
            running = true
            pauseUntil = .distantPast
            arrival = .zoom
            return
        }
        let area = groundSpan()
        let low = max(area.lowerBound, x - 520), high = min(area.upperBound, x + 520)
        guard high - low > 120 else {
            // In a tight spot: jumps in place.
            zoomLegs = 0
            hopTo(CGPoint(x: x, y: y), height: 40, duration: 0.45)
            return
        }
        let target = abs(high - x) > abs(x - low) ? high : low
        guard !avoided(CGPoint(x: target, y: y + size.height / 2)) else { zoomLegs = 0; set(.sit, for: 2); return }
        walkTarget = target
        running = true
        arrival = .zoom
    }

    // MARK: - Hiding behind a window

    /// Hides behind a nearby window and peeks from its edge. False if there is no suitable window.
    func startHiding() -> Bool {
        guard !crawls, pose == .upright, !airborne, leap == nil, let panel, panel.level == .floating else { return false }
        freshenSurfaces()
        let area = groundSpan()
        let middle = y + size.height / 2
        var options: [HideSpot] = []
        for (index, window) in windows.enumerated() {
            let rect = window.rect
            // A window wide enough that extends down and up far enough to cover its body.
            guard rect.minY <= y + 8, rect.maxY >= y + size.height + 12, rect.width > size.width * 3 else { continue }
            for left in [true, false] {
                let edge = left ? rect.minX : rect.maxX
                let outside = left ? edge - size.width * 0.62 : edge + size.width * 0.62
                guard outside > area.lowerBound + 4, outside < area.upperBound - 4, abs(outside - x) < 900, abs(outside - x) > 20,
                      !avoided(CGPoint(x: outside, y: middle)) else { continue }
                // There must be no other window in front: neither covering the edge nor the half left outside.
                let inside = CGPoint(x: left ? edge + 6 : edge - 6, y: middle)
                let out = CGPoint(x: left ? edge - size.width * 0.4 : edge + size.width * 0.4, y: middle)
                guard !windows.prefix(index).contains(where: { $0.rect.contains(inside) || $0.rect.contains(out) }) else { continue }
                options.append(HideSpot(window: window.id, edge: edge, left: left, outside: outside))
            }
        }
        guard let spot = options.min(by: { abs($0.outside - x) < abs($1.outside - x) }) else { return false }
        Self.log.debug("going to hide (window \(spot.window), \(spot.left ? "left" : "right", privacy: .public) edge)")
        hideSpot = spot
        hidePeeking = false
        walkTarget = spot.outside
        running = false
        arrival = .hideEdge
        return true
    }

    /// Reached the window's edge: goes behind it (the panel is placed right below that window), half stays outside.
    private func slipBehind() {
        guard let spot = hideSpot, let panel, windows.contains(where: { $0.id == spot.window }) else {
            endHiding()
            set(.sit, for: 2)
            return
        }
        panel.level = .normal
        panel.order(.below, relativeTo: spot.window)
        hiddenBehind = true
        // Less than half of its body is behind the window: its head stays outside.
        walkTarget = spot.left ? spot.edge - size.width * 0.08 : spot.edge + size.width * 0.08
        running = false
        arrival = .hidePeek
    }

    /// While hiding: if the window moved or closed it is startled and comes out; comes out by itself when time is up. True if hiding continues.
    func hideStep(_ now: Date) -> Bool {
        guard let spot = hideSpot else { return false }
        if hiddenBehind {
            let still = windows.first { $0.id == spot.window }.map { abs((spot.left ? $0.rect.minX : $0.rect.maxX) - spot.edge) < 4 } ?? false
            if !still {
                emit("!", count: 1, color: .yellow)
                endHiding()
                walkTarget = nil
                set(.scared, for: 0.8)
                return true
            }
        }
        if hidePeeking {
            if hovering { busyUntil = max(busyUntil, now.addingTimeInterval(0.5)) }
            guard now >= busyUntil, walkTarget == nil else { return true }
            // Hid long enough: walks out.
            hidePeeking = false
            walkTarget = spot.outside
            running = false
            arrival = .hideOut
        }
        return walkTarget != nil
    }

    /// Ends hiding: the panel goes back above everything.
    func endHiding() {
        guard hideSpot != nil || hiddenBehind else { return }
        hideSpot = nil
        hidePeeking = false
        if arrival == .hideEdge || arrival == .hidePeek || arrival == .hideOut { arrival = .sit }
        guard hiddenBehind else { return }
        hiddenBehind = false
        panel?.level = .floating
        if !hiddenForFullscreen { panel?.orderFrontRegardless() }
    }

    // MARK: - Notch home

    /// Goes home (the notch): flying and gliding pets really fly, walking ones stretch and slip in with a sparkle.
    func goHome() {
        guard let notch = homeNotch else { startNap(); return }
        homeTask?.cancel()
        if crawls {
            // If far, it goes fast: it shouldn't crawl for minutes from the other end of the screen to its home.
            crawlTarget = CGPoint(x: notch.midX, y: notch.minY - 2)
            running = hypot(notch.midX - x, notch.minY - y) > 420
            pauseUntil = .distantPast
            arrival = .enterHome
            return
        }
        if definition.flies {
            let target = CGPoint(x: notch.midX, y: notch.minY - size.height * 0.6)
            let distance = hypot(target.x - x, target.y - y)
            hopTo(target, height: 30, duration: min(max(Double(distance) / 620, 0.9), 2.4), home: true)
            return
        }
        // Stretches, vanishes with a sparkle.
        set(definition.has(.lie) ? .lie : .sit, for: 3)
        homeTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1300))
            guard !Task.isCancelled else { return }
            let pet = DesktopPet.shared
            guard pet.panel != nil, !pet.dragging, !pet.hiding else { return }
            pet.sparkle()
            pet.vanished = true
            try? await Task.sleep(for: .milliseconds(420))
            guard !Task.isCancelled, pet.panel != nil, !pet.dragging, !pet.hiding else { return }
            pet.enterHome()
        }
    }

    func enterHome() {
        endHiding()
        guard let notch = homeNotch else {
            vanished = false
            startNap()
            return
        }
        Self.log.debug("entered home")
        homeTask = nil
        atHome = true
        peeking = false
        napping = false
        vanished = true
        homeSince = .now
        nextPeek = .now.addingTimeInterval(.random(in: 14...30))
        homeRect = notch
        pose = .upright
        cling = nil
        airborne = false
        leap = nil
        walkTarget = nil
        crawlTarget = nil
        hovering = false
        panel?.ignoresMouseEvents = true
        // Waits right under the notch (invisible); the z's float from there.
        x = notch.midX
        y = crawls ? notch.minY - size.height * 0.6 : notch.minY - size.height - 4
        setAction(.sleep)
    }

    /// While at home: now and then peeks out, z's float; comes out when rested or called.
    func homeStep(_ now: Date) -> Bool {
        guard let notch = homeNotch, settings.petSleepsInNotch else {
            leaveHome()
            return false
        }
        homeRect = notch
        let quiet = situation(now).quiet
        if needs.tired < 0.06, !quiet, !isUserIdle, now.timeIntervalSince(homeSince) > 40, !peeking {
            leaveHome()
            return false
        }
        if peeking {
            // Head stretched down from the notch: slowly comes down, looks, pulls back.
            let elapsed = now.timeIntervalSince(peekStart)
            let span = size.height * 0.55
            let out: CGFloat
            if hovering {
                out = 1
                peekStart = now.addingTimeInterval(-0.4)
                if now.timeIntervalSince(lastParticle) > 0.7 { emit("♥", count: 1, color: .pink) }
            } else if elapsed < 0.35 {
                out = CGFloat(elapsed / 0.35)
            } else if elapsed < 2.9 {
                out = 1
            } else if elapsed < 3.25 {
                out = CGFloat(1 - (elapsed - 2.9) / 0.35)
            } else {
                peeking = false
                vanished = true
                pose = .upright
                x = notch.midX
                y = crawls ? notch.minY - size.height * 0.6 : notch.minY - size.height - 4
                setAction(.sleep)
                nextPeek = now.addingTimeInterval(.random(in: 25...70))
                panel?.ignoresMouseEvents = true
                return false
            }
            if crawls {
                y = notch.minY + size.height * 0.4 - span * out
            } else {
                // Upside down like on the ceiling: the top of the body stays inside the notch.
                y = notch.minY + size.height - span * out
            }
            return elapsed < 0.4 || elapsed > 2.85
        }
        if now >= nextPeek {
            peeking = true
            peekStart = now
            vanished = false
            x = min(max(notch.midX + .random(in: -notch.width / 4...notch.width / 4), notch.minX + size.width / 2), notch.maxX - size.width / 2)
            if crawls {
                heading = -.pi / 2
            } else {
                pose = .ceiling
                face(Bool.random())
            }
            setAction(.idle)
            return true
        }
        // So it's clear it's asleep: z's floating down from the notch.
        if now.timeIntervalSince(lastParticle) > 4.5 {
            emit(["z", "z", "Z"].randomElement()!, count: 1, color: .white, rise: -16)
        }
        return false
    }

    /// Leaves home: drops from under the notch (a flying one glides down).
    func leaveHome() {
        guard atHome else { return }
        Self.log.debug("left home")
        let notch = homeNotch ?? homeRect
        atHome = false
        peeking = false
        napping = false
        activity = nil
        vanished = false
        pose = .upright
        cling = nil
        let frame = screenFrame
        x = min(max(notch.midX + .random(in: -notch.width / 3...notch.width / 3), frame.minX + size.width), frame.maxX - size.width)
        busyUntil = .now
        if crawls {
            y = notch.minY - size.height * 0.6
            crawlTarget = clamped(CGPoint(x: x + .random(in: -160...160), y: y - .random(in: 140...320)), to: crawlArea(around: CGPoint(x: x, y: y)))
            arrival = .sit
            return
        }
        y = notch.minY - size.height - 2
        airborne = true
        vy = 0
        vx = .random(in: -40...40)
        setAction(definition.flies ? .fly : .fall)
    }

    // MARK: - Events in the app

    /// Every half second: whether anything new happened in the app (agent asking a question, job finished, music started…).
    func sense(_ now: Date) {
        guard now.timeIntervalSince(senses.read) > 0.5 else { return }
        var seen = senses
        seen.read = now
        let center = LiveActivityCenter.shared
        seen.approval = center.approvalActive
        seen.transient = center.transient?.kindKey
        seen.music = MediaController.shared.isPlaying
        seen.quiet = center.meetingActive || center.screenShareActive
        seen.watching = userIsWatching || !seenFullscreen.isEmpty || !fullscreenDisplays.isEmpty
        if seen.watching { lastWatching = now }
        let before = senses
        senses = seen
        // Video or game started: a running raid ends immediately, a pending "Raid incoming" card closes.
        if seen.watching != before.watching || !watchLogged {
            watchLogged = true
            Self.log.notice("watching / game: \(seen.watching ? "started" : "ended", privacy: .public) (fullscreen \(self.seenFullscreen.count + self.fullscreenDisplays.count), frontmost \(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "-", privacy: .public), playing \(MediaController.shared.isPlaying ? (MediaController.shared.bundleIdentifier ?? "?") : "-", privacy: .public))")
        }
        if seen.watching, !before.watching {
            endEvent()
            if PetEventCenter.shared.phase == .incoming { PetEventCenter.shared.dismiss() }
            endGame(quietly: true)
        }
        guard panel != nil, !hiding, !dragging, !hiddenForFullscreen else { return }

        // Reactions come from the rule list (see PetRules.swift); the default list is the old hard-coded behaviors.
        if seen.approval, !before.approval { fire(.agentApproval) }
        if seen.transient != before.transient, let event = seen.transient, let trigger = PetTrigger(transient: event) { fire(trigger) }
        if seen.music, !before.music { fire(.musicStarted) }
        // Meeting or screen sharing started: decide right away (retreat to its home); a running raid ends too.
        if seen.quiet, !before.quiet {
            endEvent()
            if !atHome, isFree { busyUntil = now }
        }
        scheduleEvents(now)
    }

    /// Whether it can start something new right now (not airborne, clinging or being carried).
    var isFree: Bool {
        !dragging && !hiding && leap == nil && !airborne && pose == .upright && !atHome
    }

    /// Agent is waiting for permission: wakes up, runs to the user, jumps to let them know.
    func summon() {
        Self.log.debug("event: agent waiting for permission")
        if atHome { leaveHome(); return }
        endHiding()
        wake()
        guard isFree else { emit("!", count: 2, color: .yellow); return }
        activity = nil
        if crawls {
            crawlTarget = besidePointer(distance: 90, in: crawlArea(around: CGPoint(x: x, y: y)))
            running = true
            pauseUntil = .distantPast
            arrival = .alert
            busyUntil = .now
            return
        }
        let area = groundSpan(), mouse = pointer
        let target = min(max(mouse.x + (x < mouse.x ? -60 : 60), area.lowerBound), area.upperBound)
        if abs(target - x) < 30 || avoided(CGPoint(x: target, y: y + size.height / 2)) {
            arrival = .alert
            arrived()
        } else {
            walkTarget = target
            running = true
            arrival = .alert
            busyUntil = .now
        }
    }

    /// Agent finished its work: rejoices.
    func celebrate() {
        Self.log.debug("event: agent finished")
        guard !atHome, !napping, isFree else { return }
        activity = nil
        walkTarget = nil
        crawlTarget = nil
        emit("✓", count: 1, color: .green)
        emit("✦", count: 2, color: .yellow)
        if crawls {
            squashVelocity += 2
            set(definition.has(.dance) ? .dance : .idle, for: 2.5)
        } else {
            hopTo(CGPoint(x: x, y: y), height: 42, duration: 0.5)
            forcedActivity = definition.has(.dance) ? .dance : (definition.has(.trick) ? .trick : nil)
        }
    }

    /// Small good news like a finished download.
    func cheer() {
        guard !atHome, !napping else { return }
        emit("✓", count: 1, color: .green)
    }

    /// Timer finished: gets startled and lets you know.
    func startle(hop: Bool) {
        if atHome { return }
        wake()
        emit("!", count: 1, color: .yellow)
        guard hop, isFree, !crawls else { return }
        hopTo(CGPoint(x: x, y: y), height: 30, duration: 0.4)
    }

    /// Break reminder: stretches, then invites you to play.
    func inviteToPlay() {
        guard !atHome, isFree else { return }
        wake()
        activity = nil
        walkTarget = nil
        if definition.has(.stretch) { set(.stretch, for: 1.5) }
        forcedActivity = .beg
    }

    /// User is back: wakes up, runs over and greets them.
    func greet() {
        Self.log.debug("event: user is back")
        if atHome { leaveHome() }
        endHiding()
        wake()
        needs.lonely = max(needs.lonely, 0.5)
        forcedActivity = .beg
    }
}

extension DesktopPet {
    /// At launch, count the current state as "seen": so music already playing or a pending question isn't treated as a new event.
    func primeSenses() {
        let center = LiveActivityCenter.shared
        senses = Senses(approval: center.approvalActive, transient: center.transient?.kindKey,
                        music: MediaController.shared.isPlaying,
                        quiet: center.meetingActive || center.screenShareActive, read: .now)
    }
}
