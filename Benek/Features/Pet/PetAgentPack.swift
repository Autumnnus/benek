import AppKit
import CoreGraphics
import CoreText
import ImageIO

/// Turns the images a coding agent (Codex, Claude Code) leaves in the `pack` folder into a pet package.
/// Only a loose contract is asked of the agent: each image holds one or several motions, its name is made of the motions
/// (`walk.png`, `idle+walk+run.png`), frames side by side. Background cleanup, frame finding and scaling are done here.
nonisolated enum PetAgentPack {
    /// Optional `about.json`.
    struct About: Decodable {
        var name: String?
        var flies: Bool?
        var crawls: Bool?
        var pixelArt: Bool?
        var fps: [String: Double]?
        /// Written by export_pet: frames are already at the app's size, do not scale down; the on-screen scale is preserved.
        var keepSize: Bool?
        var scale: Double?
        /// How it moves (see `PetBody`); if absent, flies / crawls is checked.
        var body: String?
        var personality: PetPersonality?
        var climbs: Bool?
    }

    struct Picture: @unchecked Sendable {
        let fileName: String
        let actions: [PetAction]
        let output: PetAISheetProcessor.Output
    }

    struct Processed: @unchecked Sendable {
        var about: About
        var pictures: [Picture]
        /// Notes to be read by the agent and the user (in English; goes to the agent).
        var warnings: [String]
        /// If the agent wrote its own pet.json and it loads, the images are not processed and the folder is used as is.
        var manifestFolder: URL?
    }

    struct PackError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "webp", "gif", "heic", "tif", "tiff"]

    /// "idle+walk+run" → [.idle, .walk, .run]; names that are not motions give nil.
    static func actions(in fileName: String) -> [PetAction]? {
        let stem = (fileName as NSString).deletingPathExtension.lowercased()
        let parts = stem.split(whereSeparator: { "+,".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }
        let actions = parts.compactMap(PetAction.init(rawValue:))
        guard !actions.isEmpty, actions.count == parts.count else { return nil }
        return actions
    }

    static func defaultFPS(_ action: PetAction) -> Double {
        switch action {
        case .idle: 5
        case .walk: 8
        case .run: 12
        case .sit, .lie: 4
        case .sleep: 2
        case .groom, .love, .dragged, .peck, .hang: 6
        case .stretch, .dance, .climb: 8
        case .jump, .fall, .scared, .fly, .trick: 10
        case .land: 12
        }
    }

    // MARK: - Processing (off the main thread)

    static func process(folder: URL) throws -> Processed {
        let fileManager = FileManager.default
        var about = About()
        var warnings: [String] = []
        if let data = try? Data(contentsOf: folder.appendingPathComponent("about.json")) {
            do { about = try JSONDecoder().decode(About.self, from: data) } catch {
                warnings.append("about.json could not be read (\(error.localizedDescription)); using defaults.")
            }
        }
        if fileManager.fileExists(atPath: folder.appendingPathComponent("pet.json").path) {
            do {
                _ = try PetLibrary.loadPack(folder: folder)
                return Processed(about: about, pictures: [], warnings: warnings, manifestFolder: folder)
            } catch let error as PetLibrary.LoadError {
                warnings.append("pet.json was ignored: \(error.reason)")
            } catch {
                warnings.append("pet.json was ignored: \(error.localizedDescription)")
            }
        }

        let files = ((try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { imageExtensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        var entries: [(url: URL, actions: [PetAction])] = []
        var claimed: Set<PetAction> = []
        for file in files {
            guard let actions = actions(in: file.lastPathComponent) else {
                warnings.append("\(file.lastPathComponent): the name isn’t an action list, so it was skipped.")
                continue
            }
            if let duplicate = actions.first(where: claimed.contains) {
                warnings.append("\(file.lastPathComponent): “\(duplicate.rawValue)” is already in another picture; this one was skipped.")
                continue
            }
            claimed.formUnion(actions)
            entries.append((file, actions))
        }
        guard !entries.isEmpty else {
            throw PackError(message: String(localized: "The AI didn’t make any pictures."))
        }
        // Scale is taken from the idle motion (otherwise walk/fly); that image is processed first.
        let anchor = [PetAction.idle, .walk, .fly, .sit].lazy.compactMap { action in entries.firstIndex { $0.actions.contains(action) } }.first ?? 0
        entries.insert(entries.remove(at: anchor), at: 0)

        let pixel = about.pixelArt ?? false
        var pictures: [Picture] = []
        var reference: PetAISheetProcessor.Output?
        for entry in entries {
            guard let image = PetLibrary.image(at: entry.url) else {
                warnings.append("\(entry.url.lastPathComponent): couldn’t open the picture.")
                continue
            }
            let rows = entry.actions.count
            // In the first image the row that determines the scale is the first row; if the idle motion is not first, it still gives a reasonable height.
            do {
                let output = try PetAISheetProcessor.process(image, rows: rows, columns: nil, unit: Double(image.height) / Double(rows),
                                                             targetHeight: about.keepSize == true ? 100_000 : (pixel ? 28 : 42),
                                                             hardEdges: pixel, reference: reference)
                if output.framesPerRow.count != rows {
                    warnings.append("\(entry.url.lastPathComponent): expected \(rows) row(s) of frames, found \(output.framesPerRow.count). Put each action’s frames in one row with empty space between rows.")
                }
                for (index, count) in output.framesPerRow.enumerated() where index < rows && count < 2 && entry.actions[index] != .sit {
                    warnings.append("\(entry.url.lastPathComponent): “\(entry.actions[index].rawValue)” has only \(count) frame; leave a clear gap between frames.")
                }
                if reference == nil { reference = output }
                pictures.append(Picture(fileName: entry.url.lastPathComponent, actions: entry.actions, output: output))
            } catch {
                warnings.append("\(entry.url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        guard !pictures.isEmpty else {
            throw PackError(message: String(localized: "Couldn’t find the pet in the AI’s pictures."))
        }
        if about.body == nil, about.flies == nil, about.crawls == nil {
            warnings.append("about.json has no “body”, so the pet moves as a quadruped. Set it to quadruped, biped, hopper, flier, floater or crawler.")
        } else if let body = about.body, PetBody(rawValue: body.lowercased()) == nil {
            warnings.append("about.json: “\(body)” isn’t a body. Use quadruped, biped, hopper, flier, floater or crawler.")
        }
        return Processed(about: about, pictures: pictures, warnings: warnings, manifestFolder: nil)
    }

    // MARK: - Package

    /// Writes the processed images to a package. If `folder` is nil, a new folder is created in the library.
    /// The returned identifier is `pack.<folder>`.
    @MainActor
    static func save(_ processed: Processed, fallbackName: String, flies: Bool? = nil, crawls: Bool? = nil, to folder: URL? = nil) throws -> (id: String, folder: URL) {
        let fileManager = FileManager.default
        if let source = processed.manifestFolder {
            let manifest = try PetLibrary.manifest(in: source)
            let target = try folder ?? uniqueFolder(for: manifest.name.isEmpty ? fallbackName : manifest.name)
            if target.standardizedFileURL != source.standardizedFileURL {
                if fileManager.fileExists(atPath: target.path) { try fileManager.removeItem(at: target) }
                try fileManager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fileManager.copyItem(at: source, to: target)
            }
            return ("pack." + target.lastPathComponent, target)
        }

        let work = fileManager.temporaryDirectory.appendingPathComponent("BenekPetAgent/\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: work) }
        var sheets: [SheetDraft] = []
        for (index, picture) in processed.pictures.enumerated() {
            let fileName = "\(index + 1)-" + picture.actions.map(\.rawValue).joined(separator: "-") + ".png"
            let url = work.appendingPathComponent(fileName)
            guard PetImporter.writePNG(picture.output.image, to: url),
                  let sheet = SheetDraft(source: url, fileName: fileName, image: picture.output.image, guess: nil, fps: 8, detect: false,
                                         frameWidth: picture.output.frameWidth, frameHeight: picture.output.frameHeight)
            else { continue }
            for rowIndex in sheet.rows.indices where sheet.rows[rowIndex].row < picture.actions.count {
                let action = picture.actions[sheet.rows[rowIndex].row]
                sheet.rows[rowIndex].action = action
                sheet.rows[rowIndex].fps = processed.about.fps?[action.rawValue].flatMap { $0.isFinite && $0 > 0 ? min($0, 30) : nil }
                    ?? defaultFPS(action)
                sheet.rows[rowIndex].loop = action.defaultLoops
            }
            sheets.append(sheet)
        }
        guard !sheets.isEmpty else { throw PackError(message: String(localized: "Couldn’t find the pet in the AI’s pictures.")) }
        let name = processed.about.name?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? fallbackName
        let target = try folder ?? uniqueFolder(for: name)
        let draft = PetDraft(name: name, sheets: sheets, folder: target)
        if let body = processed.about.body.flatMap({ PetBody(rawValue: $0.lowercased()) }) {
            draft.body = body
        } else if processed.about.crawls ?? crawls ?? false {
            draft.body = .crawler
        } else if processed.about.flies ?? flies ?? false {
            draft.body = .flier
        }
        draft.personality = processed.about.personality
        draft.climbs = processed.about.climbs
        draft.facesRight = true
        draft.fitScale()
        if let scale = processed.about.scale, scale.isFinite, (0.5...8).contains(scale) { draft.scale = scale }
        let id = try draft.save()
        return (id, target)
    }

    @MainActor
    static func uniqueFolder(for name: String) throws -> URL {
        PetLibrary.ensureDirectory()
        let base = PetImporter.slug(name, fallback: "pet")
        var candidate = PetLibrary.directory.appendingPathComponent(base, isDirectory: true), index = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = PetLibrary.directory.appendingPathComponent("\(base)-\(index)", isDirectory: true)
            index += 1
        }
        return candidate
    }

    // MARK: - Preview (so the agent can check its own work)

    /// Image showing every motion in the package in one row with its label.
    static func contactSheet(_ definition: PetDefinition) -> CGImage? {
        let actions = PetAction.allCases.filter(definition.has)
        guard !actions.isEmpty else { return nil }
        let scale = max(definition.scale, 1) * 2
        let cell = definition.size.applying(CGAffineTransform(scaleX: 2, y: 2))
        let label: CGFloat = 150, gap: CGFloat = 8, columns = actions.map { definition.animations[$0]!.frames.count }.max() ?? 1
        let width = Int(label + CGFloat(columns) * (cell.width + gap) + gap)
        let height = Int(CGFloat(actions.count) * (cell.height + gap) + gap)
        guard width * height < 40_000_000,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 0.93, green: 0.93, blue: 0.9, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .none
        for (index, action) in actions.enumerated() {
            let animation = definition.animations[action]!
            let top = CGFloat(height) - gap - CGFloat(index) * (cell.height + gap)
            let rowRect = CGRect(x: 0, y: top - cell.height, width: CGFloat(width), height: cell.height)
            // Ground line: so the alignment of the feet is visible.
            context.setFillColor(CGColor(red: 0.8, green: 0.8, blue: 0.76, alpha: 1))
            context.fill(CGRect(x: label, y: rowRect.minY + definition.footInset * scale - 1, width: rowRect.width - label, height: 1))
            let text = "\(action.rawValue)  \(animation.frames.count)f \(Int(animation.fps))fps" as CFString
            let attributes = [kCTFontAttributeName: CTFontCreateWithName("Menlo" as CFString, 13, nil),
                              kCTForegroundColorAttributeName: CGColor(gray: 0.15, alpha: 1)] as CFDictionary
            let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, text, attributes))
            context.textPosition = CGPoint(x: gap, y: rowRect.midY - 4)
            CTLineDraw(line, context)
            for (column, frame) in animation.frames.enumerated() {
                let w = CGFloat(frame.width) * scale, h = CGFloat(frame.height) * scale
                let x = label + CGFloat(column) * (cell.width + gap)
                context.draw(frame, in: CGRect(x: x, y: rowRect.minY, width: w, height: h))
            }
        }
        return context.makeImage()
    }

    /// Summary shown to the agent: each motion's frame count or the motion that substitutes for it, warnings.
    static func summary(_ definition: PetDefinition, warnings: [String]) -> String {
        var lines = ["Pet “\(definition.name)”: scale \(definition.scale), body \(definition.kind.rawValue)\(definition.canClimbWalls ? " (climbs)" : "")"]
        var warnings = warnings
        // The things that affect the smoothness of motion the most: so the agent sees them in the preview.
        for action in [PetAction.walk, .run] {
            if let animation = definition.animations[action], animation.frames.count < 6 {
                warnings.append("“\(action.rawValue)” has only \(animation.frames.count) frames. 6–8 frames with clearly alternating legs look much smoother.")
            }
        }
        if let jump = definition.animations[.jump], jump.frames.count < 3 {
            warnings.append("“jump” has \(jump.frames.count) frame(s). Draw at least crouch, take off, top of the jump and coming down; the app plays them across the jump.")
        }
        if definition.kind == .flier, definition.animations[.fly] == nil { warnings.append("A flier needs a “fly” action.") }
        if definition.kind == .biped, definition.animations[.climb] == nil {
            warnings.append("This biped has no “climb”, so it won’t climb window edges (it still jumps onto windows). That’s fine if it suits the character.")
        }
        for action in PetAction.allCases {
            if let animation = definition.animations[action] {
                let frame = animation.frames[0]
                lines.append("  \(action.rawValue): \(animation.frames.count) frames, \(frame.width)×\(frame.height) px, \(Int(animation.fps)) fps")
            } else {
                lines.append("  \(action.rawValue): missing → uses \(definition.animation(for: action).0.rawValue)")
            }
        }
        if !warnings.isEmpty { lines.append("Warnings:"); lines += warnings.map { "  - " + $0 } }
        return lines.joined(separator: "\n")
    }

    static func pngData(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// Writes the pet's motions in a form the agent can edit: each motion is a single-row strip
    /// (all the same height, feet aligned, gaps between frames) and about.json.
    @MainActor
    static func export(_ definition: PetDefinition, to folder: URL) throws -> [String] {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        let gap = 8
        let height = definition.animations.values.flatMap(\.frames).map(\.height).max() ?? 1
        var written: [String] = []
        var fps: [String: Double] = [:]
        for action in PetAction.allCases {
            guard let animation = definition.animations[action] else { continue }
            let width = animation.frames.reduce(gap) { $0 + $1.width + gap }
            guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            var x = gap
            for frame in animation.frames {
                context.draw(frame, in: CGRect(x: x, y: 0, width: frame.width, height: frame.height))
                x += frame.width + gap
            }
            guard let strip = context.makeImage() else { continue }
            let name = action.rawValue + ".png"
            guard PetImporter.writePNG(strip, to: folder.appendingPathComponent(name)) else {
                throw PackError(message: "Couldn’t write \(name).")
            }
            written.append(name)
            fps[action.rawValue] = animation.fps
        }
        let nature = definition.personality
        var about: [String: Any] = ["name": definition.name, "body": definition.kind.rawValue,
                                    "personality": ["energy": nature.energy, "curiosity": nature.curiosity, "affection": nature.affection,
                                                    "playfulness": nature.playfulness, "courage": nature.courage],
                                    "fps": fps, "keepSize": true, "scale": Double(definition.scale)]
        if let climbs = definition.climbs { about["climbs"] = climbs }
        let data = try JSONSerialization.data(withJSONObject: about, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: folder.appendingPathComponent("about.json"))
        return written
    }

    /// `--pet-preview <pack folder>`: builds the package as the app would, writes a summary, puts preview.png next to it.
    /// Writes nothing to the library.
    @MainActor
    static func runPreview(folder: URL) -> Int32 {
        let output = folder.deletingLastPathComponent().appendingPathComponent("preview.png")
        let build = folder.deletingLastPathComponent().appendingPathComponent(".preview-pack", isDirectory: true)
        try? FileManager.default.removeItem(at: build)
        defer { try? FileManager.default.removeItem(at: build) }
        do {
            let processed = try process(folder: folder)
            let saved = try save(processed, fallbackName: "Pet", to: build)
            let definition = try PetLibrary.loadPack(folder: saved.folder)
            var lines = [summary(definition, warnings: processed.warnings)]
            if let sheet = contactSheet(definition), PetImporter.writePNG(sheet, to: output) {
                lines.append("Preview saved to \(output.path) (each row is one action; the line is the ground).")
            }
            print(lines.joined(separator: "\n"))
            return 0
        } catch {
            print("Error: \(error.localizedDescription)")
            return 1
        }
    }

    /// Before the app opens: if `--pet-preview` is given, runs it and exits (the agent's sandbox may have no window server).
    static func runCommandLineIfRequested() {
        let args = CommandLine.arguments
        guard let index = args.firstIndex(of: "--pet-preview"), index + 1 < args.count else { return }
        let folder = URL(fileURLWithPath: args[index + 1], isDirectory: true).standardizedFileURL
        let status = MainActor.assumeIsolated { runPreview(folder: folder) }
        fflush(stdout)
        exit(status)
    }
}

private extension String {
    nonisolated var nilIfEmpty: String? { isEmpty ? nil : self }
}
