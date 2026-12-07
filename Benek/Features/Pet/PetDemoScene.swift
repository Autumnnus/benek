import SwiftUI

/// Demo scenes for the pet: loops what the pet does on a small desktop.
/// Used in settings and onboarding. There is no video file; it is drawn with the pet's real artwork,
/// so the selected pet and any added packs show up in the same scene.
struct PetDemoScene: View {
    enum Kind: String, CaseIterable, Identifiable {
        case roam, climb, crawl, linesOff, linesOn
        var id: String { rawValue }

        var title: String {
            switch self {
            case .roam: String(localized: "Roams")
            case .climb: String(localized: "Climbs")
            case .crawl: String(localized: "Crawls Anywhere")
            case .linesOff: String(localized: "Without Screen Vision")
            case .linesOn: String(localized: "With Screen Vision")
            }
        }

        var symbol: String {
            switch self {
            case .roam: "figure.walk"
            case .climb: "arrow.up.and.down.square"
            case .crawl: "scribble.variable"
            case .linesOff: "eye.slash"
            case .linesOn: "eye"
            }
        }

        var caption: String {
            switch self {
            case .roam: String(localized: "Walks along the Dock and on top of open windows, hopping from one window to the next. Hover over it to pet it. It naps when you step away.")
            case .climb: String(localized: "Climbs the sides of windows and the screen, walks upside down under the menu bar, and hangs from corners. Click it and it falls.")
            case .crawl: String(localized: "Pets like the spider don’t jump or look for solid ground. They crawl anywhere on the screen in any direction, always facing the way they’re going.")
            case .linesOff: String(localized: "Knows only the edges of windows. It can’t see the boxes inside a page, so it falls right through them.")
            case .linesOn: String(localized: "Looks around before it jumps, then lands on the edges of text fields, cards, and music bars. While it looks, the recording indicator appears in the menu bar.")
            }
        }

                /// Which pet plays in the scene: if the selected pet cannot do it, a built-in pet that can.
        func pet(for selected: PetDefinition) -> PetDefinition {
            switch self {
            case .roam, .linesOff, .linesOn: selected.roams ? BuiltinPets.cat : selected
                        // The scene shows sideways climbing and walking on the ceiling: quadrupeds do that.
            case .climb: selected.kind == .quadruped && selected.canClimbWalls ? selected : BuiltinPets.cat
            case .crawl: selected.kind == .crawler ? selected : BuiltinPets.spider
            }
        }
    }

    let kind: Kind
    let definition: PetDefinition
        /// Fixed moment (for the preview image); if nil it plays live.
    var time: Double?
    @State private var start = Date.now
        /// Do not draw scenes that are not visible when the page scrolls (settings has three scenes, at most one or two visible at once).
    @State private var scrolledAway = false
    @WindowHidden private var hidden

    var body: some View {
        Group {
            if let time {
                SceneCanvas(kind: kind, pet: kind.pet(for: definition), time: time)
            } else {
                LiveScene(kind: kind, pet: kind.pet(for: definition), start: start, paused: hidden || scrolledAway)
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.08), lineWidth: 1))
        .onScrollVisibilityChange(threshold: 0.05) { visible in scrolledAway = !visible }
        .onChange(of: kind) { start = .now }
        .onChange(of: definition.id) { start = .now }
    }
}

private struct LiveScene: View {
    let kind: PetDemoScene.Kind
    let pet: PetDefinition
    let start: Date
    let paused: Bool

    var body: some View {
                // 20 frames/s with a timer (the pet's frames are 4–12 frames/s anyway). The `.animation` schedule wakes on every
                // screen refresh (100–120 Hz); when the window is not visible the scene freezes.
        if paused {
            SceneCanvas(kind: kind, pet: pet, time: 0)
        } else {
            TimelineView(.periodic(from: start, by: 1 / 20)) { context in
                SceneCanvas(kind: kind, pet: pet, time: context.date.timeIntervalSince(start))
            }
        }
    }
}

// MARK: - Scenario

private enum Effect { case hearts, sleep, look, music, cursor }

/// A moment in the scene: what the pet is doing, where it goes from and to.
private struct Beat {
    var duration: Double
    var action: PetAction
    var pose: DesktopPet.Pose = .upright
    var from: CGPoint
    var to: CGPoint?
    var arc: CGFloat = 0
        /// Facing right (on a wall: climbing up).
    var right = true
    var wallOnRight = true
    var effect: Effect?
}

