import AppKit
import CryptoKit

/// Remembers the artwork a source sent for a track, keyed by the track (in memory and on disk).
/// Browsers (Zen/Firefox) can later publish the same track without artwork, or when the app is reopened
/// they send no artwork at all; in that case the track's previously seen artwork is used.
enum TrackArtworkMemory {
    private static var memory: [String: NSImage] = [:]
    private static var memoryOrder: [String] = []
    private static let memoryLimit = 40
    private static let ioQueue = DispatchQueue(label: "\(AppIdentity.bundleID).track-artwork", qos: .utility)

    private static let directory: URL? = {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let url = caches.appendingPathComponent("\(AppIdentity.bundleID)/TrackArtwork", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    static func image(for trackKey: String) -> NSImage? {
        if let image = memory[trackKey] { return image }
        guard let url = fileURL(for: trackKey), let image = NSImage(contentsOf: url) else { return nil }
        remember(image, for: trackKey)
        return image
    }

    static func store(_ image: NSImage, for trackKey: String) {
        guard memory[trackKey] !== image else { return }
        remember(image, for: trackKey)
        guard let url = fileURL(for: trackKey), let data = jpegData(image) else { return }
        ioQueue.async {
            try? data.write(to: url, options: .atomic)
            pruneDisk()
        }
    }

    private static func remember(_ image: NSImage, for trackKey: String) {
        if memory[trackKey] == nil { memoryOrder.append(trackKey) }
        memory[trackKey] = image
        while memoryOrder.count > memoryLimit {
            memory[memoryOrder.removeFirst()] = nil
        }
    }

    private static func fileURL(for trackKey: String) -> URL? {
        let hash = SHA256.hash(data: Data(trackKey.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        return directory?.appendingPathComponent("\(hash).jpg")
    }

    private static func jpegData(_ image: NSImage) -> Data? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return NSBitmapImageRep(cgImage: cg).representation(using: .jpeg, properties: [.compressionFactor: 0.85])
    }

    /// Keeps disk usage bounded by deleting the oldest files.
    private nonisolated static func pruneDisk() {
        guard let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("\(AppIdentity.bundleID)/TrackArtwork", isDirectory: true),
            let files = try? FileManager.default.contentsOfDirectory(at: directory,
                                                                     includingPropertiesForKeys: [.contentModificationDateKey]),
            files.count > 400 else { return }
        let sorted = files.sorted {
            let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return a < b
        }
        sorted.prefix(files.count - 400).forEach { try? FileManager.default.removeItem(at: $0) }
    }
}
