import Foundation

/// Ready-made template for the pet to be drawn by an AI (ChatGPT, Gemini…). The user only writes what it is
/// and what it looks like; the row layout, motions, facing direction and background color come from here.
/// The returned image is split by the same layout, so the motions are assigned automatically.
///
/// The prompt is deliberately in English: image models follow layout rules best in English.
/// The user's description is inserted as written; models understand every language.
nonisolated enum PetAIKind: String, CaseIterable, Identifiable {
    case walks, flies, crawls
    var id: String { rawValue }
}

nonisolated enum PetAIStyle: String, CaseIterable, Identifiable {
    case pixel, cartoon
    var id: String { rawValue }

        /// Height in pixels of the character in the idle frame on import: pixel art at 1.5x, cartoon at 1x scale
        /// ends up as large on screen as the built-in pets (about 42 points).
    var targetHeight: Int { self == .pixel ? 28 : 42 }
}

nonisolated struct PetAIRow {
    let action: PetAction
        /// What the model should draw in this row (English).
    let prompt: String
    let fps: Double
}

/// One image: how many rows, how many columns, which row is which motion.
nonisolated struct PetAISheet {
    let rows: [PetAIRow]
    let columns: Int

    var aspect: String {
        switch rows.count {
        case ...3: "landscape 4:3"
        case 4: "square 1:1"
        default: "portrait 2:3"
        }
    }
}

nonisolated struct PetAIRequest {
    var subject: String
    var look: String
    var kind: PetAIKind
    var style: PetAIStyle
        /// How many images to request (1: basic, 2: personality, 3: acrobatics); limited by the number of images in the template.
    var pictures: Int

    var trimmedSubject: String { subject.trimmingCharacters(in: .whitespacesAndNewlines) }
    var trimmedLook: String { look.trimmingCharacters(in: .whitespacesAndNewlines) }

    var sheets: [PetAISheet] {
        let all = PetAITemplate.sheets(kind)
        return Array(all.prefix(min(max(pictures, 1), all.count)))
    }

    var prompts: [String] {
        let sheets = sheets
        return sheets.indices.map { PetAITemplate.prompt(for: self, sheet: sheets[$0], number: $0 + 1) }
    }

        /// Name of the pet: the description with the first letter capitalized, short.
    var petName: String {
        let words = trimmedSubject.split(whereSeparator: \.isWhitespace).prefix(4)
        let name = words.joined(separator: " ")
        guard let first = name.first else { return String(localized: "New Pet") }
        return String((first.uppercased() + name.dropFirst()).prefix(32))
    }
}