private struct SceneWindow {
    let rect: CGRect
    var light = true
        /// Browser: a page with a search box, a card and a music bar.
    var page = false
}

private struct Layout {
    var windows: [SceneWindow] = []
    var dock: CGRect?
    var menuBar = true
}

/// Logical size of the scene; the drawing scales to the view.
private let sceneSize = CGSize(width: 480, height: 270)
/// How many units one drawing pixel is in the scene.
private let pixel: CGFloat = 2

private func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

// Lines on the browser page (seeing scenes).
private let browser = CGRect(x: 40, y: 34, width: 400, height: 200)
private let searchBox = CGRect(x: 80, y: 74, width: 170, height: 18)
private let card = CGRect(x: 80, y: 116, width: 320, height: 52)
private let musicBar: (y: CGFloat, from: CGFloat, to: CGFloat) = (200, 110, 370)

private func layout(_ kind: PetDemoScene.Kind) -> Layout {
    switch kind {
    case .roam:
        Layout(windows: [SceneWindow(rect: CGRect(x: 40, y: 70, width: 190, height: 120)),
                         SceneWindow(rect: CGRect(x: 270, y: 120, width: 180, height: 95), light: false)],
               dock: CGRect(x: 130, y: 246, width: 220, height: 20))
    case .climb:
        Layout(windows: [SceneWindow(rect: CGRect(x: 40, y: 12, width: 230, height: 232))],
               dock: CGRect(x: 20, y: 244, width: 440, height: 20))
    case .crawl:
        Layout(windows: [SceneWindow(rect: CGRect(x: 40, y: 50, width: 200, height: 130)),
                         SceneWindow(rect: CGRect(x: 260, y: 100, width: 190, height: 110), light: false)],
               dock: CGRect(x: 130, y: 246, width: 220, height: 20))
    case .linesOff, .linesOn:
        Layout(windows: [SceneWindow(rect: browser, page: true)], dock: CGRect(x: 130, y: 248, width: 220, height: 18))
    }
}

