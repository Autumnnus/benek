import Foundation
import Observation
import OSLog

/// Timed song lyrics (lrclib.net, free and keyless).
@Observable
final class LyricsService {
    static let shared = LyricsService()

    struct Line: Equatable {
        let time: Double
        let text: String
    }

    private(set) var lines: [Line] = []
    private(set) var plainAvailable = false
    @ObservationIgnored private var loadedKey = ""
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var cache: [String: [Line]] = [:]
    @ObservationIgnored private let logger = Logger(subsystem: AppIdentity.subsystem, category: "lyrics")

    var hasLyrics: Bool { !lines.isEmpty }

    /// Made-up lines for the preview renderer, timed around the sample track's position.
    func loadPreview(_ on: Bool = true) {
        loadedKey = ""
        lines = on ? [Line(time: 60, text: "Lanterns drifting over quiet water"),
                      Line(time: 70, text: "We kept the light on all night long"),
                      Line(time: 90, text: "Halcyon road, carry me home")] : []
    }

    func load(title: String, artist: String, album: String, duration: Double, key: String) {
        guard key != loadedKey else { return }
        loadedKey = key
        task?.cancel()
        lines = []
        guard AppSettings.shared.lyricsEnabled, !title.isEmpty else { return }
        if let cached = cache[key] { lines = cached; return }
        task = Task { [weak self] in
            let result = await Self.fetch(title: title, artist: artist, album: album, duration: duration)
            guard !Task.isCancelled, let self, self.loadedKey == key else { return }
            self.cache[key] = result
            self.lines = result
            self.logger.info("lyrics \(result.isEmpty ? "missing" : "loaded", privacy: .public) for \(key, privacy: .public)")
        }
    }

    func clear() {
        task?.cancel()
        loadedKey = ""
        lines = []
    }

    /// The line being sung at the given position (and the time of the next line).
    func line(at elapsed: Double) -> (current: Line, index: Int)? {
        guard !lines.isEmpty else { return nil }
        // Lines arrive slightly early; leaves time to read.
        let time = elapsed + 0.25
        var low = 0, high = lines.count - 1, found = -1
        while low <= high {
            let mid = (low + high) / 2
            if lines[mid].time <= time { found = mid; low = mid + 1 } else { high = mid - 1 }
        }
        guard found >= 0 else { return nil }
        return (lines[found], found)
    }

    // MARK: - Network

    private static func fetch(title: String, artist: String, album: String, duration: Double) async -> [Line] {
        for candidate in candidates(title: title, artist: artist) {
            var components = URLComponents(string: "https://lrclib.net/api/get")!
            var items = [URLQueryItem(name: "track_name", value: candidate.title),
                         URLQueryItem(name: "artist_name", value: candidate.artist)]
            if !album.isEmpty { items.append(URLQueryItem(name: "album_name", value: album)) }
            if duration > 0 { items.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded())))) }
            components.queryItems = items
            if let lines = await request(components.url), !lines.isEmpty { return lines }

            // If it doesn't match album/duration, a looser search.
            var search = URLComponents(string: "https://lrclib.net/api/search")!
            search.queryItems = [URLQueryItem(name: "track_name", value: candidate.title),
                                 URLQueryItem(name: "artist_name", value: candidate.artist)]
            if let lines = await requestSearch(search.url, duration: duration), !lines.isEmpty { return lines }
        }
        return []
    }

    private static func candidates(title: String, artist: String) -> [(title: String, artist: String)] {
        let base = ArtworkLookup.cleanTitle(title)
        let channel = ArtworkLookup.cleanArtist(artist)
        var list: [(String, String)] = []
        if !channel.isEmpty { list.append((base, channel)) }
        let parts = base.components(separatedBy: " - ")
        if parts.count >= 2 {
            list.append((parts[1...].joined(separator: " - "), parts[0]))
            list.append((parts[0], parts[1...].joined(separator: " - ")))
        }
        return list.filter { !$0.0.isEmpty && !$0.1.isEmpty }
    }

    private static func makeRequest(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue("Benek/1.0 (macOS notch app)", forHTTPHeaderField: "User-Agent")
        return request
    }

    private static func request(_ url: URL?) async -> [Line]? {
        guard let url,
              let (data, response) = try? await URLSession.shared.data(for: makeRequest(url)),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let record = try? JSONDecoder().decode(Record.self, from: data) else { return nil }
        return parse(record.syncedLyrics)
    }

    private static func requestSearch(_ url: URL?, duration: Double) async -> [Line]? {
        guard let url,
              let (data, _) = try? await URLSession.shared.data(for: makeRequest(url)),
              let records = try? JSONDecoder().decode([Record].self, from: data) else { return nil }
        let synced = records.filter { ($0.syncedLyrics ?? "").isEmpty == false }
        let best = synced.min { abs(($0.duration ?? 0) - duration) < abs(($1.duration ?? 0) - duration) }
        if let best, duration <= 0 || abs((best.duration ?? 0) - duration) < 8 {
            return parse(best.syncedLyrics)
        }
        return nil
    }

    /// Parses LRC text in the "[01:23.45] line" format.
    static func parse(_ lrc: String?) -> [Line] {
        guard let lrc else { return [] }
        var result: [Line] = []
        let pattern = try! NSRegularExpression(pattern: #"\[(\d+):(\d+(?:\.\d+)?)\]"#)
        for raw in lrc.components(separatedBy: .newlines) {
            let range = NSRange(raw.startIndex..., in: raw)
            let matches = pattern.matches(in: raw, range: range)
            guard let last = matches.last, let textRange = Range(NSRange(location: last.range.upperBound,
                                                                         length: range.length - last.range.upperBound), in: raw) else { continue }
            let text = raw[textRange].trimmingCharacters(in: .whitespaces)
            for match in matches {
                guard let m = Range(match.range(at: 1), in: raw), let s = Range(match.range(at: 2), in: raw),
                      let minutes = Double(raw[m]), let seconds = Double(raw[s]) else { continue }
                result.append(Line(time: minutes * 60 + seconds, text: text.isEmpty ? "♪" : text))
            }
        }
        return result.sorted { $0.time < $1.time }
    }

    private struct Record: Decodable {
        let syncedLyrics: String?
        let duration: Double?
    }
}
