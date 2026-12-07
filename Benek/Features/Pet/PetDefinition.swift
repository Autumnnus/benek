import AppKit
import CoreGraphics
import ImageIO

/// Motions the desktop pet can perform. A pack does not have to include all of them;
/// a missing one falls back to the nearest motion via the `fallback` chain.
nonisolated enum PetAction: String, CaseIterable, Codable {
    case idle, walk, run, sit, lie, sleep, groom, stretch, jump, fall, land, dragged, love, scared, dance, fly, peck
    /// While climbing a window edge (the drawing is rotated sideways) and while hanging from a corner.
    case climb, hang
    /// Pet-specific show motion (the dragon breathes fire, the robot fires a laser): now and then, sometimes when clicked.
    case trick

    var fallback: PetAction? {
        switch self {
        case .idle: nil
        case .walk: .idle
        case .run: .walk
        case .sit: .idle
        case .lie: .sit
        case .sleep: .lie
        case .groom: .sit
        case .stretch: .idle
        case .jump: .fly
        case .fly: .walk
        case .fall: .jump
        case .land: .idle
        case .dragged: .scared
        case .love: .sit
        case .scared: .jump
        case .dance: .jump
        case .peck: .idle
        case .climb: .walk
        case .hang: .dragged
        case .trick: .idle
        }
    }
}

/// The pet's body: how it moves around. The same brain behaves differently depending on the body; so a knight
/// does not turn sideways on a wall like a cat, and a ghost does not bounce on the ground like a sparrow.
nonisolated enum PetBody: String, Codable, CaseIterable, Identifiable {
    /// Four-legged (cat, dog): walks, jumps, climbs edges sideways, walks on the ceiling.
    case quadruped
    /// Two-legged (human, robot, penguin): walks, jumps; climbs edges upright if a climbing drawing exists.
    case biped
    /// Moves by hopping (rabbit, frog); does not climb.
    case hopper
    /// Flies (bird, dragon): hops on the ground, lands on windows by flying.
    case flier
    /// Floats (ghost, fish, drone): no gravity, hangs in the air and goes anywhere.
    case floater
    /// Crawls (spider, bug): seen from above, turns in any direction and roams all over the screen.
    case crawler

    var id: String { rawValue }
}

/// Personality (each 0…1): tells two pets with the same body apart. Determines how fast needs
/// build up and which behaviors stand out (see `PetBrain`).
nonisolated struct PetPersonality: Codable, Equatable {
    /// Lazy (0) … can't sit still (1).
    var energy = 0.5
    /// Homebody (0) … climbs everywhere (1).
    var curiosity = 0.5
    /// Independent (0) … always wants to be by your side (1).
    var affection = 0.5
    /// Serious (0) … playful (1).
    var playfulness = 0.5
    /// Timid (0) … fearless (1).
    var courage = 0.5

    init(energy: Double = 0.5, curiosity: Double = 0.5, affection: Double = 0.5, playfulness: Double = 0.5, courage: Double = 0.5) {
        self.energy = energy
        self.curiosity = curiosity
        self.affection = affection
        self.playfulness = playfulness
        self.courage = courage
    }

    /// Missing fields stay at the middle value; values are clamped to 0…1.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func read(_ key: CodingKeys) -> Double {
            let value = (try? values.decodeIfPresent(Double.self, forKey: key)) ?? nil
            return min(max(value ?? 0.5, 0), 1)
        }
        energy = read(.energy)
        curiosity = read(.curiosity)
        affection = read(.affection)
        playfulness = read(.playfulness)
        courage = read(.courage)
    }
}