private func script(_ kind: PetDemoScene.Kind, box: CGSize) -> [Beat] {
    switch kind {
    case .roam:
        let dock: CGFloat = 246, a: CGFloat = 70, b: CGFloat = 120
        return [
            Beat(duration: 2.2, action: .walk, from: p(160, dock), to: p(300, dock)),
            Beat(duration: 1.0, action: .sit, from: p(300, dock)),
            Beat(duration: 0.7, action: .jump, from: p(300, dock), to: p(325, b), arc: 40),
            Beat(duration: 0.3, action: .land, from: p(325, b)),
            Beat(duration: 1.4, action: .walk, from: p(325, b), to: p(420, b)),
            Beat(duration: 0.6, action: .idle, from: p(420, b), right: false),
            Beat(duration: 1.8, action: .walk, from: p(420, b), to: p(290, b), right: false),
            Beat(duration: 0.7, action: .jump, from: p(290, b), to: p(200, a), arc: 40, right: false),
            Beat(duration: 0.3, action: .land, from: p(200, a), right: false),
            Beat(duration: 2.2, action: .love, from: p(200, a), effect: .cursor),
            Beat(duration: 0.9, action: .lie, from: p(200, a), right: false),
            Beat(duration: 2.2, action: .sleep, from: p(200, a), right: false, effect: .sleep),
            Beat(duration: 1.6, action: .walk, from: p(200, a), to: p(70, a), right: false),
            Beat(duration: 0.8, action: .jump, from: p(70, a), to: p(160, dock), arc: 26),
            Beat(duration: 0.3, action: .land, from: p(160, dock)),
        ]
    case .climb:
        let dock: CGFloat = 244, wall: CGFloat = 270, top: CGFloat = 12
        return [
            Beat(duration: 2.0, action: .walk, from: p(440, dock), to: p(wall + box.width / 2, dock), right: false),
            Beat(duration: 2.4, action: .climb, pose: .wall, from: p(wall, dock - box.width / 2), to: p(wall, top + box.width / 2),
                 right: true, wallOnRight: false),
            Beat(duration: 2.2, action: .walk, pose: .ceiling, from: p(wall + box.width / 2, top), to: p(440, top)),
            Beat(duration: 1.0, action: .walk, pose: .ceiling, from: p(440, top), right: true),
            Beat(duration: 0.6, action: .fall, from: p(440, top + box.height), to: p(440, dock)),
            Beat(duration: 0.3, action: .land, from: p(440, dock)),
            Beat(duration: 1.0, action: .sit, from: p(440, dock), right: false),
        ]
    case .crawl:
                // The path is continuous below (see crawlPoint); a single "moment" is enough.
        return [Beat(duration: 2 * .pi / 0.45 * 2, action: .walk, from: .zero)]
    case .linesOff:
        let top = browser.minY, dock: CGFloat = 248
        return [
            Beat(duration: 1.6, action: .walk, from: p(300, top), to: p(400, top)),
            Beat(duration: 0.8, action: .sit, from: p(400, top)),
            Beat(duration: 2.6, action: .walk, from: p(400, top), to: p(160, top), right: false),
            Beat(duration: 0.4, action: .idle, from: p(160, top), right: false),
            Beat(duration: 0.9, action: .jump, from: p(160, top), to: p(185, dock), arc: 12),
            Beat(duration: 0.3, action: .land, from: p(185, dock)),
            Beat(duration: 1.2, action: .sit, from: p(185, dock)),
            Beat(duration: 0.8, action: .jump, from: p(185, dock), to: p(300, top), arc: 30),
            Beat(duration: 0.3, action: .land, from: p(300, top)),
        ]
    case .linesOn:
        let top = browser.minY, search = searchBox.minY, cardTop = card.minY, music = musicBar.y
        return [
            Beat(duration: 1.2, action: .walk, from: p(300, top), to: p(220, top), right: false),
            Beat(duration: 1.3, action: .idle, from: p(220, top), right: false, effect: .look),
            Beat(duration: 0.6, action: .jump, from: p(220, top), to: p(200, search), arc: 16, right: false),
            Beat(duration: 0.25, action: .land, from: p(200, search), right: false),
            Beat(duration: 1.0, action: .walk, from: p(200, search), to: p(120, search), right: false),
            Beat(duration: 1.0, action: .idle, from: p(120, search), effect: .look),
            Beat(duration: 0.6, action: .jump, from: p(120, search), to: p(150, cardTop), arc: 16),
            Beat(duration: 1.8, action: .walk, from: p(150, cardTop), to: p(330, cardTop)),
            Beat(duration: 0.6, action: .jump, from: p(330, cardTop), to: p(320, music), arc: 16, right: false),
            Beat(duration: 2.2, action: .dance, from: p(320, music), effect: .music),
            Beat(duration: 0.9, action: .jump, from: p(320, music), to: p(300, top), arc: 40, right: false),
            Beat(duration: 0.3, action: .land, from: p(300, top), right: false),
        ]
    }
}

// MARK: - Drawing

private struct SceneCanvas: View {
    let kind: PetDemoScene.Kind
    let pet: PetDefinition
    let time: Double

    var body: some View {
        Canvas { context, size in
            let zoom = size.width / sceneSize.width
            context.scaleBy(x: zoom, y: zoom)
            let box = CGSize(width: pet.size.width / pet.scale * pixel, height: pet.size.height / pet.scale * pixel)
            let beats = script(kind, box: box)
            let total = beats.reduce(0) { $0 + $1.duration }
            let t = time.truncatingRemainder(dividingBy: total)
            let looks = lookTimes(beats)
            let lastLook = looks.last { $0 <= t }
            let scene = layout(kind)

            drawBackground(&context, scene)
            drawWindows(&context, scene, highlight: kind == .linesOn ? highlight(t, looks: looks) : 0)
            if let dock = scene.dock { drawDock(&context, dock) }
            if scene.menuBar {
                                // Screen recording icon: during the look and until a few seconds after.
                let recording = lastLook.map { t - $0 < 4.2 } ?? false
                drawMenuBar(&context, recording: recording)
            }

            if kind == .crawl {
                drawCrawler(&context, t: time, box: box)
                return
            }
            var elapsed = 0.0
            for (index, beat) in beats.enumerated() {
                if t < elapsed + beat.duration || index == beats.count - 1 {
                    drawPet(&context, beat: beat, local: min(t - elapsed, beat.duration), box: box)
                    break
                }
                elapsed += beat.duration
            }
        }
    }

        // MARK: Pet

