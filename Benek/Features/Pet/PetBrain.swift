import Foundation

/// The pet's needs: each from 0 (none) … 1 (very dominant). They build up over time and drop with the right behavior.
/// The pet does not roll dice; it picks whatever helps it most at that moment, so every behavior has a reason.
nonisolated struct PetNeeds: Codable, Equatable {
        /// Tiredness: rises while awake, goes away with sleep.
    var tired = 0.2
        /// Boredom: rises while staying put, goes away by wandering and exploring.
    var bored = 0.3
        /// Wish for attention: rises when not petted, goes away when petted and when staying near the user.
    var lonely = 0.3
        /// Wish to play: rises over time, goes away by running around and playing.
    var playful = 0.3

    mutating func clamp() {
        tired = min(max(tired, 0), 1)
        bored = min(max(bored, 0), 1)
        lonely = min(max(lonely, 0), 1)
        playful = min(max(playful, 0), 1)
    }
}

/// Things the pet may choose to do at any moment. How they are done depends on the body, in `DesktopPet`.
nonisolated enum PetActivity: String, CaseIterable, Codable {
        /// Sleeps (at a favorite spot or right where it is).
    case nap
        /// Sits and looks around.
    case rest
    case groom, snack, stretch
        /// A short stroll.
    case wander
        /// Climbs, moves to another window, goes somewhere new.
    case explore
        /// Comes near where the user is working and sits.
    case visit
        /// Comes next to the pointer and asks for attention.
    case beg
        /// Runs around.
    case zoomies
    case trick, dance
        /// Goes into the notch and hides.
    case home
        /// Hides behind a window and peeks from the edge.
    case hide
}

/// Current state of the user and the computer: the pet goes quiet or perks up accordingly.
nonisolated struct PetSituation {
        /// The user is away from the computer (no input for a long time or the screen is locked).
    var userAway = false
        /// The user is typing intensely: do not disturb.
    var userBusy = false
        /// Meeting, screen sharing or low-power mode: stay calm.
    var quiet = false
    var musicPlaying = false
    var night = false
        /// Climbing / jumping is on and the body suits it.
    var canExplore = true
        /// The notch home is usable.
    var homeAvailable = false
        /// Can hide behind a window (walking bodies).
    var canHide = false
        /// Motions in the pack: it does not pick something that has no drawing.
    var has: Set<PetAction> = []
}

nonisolated enum PetMood: String {
    case asleep, sleepy, bored, lonely, playful, content
}

