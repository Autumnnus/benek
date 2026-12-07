import AppKit
import ScreenCaptureKit
import SwiftUI

/// `--glass-snapshot <folder>`: opens the notch on a real screen with each material and takes a screenshot.
/// Liquid Glass and frosted glass use the content behind them, so ImageRenderer can't draw them.
/// Must be launched with `open -n … --args` to use the app's screen recording permission.
enum GlassDebug {
    static func run(to directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let report = directory.appendingPathComponent("report.txt")
        guard CGPreflightScreenCaptureAccess() else {
            try? "no screen recording permission\n".write(to: report, atomically: true, encoding: .utf8)
            return
        }
        guard let screen = NSScreen.screens.first else { return }
        NSApp.setActivationPolicy(.accessory)
        let settings = AppSettings.shared
        let original = (settings.material, settings.glassDarkness)
        MediaController.shared.loadPreviewSample()
        WeatherService.shared.loadPreviewSnapshot()
        CalendarService.shared.loadPreviewEvents()
        var log = ""
        let backdropFrame = NotchGeometry.make(for: screen, style: settings.notchStyle).windowFrame
        // Colorful background: bright wallpaper and text; transparency and blur can only be told apart this way.
        let backdrop = NSPanel(contentRect: backdropFrame, styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered, defer: false)
        backdrop.level = NSWindow.Level(rawValue: NSWindow.Level.notch.rawValue - 1)
        backdrop.contentView = NSHostingView(rootView: Backdrop())
        for colorful in [false, true] {
            if colorful { backdrop.orderFrontRegardless() }
            for material in NotchMaterial.allCases {
                settings.material = material
                // Compare the darkness options only in the open state.
                for darkness in material == .black ? [0.5] : [0.2, 0.5, 0.85] {
                    settings.glassDarkness = darkness
                    for open in darkness == 0.5 ? [false, true] : [true] {
                        let name = "\(colorful ? "color" : "screen")-\(material.rawValue)-\(Int(darkness * 100))-\(open ? "open" : "closed")"
                        let ok = snapshot(open: open, on: screen, to: directory.appendingPathComponent("\(name).png"))
                        log += "\(name): \(ok ? "ok" : "not captured")\n"
                    }
                }
            }
        }
        backdrop.orderOut(nil)
        (settings.material, settings.glassDarkness) = original
        try? log.write(to: report, atomically: true, encoding: .utf8)
    }

    private static func snapshot(open: Bool, on screen: NSScreen, to url: URL) -> Bool {
        LiveActivityCenter.shared.mediaActive = !open
        let geometry = NotchGeometry.make(for: screen, style: AppSettings.shared.notchStyle)
        let vm = NotchViewModel(geometry: geometry)
        let panel = NotchPanel(frame: geometry.windowFrame)
        let hosting = NSHostingView(rootView: NotchRootView(vm: vm))
        hosting.sizingOptions = []
        hosting.frame = NSRect(origin: .zero, size: geometry.windowFrame.size)
        panel.contentView = hosting
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        if open { vm.open(tab: .home) }
        RunLoop.main.run(until: .now.addingTimeInterval(1.2))
        guard let image = capture(rect: geometry.windowFrame, on: screen),
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return false }
        return (try? data.write(to: url)) != nil
    }

    private static func capture(rect: CGRect, on screen: NSScreen) -> CGImage? {
        var result: CGImage?
        var done = false
        Task {
            defer { done = true }
            guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
                  let display = content.displays.first(where: { $0.displayID == screen.displayID }) else { return }
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let config = SCStreamConfiguration()
            // Screen coordinates have a top-left origin.
            config.sourceRect = CGRect(x: rect.minX - screen.frame.minX, y: screen.frame.maxY - rect.maxY,
                                       width: rect.width, height: rect.height)
            config.width = Int(rect.width * screen.backingScaleFactor)
            config.height = Int(rect.height * screen.backingScaleFactor)
            config.showsCursor = false
            result = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        }
        while !done { RunLoop.main.run(until: .now.addingTimeInterval(0.05)) }
        return result
    }
}

private struct Backdrop: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [.orange, .pink, .purple, .blue, .cyan], startPoint: .leading, endPoint: .trailing)
            Circle().fill(.yellow).frame(width: 160).offset(x: 120, y: 40)
            Circle().fill(.green).frame(width: 120).offset(x: 560, y: 90)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(0..<9) { i in
                    Text(verbatim: "Background text line \(i) — blur and legibility test")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(i.isMultiple(of: 2) ? .white : .black)
                }
            }
            .padding(.top, 40)
            .padding(.leading, 30)
        }
    }
}