    private func drawPet(_ context: inout GraphicsContext, beat: Beat, local: Double, box: CGSize) {
        let progress = CGFloat(min(max(local / beat.duration, 0), 1))
        var point = beat.from
        if let to = beat.to {
            point = CGPoint(x: beat.from.x + (to.x - beat.from.x) * progress,
                            y: beat.from.y + (to.y - beat.from.y) * progress - beat.arc * 4 * progress * (1 - progress))
        }
        let (_, animation) = pet.animation(for: beat.action)
        let frame = animation.frame(at: local)
        let (rotation, flipped) = DesktopPet.orientation(beat.pose, wallOnRight: beat.wallOnRight, climbingUp: beat.right,
                                                         facingRight: beat.right, facesRight: pet.facesRight)
        let center: CGPoint
        switch beat.pose {
        case .upright: center = CGPoint(x: point.x, y: point.y - box.height / 2)
        case .ceiling, .hang: center = CGPoint(x: point.x, y: point.y + box.height / 2)
        case .wall: center = CGPoint(x: point.x + (beat.wallOnRight ? -box.height / 2 : box.height / 2), y: point.y)
        }
        drawSprite(&context, frame, center: center, box: box, rotation: rotation, flipped: flipped, bottomAligned: true)

        let head = beat.pose == .upright ? CGPoint(x: center.x, y: center.y - box.height / 2) : center
        switch beat.effect {
        case .hearts?, .cursor?:
            particles(&context, "♥", color: .pink, at: head, local: local)
            if beat.effect == .cursor { drawCursor(&context, toward: head, local: local) }
        case .sleep?:
            particles(&context, "z", color: .white, at: head, local: local, every: 0.8)
        case .music?:
            particles(&context, "♪", color: .cyan, at: head, local: local, every: 0.6)
        case .look?:
            drawLook(&context, around: center, local: local, duration: beat.duration)
        case nil:
            break
        }
    }

    private func drawSprite(_ context: inout GraphicsContext, _ frame: CGImage, center: CGPoint, box: CGSize,
                            rotation: Double, flipped: Bool, bottomAligned: Bool) {
        var layer = context
        layer.translateBy(x: center.x, y: center.y)
        layer.rotate(by: .degrees(rotation))
        layer.scaleBy(x: flipped ? -1 : 1, y: 1)
        let width = CGFloat(frame.width) * pixel, height = CGFloat(frame.height) * pixel
        let rect = bottomAligned
            ? CGRect(x: -width / 2, y: box.height / 2 - height, width: width, height: height)
            : CGRect(x: -width / 2, y: -height / 2, width: width, height: height)
                // Shadow: so it stands out from the desktop.
        layer.addFilter(.shadow(color: .black.opacity(0.35), radius: 1.5, y: 1))
        layer.draw(Image(decorative: frame, scale: 1).interpolation(.none), in: rect)
    }

        /// The spider's path: draws a figure eight on screen, with varying speed (stop-and-go).
    private func drawCrawler(_ context: inout GraphicsContext, t: Double, box: CGSize) {
        func position(_ s: Double) -> CGPoint {
            CGPoint(x: 240 + 180 * sin(s), y: 135 + 92 * sin(2 * s + 0.5))
        }
        let s = t * 0.42 - 0.22 * sin(t * 1.5)
        let speed = 0.42 - 0.33 * cos(t * 1.5)
        let point = position(s)
        let ahead = position(s + 0.01)
        let heading = atan2(ahead.y - point.y, ahead.x - point.x) * 180 / .pi
        let action: PetAction = speed < 0.16 ? .idle : .walk
        let frame = pet.animation(for: action).1.frame(at: t)
        drawSprite(&context, frame, center: point, box: box, rotation: heading, flipped: !pet.facesRight, bottomAligned: false)
    }

        // MARK: Effects

    private func particles(_ context: inout GraphicsContext, _ text: String, color: Color, at point: CGPoint,
                           local: Double, every: Double = 0.5) {
        let lifetime = 1.4
        var index = 0.0
        while index * every <= local {
            let age = local - index * every
            if age < lifetime {
                let rise = CGFloat(age) * 22
                let drift = CGFloat(sin(index * 2.3)) * 8 + CGFloat(sin(age * 5)) * 2
                var layer = context
                layer.opacity = 1 - age / lifetime
                layer.draw(Text(text).font(.system(size: 10, weight: .heavy, design: .rounded)).foregroundStyle(color),
                           at: CGPoint(x: point.x + drift, y: point.y - 4 - rise))
            }
            index += 1
        }
    }

