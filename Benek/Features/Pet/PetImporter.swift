import AppKit
import CoreGraphics
import ImageIO
import Observation
import UniformTypeIdentifiers

/// Builds a pet pack draft from dragged-in artwork (PNG, GIF, zip, folder): finds the frame size
/// from transparent gaps, guesses the motion from the file name, and writes pet.json itself on save.
enum PetImporter {
    static let imageExtensions: Set<String> = ["png", "gif"]
    static let maxSheets = 80

    struct ImportError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

        /// New pet draft from the dropped files.
    static func draft(from urls: [URL]) throws -> PetDraft {
        let work = FileManager.default.temporaryDirectory
            .appendingPathComponent("BenekPetImport/\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)

                // Unzip zips; collect folders and files.
        var roots: [URL] = []
        for url in urls {
            if url.pathExtension.lowercased() == "zip" {
                let target = work.appendingPathComponent(url.deletingPathExtension().lastPathComponent, isDirectory: true)
                guard unzip(url, to: target) else { throw ImportError(message: String(localized: "Couldn’t open “\(url.lastPathComponent)”.")) }
                roots.append(target)
            } else {
                roots.append(url)
            }
        }

                // If a ready-made pack (a folder containing pet.json) arrives, it is opened as is.
        for root in roots {
            if let manifestFolder = findManifestFolder(in: root) {
                return try PetDraft(manifestFolder: manifestFolder, editing: false)
            }
        }

        var files: [URL] = []
        for root in roots { files += imageFiles(in: root) }
        guard !files.isEmpty else {
            throw ImportError(message: String(localized: "Couldn’t find any PNG or GIF drawings in what you added."))
        }
        files = Array(files.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }.prefix(maxSheets))

        var sheets: [SheetDraft] = []
        var usedNames: Set<String> = []
        for file in files {
            var source = file, fps = 8.0
            if file.pathExtension.lowercased() == "gif" {
                guard let strip = gifStrip(file, into: work) else { continue }
                source = strip.url
                fps = strip.fps
            }
            guard let image = PetLibrary.image(at: source),
                  let sheet = SheetDraft(source: source, fileName: uniqueName(for: file, used: &usedNames), image: image,
                                         guess: guessAction(fileName: file.deletingPathExtension().lastPathComponent),
                                         fps: fps, detect: true)
            else { continue }
            sheets.append(sheet)
        }
        guard !sheets.isEmpty else { throw ImportError(message: String(localized: "The drawings are all empty or couldn’t be read.")) }

        let name: String
        if roots.count == 1, (try? roots[0].resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            name = prettyName(roots[0].lastPathComponent)
        } else {
            name = prettyName(files[0].deletingPathExtension().lastPathComponent)
        }
        let draft = PetDraft(name: name, sheets: sheets)
        draft.applyInitialGuesses()
        return draft
    }

        // MARK: - Files

