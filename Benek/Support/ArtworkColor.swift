import AppKit
import CoreImage
import SwiftUI

/// Extracts a vivid accent color from the album cover.
enum ArtworkColor {
    private static let context = CIContext(options: [.workingColorSpace: NSNull()])

    static func accent(from image: NSImage) -> NSColor? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let input = CIImage(cgImage: cg)
        // Reduce to a small grid and pick the most saturated, bright enough cell;
        // a plain average usually gives a muddy color.
        let grid = 6
        let scale = CGFloat(grid) / max(input.extent.width, input.extent.height)
        let small = input.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        var bitmap = [UInt8](repeating: 0, count: grid * grid * 4)
        context.render(small, toBitmap: &bitmap, rowBytes: grid * 4,
                       bounds: CGRect(x: 0, y: 0, width: grid, height: grid),
                       format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())

        var best: NSColor?
        var bestScore: CGFloat = -1
        for i in stride(from: 0, to: bitmap.count, by: 4) {
            let color = NSColor(srgbRed: CGFloat(bitmap[i]) / 255, green: CGFloat(bitmap[i + 1]) / 255,
                                blue: CGFloat(bitmap[i + 2]) / 255, alpha: 1)
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            color.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
            let score = s * 0.7 + b * 0.3 - (b < 0.25 ? 1 : 0)
            if score > bestScore { bestScore = score; best = color }
        }
        guard let best else { return nil }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        best.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        // Raise the brightness so it stays readable on the black notch.
        return NSColor(hue: h, saturation: min(s * 1.1, 0.85), brightness: max(b, 0.82), alpha: 1)
    }
}
