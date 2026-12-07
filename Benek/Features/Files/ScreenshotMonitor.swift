import AppKit
import Observation
import OSLog

/// Detects new screenshots: watches macOS's save folder and checks the file's
/// kMDItemIsScreenCapture flag (no Spotlight index needed).
@Observable
final class ScreenshotMonitor {
    static let shared = ScreenshotMonitor()

    private(set) var latest: URL?
    private(set) var thumbnail: NSImage?
    /// Whether the last screenshot was added to the shelf (for the compact text).
    private(set) var addedToShelf = false

    @ObservationIgnored private var source: DispatchSourceFileSystemObject?
    @ObservationIgnored private var watched: URL?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var lastSeen = Date()
    @ObservationIgnored private var known: Set<String> = []
    private let logger = Logger(subsystem: AppIdentity.subsystem, category: "Screenshots")

    /// Changed with `defaults write com.apple.screencapture location`; defaults to the Desktop.
    private var directory: URL {
        if let path = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"), !path.isEmpty {
            let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
                return url
            }
        }
        return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
    }

    /// Whether the screenshot folder is being watched (whether macOS granted folder permission).
    var isWatching: Bool { source != nil }

    func start() {
        guard !started else { return }
        started = true
        lastSeen = .now
        watch()
        // If the location setting changes, switch to the new folder.
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil,
                                               queue: .main) { _ in
            MainActor.assumeIsolated { ScreenshotMonitor.shared.watch() }
        }
    }

    private func watch() {
        let directory = directory
        guard directory != watched else { return }
        source?.cancel()
        source = nil
        watched = directory
        // The folder is opened in the background: on first access macOS asks for permission, and `open` doesn't return until it is answered.
        FolderWatch.open(directory) { descriptor in ScreenshotMonitor.shared.watch(directory, descriptor) }
    }

    private func watch(_ directory: URL, _ fd: Int32) {
        // If the location changed again while opening, this handle is no longer needed.
        guard directory == watched, source == nil else {
            if fd >= 0 { close(fd) }
            return
        }
        guard fd >= 0 else {
            logger.error("cannot watch \(directory.path, privacy: .public)")
            return
        }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename],
                                                               queue: .main)
        source.setEventHandler { MainActor.assumeIsolated { ScreenshotMonitor.shared.scan() } }
        source.setCancelHandler { close(fd) }
        source.resume()
        self.source = source
        logger.notice("watching \(directory.lastPathComponent, privacy: .public)")
    }

    private func scan() {
        guard let watched else { return }
        let keys: [URLResourceKey] = [.creationDateKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: watched, includingPropertiesForKeys: keys,
                                                                 options: [.skipsHiddenFiles])) ?? []
        let fresh = urls.filter { url in
            guard !known.contains(url.path),
                  let created = try? url.resourceValues(forKeys: [.creationDateKey]).creationDate,
                  created > lastSeen.addingTimeInterval(-2) else { return false }
            return Self.isScreenCapture(url)
        }
        guard let newest = fresh.max(by: { Self.created($0) < Self.created($1) }) else { return }
        fresh.forEach { known.insert($0.path) }
        lastSeen = Self.created(newest)
        captured(newest)
    }

    private func captured(_ url: URL) {
        logger.notice("screenshot: \(url.lastPathComponent, privacy: .public)")
        let settings = AppSettings.shared
        guard settings.screenshotActivity else { return }
        latest = url
        thumbnail = Self.thumbnail(for: url)
        addedToShelf = settings.screenshotsToShelf && settings.shelfEnabled
        if addedToShelf { ShelfStore.shared.add(urls: [url], announce: false) }
        LiveActivityCenter.shared.show(.screenshot, for: 4)
    }

    private static func isScreenCapture(_ url: URL) -> Bool {
        getxattr(url.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) > 0
    }

    private static func created(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
    }

    private static func thumbnail(for url: URL) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 240,
              ] as CFDictionary) else { return nil }
        return NSImage(cgImage: image, size: .zero)
    }

    func reveal() {
        guard let latest else { return }
        NSWorkspace.shared.activateFileViewerSelecting([latest])
    }

    func loadPreview() {
        let size = NSSize(width: 160, height: 100)
        thumbnail = NSImage(size: size, flipped: false) { rect in
            NSGradient(colors: [.systemTeal, .systemIndigo])?.draw(in: rect, angle: 35)
            NSColor.white.withAlphaComponent(0.85).setFill()
            NSBezierPath(roundedRect: NSRect(x: 18, y: 18, width: 124, height: 64), xRadius: 6, yRadius: 6).fill()
            return true
        }
        latest = URL(fileURLWithPath: "/tmp/Ekran Resmi.png")
        addedToShelf = true
    }
}