    private static func unzip(_ zip: URL, to target: URL) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", zip.path, target.path]
        do { try process.run() } catch { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    private static func skip(_ url: URL) -> Bool {
        url.pathComponents.contains { $0.hasPrefix(".") || $0 == "__MACOSX" }
    }

    private static func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    private static func findManifestFolder(in root: URL) -> URL? {
        guard isDirectory(root) else { return nil }
        if FileManager.default.fileExists(atPath: root.appendingPathComponent("pet.json").path) { return root }
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        while let url = enumerator?.nextObject() as? URL {
            if url.lastPathComponent == "pet.json", !skip(url) { return url.deletingLastPathComponent() }
        }
        return nil
    }

    private static func imageFiles(in root: URL) -> [URL] {
        guard isDirectory(root) else {
            return imageExtensions.contains(root.pathExtension.lowercased()) ? [root] : []
        }
        var result: [URL] = []
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        while let url = enumerator?.nextObject() as? URL {
            if imageExtensions.contains(url.pathExtension.lowercased()), !skip(url) { result.append(url) }
        }
        return result
    }

    private static func uniqueName(for url: URL, used: inout Set<String>) -> String {
        let base = slug(url.deletingPathExtension().lastPathComponent, fallback: "cizim")
        var name = base + ".png", index = 2
        while used.contains(name) { name = "\(base)-\(index).png"; index += 1 }
        used.insert(name)
        return name
    }

        /// Converts an animated GIF into a PNG strip made of frames side by side.
    private static func gifStrip(_ url: URL, into directory: URL) -> (url: URL, fps: Double)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let count = min(CGImageSourceGetCount(source), 64)
        guard count > 0 else { return nil }
        var frames: [CGImage] = []
        var total = 0.0
        for index in 0..<count {
            guard let image = CGImageSourceCreateImageAtIndex(source, index, nil) else { continue }
            frames.append(image)
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            let delay = (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double) ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double) ?? 0.1
            total += delay > 0.015 ? delay : 0.1
        }
        guard let width = frames.map(\.width).max(), let height = frames.map(\.height).max(),
              let context = CGContext(data: nil, width: width * frames.count, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        for (index, frame) in frames.enumerated() {
            context.draw(frame, in: CGRect(x: index * width, y: 0, width: frame.width, height: frame.height))
        }
        guard let strip = context.makeImage() else { return nil }
        let target = directory.appendingPathComponent(UUID().uuidString + "-" + url.deletingPathExtension().lastPathComponent + ".png")
        guard writePNG(strip, to: target) else { return nil }
        let fps = min(max(Double(frames.count) / max(total, 0.05), 1), 30)
        return (target, (fps * 2).rounded() / 2)
    }

    static func writePNG(_ image: CGImage, to url: URL) -> Bool {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination)
    }

        // MARK: - Names and guesses

    static func tokens(_ text: String) -> [String] {
        var spaced = ""
        var previous: Character?
        for character in text {
            if let previous, previous.isLowercase, character.isUppercase { spaced.append(" ") }
            spaced.append(character)
            previous = character
        }
                // Turkish lowercasing turns "Idle" into "ıdle"; locale-independent so English names are recognized.
        return spaced.lowercased()
            .split { !$0.isLetter }
            .map(String.init)
    }

    private static let keywords: [(PetAction, [String])] = [
        (.idle, ["idle", "stand", "standing", "bekle", "dur", "breath"]),
        (.walk, ["walk", "yürü", "yuru", "move"]),
        (.run, ["run", "koş", "kos", "sprint", "dash", "gallop"]),
        (.sit, ["sit", "otur"]),
        (.sleep, ["sleep", "nap", "uyu", "zzz", "rest"]),
        (.lie, ["lie", "lay", "laying", "lying", "uzan", "yat", "down"]),
        (.groom, ["groom", "lick", "clean", "wash", "yalan", "temizlen"]),
        (.stretch, ["stretch", "gerin", "yawn", "esne"]),
        (.jump, ["jump", "hop", "zıpla", "zipla", "leap", "bounce"]),
        (.fall, ["fall", "düş", "dus"]),
        (.land, ["land", "iniş", "inis"]),
        (.dragged, ["drag", "grab", "hold", "held", "pick", "tutul", "taşı"]),
        (.love, ["love", "heart", "happy", "pet", "sev", "purr", "mutlu"]),
        (.scared, ["scare", "fear", "fright", "surprise", "shock", "hurt", "kork", "irkil"]),
        (.dance, ["dance", "dans", "party"]),
        (.fly, ["fly", "flap", "flight", "uç", "uc", "wing"]),
        (.peck, ["peck", "eat", "gaga", "ye", "food", "drink"]),
        (.climb, ["climb", "tırman", "tirman", "wall"]),
        (.hang, ["hang", "sark", "edge"]),
        (.trick, ["trick", "special", "attack", "fire", "magic", "spell", "skill", "özel", "saldır", "ateş", "büyü"]),
    ]

    private static func action(for token: String) -> PetAction? {
        for (action, words) in keywords
        where words.contains(where: { token == $0 || ($0.count >= 3 && token.hasPrefix($0)) }) {
            return action
        }
        return nil
    }

    static func guessAction(fileName: String) -> PetAction? {
        for token in tokens(fileName) { if let action = action(for: token) { return action } }
        return nil
    }

        /// "cat_walk_32x32" → "Cat": motion names and numbers are dropped.
    static func prettyName(_ raw: String) -> String {
        let words = tokens(raw).filter { action(for: $0) == nil && $0.count > 1 && !["sheet", "sprite", "sprites", "spritesheet", "anim", "animation", "png", "gif", "x"].contains($0) }
        let name = words.prefix(3).map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
        return name.isEmpty ? String(localized: "New Pet") : name
    }

    static func slug(_ text: String, fallback: String) -> String {
        let latin = text.replacingOccurrences(of: "ı", with: "i").replacingOccurrences(of: "İ", with: "I")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en"))
        var result = ""
        for scalar in latin.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar), scalar.isASCII { result.unicodeScalars.append(scalar) }
            else if !result.hasSuffix("-") { result.append("-") }
        }
        result = result.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return result.isEmpty ? fallback : String(result.prefix(40))
    }

        // MARK: - Frame size

        /// Finds the frame size from the gaps between the frames of the artwork.
    static func detectFrameSize(_ map: AlphaMap) -> (width: Int, height: Int) {
        var width = period(map.columnOccupancy()) ?? map.width
        let height = period(map.rowOccupancy()) ?? map.height
                // If frames touch each other there is no gap: in a one-row strip a frame is usually square.
        if width == map.width, map.width % height == 0, map.width / height >= 2 { width = height }
        return (width, height)
    }

        /// The smallest interval that cuts no drawing and has the highest ratio of filled cells.
    private static func period(_ occupied: [Bool]) -> Int? {
        let length = occupied.count
        var segments: [(Int, Int)] = []
        var start: Int?
        for (index, value) in occupied.enumerated() {
            if value, start == nil { start = index }
            if !value, let begin = start { segments.append((begin, index - 1)); start = nil }
        }
        if let begin = start { segments.append((begin, length - 1)) }
        guard !segments.isEmpty else { return nil }
        guard length > 8 else { return length }
        var best: (period: Int, score: Double)?
        for size in 8...length where length % size == 0 {
            guard segments.allSatisfy({ $0.0 / size == $0.1 / size }) else { continue }
            let cells = Set(segments.map { $0.0 / size })
            let span = (cells.max()! - cells.min()! + 1)
            let score = Double(cells.count) / Double(span)
            if best == nil || score > best!.score + 0.001 { best = (size, score) }
        }
        return best?.period
    }
}

