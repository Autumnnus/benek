import AppKit
import SwiftUI
import Observation
import OSLog

/// Watches downloads in the Downloads folder. Subscribes to the file progress browsers publish for Finder
/// (NSProgress); for those that do not publish, it scans partial files (.crdownload, .download, .part).
@Observable
final class DownloadMonitor {
    static let shared = DownloadMonitor()

    struct Download: Identifiable, Equatable {
        /// Path of the file that will exist once the download finishes.
        let id: String
        let name: String
        /// 0...1; nil if unknown.
        var fraction: Double?
        var bytes: Int64
    }

    private(set) var active: [Download] = []
    /// Last finished download (for the compact view and preview).
    private(set) var finished: URL?

    /// Combined progress for the compact view; nil if any is unknown.
    var fraction: Double? {
        let known = active.compactMap(\.fraction)
        guard !active.isEmpty, known.count == active.count else { return nil }
        return known.reduce(0, +) / Double(known.count)
    }

    var totalBytes: Int64 { active.reduce(0) { $0 + $1.bytes } }

    @ObservationIgnored private var subscriber: Any?
    @ObservationIgnored private var progresses: [ObjectIdentifier: Progress] = [:]
    @ObservationIgnored private var directorySource: DispatchSourceFileSystemObject?
    @ObservationIgnored private var timer: Timer?
    /// Partial files found by scanning: temporary path → final path.
    @ObservationIgnored private var partials: [URL: URL] = [:]
    @ObservationIgnored private var announced: [String: Date] = [:]
    private let logger = Logger(subsystem: AppIdentity.subsystem, category: "Downloads")

    static let partialExtensions: Set<String> = ["crdownload", "download", "part", "opdownload", "partial"]

