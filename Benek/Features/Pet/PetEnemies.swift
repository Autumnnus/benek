import AppKit
import QuartzCore

/// Enemies of the raid event. Drawings are `Enemies/enemy-<name>.png`: five frames side by side (four movement + one hit),
/// facing right, drawn one-to-one on screen. Frames are prepared with `scripts/pet-art/codex_enemies.py`.
nonisolated enum PetEnemyKind: String, CaseIterable, Identifiable {
    case slime, skeleton, bat, shade, bug, boss

    var id: String { rawValue }

    /// Whether it moves through the air (bat, shadow); the others stay on the ground.
    var flies: Bool { self == .bat || self == .shade }
    /// Whether it advances by hopping (slimes).
    var hops: Bool { self == .slime || self == .boss }
    /// How many hits until it goes.
    var hitPoints: Int { self == .boss ? 3 : 1 }
    /// Points/sec.
    var speed: CGFloat {
        switch self {
        case .slime: 58
        case .skeleton: 44
        case .bat: 92
        case .shade: 52
        case .bug: 80
        case .boss: 36
        }
    }
    /// Gap between the bottom of the cell and the feet (points).
    var footInset: CGFloat { 1 }
    /// Standing height (points). Our own drawings are this height; emoji and the user's image are scaled to it too.
    var height: CGFloat {
        switch self {
        case .slime: 33
        case .skeleton: 51
        case .bat: 30
        case .shade: 48
        case .bug: 27
        case .boss: 60
        }
    }
}

/// An enemy's look: our drawing, an emoji, or an image the user picked.
/// Stored in settings under `petRaidEnemyLooks` as "emoji:👾" / "image:<file>".
nonisolated enum PetEnemyLook: Equatable {
    case drawing
    case emoji(String)
    /// Name of the file in `PetEnemyLibrary.directory`.
    case image(String)

    init(stored: String?) {
        if let stored, stored.hasPrefix("emoji:"), stored.count > 6 {
            self = .emoji(String(stored.dropFirst(6)))
        } else if let stored, stored.hasPrefix("image:"), stored.count > 6 {
            self = .image(String(stored.dropFirst(6)))
        } else {
            self = .drawing
        }
    }

    var stored: String? {
        switch self {
        case .drawing: nil
        case .emoji(let emoji): "emoji:" + emoji
        case .image(let file): "image:" + file
        }
    }
}

/// An enemy's frames.
struct PetEnemyArt {
    let move: [CGImage]
    let hit: CGImage
    /// Size of one frame on screen (points).
    let size: CGSize
    /// Small image shown in settings and in the notch.
    let thumbnail: CGImage
    /// Not pixel art (emoji, photo): drawn smoothed.
    var smooth = false
}

enum PetEnemyLibrary {
    private static var cache: [PetEnemyKind: (look: String?, art: PetEnemyArt)] = [:]
    private static var drawings: [PetEnemyKind: PetEnemyArt] = [:]

    /// The user's enemy images: `~/Library/Application Support/Benek/Enemies/`.
    static var directory: URL {
        if let directoryOverride { return directoryOverride }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("\(AppIdentity.name)/Enemies", isDirectory: true)
    }

    /// For experiments: work in a different folder without touching the user's folder.
    static var directoryOverride: URL?

    static func look(_ kind: PetEnemyKind) -> PetEnemyLook {
        PetEnemyLook(stored: AppSettings.shared.petRaidEnemyLooks[kind.rawValue])
    }

    /// The enemy's current look. If the emoji or image can't be read, falls back to our own drawing.
    static func art(_ kind: PetEnemyKind) -> PetEnemyArt? {
        let stored = AppSettings.shared.petRaidEnemyLooks[kind.rawValue]
        if let cached = cache[kind], cached.look == stored { return cached.art }
        var art: PetEnemyArt?
        switch PetEnemyLook(stored: stored) {
        case .drawing: break
        case .emoji(let emoji): art = emojiImage(emoji).flatMap { custom($0, kind, mirrored: true) }
        case .image(let file): art = PetLibrary.image(at: directory.appendingPathComponent(file)).flatMap { custom($0, kind, mirrored: false) }
        }
        guard let art = art ?? drawing(kind) else { return nil }
        cache[kind] = (stored, art)
        return art
    }