// MARK: - Transparency map

/// Whether each pixel of the artwork sheet is transparent.
struct AlphaMap {
    let width: Int
    let height: Int
    private let alpha: [UInt8]

    init?(_ image: CGImage) {
        let width = image.width, height = image.height
        guard width > 0, height > 0, width * height <= 25_000_000 else { return nil }
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = rgba.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        var alpha = [UInt8](repeating: 0, count: width * height)
        for index in 0..<(width * height) { alpha[index] = rgba[index * 4 + 3] }
        self.width = width
        self.height = height
        self.alpha = alpha
    }

        /// y runs from top to bottom.
    func opaque(_ x: Int, _ y: Int) -> Bool { alpha[y * width + x] > 10 }

    func columnOccupancy() -> [Bool] {
        (0..<width).map { x in (0..<height).contains { opaque(x, $0) } }
    }

    func rowOccupancy() -> [Bool] {
        (0..<height).map { y in (0..<width).contains { opaque($0, y) } }
    }

    func isEmpty(_ rect: CGRect) -> Bool {
        let xs = Int(rect.minX)..<min(Int(rect.maxX), width), ys = Int(rect.minY)..<min(Int(rect.maxY), height)
        for y in ys { for x in xs where opaque(x, y) { return false } }
        return true
    }

        /// Empty rows above and below the artwork in the frame.
    func verticalMargins(_ rect: CGRect) -> (top: Int, bottom: Int) {
        let xs = Int(rect.minX)..<min(Int(rect.maxX), width), ys = Int(rect.minY)..<min(Int(rect.maxY), height)
        let filled = ys.filter { y in xs.contains { opaque($0, y) } }
        guard let first = filled.first, let last = filled.last else { return (ys.count, 0) }
        return (first - ys.lowerBound, ys.upperBound - 1 - last)
    }
}

// MARK: - Draft