nonisolated struct PetAnimation {
    let frames: [CGImage]
    let fps: Double
    /// false: stays on the last frame (e.g. lying down, landing).
    let loops: Bool

    var duration: Double { Double(frames.count) / fps }

    func frame(at time: Double) -> CGImage {
        // If the clock jumps back (clock sync, wake from sleep) the duration goes negative;
        // a bad fps in a pack can also yield a negative/infinite result. Never go out of the array's bounds.
        let raw = time * fps
        guard raw.isFinite, raw > 0 else { return frames[0] }
        let index = raw >= Double(Int.max) ? Int.max : Int(raw)
        return frames[loops ? index % frames.count : min(index, frames.count - 1)]
    }

    /// Where in the loop (1 = one full cycle): while walking, frames advance with the distance covered.
    func frame(atCycle cycle: Double) -> CGImage {
        guard cycle.isFinite else { return frames[0] }
        let part = cycle - cycle.rounded(.down)
        return frames[min(Int(part * Double(frames.count)), frames.count - 1)]
    }
}

/// All of a pet's motions and its personality. Built-ins load from code, packs load from a folder.
nonisolated struct PetDefinition: Identifiable {
    let id: String
    let name: String
    /// How many points one pixel is on screen.
    let scale: CGFloat
    /// Whether the frames face right (drawings that face left are flipped when mirrored).
    let facesRight: Bool
    let walkSpeed: CGFloat
    let runSpeed: CGFloat
    /// Like a bird: flies instead of jumping, lands on windows from farther away.
    let flies: Bool
    /// Padding inside the frame: so the feet touch the ground if the drawing does not reach the bottom of the frame.
    let footInset: CGFloat
    let credit: String?
    let animations: [PetAction: PetAnimation]
    /// Like a spider: no gravity, roams freely all over the screen, turns toward where it is going.
    /// The drawing is seen from above and faces right.
    var crawls = false
    /// The body if the pack specifies it; otherwise inferred from the old flies / crawls information in `kind`.
    var body: PetBody?
    var personality = PetPersonality()
    /// Whether it can climb edges; nil means by body.
    var climbs: Bool?

    var kind: PetBody { body ?? (crawls ? .crawler : flies ? .flier : .quadruped) }
    /// Roams all over the screen without gravity (crawlers and floaters).
    var roams: Bool { kind == .crawler || kind == .floater }
    /// Winged: flies instead of jumping.
    var isFlier: Bool { kind == .flier }
    /// Whether it climbs window and screen edges: four-legged sideways, two-legged (if a climbing drawing exists) upright.
    var canClimbWalls: Bool {
        if let climbs { return climbs && (kind == .quadruped || kind == .biped) }
        switch kind {
        case .quadruped: return true
        case .biped: return animations[.climb] != nil
        default: return false
        }
    }
    /// Climbs the edge upright (without rotating).
    var climbsUpright: Bool { kind == .biped }

    func animation(for action: PetAction) -> (PetAction, PetAnimation) {
        var current: PetAction? = action
        while let candidate = current {
            if let animation = animations[candidate] { return (candidate, animation) }
            current = candidate.fallback
        }
        let first = animations.first!
        return (first.key, first.value)
    }

    func has(_ action: PetAction) -> Bool { animations[action] != nil }

    /// The on-screen size of the largest frame.
    var size: CGSize {
        let frames = animations.values.flatMap(\.frames)
        let width = frames.map(\.width).max() ?? 16
        let height = frames.map(\.height).max() ?? 16
        return CGSize(width: CGFloat(width) * scale, height: CGFloat(height) * scale)
    }

    var thumbnail: CGImage? { animation(for: .sit).1.frames.first }
}

// MARK: - Pack folder