    private var directory: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    }

    /// Is the Downloads folder being watched (did macOS grant folder permission)?
    var isWatching: Bool { directorySource != nil }

    func start() {
        guard subscriber == nil else { return }
        subscriber = Self.subscribe(to: directory)
        // The folder is opened in the background (so the permission prompt does not freeze the app); the first scan happens after it opens.
        FolderWatch.open(directory) { descriptor in DownloadMonitor.shared.watch(descriptor) }
    }

    // MARK: - NSProgress

    /// Wrapper: Progress is thread-safe but not marked Sendable.
    private struct Box: @unchecked Sendable { let progress: Progress }

    private nonisolated static func subscribe(to directory: URL) -> Any {
        Progress.addSubscriber(forFileURL: directory) { progress in
            let box = Box(progress: progress)
            DispatchQueue.main.async { DownloadMonitor.shared.published(box.progress) }
            return {
                DispatchQueue.main.async { DownloadMonitor.shared.unpublished(box.progress) }
            }
        }
    }

    private func published(_ progress: Progress) {
        // Filter out non-download operations such as Finder copies.
        let kind = progress.fileOperationKind ?? progress.userInfo[.fileOperationKindKey] as? Progress.FileOperationKind
        logger.notice("progress published: \(Self.url(of: progress)?.lastPathComponent ?? "?", privacy: .public), kind: \(kind?.rawValue ?? "-", privacy: .public)")
        if let kind, kind != .downloading { return }
        guard Self.url(of: progress) != nil else { return }
        progresses[ObjectIdentifier(progress)] = progress
        refresh()
    }

    /// With progress coming from another process, `fileURL` is sometimes only in userInfo.
    private static func url(of progress: Progress) -> URL? {
        progress.fileURL ?? progress.userInfo[.fileURLKey] as? URL
    }

    private func unpublished(_ progress: Progress) {
        guard progresses.removeValue(forKey: ObjectIdentifier(progress)) != nil else { return }
        let done = !progress.isCancelled
            && (progress.fractionCompleted >= 0.999
                || (progress.totalUnitCount > 0 && progress.completedUnitCount >= progress.totalUnitCount))
        logger.notice("progress unpublished, done: \(done)")
        if done, let url = Self.url(of: progress) {
            // Renaming can take a moment after completion.
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                let final = finalURL(for: url)
                if FileManager.default.fileExists(atPath: final.path) {
                    finish(final)
                } else if let newest = newestFile(since: .now.addingTimeInterval(-10)) {
                    finish(newest)
                }
            }
        }
        refresh()
    }

    // MARK: - Scanning

    private func watch(_ fd: Int32) {
        guard fd >= 0 else {
            logger.error("cannot watch the downloads folder")
            return
        }
        defer { scan() }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename],
                                                               queue: .main)
        source.setEventHandler { MainActor.assumeIsolated { DownloadMonitor.shared.scan() } }
        source.setCancelHandler { close(fd) }
        source.resume()
        directorySource = source
    }

    private func scan() {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        var current: [URL: URL] = [:]
        for name in names where !name.hasPrefix(".") {
            let url = directory.appendingPathComponent(name)
            guard Self.partialExtensions.contains(url.pathExtension.lowercased()) else { continue }
            current[url] = finalURL(for: url)
        }
        // Partial file disappeared: the download finished or was cancelled.
        for (partial, final) in partials where current[partial] == nil {
            if FileManager.default.fileExists(atPath: final.path) {
                finish(final)
            } else if let newest = newestFile(since: .now.addingTimeInterval(-10)) {
                // Chrome gives temporary names to downloads whose name is not yet known.
                finish(newest)
            }
        }
        partials = current
        refresh()
    }

    private func newestFile(since date: Date) -> URL? {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isHiddenKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys,
                                                                 options: [.skipsHiddenFiles])) ?? []
        return urls
            .filter { !Self.partialExtensions.contains($0.pathExtension.lowercased()) }
            .compactMap { url -> (URL, Date)? in
                guard let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey])
                    .contentModificationDate, modified > date else { return nil }
                return (url, modified)
            }
            .max { $0.1 < $1.1 }?.0
    }

    // MARK: - State

    private func refresh() {
        var list: [String: Download] = [:]
        for progress in progresses.values {
            guard let url = Self.url(of: progress) else { continue }
            let final = finalURL(for: url)
            let fraction = progress.totalUnitCount > 0 && !progress.isIndeterminate ? progress.fractionCompleted : nil
            list[final.path] = Download(id: final.path, name: displayName(for: final), fraction: fraction,
                                        bytes: progress.kind == .file ? progress.completedUnitCount : 0)
        }
        for (partial, final) in partials where list[final.path] == nil {
            let (bytes, fraction) = Self.partialStatus(partial)
            list[final.path] = Download(id: final.path, name: displayName(for: final), fraction: fraction, bytes: bytes)
        }
        let sorted = list.values.sorted { $0.id < $1.id }
        if sorted != active { active = sorted }

        let isActive = !active.isEmpty && AppSettings.shared.downloadActivity
        if LiveActivityCenter.shared.downloadActive != isActive {
            withAnimation(.notchActivity) { LiveActivityCenter.shared.downloadActive = isActive }
        }
        // Published progress reports itself, but poll for file size and Safari progress.
        if active.isEmpty {
            timer?.invalidate()
            timer = nil
        } else if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
                MainActor.assumeIsolated { DownloadMonitor.shared.refresh() }
            }
        }
    }

    private func finish(_ url: URL) {
        // The same download can appear finished from both progress and scanning.
        if let last = announced[url.path], last.timeIntervalSinceNow > -5 { return }
        announced[url.path] = .now
        logger.notice("download finished: \(url.lastPathComponent, privacy: .public)")
        finished = url
        refresh()
        guard AppSettings.shared.downloadActivity else { return }
        if AppSettings.shared.downloadsToShelf, AppSettings.shared.shelfEnabled {
            ShelfStore.shared.add(urls: [url], announce: false)
        }
        LiveActivityCenter.shared.show(.downloadDone, for: 3.5)
    }

    private func finalURL(for url: URL) -> URL {
        var url = url
        while Self.partialExtensions.contains(url.pathExtension.lowercased()) {
            url.deletePathExtension()
        }
        return url
    }

    private func displayName(for final: URL) -> String {
        // Chrome: "Unconfirmed 123456" / "Onaylanmamış 123456"
        final.pathExtension.isEmpty && final.lastPathComponent.contains(" ") && final.lastPathComponent.last?.isNumber == true
            ? String(localized: "Downloading") : final.lastPathComponent
    }

    /// Size of the partial file; for a Safari package, progress is also read from Info.plist.
    private static func partialStatus(_ url: URL) -> (Int64, Double?) {
        var isDirectory: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
        guard isDirectory.boolValue else {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return (Int64(size), nil)
        }
        let info = NSDictionary(contentsOf: url.appendingPathComponent("Info.plist"))
        let done = (info?["DownloadEntryProgressBytesSoFar"] as? NSNumber)?.int64Value
        let total = (info?["DownloadEntryProgressTotalToLoad"] as? NSNumber)?.int64Value
        if let done, let total, total > 0 {
            return (done, min(1, Double(done) / Double(total)))
        }
        let size = (FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey])?
            .compactMap { ($0 as? URL).flatMap { try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize } }
            .reduce(0, +)) ?? 0
        return (Int64(size), nil)
    }

    func reveal() {
        guard let finished else { return }
        NSWorkspace.shared.activateFileViewerSelecting([finished])
    }

    func loadPreview(done: Bool) {
        if done {
            finished = URL(fileURLWithPath: "/Users/Shared/Downloads/Proje-sunumu.pdf")
        } else {
            active = [Download(id: "a", name: "Xcode_17.xip", fraction: 0.42, bytes: 2_400_000_000)]
            LiveActivityCenter.shared.downloadActive = true
        }
    }
}