struct RowDraft: Identifiable {
    let row: Int
        /// Cells in the row (empty ones are nil); up to the last filled cell.
    let cells: [CGImage?]
    var frames: Int
    var action: PetAction?
    var fps: Double
    var loop: Bool
    let top: Int
    let bottom: Int
    var id: Int { row }

    var images: [CGImage] { cells.prefix(frames).compactMap { $0 } }
}

@Observable
final class SheetDraft: Identifiable {
    let id = UUID()
    let source: URL
        /// Copied into the pack folder under this name.
    let fileName: String
    let image: CGImage
    let map: AlphaMap
    let guess: PetAction?
    let defaultFPS: Double
    private(set) var frameWidth: Int
    private(set) var frameHeight: Int
    var rows: [RowDraft] = []

    init?(source: URL, fileName: String, image: CGImage, guess: PetAction?, fps: Double, detect: Bool,
          frameWidth: Int = 0, frameHeight: Int = 0) {
        guard let map = AlphaMap(image) else { return nil }
        self.source = source
        self.fileName = fileName
        self.image = image
        self.map = map
        self.guess = guess
        defaultFPS = fps
        if detect {
            let size = PetImporter.detectFrameSize(map)
            self.frameWidth = size.width
            self.frameHeight = size.height
        } else {
            self.frameWidth = min(max(frameWidth, 4), image.width)
            self.frameHeight = min(max(frameHeight, 4), image.height)
        }
        rebuildRows()
        guard !rows.isEmpty else { return nil }
    }

    var columns: Int { max(1, image.width / frameWidth) }
    var rowCount: Int { max(1, image.height / frameHeight) }

    func setFrameSize(width: Int, height: Int) {
        let width = min(max(width, 4), image.width), height = min(max(height, 4), image.height)
        guard width != frameWidth || height != frameHeight else { return }
                // A very small frame means thousands of cells; do not freeze the UI.
        guard (image.width / width) * (image.height / height) <= 4096 else { return }
        frameWidth = width
        frameHeight = height
        rebuildRows()
    }

    func autoDetect() {
        let size = PetImporter.detectFrameSize(map)
        setFrameSize(width: size.width, height: size.height)
    }

    private func rebuildRows() {
        let old = rows
        var result: [RowDraft] = []
        for row in 0..<rowCount {
            var cells: [CGImage?] = []
            var top = Int.max, bottom = Int.max
            for column in 0..<columns {
                let rect = CGRect(x: column * frameWidth, y: row * frameHeight, width: frameWidth, height: frameHeight)
                if map.isEmpty(rect) { cells.append(nil); continue }
                cells.append(PetLibrary.copyFrame(image, rect))
                let margins = map.verticalMargins(rect)
                top = min(top, margins.top)
                bottom = min(bottom, margins.bottom)
            }
            guard let last = cells.lastIndex(where: { $0 != nil }) else { continue }
            let previous = old.first { $0.row == row }
            result.append(RowDraft(row: row, cells: Array(cells[...last]), frames: last + 1,
                                   action: previous?.action, fps: previous?.fps ?? defaultFPS,
                                   loop: previous?.loop ?? true, top: top, bottom: bottom))
        }
        rows = result
    }
}

@Observable
final class PetDraft {
    var name: String
    var credit = ""
    var facesRight = true
        /// How it moves; the old fly / crawl options derive from this.
    var body: PetBody = .quadruped
    var flies: Bool {
        get { body == .flier }
        set { body = newValue ? .flier : (body == .flier ? .quadruped : body) }
    }
        /// Roams everywhere on screen like a spider (drawn from above, facing right).
    var crawls: Bool {
        get { body == .crawler }
        set { body = newValue ? .crawler : (body == .crawler ? .quadruped : body) }
    }
        /// The pack's personality; it cannot be changed in this window but is kept on save.
    var personality: PetPersonality?
    var climbs: Bool?
    var scale: Double = 2.5
    var walkSpeed: Double = 45
    var sheets: [SheetDraft]
    var previewAction: PetAction = .walk
        /// Folder of the pack being edited; nil for a new pack.
    let existingFolder: URL?
        /// Note shown at the top of the window (e.g. if the AI image did not quite match the template).
    var notice: String?

