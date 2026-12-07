import Foundation
import Observation
import OSLog

/// Claude Code and Codex session logs on this Mac, summed into tokens and
/// API-equivalent cost by day, model and project. Logs are only read, never sent anywhere. Only the totals are kept in the cache.
@Observable
final class AICostService {
    static let shared = AICostService()
    /// The selection ID of this page in the AI tab.
    static let selectionID = "cost"

    enum Range: Int, CaseIterable, Identifiable {
        case today = 1, week = 7, month = 30
        var id: Int { rawValue }
        var title: String {
            switch self {
            case .today: String(localized: "Today")
            case .week: String(localized: "7 Days")
            case .month: String(localized: "30 Days")
            }
        }
    }

    struct Line: Identifiable {
        let id: String
        let name: String
        let cost: Double
        let tokens: Int
        /// Items with unknown pricing (e.g. Codex).
        let priced: Bool
    }

    struct Summary {
        var cost: Double = 0
        var tokens = 0
        var unpricedTokens = 0
        var models: [Line] = []
        var projects: [Line] = []
        /// Daily cost, oldest to newest.
        var days: [(day: String, cost: Double)] = []
    }

    var range: Range = .week
    private(set) var buckets: [CostBucket] = []
    private(set) var scanning = false
    private(set) var lastScan: Date?

    @ObservationIgnored private var previewing = false
    private let logger = Logger(subsystem: AppIdentity.subsystem, category: "AIUsage")

    var summary: Summary { Self.summarize(buckets, range: range) }

    /// When the tab opens: at most once a minute, in the background, reads only new lines.
    func refreshIfNeeded() {
        guard !previewing, !scanning, lastScan.map({ Date.now.timeIntervalSince($0) > 60 }) ?? true else { return }
        scanning = true
        Task.detached(priority: .utility) {
            let started = Date.now
            let result = CostScanner().scan()
            await MainActor.run {
                let service = AICostService.shared
                service.buckets = result
                service.scanning = false
                service.lastScan = .now
                service.logger.notice("cost scan: \(result.count, privacy: .public) buckets in \(Date.now.timeIntervalSince(started), format: .fixed(precision: 1), privacy: .public) s")
            }
        }
    }

    private static func summarize(_ buckets: [CostBucket], range: Range) -> Summary {
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .day, value: -(range.rawValue - 1), to: calendar.startOfDay(for: .now)) ?? .now
        let cutoff = CostScanner.dayString(start)
        var summary = Summary()
        var models: [String: (cost: Double, tokens: Int, priced: Bool)] = [:]
        var projects: [String: (cost: Double, tokens: Int)] = [:]
        var days: [String: Double] = [:]
        for bucket in buckets where bucket.day >= cutoff {
            let tokens = bucket.input + bucket.output + bucket.cacheWrite + bucket.cacheRead
            summary.tokens += tokens
            summary.cost += bucket.cost ?? 0
            if bucket.cost == nil { summary.unpricedTokens += tokens }
            let name = bucket.source == "codex" ? "Codex · \(bucket.model)" : ModelPricing.displayName(bucket.model)
            let model = models[name] ?? (0, 0, true)
            models[name] = (model.cost + (bucket.cost ?? 0), model.tokens + tokens, model.priced && bucket.cost != nil)
            let project = projects[bucket.project] ?? (0, 0)
            projects[bucket.project] = (project.cost + (bucket.cost ?? 0), project.tokens + tokens)
            days[bucket.day, default: 0] += bucket.cost ?? 0
        }
        summary.models = models.map { Line(id: $0.key, name: $0.key, cost: $0.value.cost, tokens: $0.value.tokens, priced: $0.value.priced) }
            .sorted { ($0.cost, $0.tokens) > ($1.cost, $1.tokens) }
        summary.projects = projects.map { Line(id: $0.key, name: $0.key, cost: $0.value.cost, tokens: $0.value.tokens, priced: true) }
            .sorted { ($0.cost, $0.tokens) > ($1.cost, $1.tokens) }
        summary.days = (0..<range.rawValue).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: start).map { CostScanner.dayString($0) }
        }.map { ($0, days[$0] ?? 0) }
        return summary
    }

    func loadPreview() {
        previewing = true
        let calendar = Calendar.current
        var buckets: [CostBucket] = []
        let projects = ["benek", "website", "api", "mobile-app"]
        for offset in 0..<30 {
            let day = CostScanner.dayString(calendar.date(byAdding: .day, value: -offset, to: .now)!)
            for (index, project) in projects.enumerated() {
                let scale = Double((offset * 7 + index * 3) % 11 + 1)
                buckets.append(CostBucket(source: "claude", day: day, model: index == 3 ? "claude-sonnet-5-5" : "claude-opus-5-5",
                                          project: project, input: 20_000, output: Int(scale * 9_000),
                                          cacheWrite: Int(scale * 60_000), cacheRead: Int(scale * 900_000), cost: scale * 1.7 / Double(index + 1)))
            }
            buckets.append(CostBucket(source: "codex", day: day, model: "gpt-6.1-sol", project: "benek",
                                      input: 40_000, output: 8_000, cacheWrite: 0, cacheRead: 300_000, cost: nil))
        }
        self.buckets = buckets
        lastScan = .now
    }
}

