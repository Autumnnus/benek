import CoreGraphics
import SwiftUI

/// Pets that ship with the app, drawn by us. Each character is one pixel; '.' is empty.
nonisolated enum BuiltinPets {
    static var all: [PetDefinition] { [cat, dog, bunny, penguin, bird, budgie, spider] }

    // MARK: - Cat, dog, rabbit, penguin
    // The art is generated into BuiltinPetArt.swift from the Python files in scripts/pet-art.

    private static func make(_ id: String, _ name: String, palette: [Character: CGColor], frames: [[String]],
                             animations: [PetAction: (frames: [Int], fps: Double, loops: Bool)],
                             walkSpeed: CGFloat, runSpeed: CGFloat, crawls: Bool = false, body: PetBody,
                             personality: PetPersonality, climbs: Bool? = nil) -> PetDefinition {
        let images = frames.map { image($0, palette) }
        return PetDefinition(
            id: id, name: name, scale: 3, facesRight: true, walkSpeed: walkSpeed, runSpeed: runSpeed,
            flies: false, footInset: 0, credit: nil,
            animations: animations.mapValues { PetAnimation(frames: $0.frames.map { images[$0] }, fps: $0.fps, loops: $0.loops) },
            crawls: crawls, body: body, personality: personality, climbs: climbs)
    }

    static let cat = make("builtin.cat", String(localized: "Orange Cat"), palette: catPalette, frames: catFrames, animations: catAnimations,
                          walkSpeed: 40, runSpeed: 125, body: .quadruped,
                          personality: PetPersonality(energy: 0.45, curiosity: 0.8, affection: 0.4, playfulness: 0.6, courage: 0.6))
    static let dog = make("builtin.dog", String(localized: "Dog"), palette: dogPalette, frames: dogFrames, animations: dogAnimations,
                          walkSpeed: 46, runSpeed: 140, body: .quadruped,
                          personality: PetPersonality(energy: 0.75, curiosity: 0.5, affection: 0.9, playfulness: 0.85, courage: 0.7), climbs: false)
    static let bunny = make("builtin.bunny", String(localized: "Bunny"), palette: bunnyPalette, frames: bunnyFrames, animations: bunnyAnimations,
                            walkSpeed: 38, runSpeed: 95, body: .hopper,
                            personality: PetPersonality(energy: 0.6, curiosity: 0.55, affection: 0.5, playfulness: 0.5, courage: 0.2))
    static let penguin = make("builtin.penguin", String(localized: "Penguin"), palette: penguinPalette, frames: penguinFrames,
                              animations: penguinAnimations, walkSpeed: 24, runSpeed: 85, body: .biped,
                              personality: PetPersonality(energy: 0.3, curiosity: 0.4, affection: 0.65, playfulness: 0.45, courage: 0.5), climbs: false)
    static let spider = make("builtin.spider", String(localized: "Spider"), palette: spiderPalette, frames: spiderFrames,
                             animations: spiderAnimations, walkSpeed: 65, runSpeed: 240, crawls: true, body: .crawler,
                             personality: PetPersonality(energy: 0.6, curiosity: 0.65, affection: 0.2, playfulness: 0.3, courage: 0.2))

    // MARK: - Sparrow (14×12, faces right)

    private static let birdPalette: [Character: CGColor] = [
        "k": rgb(0.13, 0.1, 0.09), "b": rgb(0.55, 0.36, 0.22), "d": rgb(0.38, 0.24, 0.15),
        "l": rgb(0.93, 0.84, 0.7), "y": rgb(0.98, 0.7, 0.2), "w": rgb(1, 1, 1), "r": rgb(0.85, 0.35, 0.25),
    ]

    private static let birdIdle1 = [
        "..............",
        "..............",
        "........kkk...",
        ".......kbbbk..",
        "......kbbwkbk.",
        "......kbbbbbyy",
        ".....kdbblllk.",
        "..kkkddbllllk.",
        ".kdddddbllllk.",
        "..kkkddbbllk..",
        "......kkkkk...",
        ".......y.y....",
    ]

    private static let birdIdle2 = [
        "..............",
        "..............",
        "..............",
        "........kkk...",
        ".......kbbbk..",
        "......kbbwkbk.",
        ".....kdbbbbbyy",
        "..kkkddblllk..",
        ".kdddddbllllk.",
        "..kkkddbbllk..",
        "......kkkkk...",
        ".......y.y....",
    ]

    private static let birdPeck = [
        "..............",
        "..............",
        "..............",
        "..............",
        "..kk..........",
        ".kddkkkkkk....",
        "..kddbblllkkk.",
        "...kdbbllkbbbk",
        "....kbbllkbwkb",
        ".....kkkkkbbbk",
        ".......y.y.kyy",
        ".......y.y..y.",
    ]

    private static let birdFly1 = [
        "....kk........",
        "...kddk.......",
        "...kdddk......",
        "....kddbkkk...",
        ".....kdbbbbk..",
        "..kk.kbbwkbk..",
        ".kddkkbbbbbbyy",
        "..kkddblllk...",
        "....kkbllk....",
        "......kkk.....",
        "..............",
        "..............",
    ]

    private static let birdFly2 = [
        "..............",
        "..............",
        "..............",
        "........kkk...",
        ".......kbbbk..",
        "..kk..kbbwkbk.",
        ".kddkkbbbbbbyy",
        "..kkdddblllk..",
        "...kdddkllk...",
        "...kddk.kk....",
        "....kk........",
        "..............",
    ]

    private static let birdSleep = [
        "..............",
        "..............",
        "..............",
        "..............",
        "........kkk...",
        ".......kbbbk..",
        "......kbbkkbk.",
        "..kkkkdbbbbbyy",
        ".kdddddbllllk.",
        "..kkkddblllk..",
        "......kkkkk...",
        ".......y.y....",
    ]

    /// Budgie: the sparrow's art, green-yellow feathers.
    private static let budgiePalette: [Character: CGColor] = [
        "k": rgb(0.08, 0.14, 0.1), "b": rgb(0.98, 0.86, 0.3), "d": rgb(0.24, 0.62, 0.3),
        "l": rgb(0.5, 0.85, 0.35), "y": rgb(0.95, 0.72, 0.45), "w": rgb(1, 1, 1), "r": rgb(0.85, 0.35, 0.25),
    ]

    static let bird = sparrow(id: "builtin.bird", name: String(localized: "Sparrow"), palette: birdPalette,
                              personality: PetPersonality(energy: 0.7, curiosity: 0.75, affection: 0.35, playfulness: 0.5, courage: 0.3))
    static let budgie = sparrow(id: "builtin.budgie", name: String(localized: "Budgie"), palette: budgiePalette,
                                personality: PetPersonality(energy: 0.65, curiosity: 0.6, affection: 0.75, playfulness: 0.7, courage: 0.45))

    private static func sparrow(id: String, name: String, palette: [Character: CGColor], personality: PetPersonality) -> PetDefinition {
        func a(_ grids: [[String]], _ fps: Double, loop: Bool = true) -> PetAnimation {
            PetAnimation(frames: grids.map { image($0, palette) }, fps: fps, loops: loop)
        }
        return PetDefinition(
            id: id, name: name, scale: 3, facesRight: true,
            walkSpeed: 34, runSpeed: 70, flies: true, footInset: 0, credit: nil,
            animations: [
                .idle: a([birdIdle1, birdIdle1, birdIdle1, birdIdle2, birdIdle1, birdIdle1], 4),
                .walk: a([birdIdle1, birdIdle2], 8),
                .peck: a([birdIdle1, birdPeck, birdIdle1, birdPeck, birdIdle1], 5),
                .fly: a([birdFly1, birdFly2], 10),
                .sleep: a([birdSleep], 1),
                .lie: a([birdSleep], 1),
                .love: a([birdIdle1, birdIdle2], 4),
                .scared: a([birdFly1, birdFly2], 14),
                .dragged: a([birdFly1, birdFly2], 14),
                .dance: a([birdIdle1, birdIdle2, birdPeck, birdIdle2], 6),
                .groom: a([birdIdle2, birdPeck, birdIdle2], 3),
            ], body: .flier, personality: personality)
    }

    // MARK: - Drawing

    static func rgb(_ r: Double, _ g: Double, _ b: Double) -> CGColor {
        CGColor(srgbRed: r, green: g, blue: b, alpha: 1)
    }

    private static func image(_ grid: [String], _ palette: [Character: CGColor]) -> CGImage {
        let width = grid.map(\.count).max() ?? 1, height = grid.count
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for (row, line) in grid.enumerated() {
            for (column, character) in line.enumerated() {
                guard let color = palette[character] else { continue }
                context.setFillColor(color)
                // CGContext's origin is bottom left.
                context.fill(CGRect(x: column, y: height - 1 - row, width: 1, height: 1))
            }
        }
        return context.makeImage()!
    }
}