        /// - Parameter folder: folder to write to; if nil, a new folder is created in the library on save.
    init(name: String, sheets: [SheetDraft], folder: URL? = nil) {
        self.name = name
        self.sheets = sheets
        existingFolder = folder
    }

        /// For editing or importing a ready-made pack (a folder with pet.json).
    init(manifestFolder folder: URL, editing: Bool) throws {
        let manifest = try PetLibrary.manifest(in: folder)
        if manifest.animations.values.contains(where: { $0.vertical == true || ($0.start ?? 0) != 0 }) {
            throw PetImporter.ImportError(message: String(localized: "This pack’s pet.json has custom settings written by hand, so it can’t be edited here. You can still edit pet.json yourself in the pack’s folder."))
        }
        var sheets: [SheetDraft] = []
        var used: Set<String> = []
        for (key, spec) in manifest.animations.sorted(by: { $0.key < $1.key }) {
            guard let action = PetAction(rawValue: key) else { continue }
            let sheet: SheetDraft
            if let existing = sheets.first(where: { $0.source.lastPathComponent == spec.sheet }) {
                sheet = existing
            } else {
                let url = folder.appendingPathComponent(spec.sheet)
                guard let image = PetLibrary.image(at: url),
                      let created = SheetDraft(source: url, fileName: editing ? spec.sheet : Self.unique(spec.sheet, &used), image: image,
                                               guess: nil, fps: spec.fps ?? 8, detect: false,
                                               frameWidth: spec.frameWidth ?? manifest.frameWidth,
                                               frameHeight: spec.frameHeight ?? manifest.frameHeight)
                else { continue }
                sheets.append(created)
                sheet = created
            }
            guard let index = sheet.rows.firstIndex(where: { $0.row == (spec.row ?? 0) }) else { continue }
            sheet.rows[index].action = action
            sheet.rows[index].frames = min(max(spec.frames, 1), sheet.rows[index].cells.count)
            sheet.rows[index].fps = spec.fps ?? 8
            sheet.rows[index].loop = spec.loop ?? true
        }
        guard !sheets.isEmpty else { throw PetImporter.ImportError(message: String(localized: "Couldn’t read the drawings in this pack.")) }
        name = manifest.name
        credit = manifest.credit ?? ""
        facesRight = manifest.facesRight ?? true
        body = manifest.body.flatMap { PetBody(rawValue: $0.lowercased()) }
            ?? (manifest.crawls == true ? .crawler : manifest.flies == true ? .flier : .quadruped)
        personality = manifest.personality
        climbs = manifest.climbs
        scale = manifest.scale ?? 2.5
        walkSpeed = manifest.walkSpeed ?? 45
        self.sheets = sheets
        existingFolder = editing ? folder : nil
        previewAction = assigned(.walk) ? .walk : (assignedActions.first ?? .idle)
    }

    private static func unique(_ name: String, _ used: inout Set<String>) -> String {
        var result = name, index = 2
        while used.contains(result) { result = "\(index)-\(name)"; index += 1 }
        used.insert(result)
        return result
    }

        /// Guesses from file names; if there are none, the layout common in a multi-row sheet (idle, walk).
    func applyInitialGuesses() {
        for sheet in sheets {
            guard let guess = sheet.guess, !assigned(guess), !sheet.rows.isEmpty else { continue }
            sheet.rows[0].action = guess
            sheet.rows[0].loop = guess.defaultLoops
        }
        if assignedActions.isEmpty, let sheet = sheets.first {
            for (index, action) in [PetAction.idle, .walk].enumerated() where index < sheet.rows.count {
                sheet.rows[index].action = action
            }
        }
        if assigned(.fly) && !assigned(.walk), body == .quadruped { body = .flier }
        fitScale()
        previewAction = assigned(.walk) ? .walk : (assignedActions.first ?? .idle)
    }

        /// Should be about 42 points tall on screen (like the built-in cat).
    func fitScale() {
        if let row = mainRow {
            let content = max(Double(row.sheet.frameHeight - row.row.top - row.row.bottom), 4)
            scale = min(max((42 / content * 2).rounded() / 2, 1), 5)
        }
    }

    var assignedActions: [PetAction] {
        PetAction.allCases.filter(assigned)
    }

    func assigned(_ action: PetAction) -> Bool {
        sheets.contains { $0.rows.contains { $0.action == action } }
    }

