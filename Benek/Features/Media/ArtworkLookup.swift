import AppKit
import OSLog

/// When the source app sends no artwork (e.g. browsers), looks the track up in the iTunes catalog.
enum ArtworkLookup {
    private static let cache = NSCache<NSString, NSImage>()
    private static var misses = Set<String>()
    /// Last matched track, for diagnostics.
    private(set) static var lastMatch: String?
    private static let logger = Logger(subsystem: AppIdentity.subsystem, category: "artwork")

    static func artwork(title: String, artist: String) async -> NSImage? {
        for query in candidates(title: title, artist: artist) {
            if let image = await search(query) { return image }
        }
        return nil
    }

    /// Possible (artist, track) readings. A title "A - B" can be both "Artist - Track" and "Track - Description";
    /// to avoid showing the wrong artwork, a result is accepted only if the artist matches too.
    private static func candidates(title: String, artist: String) -> [(title: String, artist: String)] {
        let base = cleanTitle(title)
        let channel = cleanArtist(artist)
        var list: [(String, String)] = []
        let parts = base.components(separatedBy: " - ").map(trim).filter { !$0.isEmpty }
        if parts.count >= 2 {
            list.append((parts[1...].joined(separator: " "), parts[0]))
            list.append((parts[0], parts[1...].joined(separator: " ")))
        }
        if !channel.isEmpty { list.append((parts.count >= 2 ? parts[1] : base, channel)) }
        if parts.count < 2 && channel.isEmpty { list.append((base, "")) }
        var seen = Set<String>()
        return list.filter { seen.insert("\($0.1)|\($0.0)".lowercased()).inserted && !$0.0.isEmpty }
    }

    private static func search(_ query: (title: String, artist: String)) async -> NSImage? {
        let key = "\(query.artist)|\(query.title)".lowercased()
        if let cached = cache.object(forKey: key as NSString) { return cached }
        if misses.contains(key) || query.title.isEmpty { return nil }
        // If the artist is unknown, only try with long, exact titles.
        if query.artist.isEmpty && words(query.title).count < 2 { return nil }
        var components = URLComponents(string: "https://itunes.apple.com/search")!
        components.queryItems = [
            URLQueryItem(name: "term", value: "\(query.artist) \(query.title)".trimmingCharacters(in: .whitespaces)),
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "8"),
        ]
        guard let url = components.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let response = try? JSONDecoder().decode(SearchResponse.self, from: data) else {
            return nil
        }
        let wanted = words(query.title)
        let best = response.results
            .compactMap { result -> (Result, Double)? in
                let found = words(result.trackName ?? "")
                let overlap = wanted.isEmpty ? 0 : Double(wanted.intersection(found).count) / Double(wanted.count)
                let resultArtist = (result.artistName ?? "").lowercased()
                let wantedArtist = query.artist.lowercased()
                if wantedArtist.isEmpty {
                    guard overlap >= 1 else { return nil }
                } else {
                    guard overlap >= 0.6,
                          resultArtist.contains(wantedArtist) || wantedArtist.contains(resultArtist) else { return nil }
                }
                // Prefer short, exact titles ("Little Dark Age" > "Little Dark Age (Remix)").
                return (result, overlap - Double(found.subtracting(wanted).count) * 0.05)
            }
            .max { $0.1 < $1.1 }?.0
        guard let artworkURL = best?.artworkUrl100?.replacingOccurrences(of: "100x100bb", with: "600x600bb"),
              let imageURL = URL(string: artworkURL),
              let (imageData, _) = try? await URLSession.shared.data(from: imageURL),
              let image = NSImage(data: imageData) else {
            misses.insert(key)
            logger.info("no artwork for \(key, privacy: .public)")
            return nil
        }
        cache.setObject(image, forKey: key as NSString)
        let match = "\(best?.artistName ?? "?") - \(best?.trackName ?? "?")"
        logger.info("artwork found for \(key, privacy: .public): \(match, privacy: .public)")
        lastMatch = match
        return image
    }

    /// Strips suffixes such as "(Official Video)", "[4K]", "ft. …" from YouTube titles.
    static func cleanTitle(_ title: String) -> String {
        var title = title
        let patterns = [#"\([^)]*\)"#, #"\[[^\]]*\]"#, #"(?i)\b(official|lyrics?|video|audio|hd|4k|mv|visualizer)\b"#,
                        #"(?i)\s(ft\.?|feat\.?)\s.*$"#, #"\|.*$"#]
        for pattern in patterns {
            title = title.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        return trim(title.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression))
    }

    static func cleanArtist(_ artist: String) -> String {
        trim(artist.replacingOccurrences(of: #"(?i)\s*-\s*topic$|vevo$"#, with: "", options: .regularExpression))
    }

    private static func trim(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "-–—|,.")))
    }

    private static func words(_ text: String) -> Set<String> {
        Set(text.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count > 1 })
    }

    private struct SearchResponse: Decodable { let results: [Result] }
    private struct Result: Decodable {
        let trackName: String?
        let artistName: String?
        let artworkUrl100: String?
    }
}