    /// The frames we drew.
    static func drawing(_ kind: PetEnemyKind) -> PetEnemyArt? {
        if let cached = drawings[kind] { return cached }
        guard let url = Bundle.main.url(forResource: "enemy-" + kind.rawValue, withExtension: "png"),
              let sheet = PetLibrary.image(at: url) else { return nil }
        let count = 5
        let width = sheet.width / count
        let frames = (0..<count).compactMap { sheet.cropping(to: CGRect(x: $0 * width, y: 0, width: width, height: sheet.height)) }
        guard frames.count == count else { return nil }
        let art = PetEnemyArt(move: Array(frames.prefix(4)), hit: frames[4], size: CGSize(width: width, height: sheet.height), thumbnail: frames[1])
        drawings[kind] = art
        return art
    }

    static func thumbnail(_ kind: PetEnemyKind) -> CGImage? { art(kind)?.thumbnail }

    // MARK: - Changing the look

    /// The first emoji in the text (if it can be drawn).
    static func firstEmoji(in text: String) -> String? {
        guard let character = text.first(where: \.isEmojiGlyph), emojiImage(String(character)) != nil else { return nil }
        return String(character)
    }

    /// Makes the text's first emoji the enemy's look. Leaves it alone if it isn't an emoji.
    @discardableResult
    static func setEmoji(_ kind: PetEnemyKind, _ text: String) -> Bool {
        guard let character = text.first(where: \.isEmojiGlyph), emojiImage(String(character)) != nil else { return false }
        removeFiles(of: kind)
        AppSettings.shared.petRaidEnemyLooks[kind.rawValue] = PetEnemyLook.emoji(String(character)).stored
        return true
    }