        /// A motion is assigned to only one row; the previous owner becomes empty.
    func assign(_ action: PetAction?, sheet: SheetDraft, row: Int) {
        if let action {
            for other in sheets {
                for index in other.rows.indices where other.rows[index].action == action {
                    other.rows[index].action = nil
                }
            }
        }
        guard let index = sheet.rows.firstIndex(where: { $0.row == row }) else { return }
        sheet.rows[index].action = action
        if let action { sheet.rows[index].loop = action.defaultLoops; previewAction = action }
    }

    func row(for action: PetAction) -> (sheet: SheetDraft, row: RowDraft)? {
        for sheet in sheets {
            if let row = sheet.rows.first(where: { $0.action == action }) { return (sheet, row) }
        }
        return nil
    }

        /// Drawing that replaces the motion (if missing, falls back to the nearest motion).
    func resolved(_ action: PetAction) -> (sheet: SheetDraft, row: RowDraft)? {
        var current: PetAction? = action
        while let candidate = current {
            if let found = row(for: candidate) { return found }
            current = candidate.fallback
        }
        return assignedActions.first.flatMap(row(for:))
    }

    private var mainRow: (sheet: SheetDraft, row: RowDraft)? {
        row(for: .idle) ?? row(for: .walk) ?? row(for: .sit) ?? resolved(.idle)
    }

    var problem: String? {
        if name.trimmingCharacters(in: .whitespaces).isEmpty { return String(localized: "Give your pet a name.") }
        if assignedActions.isEmpty { return String(localized: "Choose an animation for at least one row.") }
        return nil
    }

    var missingHint: String? {
        let important: [PetAction] = flies ? [.idle, .fly, .sit, .sleep] : [.idle, .walk, .sit, .sleep, .jump]
        let missing = important.filter { !assigned($0) }
        guard !missing.isEmpty else { return nil }
        let text = missing.map { "\($0.title) → \(resolved($0).flatMap { $0.row.action }?.title ?? "-")" }.joined(separator: ", ")
        return String(localized: "Animations you don’t choose use the closest one instead: \(text)")
    }

        /// Writes pet.json and the artwork to the pack folder; returns the pet's ID.
    func save() throws -> String {
        if let problem { throw PetImporter.ImportError(message: problem) }
        let fileManager = FileManager.default
        PetLibrary.ensureDirectory()
        let folder: URL
        if let existingFolder {
            folder = existingFolder
        } else {
            let base = PetImporter.slug(name, fallback: "hayvan")
            var candidate = PetLibrary.directory.appendingPathComponent(base, isDirectory: true), index = 2
            while fileManager.fileExists(atPath: candidate.path) {
                candidate = PetLibrary.directory.appendingPathComponent("\(base)-\(index)", isDirectory: true)
                index += 1
            }
            folder = candidate
        }
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)

        let used = sheets.filter { $0.rows.contains { $0.action != nil } }
        for sheet in used {
            let target = folder.appendingPathComponent(sheet.fileName)
            guard target.standardizedFileURL != sheet.source.standardizedFileURL else { continue }
            if fileManager.fileExists(atPath: target.path) { try fileManager.removeItem(at: target) }
            try fileManager.copyItem(at: sheet.source, to: target)
        }

        guard let first = used.first else { throw PetImporter.ImportError(message: String(localized: "Choose an animation for at least one row.")) }
        var animations: [String: PetLibrary.Manifest.Animation] = [:]
        for sheet in used {
            for row in sheet.rows {
                guard let action = row.action else { continue }
                var animation = PetLibrary.Manifest.Animation(sheet: sheet.fileName, frames: row.frames)
                if sheet.frameWidth != first.frameWidth { animation.frameWidth = sheet.frameWidth }
                if sheet.frameHeight != first.frameHeight { animation.frameHeight = sheet.frameHeight }
                animation.row = row.row
                animation.fps = row.fps
                if !row.loop { animation.loop = false }
                animations[action.rawValue] = animation
            }
        }
                // So its feet touch the ground: the empty space under the drawing.
        let ground = [PetAction.idle, .walk, .sit].compactMap { row(for: $0)?.row.bottom }.min() ?? 0
        let manifest = PetLibrary.Manifest(
            name: name.trimmingCharacters(in: .whitespaces), frameWidth: first.frameWidth, frameHeight: first.frameHeight,
            scale: scale, facesRight: facesRight, walkSpeed: walkSpeed, runSpeed: (walkSpeed * 2.8).rounded(), flies: flies,
            footInset: ground > 0 ? Double(ground) : nil,
            credit: credit.trimmingCharacters(in: .whitespaces).isEmpty ? nil : credit, animations: animations,
            crawls: crawls ? true : nil, body: body.rawValue, personality: personality, climbs: climbs)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(manifest).write(to: folder.appendingPathComponent("pet.json"), options: .atomic)
        return "pack." + folder.lastPathComponent
    }
}