    private func drawCursor(_ context: inout GraphicsContext, toward point: CGPoint, local: Double) {
        let approach = CGFloat(min(local / 0.7, 1))
        let eased = 1 - (1 - approach) * (1 - approach)
        let start = CGPoint(x: point.x + 70, y: point.y - 40)
        let end = CGPoint(x: point.x + 10, y: point.y + 6)
        let position = CGPoint(x: start.x + (end.x - start.x) * eased, y: start.y + (end.y - start.y) * eased)
        var cursor = context.resolve(Image(systemName: "cursorarrow"))
        cursor.shading = .color(.white)
        var layer = context
        layer.addFilter(.shadow(color: .black.opacity(0.7), radius: 1))
        layer.draw(cursor, in: CGRect(x: position.x, y: position.y, width: 10, height: 14))
    }

        /// Look: a dashed frame around the pet and a scan line sweeping across it.
    private func drawLook(_ context: inout GraphicsContext, around center: CGPoint, local: Double, duration: Double) {
        let progress = CGFloat(min(local / max(duration * 0.75, 0.1), 1))
        let rect = CGRect(x: center.x - 95, y: center.y - 40, width: 190, height: 120)
        let fade = local > duration * 0.75 ? 1 - (local - duration * 0.75) / (duration * 0.25) : 1
        var layer = context
        layer.opacity = max(fade, 0)
        let shape = RoundedRectangle(cornerRadius: 6).path(in: rect)
        layer.fill(shape, with: .color(.accentColor.opacity(0.08)))
        layer.stroke(shape, with: .color(.accentColor.opacity(0.85)), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
        let y = rect.minY + rect.height * progress
        var line = Path()
        line.move(to: CGPoint(x: rect.minX + 2, y: y))
        line.addLine(to: CGPoint(x: rect.maxX - 2, y: y))
        layer.stroke(line, with: .color(.accentColor), lineWidth: 1.5)
        layer.draw(Text("looking…").font(.system(size: 8, weight: .bold)).foregroundStyle(Color.accentColor),
                   at: CGPoint(x: rect.minX + 4, y: rect.minY - 7), anchor: .leading)
    }

    private func lookTimes(_ beats: [Beat]) -> [Double] {
        var result: [Double] = [], elapsed = 0.0
        for beat in beats {
            if beat.effect == .look { result.append(elapsed) }
            elapsed += beat.duration
        }
        return result
    }

        /// Brightness of the seen lines: appears with the first look, stays until the end of the loop.
    private func highlight(_ t: Double, looks: [Double]) -> Double {
        guard let first = looks.first, t >= first else { return 0 }
        return min((t - first) / 0.6, 1)
    }

        // MARK: Desktop

    private func drawBackground(_ context: inout GraphicsContext, _ scene: Layout) {
        let rect = CGRect(origin: .zero, size: sceneSize)
                // Same plain desktop tone as the onboarding scene (the color used when the wallpaper cannot be read).
        context.fill(Path(rect), with: .color(Color(red: 0.5, green: 0.56, blue: 0.63)))
    }

    private func drawMenuBar(_ context: inout GraphicsContext, recording: Bool) {
        context.fill(Path(CGRect(x: 0, y: 0, width: sceneSize.width, height: 12)), with: .color(.white.opacity(0.22)))
        context.fill(Path(ellipseIn: CGRect(x: 8, y: 3, width: 6, height: 6)), with: .color(.white.opacity(0.85)))
        for (index, width) in [18.0, 14, 20, 16].enumerated() {
            context.fill(Path(roundedRect: CGRect(x: 22 + Double(index) * 26, y: 4.5, width: width, height: 3), cornerRadius: 1.5),
                         with: .color(.white.opacity(0.6)))
        }
        context.fill(Path(roundedRect: CGRect(x: 420, y: 4.5, width: 48, height: 3), cornerRadius: 1.5), with: .color(.white.opacity(0.6)))
        if recording {
                        // macOS screen recording indicator (purple).
            let rect = CGRect(x: 396, y: 2, width: 18, height: 8)
            context.fill(Path(roundedRect: rect, cornerRadius: 4), with: .color(Color(red: 0.6, green: 0.35, blue: 0.95)))
            context.fill(Path(roundedRect: CGRect(x: rect.minX + 4, y: rect.minY + 2.5, width: 6, height: 3), cornerRadius: 0.8),
                         with: .color(.white))
            context.fill(Path(ellipseIn: CGRect(x: rect.minX + 11, y: rect.minY + 2.5, width: 3, height: 3)), with: .color(.white))
            let ring = Path(roundedRect: rect.insetBy(dx: -3, dy: -2), cornerRadius: 6)
            context.stroke(ring, with: .color(Color(red: 0.75, green: 0.55, blue: 1).opacity(0.8)), lineWidth: 1)
        }
    }

    private func drawDock(_ context: inout GraphicsContext, _ rect: CGRect) {
        let shape = Path(roundedRect: rect, cornerRadius: 6)
        context.fill(shape, with: .color(.white.opacity(0.24)))
        context.stroke(shape, with: .color(.white.opacity(0.3)), lineWidth: 0.6)
        let colors: [Color] = [.blue, .green, .orange, .pink, .purple, .teal, .yellow, .red, .indigo, .mint]
        let count = Int((rect.width - 8) / 18)
        for index in 0..<count {
            let icon = CGRect(x: rect.minX + 6 + CGFloat(index) * 18, y: rect.minY + 3, width: 14, height: 14)
            context.fill(Path(roundedRect: icon, cornerRadius: 3.5), with: .color(colors[index % colors.count].opacity(0.9)))
        }
    }

    private func drawWindows(_ context: inout GraphicsContext, _ scene: Layout, highlight: Double) {
        for window in scene.windows {
            let rect = window.rect
            let shape = Path(roundedRect: rect, cornerRadius: 7)
            var shadow = context
            shadow.addFilter(.shadow(color: .black.opacity(0.35), radius: 6, y: 3))
            shadow.fill(shape, with: .color(window.light ? Color(white: 0.96) : Color(white: 0.17)))
            let bar = Path(roundedRect: CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: 14), cornerRadius: 7)
            context.fill(bar, with: .color(window.light ? Color(white: 0.88) : Color(white: 0.25)))
            for (index, color) in [Color.red, .yellow, .green].enumerated() {
                context.fill(Path(ellipseIn: CGRect(x: rect.minX + 6 + CGFloat(index) * 8, y: rect.minY + 4.5, width: 5, height: 5)),
                             with: .color(color.opacity(0.85)))
            }
            if window.page {
                drawPage(&context, in: rect, highlight: highlight)
            } else {
                let ink = window.light ? Color.black.opacity(0.12) : Color.white.opacity(0.12)
                for row in 0..<Int((rect.height - 30) / 14) {
                    let width = (rect.width - 30) * (row % 3 == 2 ? 0.55 : 0.85)
                    context.fill(Path(roundedRect: CGRect(x: rect.minX + 14, y: rect.minY + 24 + CGFloat(row) * 14, width: width, height: 5),
                                      cornerRadius: 2.5), with: .color(ink))
                }
            }
        }
    }