    /// Makes an image file (PNG, JPEG, GIF…) the enemy's look: shrinks it, trims its empty edges and
    /// copies it to our own folder. An image without transparency (photo) is cut round.
    @discardableResult
    static func setImage(_ kind: PetEnemyKind, from url: URL) -> Bool {
        guard let image = prepared(from: url),
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return false }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        removeFiles(of: kind)
        // The name changes every time: so even if a second image is picked in the same second, the old drawing doesn't linger in memory.
        let name = "\(kind.rawValue)-\(UUID().uuidString.prefix(8)).png"
        guard (try? png.write(to: directory.appendingPathComponent(name))) != nil else { return false }
        AppSettings.shared.petRaidEnemyLooks[kind.rawValue] = PetEnemyLook.image(name).stored
        return true
    }

    /// Prepares the user's image for use: fixes its orientation, shrinks it, trims its empty edges.
    static func prepared(from url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let loaded = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 384,
              ] as CFDictionary) else { return nil }
        let width = loaded.width, height = loaded.height
        let whole = CGRect(x: 0, y: 0, width: width, height: height)
        guard let context = bitmap(width, height) else { return nil }
        context.draw(loaded, in: whole)
        if let data = context.data {
            let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
            let corners = [0, width - 1, (height - 1) * width, height * width - 1]
            if corners.allSatisfy({ pixels[$0 * 4 + 3] == 255 }) {
                // Corners are filled: an image with a background. Keep it round instead of rectangular.
                context.clear(whole)
                context.addEllipse(in: whole)
                context.clip()
                context.draw(loaded, in: whole)
            }
        }
        return context.makeImage().flatMap(trimmed)
    }

    /// Falls back to our own drawing.
    static func reset(_ kind: PetEnemyKind) {
        removeFiles(of: kind)
        AppSettings.shared.petRaidEnemyLooks[kind.rawValue] = nil
    }

    private static func removeFiles(of kind: PetEnemyKind) {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.lastPathComponent.hasPrefix(kind.rawValue + "-") { try? FileManager.default.removeItem(at: file) }
    }

    // MARK: - Generating the frames

    private static func bitmap(_ width: Int, _ height: Int) -> CGContext? {
        guard width > 0, height > 0 else { return nil }
        return CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                         space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    /// The emoji's image with empty edges trimmed.
    static func emojiImage(_ emoji: String) -> CGImage? {
        let side = 256
        guard let context = bitmap(side, side) else { return nil }
        let text = NSAttributedString(string: emoji, attributes: [.font: NSFont.systemFont(ofSize: 170)])
        let size = text.size()
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        text.draw(at: CGPoint(x: (CGFloat(side) - size.width) / 2, y: (CGFloat(side) - size.height) / 2))
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage().flatMap(trimmed)
    }

    /// Trims the image's transparent edges; nil if completely empty.
    private static func trimmed(_ image: CGImage) -> CGImage? {
        let width = image.width, height = image.height
        guard let context = bitmap(width, height) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return nil }
        let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            for x in 0..<width where pixels[(y * width + x) * 4 + 3] > 12 {
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        // The first row in memory is the top of the image; `cropping` also has a top-left origin.
        return context.makeImage()?.cropping(to: CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1))
    }

    /// Enemy frames from a single image: so no drawing is needed, the motion is made by slightly squashing and stretching the image;
    /// the hit frame flashes white. `mirrored`: emoji mostly face left, the frames must face right.
    static func custom(_ source: CGImage, _ kind: PetEnemyKind, mirrored: Bool) -> PetEnemyArt? {
        let scale: CGFloat = 3
        let aspect = min(max(CGFloat(source.width) / CGFloat(max(source.height, 1)), 0.45), 2.4)
        var height = kind.height, width = height * aspect
        if width > kind.height * 1.8 {
            width = kind.height * 1.8
            height = width / aspect
        }
        let cell = CGSize(width: ceil(width * 1.12) + 2, height: ceil(height * 1.12) + 2)
        func frame(_ stretch: CGSize, flash: Bool = false) -> CGImage? {
            guard let context = bitmap(Int(cell.width * scale), Int(cell.height * scale)) else { return nil }
            context.interpolationQuality = .high
            context.scaleBy(x: scale, y: scale)
            if mirrored {
                context.translateBy(x: cell.width, y: 0)
                context.scaleBy(x: -1, y: 1)
            }
            let size = CGSize(width: width * stretch.width, height: height * stretch.height)
            context.draw(source, in: CGRect(x: (cell.width - size.width) / 2, y: 1, width: size.width, height: size.height))
            if flash {
                context.setBlendMode(.sourceAtop)
                context.setFillColor(CGColor(gray: 1, alpha: 0.8))
                context.fill(CGRect(origin: .zero, size: cell))
            }
            return context.makeImage()
        }
        // Hoppers: crouch, gather, stretch, land. Others: breathe slightly.
        let shapes: [CGSize] = kind.hops
            ? [CGSize(width: 1.1, height: 0.86), CGSize(width: 1, height: 1), CGSize(width: 0.93, height: 1.1), CGSize(width: 1.06, height: 0.92)]
            : [CGSize(width: 1, height: 1), CGSize(width: 1.04, height: 0.95), CGSize(width: 1, height: 1), CGSize(width: 0.96, height: 1.05)]
        let move = shapes.compactMap { frame($0) }
        guard move.count == shapes.count, let hit = frame(CGSize(width: 1.08, height: 0.9), flash: true),
              let thumbnail = frame(CGSize(width: 1, height: 1)) else { return nil }
        return PetEnemyArt(move: move, hit: hit, size: cell, thumbnail: thumbnail, smooth: true)
    }
}

private extension Character {
    /// Whether a character is drawn as an emoji (those with a plain-text form, like digits and #, don't count).
    var isEmojiGlyph: Bool {
        unicodeScalars.contains { $0.properties.isEmojiPresentation || ($0.properties.isEmoji && $0.value > 0x238C) }
    }
}