nonisolated enum PetAITemplate {
    static let columns = 4

        /// The rows only say what it is; how to do it the model picks from the pet's own traits
        /// (a dragon blows smoke, a robot's lights blink). The order is the order the motions are assigned.
    static func sheets(_ kind: PetAIKind) -> [PetAISheet] {
        let idle = PetAIRow(action: .idle, prompt: "Idle: standing and breathing, with a small personal touch (blinking, looking around, a tail flick, a puff of smoke, blinking lights…).", fps: 5)
        let sit = PetAIRow(action: .sit, prompt: "Sit: sitting down calmly, only small movements.", fps: 4)
        let sleep = PetAIRow(action: .sleep, prompt: "Sleep: curled up asleep, eyes closed, breathing slowly.", fps: 2)
        let trick = PetAIRow(action: .trick, prompt: "Signature move: the most characteristic or impressive thing this character can do, you choose (for example a dragon breathes fire, a wizard casts a spell, a robot fires a laser, a cat chases its tail). Effects like fire or sparkles are welcome but stay inside the cell.", fps: 10)
        let love = PetAIRow(action: .love, prompt: "Being petted: loves the attention, eyes closed with joy, a small heart may appear.", fps: 6)
        let scared = PetAIRow(action: .scared, prompt: "Startled: suddenly surprised, jumps back, puffed up, eyes wide.", fps: 10)
        let dance = PetAIRow(action: .dance, prompt: "Dancing to music: a cheerful little dance in its own style.", fps: 8)
        let lie = PetAIRow(action: .lie, prompt: "Getting sleepy: lying down to rest, eyes half closed, a yawn.", fps: 4)
        let stretch = PetAIRow(action: .stretch, prompt: "Waking up: a big stretch or yawn, ending back in a normal standing pose.", fps: 8)
        let land = PetAIRow(action: .land, prompt: "Landing: touching down after a jump or flight and absorbing the impact, ending standing.", fps: 12)
        let dragged = PetAIRow(action: .dragged, prompt: "Being carried: picked up from above, hanging in the air with legs dangling, a bit confused.", fps: 6)
        let hang = PetAIRow(action: .hang, prompt: "Hanging: dangling from a ledge above it by its front paws or hands, body hanging down, legs swinging.", fps: 6)
        switch kind {
        case .walks:
            return [
                PetAISheet(rows: [
                    idle,
                    PetAIRow(action: .walk, prompt: "Walk: a walking cycle in place with the legs clearly alternating from frame to frame (one leg forward, legs passing, the other leg forward, legs passing). The body stays in the same spot.", fps: 8),
                    PetAIRow(action: .run, prompt: "Run: a fast running cycle, body stretched out, legs reaching far.", fps: 12),
                    sit, sleep,
                    PetAIRow(action: .jump, prompt: "Jump, in this order: crouch, take off, highest point, coming down (the body is higher in the middle frames).", fps: 10),
                ], columns: columns),
                PetAISheet(rows: [
                    trick,
                    PetAIRow(action: .groom, prompt: "Self-care: tidying itself up in its own way (licking a paw, preening, polishing its scales or armor…).", fps: 6),
                    love, scared, dance, lie,
                ], columns: columns),
                PetAISheet(rows: [
                    stretch,
                    PetAIRow(action: .fall, prompt: "Falling: tumbling through the air, legs flailing, surprised.", fps: 10),
                    land, dragged,
                    PetAIRow(action: .climb, prompt: "Climbing: gripping and pulling itself forward with the body low and stretched, still facing right (the app turns it sideways on walls).", fps: 8),
                    hang,
                ], columns: columns),
            ]
        case .flies:
            return [
                PetAISheet(rows: [
                    PetAIRow(action: .idle, prompt: "Idle: standing on the ground with the wings folded, looking around, with a small personal touch.", fps: 5),
                    PetAIRow(action: .fly, prompt: "Fly: flying forward while flapping (wings up, middle, down, middle).", fps: 10),
                    PetAIRow(action: .walk, prompt: "Hop: moving forward on the ground with the wings folded.", fps: 8),
                    PetAIRow(action: .peck, prompt: "Snack: bending down to eat or pick something up off the ground, in its own way.", fps: 6),
                    PetAIRow(action: .sit, prompt: "Rest: sitting fluffed up on the ground, relaxed.", fps: 4),
                    sleep,
                ], columns: columns),
                PetAISheet(rows: [
                    trick,
                    PetAIRow(action: .groom, prompt: "Self-care: preening its feathers or tidying itself up in its own way.", fps: 6),
                    love, scared, dance, lie,
                ], columns: columns),
                PetAISheet(rows: [stretch, land, dragged, hang], columns: columns),
            ]
        case .crawls:
            return [
                PetAISheet(rows: [
                    PetAIRow(action: .walk, prompt: "Crawl: moving forward with the legs alternating.", fps: 10),
                    PetAIRow(action: .run, prompt: "Scurry: moving forward fast, legs stretched far.", fps: 14),
                    PetAIRow(action: .idle, prompt: "Rest: standing still, only the legs or antennae twitch a little.", fps: 4),
                ], columns: columns),
                PetAISheet(rows: [
                    trick,
                    PetAIRow(action: .groom, prompt: "Self-care: cleaning its legs or antennae.", fps: 6),
                    love, scared, dance,
                    PetAIRow(action: .sleep, prompt: "Sleep: legs tucked in, still, asleep.", fps: 2),
                ], columns: columns),
            ]
        }
    }

        // MARK: - Prompt

    static func prompt(for request: PetAIRequest, sheet: PetAISheet, number: Int) -> String {
        let key = keyColor(avoiding: request.trimmedSubject + " " + request.trimmedLook)
        var character = request.trimmedSubject
        if !request.trimmedLook.isEmpty { character += "\nLook: " + request.trimmedLook }
        let rows = sheet.rows.enumerated().map { "  Row \($0.offset + 1) – \($0.element.prompt)" }.joined(separator: "\n")
                // Rows that happen in mid-air are exempt from the ground line rule.
        let airborne = sheet.rows.filter { [.jump, .fly, .fall, .dragged, .hang].contains($0.action) }
            .map { $0.prompt.prefix { $0 != ":" }.lowercased() }
        let ground: String
        if request.kind == .crawls {
            ground = "- The character stays in the middle of every cell, always pointing the same way."
        } else if airborne.isEmpty {
            ground = "- The feet touch the same ground line in every cell."
        } else {
            let list = airborne.count == 1 ? airborne[0] : airborne.dropLast().joined(separator: ", ") + " and " + airborne.last!
            ground = "- The feet touch the same ground line in every cell, except the \(list) \(airborne.count == 1 ? "row, which is" : "rows, which are") off the ground."
        }
        let view = request.kind == .crawls
            ? "Seen from directly above (top-down view), the head always points to the RIGHT."
            : "Side view, the character always faces RIGHT."
        let style = switch request.style {
        case .pixel: "Pixel art like a classic 16-bit game: crisp square pixels, a small color palette, a dark outline, no blur, no anti-aliasing, no gradients."
        case .cartoon: "Cute flat cartoon: clean thick outlines, flat colors, simple shading, no gradients or textures."
        }
        let ordinal = ["", "first", "second", "third", "fourth"][min(number, 4)]
        let intro = number > 1
            ? "Now make the \(ordinal) sprite sheet of the exact same character as in the previous images, in the same style, view, size and background color. Use new animations, don’t repeat earlier ones."
            : "Create a sprite sheet for an animated desktop pet. Give the character lots of personality."
        let characterLine = number > 1 ? "Character (same as before): \(character)" : "Character: \(character)"
        return """
        \(intro)

        \(characterLine)
        Style: \(style)
        View: \(view)

        Each row below says what is happening. You decide exactly how this character does it: use its own features and abilities (wings, tail, fire breath, magic, gadgets…) and make it fun and expressive, but every frame must clearly show that row’s action.

        Layout (follow exactly):
        - A \(sheet.aspect) image with a grid of \(sheet.rows.count) rows × \(sheet.columns) columns. All cells are the same size and evenly spaced.
        - Each row is one animation of \(sheet.columns) frames, read left to right, that loops smoothly:
        \(rows)
        - Exactly one character per cell, centered, the whole body visible, with clear empty space around it. Nothing touches or crosses into another cell.
        - The same character in every cell: same size, proportions, colors and details. The character fills about two thirds of the cell height.
        \(ground)
        - Background: one flat solid \(key.name) color (\(key.hex)) filling the whole image. Don’t use that color anywhere on the character. No gradient, no checkerboard, no shadow, no ground, no scenery.
        - No text, letters, numbers, labels, grid lines or borders anywhere.
        """
    }

    struct KeyColor { let name: String; let hex: String }

        /// Background color: must not blend with colors in the description (no magenta for a pink cat).
    static func keyColor(avoiding description: String) -> KeyColor {
        let text = description.lowercased()
        let candidates: [(KeyColor, [String])] = [
            (KeyColor(name: "magenta", hex: "#FF00FF"),
             ["pink", "magenta", "purple", "violet", "fuchsia", "lilac", "lavender", "pembe", "mor", "eflatun", "lila", "rosa", "rose", "violett", "morado", "ピンク", "紫", "粉"]),
            (KeyColor(name: "green", hex: "#00FF00"),
             ["green", "lime", "olive", "mint", "yeşil", "yesil", "fıstık", "grün", "vert", "verde", "緑", "绿"]),
            (KeyColor(name: "blue", hex: "#0000FF"),
             ["blue", "navy", "mavi", "lacivert", "blau", "bleu", "azul", "青", "蓝"]),
        ]
        for (color, words) in candidates where !words.contains(where: { text.contains($0) }) {
            return color
        }
        return candidates[0].0
    }

        /// Guesses the motion style from the description (the user can change it). Because it is text
        /// the user wrote, words in all supported languages are checked.
    static func guessKind(_ subject: String) -> PetAIKind? {
        let text = subject.lowercased()
        let flying = ["bird", "owl", "parrot", "budgie", "sparrow", "pigeon", "crow", "bat", "butterfly", "bee", "dragonfly",
                      "phoenix", "eagle", "duck", "chick", "kuş", "kus", "baykuş", "papağan", "serçe", "güvercin", "karga",
                      "yarasa", "kelebek", "arı", "kartal", "ördek", "civciv", "vogel", "oiseau", "pájaro", "pajaro", "鳥", "鸟"]
        let crawling = ["spider", "ant", "beetle", "bug", "ladybug", "scorpion", "crab", "cockroach", "örümcek", "karınca",
                        "böcek", "uğur böceği", "akrep", "yengeç", "hamamböceği", "spinne", "araignée", "araña", "蜘蛛", "虫"]
        let words = text.split { !$0.isLetter }.map(String.init)
        func matches(_ list: [String]) -> Bool {
            list.contains { term in term.count <= 3 ? words.contains(term) : text.contains(term) }
        }
        if matches(crawling) { return .crawls }
        if matches(flying) { return .flies }
        return nil
    }
}
