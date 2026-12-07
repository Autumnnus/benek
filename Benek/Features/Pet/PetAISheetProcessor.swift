import CoreGraphics
import CoreVideo
import Foundation
import Vision

/// Turns the sprite sheet drawn by the AI into a clean sheet the app can read:
/// removes the solid-color (or fake checkerboard) background, finds rows and frames from the gaps,
/// places each frame in a same-size cell and scales it down. Since models never draw the grid perfectly
/// evenly, the frame size is derived from the drawings found, not from the sheet.
nonisolated enum PetAISheetProcessor {
    struct Output {
        let image: CGImage
        let frameWidth: Int
        let frameHeight: Int
        /// Number of frames in each row (in the order found).
        let framesPerRow: [Int]
        /// Scale-down ratio from source pixels to output pixels; the second image is scaled down by the same ratio.
        let pixelScale: Double
        /// Source unit for scale comparison: the width of one cell in the template, the height of the image
        /// in a single-row strip. Later images are scaled down by the same ratio relative to this unit.
        let sourceUnit: Double
        let log: String
    }

    struct ProcessError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// - Parameter reference: output of the first image; if given, the same scale is used so the character stays the same size.
    static func process(_ source: CGImage, sheet: PetAISheet, style: PetAIStyle, reference: Output? = nil) throws -> Output {
        try process(source, rows: sheet.rows.count, columns: sheet.columns, unit: Double(source.width) / Double(sheet.columns),
                    targetHeight: style.targetHeight, hardEdges: style == .pixel, reference: reference)
    }

    /// - Parameters:
    ///   - columns: expected number of frames; nil if unknown (only gaps are considered).
    ///   - unit: scale comparison unit (see `Output.sourceUnit`).
    ///   - targetHeight: height the character in the first row is scaled down to; never scaled up.
    static func process(_ source: CGImage, rows expectedRows: Int, columns expectedColumns: Int?, unit: Double,
                        targetHeight: Int, hardEdges: Bool, reference: Output? = nil) throws -> Output {
        var log = "kaynak \(source.width)×\(source.height)\n"
        var canvas = try RGBA(source)
        log += removeBackground(&canvas)
        removeSpecks(&canvas)

        let rows = split(profile: canvas.rowProfile(), parts: expectedRows, crossLength: canvas.width)
        guard !rows.isEmpty else {
            throw ProcessError(message: String(localized: "Couldn’t find the pet in this picture. Make sure the background is one flat color."))
        }
        var frames: [[Box]] = []
        for band in rows {
            let profile = canvas.columnProfile(rows: band)
            var columns = split(profile: profile, parts: expectedColumns ?? 0, crossLength: band.count)
            if expectedColumns == nil, let estimate = estimatedParts(columns), estimate.parts > columns.count {
                // Frame count unknown: a region much wider than the median means two frames touch each other (e.g. a flame reaching into the next frame).
                columns = split(profile: profile, parts: estimate.parts, crossLength: band.count, unitWidth: estimate.median)
            }
            let boxes = columns.compactMap { canvas.contentBox(x: $0, y: band) }
            if !boxes.isEmpty { frames.append(boxes) }
        }
        guard !frames.isEmpty else {
            throw ProcessError(message: String(localized: "Couldn’t find the pet in this picture. Make sure the background is one flat color."))
        }
        log += "rows: \(frames.count) (expected \(expectedRows)), frames: \(frames.map(\.count))\n"

        // Scale: the character in the first row (idle) is scaled down to the target height; the second image follows the first.
        let scale: Double
        if let reference {
            scale = reference.pixelScale * reference.sourceUnit / unit
        } else {
            let heights = frames[0].map { Double($0.height) }.sorted()
            let median = heights[heights.count / 2]
            scale = Double(targetHeight) / max(median, 1)
        }
        let pixelScale = min(scale, 1)

        // Cell: the widest frame and the tallest row (the rise is preserved in jumps).
        let cellSourceWidth = frames.flatMap { $0 }.map(\.width).max() ?? 1
        let cellSourceHeight = frames.map { row in (row.map(\.maxY).max() ?? 0) - (row.map(\.minY).min() ?? 0) + 1 }.max() ?? 1
        let pad = 2
        let frameWidth = Int((Double(cellSourceWidth) * pixelScale).rounded(.up)) + pad * 2
        let frameHeight = Int((Double(cellSourceHeight) * pixelScale).rounded(.up)) + pad + 1
        let columns = frames.map(\.count).max() ?? 1
        let width = frameWidth * columns, height = frameHeight * frames.count
        guard width * height <= 16_000_000, let cleaned = canvas.makeImage(),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw ProcessError(message: String(localized: "Couldn’t read this picture.")) }
        context.interpolationQuality = .high

        for (rowIndex, row) in frames.enumerated() {
            let rowBottom = row.map(\.maxY).max() ?? 0
            for (column, box) in row.enumerated() {
                guard let crop = cleaned.cropping(to: CGRect(x: box.minX, y: box.minY, width: box.width, height: box.height)) else { continue }
                let w = Double(box.width) * pixelScale, h = Double(box.height) * pixelScale
                let x = Double(column * frameWidth) + (Double(frameWidth) - w) / 2
                // Position measured from the top: the row's base is one pixel above the cell; frames keep the difference between them.
                let bottomGap = Double(rowBottom - box.maxY) * pixelScale
                let top = Double(rowIndex * frameHeight + frameHeight - 1) - bottomGap - h
                let rect = CGRect(x: x.rounded(), y: (Double(height) - top - h).rounded(), width: w, height: h)
                context.draw(crop, in: rect)
            }
        }
        guard var output = context.makeImage() else { throw ProcessError(message: String(localized: "Couldn’t read this picture.")) }
        if hardEdges, var pixels = try? RGBA(output) {
            pixels.hardenEdges()
            output = pixels.makeImage() ?? output
        }
        log += "scale \(String(format: "%.3f", pixelScale)), frame \(frameWidth)×\(frameHeight), sheet \(width)×\(height)\n"
        return Output(image: output, frameWidth: frameWidth, frameHeight: frameHeight, framesPerRow: frames.map(\.count),
                      pixelScale: pixelScale, sourceUnit: unit, log: log)
    }

    // MARK: - Background

    /// If not transparent, erases the dominant colors on the edges (solid color or checkered pattern) starting from the edge.
    /// If the edges are mixed (a scene was drawn), falls back to Vision's foreground mask.
    private static func removeBackground(_ canvas: inout RGBA) -> String {
        let total = canvas.width * canvas.height
        var transparent = 0
        for index in 0..<total where canvas.alpha(index) < 16 { transparent += 1 }
        if transparent > total / 10 { return "arka plan zaten saydam\n" }

        let colors = canvas.borderColors()
        guard !colors.isEmpty else {
            if canvas.applyForegroundMask() { return "arka plan: Vision maskesi\n" }
            return "background not found\n"
        }
        canvas.floodClear(colors)
        return "arka plan renkleri: \(colors.map { String(format: "#%02X%02X%02X", $0.r, $0.g, $0.b) })\n"
    }

    /// So that tiny specks detached from the character (compression crumbs) do not disrupt row/column finding.
    private static func removeSpecks(_ canvas: inout RGBA) {
        let limit = max(24, canvas.width * canvas.height / 25_000)
        canvas.removeComponents(smallerThan: limit)
    }

    // MARK: - Finding rows and columns

    /// Finds filled regions separated by gaps. Small detached pieces (the sleep "zzz", a heart) join the nearest neighbor;
    /// if there are fewer regions than expected and one is very wide (drawings touch each other), it is split at the emptiest spot.
    /// - Parameter unitWidth: the expected width of one piece; if not given, length / piece count.
    static func split(profile: [Int], parts: Int, crossLength: Int, unitWidth: Double? = nil) -> [Range<Int>] {
        let noise = max(1, crossLength / 400)
        var segments: [(range: Range<Int>, mass: Int)] = []
        var start: Int?
        var mass = 0
        for (index, value) in profile.enumerated() {
            if value > noise {
                if start == nil { start = index; mass = 0 }
                mass += value
            } else if let begin = start {
                segments.append((begin..<index, mass))
                start = nil
            }
        }
        if let begin = start { segments.append((begin..<profile.count, mass)) }
        guard !segments.isEmpty else { return [] }

        // Merge small pieces into their neighbor.
        while segments.count > 1 {
            let masses = segments.map(\.mass).sorted()
            let median = masses[masses.count / 2]
            guard let small = segments.indices.filter({ segments[$0].mass * 100 < median * 30 })
                .min(by: { segments[$0].mass < segments[$1].mass }) else { break }
            let left = small > 0 ? segments[small].range.lowerBound - segments[small - 1].range.upperBound : Int.max
            let right = small < segments.count - 1 ? segments[small + 1].range.lowerBound - segments[small].range.upperBound : Int.max
            let other = left <= right ? small - 1 : small + 1
            let a = min(small, other), b = max(small, other)
            segments[a] = (segments[a].range.lowerBound..<segments[b].range.upperBound, segments[a].mass + segments[b].mass)
            segments.remove(at: b)
        }

        // Drawings touching each other: split the wide region by the expected count.
        let expected = unitWidth ?? Double(profile.count) / Double(max(parts, 1))
        var result: [Range<Int>] = []
        var missing = parts - segments.count
        for segment in segments {
            let width = Double(segment.range.count)
            let pieces = missing > 0 && width > expected * 1.5 ? min(Int((width / expected).rounded()), missing + 1) : 1
            if pieces <= 1 { result.append(segment.range); continue }
            missing -= pieces - 1
            var cuts: [Int] = [segment.range.lowerBound]
            let step = width / Double(pieces)
            for piece in 1..<pieces {
                let nominal = segment.range.lowerBound + Int(step * Double(piece))
                let window = max(1, Int(step * 0.25))
                let lower = max(cuts.last! + 1, nominal - window), upper = min(segment.range.upperBound - 1, nominal + window)
                let cut = lower <= upper ? (lower...upper).min { profile[$0] < profile[$1] } ?? nominal : nominal
                cuts.append(cut)
            }
            cuts.append(segment.range.upperBound)
            for index in 0..<(cuts.count - 1) where cuts[index] < cuts[index + 1] {
                result.append(cuts[index]..<cuts[index + 1])
            }
        }
        return result
    }

    /// How many frames regions wider than 1.8 times the median width should count as; nil if there is nothing to split.
    static func estimatedParts(_ segments: [Range<Int>]) -> (parts: Int, median: Double)? {
        guard segments.count > 1 else { return nil }
        let widths = segments.map(\.count).sorted()
        let median = Double(widths[widths.count / 2])
        guard median > 0 else { return nil }
        var total = 0, wide = false
        for segment in segments {
            let ratio = Double(segment.count) / median
            if ratio >= 1.8 { total += Int(ratio.rounded()); wide = true } else { total += 1 }
        }
        return wide ? (total, median) : nil
    }

    struct Box {
        let minX: Int, minY: Int, maxX: Int, maxY: Int
        var width: Int { maxX - minX + 1 }
        var height: Int { maxY - minY + 1 }
    }
}