/// Total for one day × model × project.
nonisolated struct CostBucket: Codable, Sendable {
    var source: String
    var day: String
    var model: String
    var project: String
    var input: Int
    var output: Int
    var cacheWrite: Int
    var cacheRead: Int
    /// Dollars; nil for models with unknown pricing.
    var cost: Double?

    var key: String { "\(source)|\(day)|\(model)|\(project)" }
}

/// Scanner that resumes reading the log files where it left off. The first scan can be large (many GB); later ones read only appended lines.
nonisolated struct CostScanner {
    private struct FileState: Codable {
        var offset: UInt64
        /// Codex: the session's last total (input, cached input, output) and its model.
        var codexTotals: [Int]?
        var codexModel: String?
        var codexProject: String?
    }

    private struct Cache: Codable {
        var version = 1
        var files: [String: FileState] = [:]
        var buckets: [String: CostBucket] = [:]
        /// Digests of message IDs, so the same reply is not counted again across several lines (or in a resumed session).
        var seen: Set<UInt64> = []
    }

    private static var cacheURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("\(AppIdentity.name)/ai-cost-cache.json")
    }

    private static var cacheVersion: Int { 1 }

    func scan() -> [CostBucket] {
        var cache = (try? Data(contentsOf: Self.cacheURL)).flatMap { try? JSONDecoder().decode(Cache.self, from: $0) } ?? Cache()
        if cache.version != Self.cacheVersion { cache = Cache() }
        let home = FileManager.default.homeDirectoryForCurrentUser
        var changed = false

        let claudeRoots = ((try? FileManager.default.contentsOfDirectory(at: home, includingPropertiesForKeys: nil, options: [])) ?? [])
            .filter { $0.lastPathComponent.hasPrefix(".claude") }
            .map { $0.appendingPathComponent("projects") }
        for file in claudeRoots.flatMap(Self.jsonlFiles) {
            changed = read(file, cache: &cache) { line, state, cache in parseClaude(line, cache: &cache) } || changed
        }
        for file in Self.jsonlFiles(in: home.appendingPathComponent(".codex/sessions")) {
            changed = read(file, cache: &cache) { line, state, cache in parseCodex(line, state: &state, cache: &cache) } || changed
        }

        if changed, let data = try? JSONEncoder().encode(cache) {
            try? FileManager.default.createDirectory(at: Self.cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: Self.cacheURL, options: .atomic)
        }
        return Array(cache.buckets.values)
    }

    private static func jsonlFiles(in root: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey]) else { return [] }
        return enumerator.compactMap { $0 as? URL }.filter { $0.pathExtension == "jsonl" }
    }

    /// Processes the file's new complete lines; true if anything changed.
    private func read(_ url: URL, cache: inout Cache,
                      handle line: (Data, inout FileState, inout Cache) -> Void) -> Bool {
        let path = url.path
        guard let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.uint64Value else { return false }
        var state = cache.files[path] ?? FileState(offset: 0)
        // If the file shrank it was rewritten; read from the start (duplicates are filtered out via `seen`).
        if size < state.offset { state = FileState(offset: 0) }
        guard size > state.offset, let file = FileHandle(forReadingAtPath: path) else { return false }
        defer { try? file.close() }
        try? file.seek(toOffset: state.offset)

        var pending = Data()
        let newline = UInt8(ascii: "\n")
        while let chunk = try? file.read(upToCount: 8 << 20), !chunk.isEmpty {
            pending.append(chunk)
            var start = pending.startIndex
            while let end = pending[start...].firstIndex(of: newline) {
                line(pending[start..<end], &state, &cache)
                state.offset += UInt64(end - start + 1)
                start = end + 1
            }
            pending = Data(pending[start...])
        }
        // A partial last line is read on the next scan.
        cache.files[path] = state
        return true
    }

    private static let usageMarker = Data(#""usage""#.utf8)
    private static let tokenCountMarker = Data(#""token_count""#.utf8)
    private static let turnContextMarker = Data(#""turn_context""#.utf8)

    private func parseClaude(_ line: Data, cache: inout Cache) {
        guard line.range(of: Self.usageMarker) != nil,
              let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              object["type"] as? String == "assistant",
              let message = object["message"] as? [String: Any],
              let usage = message["usage"] as? [String: Any],
              let model = message["model"] as? String, model.hasPrefix("claude") else { return }
        let identity = "\(message["id"] as? String ?? "")|\(object["requestId"] as? String ?? "")"
        guard identity != "|", cache.seen.insert(Self.hash(identity)).inserted else { return }
        guard let timestamp = object["timestamp"] as? String, let date = Self.date(timestamp) else { return }

        let input = usage["input_tokens"] as? Int ?? 0
        let output = usage["output_tokens"] as? Int ?? 0
        let read = usage["cache_read_input_tokens"] as? Int ?? 0
        let creation = usage["cache_creation_input_tokens"] as? Int ?? 0
        let detail = usage["cache_creation"] as? [String: Any]
        let write1h = detail?["ephemeral_1h_input_tokens"] as? Int ?? 0
        let write5m = detail == nil ? creation : (detail?["ephemeral_5m_input_tokens"] as? Int ?? 0)
        let fast = usage["speed"] as? String == "fast"
        let cost = ModelPricing.cost(model: model, input: input, output: output, write5m: write5m, write1h: write1h, read: read, fast: fast)
        let project = (object["cwd"] as? String).map { URL(fileURLWithPath: $0).lastPathComponent } ?? "—"
        add(CostBucket(source: "claude", day: Self.dayString(date), model: model, project: project,
                       input: input, output: output, cacheWrite: write5m + write1h, cacheRead: read, cost: cost), to: &cache)
    }

    /// After each reply Codex writes the session's cumulative total; the difference is added to that day. Tokens only, since the price is unknown.
    private func parseCodex(_ line: Data, state: inout FileState, cache: inout Cache) {
        if line.range(of: Self.turnContextMarker) != nil,
           let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
           object["type"] as? String == "turn_context",
           let payload = object["payload"] as? [String: Any] {
            if let model = payload["model"] as? String { state.codexModel = model }
            if let cwd = payload["cwd"] as? String { state.codexProject = URL(fileURLWithPath: cwd).lastPathComponent }
            return
        }
        guard line.range(of: Self.tokenCountMarker) != nil,
              let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let payload = object["payload"] as? [String: Any], payload["type"] as? String == "token_count",
              let total = (payload["info"] as? [String: Any])?["total_token_usage"] as? [String: Any],
              let timestamp = object["timestamp"] as? String, let date = Self.date(timestamp) else { return }
        let current = [total["input_tokens"] as? Int ?? 0, total["cached_input_tokens"] as? Int ?? 0, total["output_tokens"] as? Int ?? 0]
        let previous = state.codexTotals ?? [0, 0, 0]
        state.codexTotals = current
        let delta = zip(current, previous).map { max(0, $0 - $1) }
        guard delta.contains(where: { $0 > 0 }) else { return }
        add(CostBucket(source: "codex", day: Self.dayString(date), model: state.codexModel ?? "codex",
                       project: state.codexProject ?? "Codex",
                       input: max(0, delta[0] - delta[1]), output: delta[2], cacheWrite: 0, cacheRead: delta[1], cost: nil), to: &cache)
    }

    private func add(_ bucket: CostBucket, to cache: inout Cache) {
        guard var existing = cache.buckets[bucket.key] else { cache.buckets[bucket.key] = bucket; return }
        existing.input += bucket.input
        existing.output += bucket.output
        existing.cacheWrite += bucket.cacheWrite
        existing.cacheRead += bucket.cacheRead
        if let cost = bucket.cost { existing.cost = (existing.cost ?? 0) + cost }
        cache.buckets[bucket.key] = existing
    }

    /// FNV-1a; Swift's randomly seeded `hashValue` is not used so the persistent cache stays stable.
    private static func hash(_ text: String) -> UInt64 {
        var value: UInt64 = 0xcbf29ce484222325
        for byte in text.utf8 { value = (value ^ UInt64(byte)) &* 0x100000001b3 }
        return value
    }

    private static func date(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }

    static func dayString(_ date: Date) -> String {
        let components = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", components.year ?? 0, components.month ?? 0, components.day ?? 0)
    }
}

/// Anthropic API list prices ($ / million tokens). Cache write: 5 min 1.25×, 1 h 2× input; fast mode 2×.
nonisolated enum ModelPricing {
    private static let table: [(prefix: String, input: Double, output: Double, read: Double)] = [
        ("claude-fable-5-1", 10, 50, 0.25), ("claude-mythos-5-1", 10, 50, 0.25),
        ("claude-fable-5", 10, 50, 1), ("claude-mythos-5", 10, 50, 1),
        ("claude-opus-5-5", 4, 20, 0.2), ("claude-opus-5", 5, 25, 0.5),
        ("claude-opus-4-8", 5, 25, 0.5), ("claude-opus-4-7", 5, 25, 0.5), ("claude-opus-4-6", 5, 25, 0.5), ("claude-opus-4-5", 5, 25, 0.5),
        ("claude-opus-4", 15, 75, 1.5),
        ("claude-sonnet-5-5", 2, 10, 0.2), ("claude-sonnet-5", 2, 10, 0.2), ("claude-sonnet-4", 3, 15, 0.3),
        ("claude-haiku-5-5", 0.1, 0.5, 0.01), ("claude-haiku-4-5", 1, 5, 0.1), ("claude-3-5-haiku", 0.8, 4, 0.08),
    ]

    static func cost(model: String, input: Int, output: Int, write5m: Int, write1h: Int, read: Int, fast: Bool) -> Double? {
        guard let rate = table.first(where: { model.hasPrefix($0.prefix) }) else { return nil }
        let dollars = (Double(input) * rate.input + Double(write5m) * rate.input * 1.25 + Double(write1h) * rate.input * 2
                       + Double(read) * rate.read + Double(output) * rate.output) / 1_000_000
        return fast ? dollars * 2 : dollars
    }

    /// claude-opus-5-5 → "Opus 5.5", claude-haiku-4-5-20251001 → "Haiku 4.5".
    static func displayName(_ model: String) -> String {
        guard model.hasPrefix("claude-") else { return model }
        let parts = String(model.dropFirst("claude-".count)).components(separatedBy: "-")
            .filter { !($0.count == 8 && $0.allSatisfy(\.isNumber)) }
        guard let family = parts.first(where: { !$0.allSatisfy(\.isNumber) }) else { return model }
        let version = parts.filter { $0.allSatisfy(\.isNumber) }.joined(separator: ".")
        return family.prefix(1).uppercased() + String(family.dropFirst()) + (version.isEmpty ? "" : " " + version)
    }
}
