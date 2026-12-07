import AppKit
import SwiftUI

/// `--pet-sim <folder> [pet] [scenario…]`: tries the pet's mind, body and games with the real engine but a fake
/// pointer; writes what it did to `log.txt` and layer images of key moments to `sheet.png`.
/// Does not look at the screen and does not move the real mouse: works even when the screen is locked.
/// Scenarios: free, pet, social, nap, home, events, fetch, laser, treat, climb (all if empty); also raid, card, hide, tag, rules and event names (bugHunt, treasure, stars, duel, thief, butterfly, fireflies, collect).
/// If `--unseen` is added the windows stay transparent: nothing is visible on screen, images are taken from the layers.
extension DesktopPet {
    static func simulate(output: URL, petID: String?, scenarios: [String]) {
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let pet = DesktopPet.shared
        let settings = AppSettings.shared
        let previousID = settings.petID, previousVision = settings.petSeesLines, previousChase = settings.petChasesCursor
        if let petID { settings.petID = petID }
        settings.petSeesLines = false
        settings.petChasesCursor = false
        pet.ignoresIdle = true
        pet.keepsSpotsInMemory = true
        pet.avoidSpots = []
        pet.favoriteSpots = []
        // The notch is only needed for the home scenario (so it does not overlap the running app's notch).
        if scenarios.isEmpty || scenarios.contains("home") { NotchManager.shared.start() }
        pet.pointerOverride = CGPoint(x: -4000, y: -4000)
        pet.start()
        pet.needs = PetNeeds()
        let wanted = Set(scenarios.isEmpty ? ["free", "pet", "social", "nap", "home", "events", "drag", "fetch", "laser", "treat", "climb"] : scenarios)
        let begin = Date.now
        var log = "pet: \(pet.definition.name)  body: \(pet.definition.kind.rawValue)  climbs: \(pet.canClimb)  personality: \(pet.definition.personality)\n"
        var shots: [(String, CGImage)] = []

        func state() -> String {
            let n = pet.needs
            var text = String(format: "%6.1f  x %5.0f y %5.0f  %@ %-7@", Date.now.timeIntervalSince(begin), pet.x, pet.y,
                              String(describing: pet.pose), pet.action.rawValue)
            text += "  job \(pet.activity?.rawValue ?? "-")"
            text += String(format: "  [tired %.2f bored %.2f lonely %.2f playful %.2f]", n.tired, n.bored, n.lonely, n.playful)
            if pet.atHome { text += pet.peeking ? "  AT HOME (peeking)" : "  AT HOME" }
            if pet.napping { text += "  sleeping" }
            if let game = pet.game, let toy = pet.toy {
                text += String(format: "  game %@/%@ toy (%.0f, %.0f)%@", String(describing: game.kind), String(describing: game.phase),
                               toy.position.x, toy.position.y, toy.carried ? " in mouth" : toy.resting ? " on ground" : "")
            }
            return text
        }
        func note(_ label: String) { log += state() + "  ← " + label + "\n" }
        func shot(_ name: String) {
            if let image = pet.view?.snapshot(background: CGColor(gray: 0.86, alpha: 1)) { shots.append((name, image)) }
        }
        /// Waits for `seconds`; writes one line every `every` seconds.
        func run(_ seconds: TimeInterval, _ label: String, every: TimeInterval = 1) {
            let until = Date.now.addingTimeInterval(seconds)
            while Date.now < until {
                pump(min(every, max(until.timeIntervalSinceNow, 0.01)))
                note(label)
            }
        }
        /// Waits until the condition holds (at most `limit` s).
        @discardableResult
        func wait(_ limit: TimeInterval, _ label: String, until done: () -> Bool) -> Bool {
            let deadline = Date.now.addingTimeInterval(limit)
            while Date.now < deadline {
                if done() { note(label + " ✓"); return true }
                pump(0.1)
            }
            note(label + " ✗ (timed out)")
            return false
        }
        func calm() {
            pet.endGame(quietly: true)
            pet.endEvent()
            pet.homeTask?.cancel()
            if pet.atHome { pet.leaveHome() }
            pet.napping = false
            pet.forcedQuiet = nil
            pet.timeScale = 1
            pet.activity = nil
            pet.walkTarget = nil
            pet.crawlTarget = nil
            if pet.pose != .upright { pet.letGo() }
            wait(4, "landed") { !pet.airborne && pet.leap == nil }
            pet.needs = PetNeeds()
            pet.pointerOverride = CGPoint(x: -4000, y: -4000)
            pet.set(.sit, for: 0.3)
        }
        func floorPoint(_ dx: CGFloat) -> CGPoint {
            let frame = pet.screenFrame
            return CGPoint(x: min(max(pet.x + dx, frame.minX + 120), frame.maxX - 120), y: frame.minY + 30)
        }

        pump(2)
        note("start")
        shot("start")

        if wanted.contains("free") {
            // A sped-up half hour: needs build up 40 times faster.
            log += "\n== free (needs ×40) ==\n"
            pet.timeScale = 30
            pet.decisions = []
            // The pointer is in the middle of the screen, a bit above the ground.
            pet.pointerOverride = CGPoint(x: pet.screenFrame.midX, y: pet.screenFrame.minY + 240)
            run(90, "free", every: 3)
            var counts: [PetActivity: Int] = [:]
            for decision in pet.decisions { counts[decision, default: 0] += 1 }
            log += "decisions: " + counts.sorted { $0.value > $1.value }.map { "\($0.key.rawValue) ×\($0.value)" }.joined(separator: ", ") + "\n"
            shot("free")
            calm()
        }

        if wanted.contains("pet") {
            log += "\n== petting and favorite spot ==\n"
            pet.needs.lonely = 0.8
            pet.pointerOverride = CGPoint(x: pet.bodyRect.midX, y: pet.bodyRect.midY)
            run(3.2, "pointer over it", every: 0.8)
            shot("being petted")
            pet.pointerOverride = CGPoint(x: -4000, y: -4000)
            run(1, "pointer withdrawn")
            log += "favorite spots: \(pet.favoriteSpots.map { "(\(Int($0.x)), \(Int($0.y))) ×\($0.count)" })\n"
            calm()
        }

        if wanted.contains("social") {
            log += "\n== asking for attention: comes next to the pointer ==\n"
            pet.pointerOverride = floorPoint(520)
            pet.needs.lonely = 0.95
            pet.forcedActivity = .beg
            pet.busyUntil = .now
            run(1, "wants attention", every: 0.5)
            wait(9, "reached the pointer") { pet.walkTarget == nil && pet.crawlTarget == nil && pet.leap == nil }
            shot("wants attention")
            log += String(format: "distance to pointer: %.0f\n", abs(pet.pointer.x - pet.x))
            calm()
            log += "\n== visit: next to the user ==\n"
            pet.pointerOverride = floorPoint(-600)
            pet.forcedActivity = .visit
            pet.busyUntil = .now
            run(1, "visit", every: 0.5)
            wait(10, "reached the user") { pet.walkTarget == nil && pet.crawlTarget == nil && pet.leap == nil && !pet.airborne }
            shot("visit")
            calm()
            log += "\n== running around ==\n"
            pet.needs.playful = 0.95
            pet.forcedActivity = .zoomies
            pet.busyUntil = .now
            run(4, "running around", every: 0.5)
            shot("running around")
            calm()
        }

        if wanted.contains("nap") {
            log += "\n== sleep ==\n"
            pet.needs.tired = 0.95
            pet.busyUntil = .now
            pet.forcedQuiet = false
            let wasHome = settings.petSleepsInNotch
            settings.petSleepsInNotch = false
            wait(20, "fell asleep") { pet.napping && pet.action == .sleep }
            shot("sleeping")
            pet.needs.tired = 0
            wait(8, "woke up") { !pet.napping }
            pump(0.5)
            shot("woke up")
            settings.petSleepsInNotch = wasHome
            calm()
        }

        if wanted.contains("home") {
            log += "\n== notch home (meeting started) ==\n"
            log += "notch: \(String(describing: pet.homeNotch))\n"
            pet.forcedQuiet = true
            pet.busyUntil = .now
            wait(12, "entered the home") { pet.atHome }
            run(2, "at home", every: 1)
            pet.nextPeek = .now
            pump(0.5)
            note("peeking")
            shot("peeking from the notch")
            pump(0.9)
            shot("peeking 2")
            log += "position of the view while peeking: \(pet.bodyRect), notch \(pet.homeRect)\n"
            pet.forcedQuiet = false
            pet.tapped()
            note("clicked")
            run(2.6, "coming out", every: 0.4)
            shot("left the home")
            calm()
        }

        if wanted.contains("events") {
            log += "\n== events ==\n"
            pet.pointerOverride = floorPoint(450)
            pet.summon()
            run(1, "agent waiting for permission", every: 0.5)
            wait(8, "ran to the user") { pet.walkTarget == nil && pet.crawlTarget == nil && pet.leap == nil && !pet.airborne }
            shot("giving news")
            calm()
            pet.celebrate()
            pump(0.3)
            shot("celebrating")
            run(3, "agent finished", every: 0.6)
            calm()
            pet.needs.tired = 0.95
            pet.startNap()
            pump(3.5)
            note("while sleeping")
            pet.pointerOverride = floorPoint(300)
            pet.greet()
            run(5, "greeting", every: 0.7)
            calm()
        }

        if wanted.contains("drag") {
            log += "\n== holding, carrying, throwing (with the view's mouse handlers) ==\n"
            guard let view = pet.view,
                  let event = NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                                 context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
            // Click: jumps (or does its show).
            pet.pointerOverride = CGPoint(x: pet.bodyRect.midX, y: pet.bodyRect.midY)
            pump(0.3)
            log += "catches clicks while hovering over it: \(pet.panel?.ignoresMouseEvents == false)\n"
            view.mouseDown(with: event)
            view.mouseUp(with: event)
            pump(0.15)
            note("clicked")
            wait(3, "click finished") { pet.leap == nil && !pet.airborne }
            // Move slowly and release.
            pet.set(.sit, for: 5)
            pet.pointerOverride = CGPoint(x: pet.bodyRect.midX, y: pet.bodyRect.midY)
            pump(0.3)
            let start = pet.pointer
            view.mouseDown(with: event)
            for index in 1...20 {
                pet.pointerOverride = CGPoint(x: start.x + CGFloat(index) * 13, y: start.y + CGFloat(index) * 16)
                view.mouseDragged(with: event)
                pump(0.03)
            }
            log += "being carried: \(pet.dragging)\n"
            pump(0.4)
            note("being held")
            shot("being held")
            view.mouseUp(with: event)
            pet.pointerOverride = CGPoint(x: -4000, y: -4000)
            log += "released: carried \(pet.dragging), airborne \(pet.airborne)\n"
            wait(4, "landed") { !pet.airborne && pet.leap == nil }
            log += "remembered spots: \(pet.avoidSpots.map { "(\(Int($0.x)), \(Int($0.y))) ×\($0.count)" })\n"
            // Throw.
            pet.set(.sit, for: 5)
            pet.pointerOverride = CGPoint(x: pet.bodyRect.midX, y: pet.bodyRect.midY)
            pump(0.3)
            let from = pet.pointer
            view.mouseDown(with: event)
            for index in 1...6 {
                pet.pointerOverride = CGPoint(x: from.x + CGFloat(index) * 45, y: from.y + CGFloat(index) * 26)
                view.mouseDragged(with: event)
                pump(0.015)
            }
            view.mouseUp(with: event)
            pet.pointerOverride = CGPoint(x: -4000, y: -4000)
            log += String(format: "thrown: vx %.0f vy %.0f airborne %@\n", pet.vx, pet.vy, pet.airborne ? "yes" : "no")
            pump(0.25)
            shot("thrown")
            wait(5, "landed after the throw") { !pet.airborne && pet.leap == nil && pet.pose == .upright }
            calm()
        }

        if wanted.contains("raid") {
            log += "\n== raid ==\n"
            let wasEvents = settings.petEventsEnabled, wasRaids = settings.petRaidsEnabled, wasOff = settings.petRaidEnemiesOff
            settings.petEventsEnabled = true
            settings.petRaidsEnabled = true
            settings.petRaidEnemiesOff = []
            // If `emoji` was also requested the enemies come as emoji (an attempt at changing their look).
            let wasLooks = settings.petRaidEnemyLooks
            if wanted.contains("emoji") {
                settings.petRaidEnemyLooks = ["slime": "emoji:👾", "skeleton": "emoji:🤖", "bat": "emoji:🦇", "shade": "emoji:👻", "bug": "emoji:🐀", "boss": "emoji:🐉"]
            }
            log += "enemy roster: \(pet.raidRoster.map(\.rawValue)), courage: \(pet.definition.personality.courage)\n"
            pet.startRaid()
            log += "stage open: \(pet.stage != nil), \(pet.raid?.queue.count ?? -1) enemies queued\n"
            var shotsTaken = 0
            let raidStart = Date.now
            while pet.raid != nil, Date.now.timeIntervalSince(raidStart) < 80 {
                pump(0.5)
                if let raid = pet.raid {
                    let enemies = raid.enemies.map { String(format: "%@(%.0f,%.0f)", $0.kind.rawValue, $0.x, $0.y) }.joined(separator: " ")
                    note("destroyed \(raid.kills) escaped \(raid.escaped) queued \(raid.queue.count) | \(enemies)")
                    let elapsed = Date.now.timeIntervalSince(raidStart)
                    let close = raid.enemies.contains { abs($0.x - pet.x) < 150 }
                    if shotsTaken < 3, elapsed > Double(4 + shotsTaken * 6), close, let stage = pet.stage {
                        shotsTaken += 1
                        let area = CGRect(x: pet.bodyRect.midX - 330, y: raid.floor - 6, width: 660, height: 330)
                        if let image = stage.snapshot(of: area) {
                            _ = PetImporter.writePNG(image, to: output.appendingPathComponent("baskin-sahne-\(shotsTaken).png"))
                        }
                        capture(area, to: output.appendingPathComponent("baskin-ekran-\(shotsTaken).png"))
                        shot("raid \(shotsTaken)")
                    }
                }
            }
            log += "raid over: \(pet.raid == nil), stage closed: \(pet.stage == nil), time \(Int(Date.now.timeIntervalSince(raidStart))) s, notch card: \(PetEventCenter.shared.phase)\n"
            run(3, "after the raid", every: 1)
            settings.petEventsEnabled = wasEvents
            settings.petRaidsEnabled = wasRaids
            settings.petRaidEnemiesOff = wasOff
            settings.petRaidEnemyLooks = wasLooks
            calm()
        }

        /// Scene layers and the pet's layers in one image (does not look at the screen; also works in invisible mode).
        func scene(_ area: CGRect, on stage: EventStage) -> CGImage? {
            guard let base = stage.snapshot(of: area),
                  let context = CGContext(data: nil, width: base.width, height: base.height, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            context.draw(base, in: CGRect(x: 0, y: 0, width: base.width, height: base.height))
            if let panel = pet.panel, let sprite = pet.view?.snapshot(scale: 1) {
                context.interpolationQuality = .none
                context.draw(sprite, in: panel.frame.offsetBy(dx: -area.minX, dy: -area.minY))
            }
            return context.makeImage()
        }

        for kind in PetEventKind.allCases where kind != .raid && wanted.contains(kind.rawValue) {
            log += "\n== event: \(kind.rawValue) ==\n"
            let wasEvents = settings.petEventsEnabled, wasFound = settings.petFoundToys, wasToy = settings.petFetchToy
            settings.petEventsEnabled = true
            pet.startEncounter(kind)
            log += "stage open: \(pet.stage != nil), event: \(pet.encounter?.kind.rawValue ?? "-"), notch card: \(PetEventCenter.shared.phase) (\(PetEventCenter.shared.kind.rawValue))\n"
            var taken = 0
            let start = Date.now
            var lastCaught = 0, lastPhase = 0
            let openStage = pet.stage
            while let event = pet.encounter, Date.now.timeIntervalSince(start) < 60 {
                pump(0.25)
                var detail = "caught \(event.caught)/\(event.total) phase \(event.phase)"
                if let bug = event.bug { detail += String(format: " bug x %.0f %@ misses %d", bug.x, bug.moving ? "running" : "standing", bug.misses) }
                if let chest = event.chest { detail += String(format: " chest x %.0f %@", chest.x, chest.opened ? "open" : chest.digStart != nil ? "being poked" : "closed") }
                if !event.stars.isEmpty { detail += " stars " + event.stars.map { String(format: "(%.0f,%.0f)", $0.x, $0.y) }.joined() }
                if let actor = event.actor { detail += String(format: " other (%.0f,%.0f)", actor.x, actor.y) }
                if kind == .duel { detail += " rival \(event.rivalScore)" }
                if !event.items.isEmpty, kind != .fireflies { detail += " items " + event.items.map { String(format: "%.0f%@", $0.x, $0.carried ? "*" : "") }.joined(separator: ",") }
                note(detail)
                let elapsed = Date.now.timeIntervalSince(start)
                let interesting = event.caught != lastCaught || event.phase != lastPhase || elapsed > Double(3 + taken * 5)
                lastCaught = event.caught
                lastPhase = event.phase
                if taken < 5, interesting, let stage = pet.stage {
                    taken += 1
                    let area = CGRect(x: pet.bodyRect.midX - 330, y: event.floor - 6, width: 660, height: 330)
                    if let image = scene(area, on: stage) {
                        _ = PetImporter.writePNG(image, to: output.appendingPathComponent("\(kind.rawValue)-sahne-\(taken).png"))
                    }
                    capture(area, to: output.appendingPathComponent("\(kind.rawValue)-ekran-\(taken).png"))
                    shot("\(kind.rawValue) \(taken)")
                }
            }
            if kind == .treasure, let stage = openStage {
                pump(0.9)
                let area = CGRect(x: pet.bodyRect.midX - 330, y: pet.screenFrame.minY, width: 660, height: 330)
                capture(area, to: output.appendingPathComponent("treasure-ekran-acik.png"))
                if let image = scene(area, on: stage) { _ = PetImporter.writePNG(image, to: output.appendingPathComponent("treasure-sahne-acik.png")) }
            }
            log += "event over: \(pet.encounter == nil), time \(Int(Date.now.timeIntervalSince(start))) s, notch card: \(PetEventCenter.shared.phase)\n"
            if kind == .treasure { log += "found toys: \(settings.petFoundToys), fetch toy: “\(settings.petFetchToy)”\n" }
            run(4, "after the event", every: 1)
            log += "stage closed: \(pet.stage == nil)\n"
            settings.petEventsEnabled = wasEvents
            settings.petFoundToys = wasFound
            settings.petFetchToy = wasToy
            calm()
        }

        if wanted.contains("tag") {
            log += "\n== tag ==\n"
            pet.pointerOverride = floorPoint(700)
            pet.startTag()
            log += "game open: \(pet.tag != nil)\n"
            run(1.2, "pointer far away: watches", every: 0.4)
            // Pointer approaches: the pet should run away.
            let before = pet.x
            for step in 0..<12 {
                pet.pointerOverride = CGPoint(x: pet.x + (pet.pointer.x >= pet.x ? 1 : -1) * CGFloat(max(260 - step * 14, 90)), y: pet.y + 20)
                pump(0.2)
            }
            note(String(format: "pointer approached: pet ran %.0f points", abs(pet.x - before)))
            shot("running away")
            // Pointer lands on it: it is caught, being "it" passes to the pet.
            wait(4, "landed") { pet.leap == nil && !pet.airborne }
            pet.pointerOverride = CGPoint(x: pet.bodyRect.midX, y: pet.bodyRect.midY)
            wait(3, "caught (pet is now it)") {
                pet.pointerOverride = CGPoint(x: pet.bodyRect.midX, y: pet.bodyRect.midY)
                return pet.tag?.petIsIt == true
            }
            // Pointer runs away: the pet should chase and touch it.
            pet.pointerOverride = CGPoint(x: min(max(pet.x + (pet.x > pet.screenFrame.midX ? -320 : 320), pet.screenFrame.minX + 80), pet.screenFrame.maxX - 80), y: pet.y + 24)
            run(0.6, "pointer ran away", every: 0.3)
            shot("chasing")
            wait(8, "pet touched the pointer (user is now it)") { pet.tag?.petIsIt == false && (pet.tag?.swaps ?? 0) >= 2 }
            log += "number of swaps: \(pet.tag?.swaps ?? -1)\n"
            // Pointer is up high: it should jump and touch.
            pet.pointerOverride = CGPoint(x: pet.bodyRect.midX, y: pet.bodyRect.midY)
            wait(3, "caught again") {
                pet.pointerOverride = CGPoint(x: pet.bodyRect.midX, y: pet.bodyRect.midY)
                return pet.tag?.petIsIt == true
            }
            pet.pointerOverride = CGPoint(x: pet.x + 10, y: pet.y + 170)
            wait(6, "jumped and touched the pointer up high") { pet.tag?.petIsIt == false }
            pet.endGame()
            log += "game closed: \(pet.tag == nil)\n"
            pet.pointerOverride = CGPoint(x: -4000, y: -4000)
            calm()
        }

        if wanted.contains("rules") {
            log += "\n== reactions (rules) ==\n"
            let wasRules = settings.petRules, wasEvents = settings.petEventsEnabled
            settings.petRules = PetRule.defaults
            log += "default rules: \(settings.petRules)\n"
            for trigger in [PetTrigger.agentDone, .timerFinished, .notification, .downloadDone] {
                pet.particles = []
                pet.fire(trigger)
                pump(0.25)
                log += "\(trigger.rawValue) → action \(pet.action.rawValue), jumping \(pet.leap != nil), marks \(pet.particles.map(\.text))\n"
                wait(4, "landed") { pet.leap == nil && !pet.airborne }
                calm()
            }
            // The user's rule: fireflies when an agent finishes; a second rule can be added to the same trigger.
            settings.petEventsEnabled = false
            settings.petRules = ["agentDone>fireflies", "screenshot>trick", "broken rule"]
            let free = pet.canOfferEvent(.now)
            pet.fire(.agentDone)
            pump(0.4)
            log += "custom rule (agent done → fireflies): good moment \(free), event \(pet.encounter?.kind.rawValue ?? "-") (events also work when the events master switch is off)\n"
            pet.endEvent()
            pet.forcedQuiet = true
            pet.fire(.agentDone)
            pump(0.3)
            log += "same rule during a call: event \(pet.encounter?.kind.rawValue ?? "did not start ✓")\n"
            pet.endEvent()
            pet.forcedQuiet = nil
            pet.fire(.screenshot)
            pump(0.3)
            log += "screenshot → custom action: action \(pet.action.rawValue) (trick if it has artwork)\n"
            settings.petRules = []
            pet.particles = []
            pet.fire(.agentDone)
            pump(0.3)
            log += "with no rules: marks \(pet.particles.map(\.text)) (should not react)\n"
            settings.petRules = wasRules
            settings.petEventsEnabled = wasEvents
            calm()
        }

        if wanted.contains("card") {
            // Timing and the notch card's buttons: the card is built in an off-screen window, its real buttons are pressed.
            log += "\n== timing and notch card ==\n"
            let wasEvents = settings.petEventsEnabled, wasRaids = settings.petRaidsEnabled, wasFrequency = settings.petEventFrequency
            settings.petEventsEnabled = true
            settings.petRaidsEnabled = true
            settings.petEventFrequency = "sometimes"
            pet.nextRaidAt = nil
            pet.scheduleEvents(.now)
            log += "first call set a timer: \(pet.nextRaidAt.map { "in \(Int($0.timeIntervalSinceNow / 60)) min" } ?? "did not set")\n"
            settings.petEventFrequency = "often"
            pet.nextRaidAt = nil
            pet.scheduleEvents(.now)
            log += "with “often” selected: \(pet.nextRaidAt.map { "in \(Int($0.timeIntervalSinceNow / 60)) min" } ?? "did not set")\n"
            settings.petEventFrequency = "manual"
            pet.scheduleEvents(.now)
            log += "with “only when I start it” selected: \(pet.nextRaidAt == nil ? "did not set ✓" : "set ✗")\n"
            settings.petEventFrequency = "sometimes"
            log += "enabled events: \(pet.enabledEvents.map(\.rawValue))\n"
            pet.forcedEventKind = .raid
            pet.nextRaidAt = .now.addingTimeInterval(-1)
            let offer = pet.canOfferEvent(.now)
            log += "good moment: \(offer) (watching \(pet.userIsWatching), full screen \(pet.seenFullscreen.count), CPU busy \(DesktopPet.systemIsBusy()))\n"
            pet.scheduleEvents(.now)
            let asked = LiveActivityCenter.shared.transient == .petEvent && PetEventCenter.shared.phase == .incoming
            log += "notch asked when the time came: \(asked ? "yes ✓" : "no") (next: \(pet.nextRaidAt.map { "retries in \(Int($0.timeIntervalSinceNow)) s" } ?? "-"))\n"
            if !asked { pet.announceRaid() }

            let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 320, height: 30), styleMask: [.borderless], backing: .buffered, defer: false)
            let host = NSHostingView(rootView: PetEventBanner().frame(width: 320, height: 30).environment(\.colorScheme, .dark))
            window.contentView = host
            window.orderFrontRegardless()
            window.setFrameOrigin(NSPoint(x: -4000, y: -4000))
            pump(0.5)
            /// Presses, with the mouse, the `fromRight`-th of the buttons lined up on the right of the card (counting from the right): the event is given straight to the window,
            /// the real pointer does not move. Button positions are computed from the width of their text (PillButton: 10.5 pt bold + 18 points).
            func click(_ titles: [String], fromRight: Int) -> String {
                let widths = titles.map { NSAttributedString(string: $0, attributes: [.font: NSFont.systemFont(ofSize: 10.5, weight: .bold)]).size().width + 18 }
                var right: CGFloat = 320
                for index in stride(from: titles.count - 1, to: titles.count - 1 - fromRight, by: -1) { right -= widths[index] + 8 }
                let target = titles.count - 1 - fromRight
                let point = CGPoint(x: right - widths[target] / 2, y: 17)
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                      windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                        window.sendEvent(event)
                    }
                    pump(0.08)
                }
                return "“\(titles[target])” (\(Int(point.x)), \(Int(point.y)))"
            }
            let later = String(localized: "Later"), defend = String(localized: "Defend"), end = String(localized: "End")
            log += "Later: \(click([later, defend], fromRight: 1))"
            pump(0.3)
            log += " → card closed: \(LiveActivityCenter.shared.transient != .petEvent ? "yes ✓" : "no ✗"), raid did not start: \(pet.raid == nil ? "yes ✓" : "no ✗")\n"
            pet.announceRaid()
            pump(0.5)
            log += "Defend: \(click([later, defend], fromRight: 0))"
            pump(0.6)
            log += " → raid started: \(pet.raid != nil ? "yes ✓" : "no ✗"), card: \(PetEventCenter.shared.phase)\n"
            pump(2.5)
            log += "End: \(click([end], fromRight: 0))"
            pump(0.8)
            log += " → raid ended: \(pet.raid == nil ? "yes ✓" : "no ✗"), stage closed: \(pet.stage == nil ? "yes ✓" : "no ✗")\n"
            // Short event: starts without asking when the time comes; End on the card ends it too.
            pump(1.5)
            LiveActivityCenter.shared.dismissTransient()
            pet.forcedEventKind = .stars
            pet.nextRaidAt = .now.addingTimeInterval(-1)
            let free = pet.canOfferEvent(.now)
            pet.scheduleEvents(.now)
            if pet.encounter == nil { pet.startEncounter(.stars) }
            pump(1.5)
            log += "short event started by itself: \(free ? "yes ✓" : "not a good moment, started by hand") → event \(pet.encounter?.kind.rawValue ?? "-"), card: \(PetEventCenter.shared.phase) (\(PetEventCenter.shared.kind.rawValue))\n"
            log += "End: \(click([end], fromRight: 0))"
            pump(0.8)
            log += " → event ended: \(pet.encounter == nil ? "yes ✓" : "no ✗"), stage closed: \(pet.stage == nil ? "yes ✓" : "no ✗")\n"
            pet.forcedEventKind = nil
            window.close()
            settings.petEventsEnabled = wasEvents
            settings.petRaidsEnabled = wasRaids
            settings.petEventFrequency = wasFrequency
            pet.nextRaidAt = nil
            calm()
        }

        if wanted.contains("hide") {
            log += "\n== hiding behind a window ==\n"
            pet.freshenSurfaces()
            log += "window count: \(pet.windows.count)\n"
            if pet.startHiding() {
                pet.busyUntil = .now.addingTimeInterval(60)
                wait(30, "went behind the window") { pet.hiddenBehind }
                wait(8, "peeking from the edge") { pet.hidePeeking }
                pump(0.6)
                log += "panel level: \(pet.panel?.level.rawValue ?? -1), body \(pet.bodyRect), edge \(pet.hideSpot?.edge ?? -1) left: \(pet.hideSpot?.left ?? false)\n"
                // Real screenshot (if the screen is not locked): does the window cover half of the pet.
                capture(pet.bodyRect.insetBy(dx: -110, dy: -70), to: output.appendingPathComponent("saklaniyor.png"))
                shot("hiding")
                pet.tapped()
                pump(0.7)
                note("found")
                log += "panel level (when found): \(pet.panel?.level.rawValue ?? -1), hidden: \(pet.hiddenBehind)\n"
                capture(pet.bodyRect.insetBy(dx: -110, dy: -70), to: output.appendingPathComponent("bulundu.png"))
            } else {
                log += "no suitable window to hide behind\n"
            }
            calm()
        }

        if wanted.contains("fetch") {
            log += "\n== ball: fetch ==\n"
            // The pointer is left of the pet, high above the ground (so hovering over it is not counted as petting).
            pet.pointerOverride = CGPoint(x: floorPoint(-420).x, y: pet.y + 200)
            pet.startGame(.ball)
            wait(6, "ball landed") { pet.toy?.resting == true }
            wait(10, "took the ball") { pet.toy?.carried == true }
            shot("ball in mouth")
            wait(12, "brought it to the user") { pet.game?.phase == .wait }
            run(1, "waiting", every: 0.5)
            shot("waiting for a new throw")
            if let toy = pet.toy, let image = toy.view.layer.flatMap({ layer -> CGImage? in
                guard let context = CGContext(data: nil, width: 176, height: 176, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
                context.setFillColor(CGColor(gray: 0.86, alpha: 1))
                context.fill(CGRect(x: 0, y: 0, width: 176, height: 176))
                context.scaleBy(x: 4, y: 4)
                layer.render(in: context)
                return context.makeImage()
            }) {
                _ = PetImporter.writePNG(image, to: output.appendingPathComponent("top.png"))
            }
            // The user holds and throws the ball.
            if let toy = pet.toy {
                pet.pointerOverride = toy.position
                pet.toyGrabbed()
                let start = toy.position
                for index in 1...8 {
                    pet.pointerOverride = CGPoint(x: start.x + CGFloat(index) * 55, y: start.y + CGFloat(index) * 38)
                    pet.toyDragged()
                    pump(0.02)
                }
                pet.toyReleased()
                log += String(format: "thrown: velocity (%.0f, %.0f)\n", toy.velocity.dx, toy.velocity.dy)
                pet.pointerOverride = CGPoint(x: pet.x, y: pet.y + 260)
            }
            wait(8, "ball stopped") { pet.toy?.resting == true }
            wait(12, "took it a second time") { pet.toy?.carried == true }
            wait(12, "brought it a second time") { pet.game?.phase == .wait }
            log += "number of fetches: \(pet.game?.fetches ?? -1)\n"
            pet.endGame()
            run(1, "game over", every: 0.5)
            calm()
        }

        if wanted.contains("laser") {
            log += "\n== laser ==\n"
            pet.pointerOverride = floorPoint(500)
            pet.startGame(.laser)
            run(3, "running to the dot", every: 0.5)
            // The dot stays a bit in front of and above the pet: it should jump on it.
            var pounced = false
            for _ in 0..<40 {
                pet.pointerOverride = CGPoint(x: pet.x + 90, y: pet.y + 70)
                pump(0.1)
                if pet.leap != nil { pounced = true; break }
            }
            note(pounced ? "pounced ✓" : "did not pounce ✗")
            shot("pouncing on the laser")
            run(1.5, "laser", every: 0.5)
            pet.endGame()
            calm()
        }

        if wanted.contains("treat") {
            log += "\n== treat ==\n"
            pet.pointerOverride = CGPoint(x: pet.x + 260, y: pet.y + 300)
            pet.startGame(.treat)
            wait(6, "treat fell to the ground") { pet.toy?.resting == true }
            wait(8, "reached the treat") { pet.game?.phase == .eat || pet.game == nil }
            shot("eating treat")
            run(2, "eating", every: 0.5)
            log += "game closed: \(pet.game == nil)\n"
            calm()
        }

        if wanted.contains("climb") {
            log += "\n== climbing ==\n"
            pet.freshenSurfaces()
            log += "can climb: \(pet.canClimb), ceiling: \(pet.canCeiling), wall count: \(pet.walls.count)\n"
            if pet.canClimb, pet.approachWall() {
                wait(25, "grabbed the edge") { pet.pose == .wall }
                pump(0.8)
                note("climbing")
                shot("climbing")
                log += "body: \(pet.bodyRect) wall x: \(pet.cling?.x ?? -1) on right: \(pet.cling?.onRight ?? false)\n"
                pump(1.2)
                shot("climbing 2")
                pet.letGo()
                wait(4, "came down") { !pet.airborne }
            } else if !pet.crawls {
                // Body that does not climb: show its walk.
                pet.walkTarget = pet.x + 300
                pet.busyUntil = .now.addingTimeInterval(10)
                for index in 0..<4 {
                    pump(0.22)
                    shot("walk \(index + 1)")
                    note(String(format: "walking (height %.1f, phase %.2f)", pet.lift, pet.hopPhase))
                }
            } else {
                pet.forcedActivity = .wander
                pet.busyUntil = .now
                for index in 0..<4 {
                    pump(0.5)
                    shot("roaming \(index + 1)")
                    note("roaming")
                }
            }
        }

        calm()
        settings.petID = previousID
        settings.petSeesLines = previousVision
        settings.petChasesCursor = previousChase
        pet.pointerOverride = nil
        pet.stop()
        try? log.write(to: output.appendingPathComponent("log.txt"), atomically: true, encoding: .utf8)
        writeSheet(shots, to: output.appendingPathComponent("sheet.png"))
    }
}