/// The stage the events play on: a single transparent window covering the pet's screen, with layers inside.
/// It never captures the mouse (events are only watched) and exists only while an event is running.
/// Measurement: 8 characters in separate windows use 10.8% of one core, with this method 1.5%.
final class EventStage {
    let panel: PetPanel
    private let root = CALayer()
    private let origin: CGPoint

    init(screen: NSScreen) {
        panel = PetPanel.make()
        origin = screen.frame.origin
        panel.setFrame(screen.frame, display: false)
        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.wantsLayer = true
        root.frame = view.bounds
        view.layer?.addSublayer(root)
        panel.contentView = view
        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
    }

    /// Screen point → stage point.
    func local(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x - origin.x, y: point.y - origin.y) }

    /// `smooth`: frames that aren't pixel art (emoji, photo) are shrunk with smoothing.
    func addSprite(size: CGSize, smooth: Bool = false) -> CALayer {
        let layer = CALayer()
        layer.bounds = CGRect(origin: .zero, size: size)
        layer.anchorPoint = CGPoint(x: 0.5, y: 0)
        layer.magnificationFilter = smooth ? .linear : .nearest
        layer.minificationFilter = smooth ? .trilinear : .nearest
        layer.actions = ["position": NSNull(), "contents": NSNull(), "transform": NSNull(), "opacity": NSNull(), "bounds": NSNull()]
        root.addSublayer(layer)
        return layer
    }

    /// A small sparkle at the moment of impact.
    func spark(at point: CGPoint, color: NSColor = .white, count: Int = 5) {
        let center = local(point)
        for index in 0..<count {
            let dot = CALayer()
            let size = CGFloat.random(in: 3...6)
            dot.backgroundColor = color.cgColor
            dot.bounds = CGRect(x: 0, y: 0, width: size, height: size)
            dot.cornerRadius = size / 2
            dot.position = center
            dot.opacity = 0
            root.addSublayer(dot)
            let angle = CGFloat(index) / CGFloat(count) * 2 * .pi + .random(in: -0.4...0.4)
            let reach = CGFloat.random(in: 14...30)
            let move = CABasicAnimation(keyPath: "position")
            move.fromValue = NSValue(point: center)
            move.toValue = NSValue(point: CGPoint(x: center.x + cos(angle) * reach, y: center.y + sin(angle) * reach))
            move.timingFunction = CAMediaTimingFunction(name: .easeOut)
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.toValue = 0
            let group = CAAnimationGroup()
            group.animations = [move, fade]
            group.duration = 0.32
            dot.add(group, forKey: "spark")
            DispatchQueue.main.asyncAfter(deadline: .now() + group.duration) { dot.removeFromSuperlayer() }
        }
    }

    /// A vanishing enemy: grows and fades out.
    func poof(_ layer: CALayer) {
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = 1
        grow.toValue = 1.5
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        let group = CAAnimationGroup()
        group.animations = [grow, fade]
        group.duration = 0.28
        layer.opacity = 0
        layer.add(group, forKey: "poof")
        DispatchQueue.main.asyncAfter(deadline: .now() + group.duration) { layer.removeFromSuperlayer() }
    }

    /// The layers' current image (for experiments; doesn't look at the screen). `rect` is in screen coordinates.
    func snapshot(of rect: CGRect, scale: CGFloat = 1) -> CGImage? {
        let area = CGRect(origin: local(rect.origin), size: rect.size)
        guard let context = CGContext(data: nil, width: Int(area.width * scale), height: Int(area.height * scale), bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(gray: 0.86, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -area.minX, y: -area.minY)
        context.interpolationQuality = .none
        (root.presentation() ?? root).render(in: context)
        return context.makeImage()
    }

    /// The stage fades out as it closes (so a chest, toy… left inside doesn't vanish abruptly).
    func close() {
        let panel = panel
        NSAnimationContext.runAnimationGroup { $0.duration = 0.25; panel.animator().alphaValue = 0 } completionHandler: {
            MainActor.assumeIsolated { panel.orderOut(nil) }
        }
    }
}