nonisolated enum PetBrain {
        // MARK: - Needs

        /// How needs change as time passes. `seconds` is real time.
    static func advance(_ needs: inout PetNeeds, by seconds: Double, asleep: Bool, situation: PetSituation,
                        personality: PetPersonality) {
        let minutes = seconds / 60
        if asleep {
                        // Fully rested in about 8 minutes.
            needs.tired -= 0.125 * minutes
            needs.bored += 0.008 * minutes
            needs.playful += 0.008 * minutes * (0.5 + personality.playfulness)
        } else {
                        // A lazy pet tires quickly; at night everyone does.
            needs.tired += 0.009 * minutes * (1.7 - personality.energy * 1.4) * (situation.night ? 1.8 : 1)
            needs.bored += 0.05 * minutes * (0.5 + personality.curiosity)
            needs.playful += 0.02 * minutes * (0.4 + personality.playfulness * 1.2)
        }
                // Wish for attention does not build up while nobody is around (it greets on return, not overwhelms).
        if !situation.userAway {
            needs.lonely += 0.022 * minutes * (0.35 + personality.affection * 1.3) * (asleep ? 0.25 : 1)
        }
        needs.clamp()
    }

        /// Effect on needs when a behavior ends (the reward is given at the end: an interrupted task does not count).
    static func finish(_ activity: PetActivity, _ needs: inout PetNeeds) {
        switch activity {
        case .nap, .home: break
        case .hide:
            needs.playful -= 0.14
            needs.bored -= 0.16
        case .rest: needs.bored += 0.01
        case .groom, .snack, .stretch: needs.bored -= 0.03
        case .wander:
            needs.bored -= 0.05
            needs.tired += 0.004
        case .explore:
            needs.bored -= 0.34
            needs.tired += 0.012
        case .visit:
                        // Staying close is attention too: even if nobody pets, it lasts a while.
            needs.lonely -= 0.25
            needs.bored -= 0.04
        case .beg:
                        // It asked, it didn't work: it will not insist for a while (if petted, `petted` clears it anyway).
            needs.lonely -= 0.35
        case .zoomies:
            needs.playful -= 0.5
            needs.bored -= 0.25
            needs.tired += 0.04
        case .trick:
            needs.playful -= 0.04
            needs.bored -= 0.05
        case .dance:
            needs.playful -= 0.3
            needs.bored -= 0.1
            needs.tired += 0.008
        }
        needs.clamp()
    }

        /// Being petted (per second) and play: the strongest rewards.
    static func petted(_ needs: inout PetNeeds, seconds: Double) {
        needs.lonely -= 0.13 * seconds
        needs.clamp()
    }

    static func played(_ needs: inout PetNeeds, amount: Double = 1) {
        needs.playful -= 0.7 * amount
        needs.lonely -= 0.4 * amount
        needs.bored -= 0.5 * amount
        needs.tired += 0.06 * amount
        needs.clamp()
    }

        // MARK: - Decision

        /// How useful this behavior is right now (0 = not at all).
    static func score(_ activity: PetActivity, needs: PetNeeds, situation: PetSituation, personality: PetPersonality) -> Double {
                // If told to stay calm, active tasks take a back seat; if the user is busy, they are halved.
        let calm = situation.quiet ? 0.12 : (situation.userBusy ? 0.5 : 1)
        let rested = 1 - needs.tired
        switch activity {
        case .nap:
            if situation.userAway { return 3 }
                        // Below a certain tiredness it never sleeps; above it, it quickly becomes dominant (rare but satisfying naps).
            return max(needs.tired - (situation.night ? 0.38 : 0.5), 0) * 3
        case .rest:
            return 0.2 + needs.tired * 0.25 + (situation.userBusy ? 0.22 : 0) + (situation.quiet ? 0.35 : 0)
        case .groom:
            return situation.has.contains(.groom) ? 0.09 : 0
        case .snack:
            return situation.has.contains(.peck) ? 0.07 : 0
        case .stretch:
            return situation.has.contains(.stretch) ? 0.04 : 0
        case .wander:
            return (0.07 + needs.bored * 0.3) * max(calm, 0.4)
        case .explore:
            guard situation.canExplore else { return 0 }
            return needs.bored * (0.55 + personality.curiosity * 0.7) * calm * (0.4 + rested * 0.6)
        case .visit:
            guard !situation.userAway else { return 0 }
            return needs.lonely * (0.45 + personality.affection * 0.6) * (situation.quiet ? 0.4 : 1)
        case .beg:
            guard !situation.userAway, !situation.userBusy, !situation.quiet else { return 0 }
            return needs.lonely * needs.lonely * (0.7 + personality.affection * 0.9)
        case .zoomies:
            return needs.playful * (0.45 + personality.energy * 0.7) * calm * rested
        case .trick:
            guard situation.has.contains(.trick) else { return 0 }
            return (0.075 + needs.playful * 0.1) * max(calm, 0.3)
        case .dance:
            guard situation.musicPlaying, situation.has.contains(.dance), !situation.quiet else { return 0 }
            return 0.24 + needs.playful * 0.5
        case .hide:
                        // Playful and timid pets like hiding; it happens while on a surface (gravity bodies) and when a window exists.
            guard situation.canHide, !situation.userAway else { return 0 }
            return (0.04 + needs.playful * 0.2 + (1 - personality.courage) * 0.1) * calm
        case .home:
            guard situation.homeAvailable, !situation.userAway else { return 0 }
                        // Should not be visible during a meeting or screen sharing; if very tired at night it sleeps in its home.
            return (situation.quiet ? 1.3 : 0) + (needs.tired > 0.7 ? needs.tired * 0.9 : 0)
        }
    }

        /// Picks one of the three most useful behaviors, weighted: always picking the best would look like a machine,
        /// picking completely at random would look aimless. It does not repeat the previous one right away.
    static func choose<G: RandomNumberGenerator>(needs: PetNeeds, situation: PetSituation, personality: PetPersonality,
                                                 previous: PetActivity?, using generator: inout G) -> PetActivity {
        var scored: [(PetActivity, Double)] = PetActivity.allCases.map { activity in
            var value = score(activity, needs: needs, situation: situation, personality: personality)
            if activity == previous, activity != .nap, activity != .home { value *= activity == .rest ? 0.7 : 0.35 }
            return (activity, value)
        }
        scored.sort { $0.1 > $1.1 }
        let top = scored.prefix(3).filter { $0.1 > 0.02 }
        guard let best = top.first else { return .rest }
                // Sleep and home, when clearly ahead, are certain picks; the others never become the only choice however dominant
                // (a pet wanting attention should not keep insisting).
        if top.count == 1 || (best.1 > 1.2 && (best.0 == .nap || best.0 == .home)) { return best.0 }
        let weights = top.map { $0.1 * $0.1 }
        var roll = Double.random(in: 0..<weights.reduce(0, +), using: &generator)
        for (index, weight) in weights.enumerated() {
            if roll < weight { return top[index].0 }
            roll -= weight
        }
        return best.0
    }

    static func mood(_ needs: PetNeeds, asleep: Bool) -> PetMood {
        if asleep { return .asleep }
        let strongest = [(PetMood.sleepy, needs.tired), (.lonely, needs.lonely), (.playful, needs.playful), (.bored, needs.bored)]
            .max { $0.1 < $1.1 }!
        return strongest.1 > 0.6 ? strongest.0 : .content
    }

        // MARK: - Simulation

        /// `--pet-brain-sim`: fast-forwards a day lasting hours for several personalities and situations; prints which behavior
        /// is chosen how often and the range of the naps. For testing the settings without looking at the screen.
    static func simulationReport() -> String {
        var report = ""
        let everything = Set(PetAction.allCases)
        let cases: [(String, PetPersonality, PetSituation)] = [
            ("cat, calm day", PetPersonality(energy: 0.45, curiosity: 0.8, affection: 0.4, playfulness: 0.6, courage: 0.6),
             PetSituation(canExplore: true, homeAvailable: true, canHide: true, has: everything)),
            ("dog, calm day", PetPersonality(energy: 0.75, curiosity: 0.5, affection: 0.9, playfulness: 0.85, courage: 0.7),
             PetSituation(canExplore: true, homeAvailable: true, canHide: true, has: everything)),
            ("penguin (lazy)", PetPersonality(energy: 0.3, curiosity: 0.4, affection: 0.65, playfulness: 0.45, courage: 0.5),
             PetSituation(canExplore: true, homeAvailable: true, canHide: true, has: everything)),
            ("cat, user typing intensely", PetPersonality(energy: 0.45, curiosity: 0.8, affection: 0.4, playfulness: 0.6, courage: 0.6),
             PetSituation(userBusy: true, canExplore: true, homeAvailable: true, canHide: true, has: everything)),
            ("cat, meeting", PetPersonality(energy: 0.45, curiosity: 0.8, affection: 0.4, playfulness: 0.6, courage: 0.6),
             PetSituation(quiet: true, canExplore: true, homeAvailable: true, canHide: true, has: everything)),
            ("cat, music playing", PetPersonality(energy: 0.45, curiosity: 0.8, affection: 0.4, playfulness: 0.6, courage: 0.6),
             PetSituation(musicPlaying: true, canExplore: true, homeAvailable: true, canHide: true, has: everything)),
            ("pack with few motions", PetPersonality(),
             PetSituation(canExplore: true, homeAvailable: false, has: [.idle, .walk, .sit, .sleep])),
        ]
        var generator = SystemRandomNumberGenerator()
        for (name, personality, situation) in cases {
            var needs = PetNeeds()
            var counts: [PetActivity: Int] = [:]
            var seconds: [PetActivity: Double] = [:]
            var previous: PetActivity?
            var clock = 0.0, naps = 0
            let total = 4.0 * 3600
            while clock < total {
                let activity = choose(needs: needs, situation: situation, personality: personality, previous: previous, using: &generator)
                                // Approximate durations of the behaviors.
                var duration: Double = switch activity {
                case .nap, .home: 60
                case .rest: 6
                case .groom, .snack: 3
                case .stretch: 1.5
                case .wander: 6
                case .explore: 9
                case .visit: 14
                case .beg: 8
                case .zoomies: 7
                case .trick: 2.5
                case .dance: 5
                case .hide: 14
                }
                if activity == .nap || activity == .home {
                                        // Sleeps until rested (stays in its home during a meeting).
                    naps += previous == activity ? 0 : 1
                    duration = 0
                    while needs.tired > 0.1 || (situation.quiet && activity == .home && duration < 600), duration < 1800 {
                        advance(&needs, by: 10, asleep: true, situation: situation, personality: personality)
                        duration += 10
                    }
                    duration = max(duration, 30)
                } else {
                    advance(&needs, by: duration, asleep: false, situation: situation, personality: personality)
                    finish(activity, &needs)
                }
                counts[activity, default: 0] += 1
                seconds[activity, default: 0] += duration
                previous = activity
                clock += duration
            }
            report += "\n\(name) — 4 hours, \(naps) naps\n"
            for activity in PetActivity.allCases where counts[activity] != nil {
                report += String(format: "  %-8@ %4d times  %%%4.1f of the time\n", activity.rawValue as NSString, counts[activity]!,
                                 seconds[activity]! / clock * 100)
            }
            report += String(format: "  final state: tired %.2f bored %.2f attention %.2f play %.2f\n", needs.tired, needs.bored, needs.lonely, needs.playful)
        }
        return report
    }
}