/// `~/Library/Application Support/Benek/Pets/<name>/pet.json` + PNGs.
/// Purchased packs are placed here; they do not go into the app or the repo.
nonisolated enum PetLibrary {
    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("\(AppIdentity.name)/Pets", isDirectory: true)
    }

    struct Manifest: Codable {
        struct Animation: Codable {
            let sheet: String
            /// Frame size; if not given, the pack's overall size.
            var frameWidth: Int?
            var frameHeight: Int?
            var row: Int?
            var start: Int?
            let frames: Int
            var fps: Double?
            var loop: Bool?
            /// If the frames are stacked vertically.
            var vertical: Bool?
        }
        let name: String
        let frameWidth: Int
        let frameHeight: Int
        var scale: Double?
        var facesRight: Bool?
        var walkSpeed: Double?
        var runSpeed: Double?
        var flies: Bool?
        var footInset: Double?
        var credit: String?
        let animations: [String: Animation]
        var crawls: Bool?
        /// quadruped, biped, hopper, flier, floater, crawler. If absent, inferred from flies / crawls.
        var body: String?
        var personality: PetPersonality?
        var climbs: Bool?
    }

    static func ensureDirectory() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let readme = directory.appendingPathComponent(String(localized: "pet.readme.filename", defaultValue: "README.txt",
            comment: "File name of the help text Benek writes into the user's pet folder (~/…/Pets). Keep “.txt”."))
        let actions = PetAction.allCases.map(\.rawValue).joined(separator: ", ")
        let bodies = PetBody.allCases.map(\.rawValue).joined(separator: ", ")
        let intro = String(localized: """
        The easiest way: drag your drawings (PNG, GIF, zip, or a folder) onto “Add Pet” in Settings › Pet. \
        Benek finds the frames itself; you only choose which row is which animation.

        To do it by hand: put each pet in its own folder with PNG sprite sheets and a pet.json file.
        Example pet.json:
        """, comment: "Help text file in the user's pet folder, first part. A JSON example follows it. “Add Pet” and “Pet” must match the button and the settings page name.")
        let notes = String(localized: """
        Animation names: \(actions).
        "body": how it moves → \(bodies).
        "personality": { "energy": 0.5, "curiosity": 0.5, "affection": 0.5, "playfulness": 0.5, "courage": 0.5 } (each 0–1).
        "crawls": true → roams the whole screen like a spider (drawn seen from above, facing right).
        Missing animations fall back to the closest one (for example, no sleep → lie, no lie → sit).
        """, comment: "Help text file in the user's pet folder, last part, after the JSON example. Keep the JSON keys in quotes (\"body\", \"personality\", \"energy\"…, \"crawls\") and the animation names (sleep, lie, sit) in English: they are file format names. First %@ = list of animation names, second %@ = list of body types.")
        let text = """
        \(intro)
        {
          "name": "Cat",
          "frameWidth": 32, "frameHeight": 32, "scale": 2.5, "facesRight": true,
          "credit": "Art: artist name",
          "animations": {
            "idle":  { "sheet": "cat.png", "row": 0, "frames": 4, "fps": 6 },
            "walk":  { "sheet": "cat.png", "row": 1, "frames": 8, "fps": 10 },
            "sleep": { "sheet": "sleep.png", "frames": 4, "fps": 2 }
          }
        }
        \(notes)
        """
        if (try? String(contentsOf: readme, encoding: .utf8)) == text { return }
        try? text.write(to: readme, atomically: true, encoding: .utf8)
    }

    /// A pack that failed to load and the reason; shown in settings.
    struct Problem: Identifiable {
        let folder: URL
        let reason: String
        var id: String { folder.path }
    }

    struct LoadError: Error {
        let reason: String
        init(_ reason: String) { self.reason = reason }
    }

    static func loadPacks() -> [PetDefinition] { loadReport().packs }

    static func loadReport() -> (packs: [PetDefinition], problems: [Problem]) {
        let folders = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        var packs: [PetDefinition] = [], problems: [Problem] = []
        for folder in folders.sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
        where (try? folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            do { packs.append(try loadPack(folder: folder)) } catch let error as LoadError {
                problems.append(Problem(folder: folder, reason: error.reason))
            } catch {
                problems.append(Problem(folder: folder, reason: error.localizedDescription))
            }
        }
        return (packs, problems)
    }

    static func load(folder: URL) -> PetDefinition? { try? loadPack(folder: folder) }

    static func manifest(in folder: URL) throws -> Manifest {
        let manifestURL = folder.appendingPathComponent("pet.json")
        guard let data = try? Data(contentsOf: manifestURL) else { throw LoadError(String(localized: "There’s no pet.json in this folder.")) }
        do {
            return try JSONDecoder().decode(Manifest.self, from: data)
        } catch DecodingError.keyNotFound(let key, _) {
            throw LoadError(String(localized: "pet.json is missing “\(key.stringValue)”."))
        } catch DecodingError.typeMismatch(_, let context), DecodingError.valueNotFound(_, let context) {
            let path = context.codingPath.map(\.stringValue).joined(separator: ".")
            throw LoadError(String(localized: "In pet.json, “\(path)” has the wrong type of value."))
        } catch {
            throw LoadError(String(localized: "Couldn’t read pet.json. It may have a typo, like a missing comma or quotation mark."))
        }
    }

    static func loadPack(folder: URL) throws -> PetDefinition {
        let manifest = try manifest(in: folder)
        var sheets: [String: CGImage] = [:]
        var animations: [PetAction: PetAnimation] = [:]
        var notes: [String] = []
        for (key, spec) in manifest.animations {
            guard let action = PetAction(rawValue: key) else { notes.append(String(localized: "there’s no animation called “\(key)”")); continue }
            if sheets[spec.sheet] == nil { sheets[spec.sheet] = image(at: folder.appendingPathComponent(spec.sheet)) }
            guard let sheet = sheets[spec.sheet] else { notes.append(String(localized: "\(spec.sheet) not found")); continue }
            let width = spec.frameWidth ?? manifest.frameWidth
            let height = spec.frameHeight ?? manifest.frameHeight
            guard width > 0, height > 0 else { notes.append(String(localized: "\(key): frame size is 0")); continue }
            let row = spec.row ?? 0, start = spec.start ?? 0
            let frames: [CGImage] = (0..<max(spec.frames, 0)).compactMap { offset in
                let index = start + offset
                let rect = spec.vertical == true
                    ? CGRect(x: row * width, y: index * height, width: width, height: height)
                    : CGRect(x: index * width, y: row * height, width: width, height: height)
                guard rect.maxX <= CGFloat(sheet.width), rect.maxY <= CGFloat(sheet.height) else { return nil }
                return copyFrame(sheet, rect)
            }
            guard !frames.isEmpty else { notes.append(String(localized: "\(key): frames are empty or outside the drawing")); continue }
            animations[action] = PetAnimation(frames: frames, fps: spec.fps.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 8,
                                             loops: spec.loop ?? true)
        }
        guard !animations.isEmpty else {
            guard !notes.isEmpty else { throw LoadError(String(localized: "No usable animations.")) }
            let details = notes.prefix(3).joined(separator: "; ")
            throw LoadError(String(localized: "No usable animations (\(details))."))
        }
        let body = manifest.body.flatMap { PetBody(rawValue: $0.lowercased()) }
        return PetDefinition(id: "pack." + folder.lastPathComponent, name: manifest.name,
                             scale: CGFloat(manifest.scale ?? 2.5), facesRight: manifest.facesRight ?? true,
                             walkSpeed: CGFloat(manifest.walkSpeed ?? 45), runSpeed: CGFloat(manifest.runSpeed ?? 130),
                             flies: body.map { $0 == .flier } ?? (manifest.flies ?? false), footInset: CGFloat(manifest.footInset ?? 0),
                             credit: manifest.credit, animations: animations,
                             crawls: body.map { $0 == .crawler } ?? (manifest.crawls ?? false),
                             body: body, personality: manifest.personality ?? PetPersonality(), climbs: manifest.climbs)
    }

    static func folder(of definition: PetDefinition) -> URL? {
        guard definition.id.hasPrefix("pack.") else { return nil }
        return directory.appendingPathComponent(String(definition.id.dropFirst(5)), isDirectory: true)
    }

    static func image(at url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// Copies the frame into its own memory; nil if it is entirely empty (the unfilled end of the sheet).
    static func copyFrame(_ sheet: CGImage, _ rect: CGRect) -> CGImage? {
        guard let cropped = sheet.cropping(to: rect) else { return nil }
        let width = Int(rect.width), height = Int(rect.height)
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        var index = 3
        var empty = true
        while index < width * height * 4 {
            if bytes[index] != 0 { empty = false; break }
            index += 4
        }
        return empty ? nil : context.makeImage()
    }
}
