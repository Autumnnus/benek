// Draws the Benek app icon: swift scripts/make-icon.swift <output.png>
// A flat coral tile, a black notch hanging from the top of the screen and two watching eyes. No gradients or glow.
import AppKit

let size: CGFloat = 1024
let output = CommandLine.arguments.dropFirst().first ?? "icon.png"
let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { _ in
    guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)
    ctx.saveGState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
    shadow.shadowBlurRadius = 24
    shadow.shadowOffset = NSSize(width: 0, height: -10)
    shadow.set()
    NSColor(red: 0.94, green: 0.34, blue: 0.235, alpha: 1).setFill()
    tilePath.fill()
    ctx.restoreGState()
    ctx.saveGState()
    tilePath.addClip()
    NSColor(red: 0.94, green: 0.34, blue: 0.235, alpha: 1).setFill()
    tilePath.fill()
    let left: CGFloat = 264, right: CGFloat = 760, top: CGFloat = 100, bottom: CGFloat = 478
    let ear: CGFloat = 32, corner: CGFloat = 140
    let notch = NSBezierPath()
    notch.move(to: NSPoint(x: left - ear, y: top))
    notch.curve(to: NSPoint(x: left, y: top + ear), controlPoint1: NSPoint(x: left - ear * 0.4, y: top), controlPoint2: NSPoint(x: left, y: top + ear * 0.4))
    notch.line(to: NSPoint(x: left, y: bottom - corner))
    notch.curve(to: NSPoint(x: left + corner, y: bottom), controlPoint1: NSPoint(x: left, y: bottom - corner * 0.42), controlPoint2: NSPoint(x: left + corner * 0.42, y: bottom))
    notch.line(to: NSPoint(x: right - corner, y: bottom))
    notch.curve(to: NSPoint(x: right, y: bottom - corner), controlPoint1: NSPoint(x: right - corner * 0.42, y: bottom), controlPoint2: NSPoint(x: right, y: bottom - corner * 0.42))
    notch.line(to: NSPoint(x: right, y: top + ear))
    notch.curve(to: NSPoint(x: right + ear, y: top), controlPoint1: NSPoint(x: right, y: top + ear * 0.4), controlPoint2: NSPoint(x: right + ear * 0.4, y: top))
    notch.close()
    NSColor.black.setFill()
    notch.fill()
    for cx in [CGFloat(410), CGFloat(614)] {
        let cy: CGFloat = 282, r: CGFloat = 60
        NSColor.white.setFill()
        NSBezierPath(ovalIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)).fill()
        // Pupil: looks slightly down and to the right.
        NSColor.black.setFill()
        NSBezierPath(ovalIn: CGRect(x: cx + 13 - 29, y: cy + 13 - 29, width: 58, height: 58)).fill()
    }
    ctx.restoreGState()
    return true
}
guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
try png.write(to: URL(fileURLWithPath: output))