// MARK: - Pixel buffer

nonisolated struct RGBA {
    let width: Int
    let height: Int
    /// Premultiplied RGBA, sRGB.
    var bytes: [UInt8]

    struct Color { let r: Int, g: Int, b: Int }

    init(_ image: CGImage) throws {
        let width = image.width, height = image.height
        guard width > 0, height > 0, width * height <= 30_000_000 else {
            throw PetAISheetProcessor.ProcessError(message: String(localized: "Couldn’t read this picture."))
        }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { throw PetAISheetProcessor.ProcessError(message: String(localized: "Couldn’t read this picture.")) }
        self.width = width
        self.height = height
        self.bytes = bytes
    }

    func makeImage() -> CGImage? {
        var copy = bytes
        return copy.withUnsafeMutableBytes { raw in
            CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        }
    }

    @inline(__always) func alpha(_ index: Int) -> Int { Int(bytes[index * 4 + 3]) }
    @inline(__always) func opaque(_ index: Int) -> Bool { bytes[index * 4 + 3] > 40 }

    @inline(__always) func color(_ index: Int) -> Color {
        Color(r: Int(bytes[index * 4]), g: Int(bytes[index * 4 + 1]), b: Int(bytes[index * 4 + 2]))
    }

    @inline(__always) mutating func clear(_ index: Int) {
        bytes[index * 4] = 0; bytes[index * 4 + 1] = 0; bytes[index * 4 + 2] = 0; bytes[index * 4 + 3] = 0
    }

    @inline(__always) static func distance(_ a: Color, _ b: Color) -> Int {
        let r = a.r - b.r, g = a.g - b.g, b2 = a.b - b.b
        return r * r + g * g + b2 * b2
    }

    /// Dominant colors in the edge strip (at most three: a solid color or the two colors of a checkered pattern).
    /// Returns empty if most of the edges cannot be explained by a few colors.
    func borderColors() -> [Color] {
        var buckets: [Int: (count: Int, r: Int, g: Int, b: Int)] = [:]
        var samples = 0
        let ring = 3
        for y in 0..<height {
            for x in 0..<width where y < ring || y >= height - ring || x < ring || x >= width - ring {
                let c = color(y * width + x)
                let key = (c.r >> 4) << 8 | (c.g >> 4) << 4 | (c.b >> 4)
                var entry = buckets[key] ?? (0, 0, 0, 0)
                entry.count += 1; entry.r += c.r; entry.g += c.g; entry.b += c.b
                buckets[key] = entry
                samples += 1
            }
        }
        var colors: [(color: Color, count: Int)] = []
        for entry in buckets.values.sorted(by: { $0.count > $1.count }) {
            let mean = Color(r: entry.r / entry.count, g: entry.g / entry.count, b: entry.b / entry.count)
            if let near = colors.firstIndex(where: { Self.distance($0.color, mean) < 900 }) {
                colors[near].count += entry.count
            } else if entry.count * 100 >= samples * 4, colors.count < 3 {
                colors.append((mean, entry.count))
            }
        }
        let covered = colors.reduce(0) { $0 + $1.count }
        return covered * 100 >= samples * 70 ? colors.map(\.color) : []
    }

    /// Erases by spreading from the edge to neighbors close to the background color; then cleans edge bleed.
    /// With vivid (saturated) background colors, pockets remaining inside the character are erased too.
    mutating func floodClear(_ colors: [Color]) {
        let total = width * height
        func near(_ index: Int, _ limit: Int) -> Bool {
            let c = color(index)
            return colors.contains { RGBA.distance(c, $0) < limit }
        }
        let flood = 62 * 62
        var background = [Bool](repeating: false, count: total)
        var queue: [Int] = []
        queue.reserveCapacity(total / 4)
        for x in 0..<width {
            for index in [x, (height - 1) * width + x] where !background[index] && near(index, flood) {
                background[index] = true; queue.append(index)
            }
        }
        for y in 0..<height {
            for index in [y * width, y * width + width - 1] where !background[index] && near(index, flood) {
                background[index] = true; queue.append(index)
            }
        }
        var head = 0
        while head < queue.count {
            let index = queue[head]; head += 1
            let x = index % width, y = index / width
            for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)] where nx >= 0 && ny >= 0 && nx < width && ny < height {
                let next = ny * width + nx
                if !background[next] && near(next, flood) { background[next] = true; queue.append(next) }
            }
        }
        // Closed pockets: vivid colors like magenta/green do not occur in the character, so they are erased everywhere with a tight threshold.
        let vivid = colors.filter { max($0.r, $0.g, $0.b) - min($0.r, $0.g, $0.b) > 150 }
        if !vivid.isEmpty {
            for index in 0..<total where !background[index] {
                let c = color(index)
                if vivid.contains(where: { RGBA.distance(c, $0) < 40 * 40 }) { background[index] = true }
            }
        }
        // Edge bleed: pixels touching the background and close to its color (soft edges, compression).
        for _ in 0..<2 {
            var fringe: [Int] = []
            for index in 0..<total where !background[index] {
                let x = index % width, y = index / width
                let touches = (x > 0 && background[index - 1]) || (x < width - 1 && background[index + 1])
                    || (y > 0 && background[index - width]) || (y < height - 1 && background[index + width])
                if touches && near(index, 110 * 110) { fringe.append(index) }
            }
            for index in fringe { background[index] = true }
        }
        if !vivid.isEmpty { despill(near: background, keys: vivid) }
        unmixEdges(near: background, colors: colors)
        for index in 0..<total where background[index] { clear(index) }
    }

    /// Soft edges are mixed with the background (turning gray on a white background). How far a pixel within three pixels of the background is
    /// from the background gives the transparency; the color is recovered by subtracting the background.
    private mutating func unmixEdges(near background: [Bool], colors: [Color]) {
        var updates: [(Int, [UInt8])] = []
        let distance = distanceMap(background, limit: 3)
        for index in 0..<(width * height) where distance[index] > 0 && distance[index] <= 3 {
            let c = color(index)
            guard let bg = colors.min(by: { RGBA.distance(c, $0) < RGBA.distance(c, $1) }) else { continue }
            // The character's real color: the pixel farthest from the background among nearby ones (7×7).
            let x = index % width, y = index / width
            var fg = c, best = RGBA.distance(c, bg)
            for ny in max(0, y - 3)...min(height - 1, y + 3) {
                for nx in max(0, x - 3)...min(width - 1, x + 3) where !background[ny * width + nx] {
                    let candidate = color(ny * width + nx), d = RGBA.distance(candidate, bg)
                    if d > best { best = d; fg = candidate }
                }
            }
            guard best > 0 else { continue }
            // c = bg + alpha·(fg − bg) → alpha, by projection onto the (fg − bg) direction.
            let dot = (c.r - bg.r) * (fg.r - bg.r) + (c.g - bg.g) * (fg.g - bg.g) + (c.b - bg.b) * (fg.b - bg.b)
            let alpha = min(1, max(0, Double(dot) / Double(best)))
            guard alpha < 0.97 else { continue }
            // Only if it is truly a mix of two colors: so an orange feather next to a dark line does not turn transparent.
            let mixed = Color(r: bg.r + Int(alpha * Double(fg.r - bg.r)), g: bg.g + Int(alpha * Double(fg.g - bg.g)),
                              b: bg.b + Int(alpha * Double(fg.b - bg.b)))
            guard RGBA.distance(c, mixed) < 36 * 36 else { continue }
            if alpha < 0.12 { updates.append((index, [0, 0, 0, 0])); continue }
            func channel(_ value: Int, _ base: Int) -> UInt8 {
                let straight = min(255, max(0, Double(base) + Double(value - base) / alpha))
                return UInt8((straight * alpha).rounded())
            }
            updates.append((index, [channel(c.r, bg.r), channel(c.g, bg.g), channel(c.b, bg.b), UInt8((alpha * 255).rounded())]))
        }
        for (index, value) in updates { for offset in 0..<4 { bytes[index * 4 + offset] = value[offset] } }
    }

    /// Distance of each pixel from the background (4-neighborhood), at most `limit`; farther ones are Int.max.
    private func distanceMap(_ background: [Bool], limit: Int) -> [Int] {
        var distance = background.map { $0 ? 0 : Int.max }
        for pass in 1...limit {
            var next = distance
            for index in distance.indices where distance[index] == Int.max {
                let x = index % width, y = index / width
                if (x > 0 && distance[index - 1] < pass) || (x < width - 1 && distance[index + 1] < pass)
                    || (y > 0 && distance[index - width] < pass) || (y < height - 1 && distance[index + width] < pass) {
                    next[index] = pass
                }
            }
            distance = next
        }
        return distance
    }

    /// Compression bleeds the vivid background color into the outline (purplish edge on a magenta background).
    /// Takes back the excess of that color in pixels within two pixels of the background.
    private mutating func despill(near background: [Bool], keys: [Color]) {
        let distance = distanceMap(background, limit: 2)
        for index in distance.indices where distance[index] > 0 && distance[index] <= 2 {
            for key in keys {
                let channels = [key.r, key.g, key.b]
                let high = (0..<3).filter { channels[$0] > 200 }, low = (0..<3).filter { channels[$0] < 60 }
                guard !high.isEmpty, !low.isEmpty else { continue }
                let base = index * 4
                let lowMax = low.map { Int(bytes[base + $0]) }.max()!
                let spill = high.map { Int(bytes[base + $0]) }.min()! - lowMax
                guard spill > 0 else { continue }
                for channel in high { bytes[base + channel] = UInt8(Int(bytes[base + channel]) - spill) }
            }
        }
    }

    /// If there is no solid color on the edges: Vision's foreground mask (macOS 14+).
    mutating func applyForegroundMask() -> Bool {
        guard let image = makeImage() else { return false }
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image)
        guard (try? handler.perform([request])) != nil, let result = request.results?.first,
              let mask = try? result.generateScaledMaskForImage(forInstances: result.allInstances, from: handler)
        else { return false }
        CVPixelBufferLockBaseAddress(mask, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
        guard CVPixelBufferGetWidth(mask) == width, CVPixelBufferGetHeight(mask) == height,
              let base = CVPixelBufferGetBaseAddress(mask) else { return false }
        let rowBytes = CVPixelBufferGetBytesPerRow(mask)
        for y in 0..<height {
            let row = base.advanced(by: y * rowBytes).assumingMemoryBound(to: Float32.self)
            for x in 0..<width where row[x] < 0.5 { clear(y * width + x) }
        }
        return true
    }

    /// Erases connected pieces smaller than a given size (8-neighborhood).
    mutating func removeComponents(smallerThan limit: Int) {
        let total = width * height
        var seen = [Bool](repeating: false, count: total)
        var stack: [Int] = []
        var component: [Int] = []
        for start in 0..<total where !seen[start] && opaque(start) {
            seen[start] = true
            stack.append(start)
            component.removeAll(keepingCapacity: true)
            while let index = stack.popLast() {
                component.append(index)
                let x = index % width, y = index / width
                for dy in -1...1 {
                    for dx in -1...1 where dx != 0 || dy != 0 {
                        let nx = x + dx, ny = y + dy
                        guard nx >= 0, ny >= 0, nx < width, ny < height else { continue }
                        let next = ny * width + nx
                        if !seen[next] && opaque(next) { seen[next] = true; stack.append(next) }
                    }
                }
            }
            if component.count < limit { for index in component { clear(index) } }
        }
    }

    func rowProfile() -> [Int] {
        (0..<height).map { y in (0..<width).reduce(0) { $0 + (opaque(y * width + $1) ? 1 : 0) } }
    }

    func columnProfile(rows: Range<Int>) -> [Int] {
        var profile = [Int](repeating: 0, count: width)
        for y in rows { for x in 0..<width where opaque(y * width + x) { profile[x] += 1 } }
        return profile
    }

    func contentBox(x columns: Range<Int>, y rows: Range<Int>) -> PetAISheetProcessor.Box? {
        var minX = Int.max, minY = Int.max, maxX = -1, maxY = -1
        for y in rows {
            for x in columns where opaque(y * width + x) {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= 0 else { return nil }
        return PetAISheetProcessor.Box(minX: minX, minY: minY, maxX: maxX, maxY: maxY)
    }

    /// Pixel art: makes semi-transparent edges either fully filled or fully empty (so the blur from scaling down goes away).
    mutating func hardenEdges() {
        for index in 0..<(width * height) {
            let a = Int(bytes[index * 4 + 3])
            if a < 110 {
                clear(index)
            } else if a < 255 {
                for channel in 0..<3 {
                    bytes[index * 4 + channel] = UInt8(min(255, Int(bytes[index * 4 + channel]) * 255 / a))
                }
                bytes[index * 4 + 3] = 255
            }
        }
    }
}