        /// Browser page: address bar, search box, card, music bar.
    private func drawPage(_ context: inout GraphicsContext, in rect: CGRect, highlight: Double) {
        context.fill(Path(roundedRect: CGRect(x: rect.minX + 40, y: rect.minY + 3, width: rect.width - 80, height: 8), cornerRadius: 4),
                     with: .color(.white))
        let lineColor = Color(white: 0.72)
        let glow = Color.accentColor
        func edge(_ path: Path, _ width: CGFloat = 1) {
            context.stroke(path, with: .color(lineColor), lineWidth: width)
            if highlight > 0 {
                var layer = context
                layer.opacity = highlight
                layer.addFilter(.shadow(color: glow, radius: 3))
                layer.stroke(path, with: .color(glow), lineWidth: width + 0.6)
            }
        }
        edge(RoundedRectangle(cornerRadius: 4).path(in: searchBox))
        context.fill(Path(roundedRect: CGRect(x: searchBox.minX + 6, y: searchBox.midY - 2, width: 70, height: 4), cornerRadius: 2),
                     with: .color(.black.opacity(0.12)))
        edge(RoundedRectangle(cornerRadius: 5).path(in: card))
        for row in 0..<3 {
            context.fill(Path(roundedRect: CGRect(x: card.minX + 10, y: card.minY + 10 + CGFloat(row) * 12,
                                                  width: card.width * (row == 2 ? 0.4 : 0.75), height: 5), cornerRadius: 2.5),
                         with: .color(.black.opacity(0.1)))
        }
                // Music bar and play button.
        context.fill(Path(ellipseIn: CGRect(x: musicBar.from - 22, y: musicBar.y - 7, width: 14, height: 14)), with: .color(.black.opacity(0.7)))
        var bar = Path()
        bar.move(to: CGPoint(x: musicBar.from, y: musicBar.y))
        bar.addLine(to: CGPoint(x: musicBar.to, y: musicBar.y))
        edge(bar, 3)
        context.fill(Path(ellipseIn: CGRect(x: musicBar.from + 90, y: musicBar.y - 4, width: 8, height: 8)), with: .color(.black.opacity(0.6)))
    }
}

