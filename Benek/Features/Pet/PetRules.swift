import AppKit
import SwiftUI

/// Rules: "when this happens, do that". The pet's reactions to events on the computer used to be fixed;
/// now it is a list and the user changes it in Settings › Pet › Reactions.
nonisolated enum PetTrigger: String, CaseIterable, Identifiable {
    case agentDone, agentApproval, timerFinished, downloadDone, breakReminder, unlocked, musicStarted, notification, screenshot

    var id: String { rawValue }

    /// From the key of the temporary activity in the notch (see `LiveActivity.kindKey`).
    init?(transient key: String) {
        switch key {
        case "agentDone": self = .agentDone
        case "timerFinished", "pomodoroPhase": self = .timerFinished
        case "downloadDone": self = .downloadDone
        case "breakReminder": self = .breakReminder
        case "unlocked": self = .unlocked
        case "screenshot": self = .screenshot
        default: return nil
        }
    }
}

nonisolated enum PetReaction: String, CaseIterable, Identifiable {
    case celebrate, come, startle, fright, nod, greet, invite, dance, trick, nap
    case stars, bugHunt, treasure, butterfly, fireflies

    var id: String { rawValue }

    /// If the reaction starts an event, which one.
    var event: PetEventKind? {
        switch self {
        case .stars: .stars
        case .bugHunt: .bugHunt
        case .treasure: .treasure
        case .butterfly: .butterfly
        case .fireflies: .fireflies
        default: nil
        }
    }
}

nonisolated struct PetRule: Equatable {
    var trigger: PetTrigger
    var reaction: PetReaction

    init(_ trigger: PetTrigger, _ reaction: PetReaction) {
        self.trigger = trigger
        self.reaction = reaction
    }

    /// Its form in settings: "trigger>reaction".
    init?(stored: String) {
        let parts = stored.split(separator: ">").map(String.init)
        guard parts.count == 2, let trigger = PetTrigger(rawValue: parts[0]), let reaction = PetReaction(rawValue: parts[1]) else { return nil }
        self.init(trigger, reaction)
    }

    var stored: String { trigger.rawValue + ">" + reaction.rawValue }

    /// The fixed behaviors from before rules existed.
    static let defaults: [String] = [
        PetRule(.agentApproval, .come), PetRule(.agentDone, .celebrate), PetRule(.timerFinished, .startle), PetRule(.downloadDone, .nod),
        PetRule(.breakReminder, .invite), PetRule(.unlocked, .greet), PetRule(.musicStarted, .dance), PetRule(.notification, .fright),
    ].map(\.stored)
}

extension PetTrigger {
    @MainActor var title: String {
        switch self {
        case .agentDone: String(localized: "An AI agent finishes")
        case .agentApproval: String(localized: "An AI agent needs approval")
        case .timerFinished: String(localized: "A timer ends")
        case .downloadDone: String(localized: "A download finishes")
        case .breakReminder: String(localized: "It’s time for a break")
        case .unlocked: String(localized: "I unlock my Mac")
        case .musicStarted: String(localized: "Music starts")
        case .notification: String(localized: "A notification arrives")
        case .screenshot: String(localized: "I take a screenshot")
        }
    }
}

extension PetReaction {
    @MainActor var title: String {
        switch self {
        case .celebrate: String(localized: "Celebrate")
        case .come: String(localized: "Run to my pointer")
        case .startle: String(localized: "Perk up")
        case .fright: String(localized: "Jump in fright")
        case .nod: String(localized: "Give a little nod")
        case .greet: String(localized: "Greet me")
        case .invite: String(localized: "Ask to play")
        case .dance: String(localized: "Do a dance")
        case .trick: String(localized: "Do its signature move")
        case .nap: String(localized: "Take a nap")
        case .stars: String(localized: "Star Shower")
        case .bugHunt: String(localized: "Bug Hunt")
        case .treasure: String(localized: "Treasure")
        case .butterfly: String(localized: "Butterfly")
        case .fireflies: String(localized: "Fireflies")
        }
    }
}

extension DesktopPet {
    /// Something happened: applies the rules bound to that trigger in order.
    func fire(_ trigger: PetTrigger) {
        for stored in settings.petRules {
            guard let rule = PetRule(stored: stored), rule.trigger == trigger else { continue }
            perform(rule.reaction)
        }
    }

    func perform(_ reaction: PetReaction) {
        Self.log.debug("reaction: \(reaction.rawValue, privacy: .public)")
        if let event = reaction.event {
            // An event started by a rule obeys the same rules: it does not start during video, games, full screen, calls, or typing.
            if canOfferEvent(.now) { startEncounter(event) }
            return
        }
        switch reaction {
        case .celebrate: celebrate()
        case .come: summon()
        case .startle: startle(hop: true)
        case .fright: fright()
        case .nod: cheer()
        case .greet: greet()
        case .invite: inviteToPlay()
        case .dance:
            if !atHome, !napping, !eventRunning, definition.has(.dance), isFree {
                forcedActivity = .dance
                busyUntil = .now
            }
        case .trick:
            if !atHome, !napping, !eventRunning, definition.has(.trick), isFree { performTrick() }
        case .nap:
            if !atHome, !eventRunning, !playing, isFree {
                activity = nil
                startNap()
            }
        default:
            break
        }
    }

    /// Gets scared and jumps; falls if it is holding onto something.
    func fright() {
        guard leap == nil, !dragging, !atHome else { return }
        wake()
        emit("!", count: 1, color: .yellow)
        if crawls {
            set(.scared, for: 0.4)
            scurry(from: CGPoint(x: x + .random(in: -20...20), y: y + 60))
        } else if pose != .upright {
            letGo()
        } else if !airborne {
            set(.scared, for: 0.9)
            hopTo(CGPoint(x: x, y: y), height: 30, duration: 0.4)
        }
    }
}