extension PetAction {
    var title: String {
        switch self {
        case .idle: String(localized: "Idle")
        case .walk: String(localized: "Walk")
        case .run: String(localized: "Run")
        case .sit: String(localized: "Sit")
        case .lie: String(localized: "Lie Down")
        case .sleep: String(localized: "Sleep")
        case .groom: String(localized: "Groom")
        case .stretch: String(localized: "Stretch")
        case .jump: String(localized: "Jump")
        case .fall: String(localized: "Fall")
        case .land: String(localized: "Land")
        case .dragged: String(localized: "Carried")
        case .love: String(localized: "Petted")
        case .scared: String(localized: "Startled")
        case .dance: String(localized: "Dance")
        case .fly: String(localized: "Fly")
        case .peck: String(localized: "Eat / Peck")
        case .climb: String(localized: "Climb")
        case .hang: String(localized: "Hang")
        case .trick: String(localized: "Signature Move")
        }
    }

        /// When it plays; to help when choosing.
    var hint: String {
        switch self {
        case .idle: String(localized: "While standing around")
        case .walk: String(localized: "While wandering around")
        case .run: String(localized: "While chasing the pointer")
        case .sit: String(localized: "While sitting and resting")
        case .lie: String(localized: "Before falling asleep")
        case .sleep: String(localized: "When you step away")
        case .groom: String(localized: "Cleans itself now and then")
        case .stretch: String(localized: "On waking up (once)")
        case .jump: String(localized: "When clicked, or jumping onto a window")
        case .fall: String(localized: "While falling")
        case .land: String(localized: "On touching the ground (once)")
        case .dragged: String(localized: "While you drag it with the pointer")
        case .love: String(localized: "When the pointer is over it")
        case .scared: String(localized: "When a notification arrives")
        case .dance: String(localized: "While music is playing")
        case .fly: String(localized: "While flying (birds)")
        case .peck: String(localized: "Eats off the ground now and then")
        case .climb: String(localized: "While climbing a wall (turned sideways)")
        case .hang: String(localized: "While hanging off a corner")
        case .trick: String(localized: "Now and then, and sometimes when clicked")
        }
    }

    var defaultLoops: Bool { self != .stretch && self != .land }

        /// Motions played by moving across the screen (walked in the preview).
    var moves: Bool { self == .walk || self == .run || self == .fly }
}

extension PetBody {
        /// Option name in the "Add pet" window.
    var title: String {
        switch self {
        case .quadruped: String(localized: "Four Legs")
        case .biped: String(localized: "Two Legs")
        case .hopper: String(localized: "Hops")
        case .flier: String(localized: "Flies")
        case .floater: String(localized: "Floats")
        case .crawler: String(localized: "Crawls")
        }
    }

    var caption: String {
        switch self {
        case .quadruped: String(localized: "Walks, jumps, and climbs the sides of windows, like a cat.")
        case .biped: String(localized: "Walks upright and jumps. It climbs only if it has a climbing animation, drawn standing up.")
        case .hopper: String(localized: "Moves in little hops, like a bunny. It doesn’t climb.")
        case .flier: String(localized: "Hops on the ground and flies up to windows, like a bird.")
        case .floater: String(localized: "Hovers in the air and drifts anywhere on the screen, like a ghost or a fish.")
        case .crawler: String(localized: "Crawls anywhere on the screen. Draw it as seen from above, facing right; it’s turned to face where it’s going.")
        }
    }
}