// MARK: - Seeing: pros and cons

/// What the "see the lines on screen" feature gains and why it may be kept off.
struct PetVisionFacts: View {
        /// Dark, hand-drawn look in onboarding.
    var onboarding = false

    static let pros = [
        String(localized: "Borders, text fields, cards, and music bars on web pages become places to stand."),
        String(localized: "Works in any app: browsers, VS Code, Slack…"),
    ]
    static let cons = [
        String(localized: "Requires Screen Recording permission."),
        String(localized: "Each time it looks, the purple screen recording indicator appears in the macOS menu bar for a few seconds. That can be confusing while you’re sharing your screen in a meeting or recording."),
        String(localized: "It looks only at a small area around your pet, and only right before it jumps. The image is never saved or sent anywhere, and it’s deleted right away. If you’d still rather your screen not be seen, leave this off."),
    ]

        /// Short version that fits onboarding.
    static let shortCons = [
        String(localized: "Requires Screen Recording permission."),
        String(localized: "Each time it looks, a purple recording indicator briefly appears in the menu bar. This can be confusing while sharing your screen."),
        String(localized: "It looks only at a small area around your pet. The image isn’t kept or sent anywhere. Still, if you’d rather not, leave this off."),
    ]

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            column(String(localized: "What you get"), symbol: "checkmark.circle.fill", tint: .green, items: Self.pros)
            column(String(localized: "Why you might keep it off"), symbol: "exclamationmark.circle.fill", tint: .orange,
                   items: onboarding ? Self.shortCons : Self.cons)
        }
    }

    private func column(_ title: String, symbol: String, tint: Color, items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: onboarding ? 11.5 : 12, weight: .semibold))
                .foregroundStyle(.primary)
            ForEach(items, id: \.self) { item in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: symbol).font(.system(size: 10)).foregroundStyle(tint)
                    Text(item)
                        .font(.system(size: onboarding ? 11 : 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Without seeing / with seeing: the same scene side by side.
struct PetVisionComparison: View {
    let definition: PetDefinition
    var onboarding = false
    var time: Double?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            panel(.linesOff, label: String(localized: "pet.demo.badge.off", defaultValue: "Off", comment: "Pet Screen Vision side-by-side demo (Settings › Pet). Tiny badge on the left demo meaning Screen Vision is off; the app shows it in uppercase. ~8 characters."), tint: .secondary)
            panel(.linesOn, label: String(localized: "pet.demo.badge.on", defaultValue: "On", comment: "Pet Screen Vision side-by-side demo (Settings › Pet). Tiny badge on the right demo meaning Screen Vision is on; the app shows it in uppercase. ~8 characters."), tint: .accentColor)
        }
    }

    private func panel(_ kind: PetDemoScene.Kind, label: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            PetDemoScene(kind: kind, definition: definition, time: time)
                .frame(height: onboarding ? 140 : nil)
            HStack(spacing: 5) {
                Text(label.uppercased())
                    .font(.system(size: 9, weight: .heavy))
                    .foregroundStyle(kind == .linesOn ? Color.white : Color.primary)
                    .padding(.horizontal, 6)
                    .frame(height: 15)
                    .background(Capsule().fill(kind == .linesOn ? (onboarding ? Onb.accent : Color.accentColor) : Color.secondary.opacity(0.25)))
                Text(kind == .linesOn ? String(localized: "Lands on borders and boxes") : String(localized: "Window edges only"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.primary)
            }
            if !onboarding {
                Text(kind.caption)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: onboarding ? .center : .leading)
    }
}
