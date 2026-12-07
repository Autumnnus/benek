import Foundation

struct NowPlayingUpdate: Sendable {

    var hasInfo: Bool
    var title: String?
    var artist: String?
    var album: String?
    var duration: Double?
    var elapsed: Double?
    var rate: Double?
    var timestamp: Double?
    var playing: Bool
    var bundle: String?
    var parentBundle: String?
    var contentId: String?
    /// MediaRemote modes: 1 closed, 2/3 open. nil = the source does not support it.
    var shuffle: Int?
    var repeatMode: Int?
    /// The source's artwork ID; if empty, the source sends no artwork.
    var artworkId: String
    /// Only filled in when the ID changes.
    var artworkData: Data?

    nonisolated init?(json: Data) {
        guard let object = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              object["error"] == nil else { return nil }
        func string(_ key: String) -> String? { object[key] as? String }
        func double(_ key: String) -> Double? {
            guard let value = (object[key] as? NSNumber)?.doubleValue, value.isFinite else { return nil }
            return value
        }
        hasInfo = (object["hasInfo"] as? NSNumber)?.boolValue ?? false
        title = string("title")
        artist = string("artist")
        album = string("album")
        duration = double("duration")
        elapsed = double("elapsed")
        rate = double("rate")
        timestamp = double("timestamp")
        playing = (object["playing"] as? NSNumber)?.boolValue ?? false
        bundle = string("bundle")
        parentBundle = string("parentBundle")
        contentId = string("contentId")
        shuffle = (object["shuffle"] as? NSNumber)?.intValue
        repeatMode = (object["repeat"] as? NSNumber)?.intValue
        artworkId = string("artworkId") ?? ""
        artworkData = (object["artwork"] as? String).flatMap { Data(base64Encoded: $0) }
    }
}

/// Helper process that runs the bridge library inside the Apple-signed /usr/bin/perl.
final class NowPlayingBridgeProcess {
    var onUpdate: ((NowPlayingUpdate) -> Void)?

    private var process: Process?
    private var input: FileHandle?
    private var restartDelay: Double = 0.5
    private var launchDate = Date.distantPast

    func start() {
        let candidates = [
            Bundle.main.url(forResource: "libNowPlayingBridge", withExtension: "dylib"),
            Bundle.main.privateFrameworksURL?.appendingPathComponent("libNowPlayingBridge.dylib"),
        ]
        guard let script = Bundle.main.url(forResource: "nowplaying-bridge", withExtension: "pl"),
              let library = candidates.compactMap({ $0 }).first(where: { FileManager.default.fileExists(atPath: $0.path) })
        else {
            NSLog("NowPlayingBridge: resources missing")
            return
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [script.path, library.path]
        let stdout = Pipe()
        let stdin = Pipe()
        process.standardOutput = stdout
        process.standardInput = stdin
        process.standardError = FileHandle.nullDevice

        let reader = LineReader { [weak self] line in
            guard let update = NowPlayingUpdate(json: line) else { return }
            Task { @MainActor in self?.onUpdate?(update) }
        }
        stdout.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
            } else {
                reader.append(data)
            }
        }
        process.terminationHandler = { [weak self] _ in
            Task { @MainActor in self?.scheduleRestart() }
        }
        do {
            try process.run()
            self.process = process
            self.input = stdin.fileHandleForWriting
            launchDate = .now
        } catch {
            NSLog("NowPlayingBridge: launch failed \(error)")
            scheduleRestart()
        }
    }

    func send(_ command: String) {
        guard let input else { return }
        try? input.write(contentsOf: Data((command + "\n").utf8))
    }

    private func scheduleRestart() {
        process = nil
        input = nil
        // If it ran without problems for a long time, restart immediately; if it crashes repeatedly, back off.
        if Date.now.timeIntervalSince(launchDate) > 20 { restartDelay = 0.5 }
        let delay = restartDelay
        restartDelay = min(restartDelay * 2, 10)
        NSLog("NowPlayingBridge: exited, restarting in \(delay)s")
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            self?.start()
        }
    }

    func stop() {
        process?.terminationHandler = nil
        process?.terminate()
    }
}

/// Splits into pieces at line ends; runs on a background queue.
private nonisolated final class LineReader: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = Data()
    private let handler: @Sendable (Data) -> Void

    nonisolated init(handler: @escaping @Sendable (Data) -> Void) {
        self.handler = handler
    }

    nonisolated func append(_ data: Data) {
        var lines: [Data] = []
        lock.withLock {
            buffer.append(data)
            while let index = buffer.firstIndex(of: 0x0A) {
                lines.append(buffer.subdata(in: buffer.startIndex..<index))
                buffer.removeSubrange(buffer.startIndex...index)
            }
        }
        lines.forEach(handler)
    }
}
