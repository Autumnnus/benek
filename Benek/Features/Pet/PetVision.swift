import AppKit
import ScreenCaptureKit

/// The pet's eyes: captures a small piece of the screen around it and finds the visible horizontal
/// lines. The edge of a text box, borders on a web page, a music bar, table lines…
/// any flat edge visible on screen can serve as ground, whatever the app.
///
/// To stay cheap: only around the pet (at most ~900×560 points), 1x resolution, grayscale and
/// only when needed (see `DesktopPet.lookIfNeeded`). The image is not stored; our own windows are excluded.
nonisolated final class PetVision: @unchecked Sendable {
    static let shared = PetVision()

    struct Line: Sendable {
        let minX: CGFloat
        let maxX: CGFloat
        /// The top edge of the line (AppKit, bottom-left origin): where the pet's feet will rest.
        let y: CGFloat
    }

    struct Look: Sendable {
        let rect: CGRect
        let lines: [Line]
        let milliseconds: Double
    }

    /// The smallest brightness difference between two rows to count as an edge (0–255). Faint borders
    /// in dark theme are around 15.
    static let contrast = 12
    /// Flat segments shorter than this many points do not count: text, icons.
    static let minLength = 80
    /// Gaps this many pixels wide along the edge are ignored (dashed line, rounded corner).
    static let maxGap = 3
    /// Minimum fraction of differing pixels along the edge.
    static let minCoverage = 0.9

    private let lock = NSLock()
    private var content: SCShareableContent?
    private var contentRead = Date.distantPast

    static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    /// The screen to look at: NSScreen is tied to the main thread, so the caller fills it in.
    struct Screen: Sendable {
        let frame: CGRect
        let displayID: CGDirectDisplayID

        @MainActor
        static func containing(_ rect: CGRect) -> Screen? {
            let center = CGPoint(x: rect.midX, y: rect.midY)
            guard let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? NSScreen.main else { return nil }
            return Screen(frame: screen.frame, displayID: screen.displayID)
        }
    }

    /// `rect`: the area to look at (AppKit, screen points). nil if the image cannot be captured.
    func look(at rect: CGRect, on screen: Screen) async -> Look? {
        let start = Date.now
        let area = rect.intersection(screen.frame).integral
        guard area.width >= 40, area.height >= 40,
              let image = await capture(area, on: screen) else { return nil }
        let lines = Self.detect(in: image, area: area)
        return Look(rect: area, lines: lines, milliseconds: Date.now.timeIntervalSince(start) * 1000)
    }

    private func capture(_ area: CGRect, on screen: Screen) async -> CGImage? {
        guard let content = await shareableContent(),
              let display = content.displays.first(where: { $0.displayID == screen.displayID }) else { return nil }
        // The pet itself and the notch should not appear in the image.
        let ours = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: ours, exceptingWindows: [])
        let config = SCStreamConfiguration()
        // Image coordinates start at the top left of the screen.
        config.sourceRect = CGRect(x: area.minX - screen.frame.minX, y: screen.frame.maxY - area.maxY,
                                   width: area.width, height: area.height)
        config.width = Int(area.width)
        config.height = Int(area.height)
        config.showsCursor = false
        config.capturesAudio = false
        return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    /// The screen and app list are expensive; kept for a few seconds.
    private func shareableContent() async -> SCShareableContent? {
        let cached = lock.withLock { Date.now.timeIntervalSince(contentRead) < 15 ? content : nil }
        if let cached { return cached }
        guard let fresh = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) else { return nil }
        lock.withLock {
            content = fresh
            contentRead = .now
        }
        return fresh
    }

    // MARK: - Finding lines

    /// Compares each row with the row two above it: a thin line, and the edge where a box's fill begins,
    /// both give a large difference. If the difference lasts long enough without interruption, that is a line.
    static func detect(in image: CGImage, area: CGRect) -> [Line] {
        let width = image.width, height = image.height
        guard width > 0, height > 4 else { return [] }
        var gray = [UInt8](repeating: 0, count: width * height)
        let drawn = gray.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .none
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return [] }
        // Image point → screen point (the image is captured at 1x but the screen scale may differ).
        let sx = area.width / CGFloat(width), sy = area.height / CGFloat(height)

        // (row, start, end): CGContext memory starts from the top row.
        var runs: [(row: Int, start: Int, end: Int)] = []
        gray.withUnsafeBufferPointer { pixels in
            for row in 2..<height {
                let current = row * width, above = (row - 2) * width
                var start = -1, last = -1, hits = 0
                // On a real line almost every pixel differs; below a text row it is full of holes.
                func close() {
                    let length = last - start + 1
                    if length >= minLength, Double(hits) / Double(length) >= minCoverage { runs.append((row, start, last)) }
                    start = -1
                    hits = 0
                }
                for column in 0..<width {
                    let difference = abs(Int(pixels[current + column]) - Int(pixels[above + column]))
                    if difference >= contrast {
                        if start < 0 { start = column }
                        last = column
                        hits += 1
                    } else if start >= 0, column - last > maxGap {
                        close()
                    }
                }
                if start >= 0 { close() }
            }
        }

        // A line leaves a trace on several rows (top, bottom, thickness): merge the overlapping ones, keep the topmost.
        var merged: [(row: Int, start: Int, end: Int, lastRow: Int)] = []
        for run in runs {
            if let index = merged.firstIndex(where: { run.row - $0.lastRow <= 3 && run.start <= $0.end && $0.start <= run.end }) {
                merged[index].start = min(merged[index].start, run.start)
                merged[index].end = max(merged[index].end, run.end)
                merged[index].lastRow = run.row
            } else {
                merged.append((run.row, run.start, run.end, run.row))
            }
        }
        // Traces in the topmost rows of the image may be cut-off edges.
        return merged.filter { $0.row > 3 }.map { item in
            Line(minX: area.minX + CGFloat(item.start) * sx,
                 maxX: area.minX + CGFloat(item.end + 1) * sx,
                 y: area.maxY - CGFloat(item.row) * sy)
        }
    }

    // MARK: - Debugging

    /// `--pet-vision-test <folder>`: looks at a few places on the screen, draws the lines found in red and saves;
    /// also writes the timings and the right end of the menu bar (whether the recording indicator is lit).
    @MainActor
    static func runTest(to directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let main = NSScreen.screens.first else { return }
        let screen = Screen(frame: main.frame, displayID: main.displayID)
        let frame = main.visibleFrame
        let spots: [CGRect] = [
            CGRect(x: frame.maxX - 1000, y: frame.minY, width: 900, height: 560),
            CGRect(x: frame.minX + 300, y: frame.minY, width: 900, height: 560),
            CGRect(x: frame.midX - 450, y: frame.midY - 280, width: 900, height: 560),
            CGRect(x: frame.minX + 300, y: frame.maxY - 600, width: 900, height: 560),
        ]
        let permission = hasPermission
        let finished = Finished()
        Task.detached {
            var report = "izin: \(permission)\n"
            for (index, spot) in spots.enumerated() {
                guard let look = await PetVision.shared.look(at: spot, on: screen),
                      let image = await PetVision.shared.capture(look.rect, on: screen) else {
                    report += "\(index): capture failed\n"
                    continue
                }
                report += "\(index): \(Int(look.milliseconds)) ms, \(look.lines.count) lines\n"
                annotate(image, look: look, to: directory.appendingPathComponent("spot-\(index).png"))
            }
            // 10 looks in a row: average time.
            let start = Date.now
            for _ in 0..<10 { _ = await PetVision.shared.look(at: spots[0], on: screen) }
            report += "average of 10 looks: \(Int(Date.now.timeIntervalSince(start) * 100)) ms\n"
            // The right end of the menu bar: the purple recording indicator appears here.
            let bar = CGRect(x: screen.frame.maxX - 700, y: screen.frame.maxY - 34, width: 700, height: 34)
            if let image = await PetVision.shared.capture(bar, on: screen) {
                save(image, to: directory.appendingPathComponent("menubar.png"))
            }
            try? report.write(to: directory.appendingPathComponent("report.txt"), atomically: true, encoding: .utf8)
            finished.set()
        }
        while !finished.value { RunLoop.main.run(until: .now.addingTimeInterval(0.05)) }
    }

    private static func annotate(_ image: CGImage, look: Look, to url: URL) {
        let width = image.width, height = image.height
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 0.9))
        let sx = CGFloat(width) / look.rect.width, sy = CGFloat(height) / look.rect.height
        for line in look.lines {
            // CGContext has a bottom-left origin: the top edge of the line.
            context.fill(CGRect(x: (line.minX - look.rect.minX) * sx, y: (line.y - look.rect.minY) * sy,
                                width: (line.maxX - line.minX) * sx, height: 2))
        }
        if let result = context.makeImage() { save(result, to: url) }
    }

    private static func save(_ image: CGImage, to url: URL) {
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
    }

    private final class Finished: @unchecked Sendable {
        private let lock = NSLock()
        private var flag = false
        var value: Bool { lock.withLock { flag } }
        func set() { lock.withLock { flag = true } }
    }
}
