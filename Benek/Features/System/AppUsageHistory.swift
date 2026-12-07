import AppKit
import Observation
import os

/// How much each app used over time: CPU time, energy and disk writes, measured once a minute and kept for 24 hours.
/// The System tab ranks apps over the last hour or today with it; AI tools read it through get_status.
/// One measurement reads each process's counters once (about the cost of opening the Activity Monitor list once).
@Observable
final class AppUsageHistory {
    static let shared = AppUsageHistory()
    static let interval: TimeInterval = 60
    static let keep: TimeInterval = 24 * 3600

    /// One app's use within one minute.
    struct Use: Codable, Equatable {
        var cpu: Double = 0 // seconds of CPU time
        var energy: Double = 0 // joules
        var written: Double = 0 // bytes written to disk
    }

    struct Bucket: Codable, Equatable {
        let start: Date
        var apps: [String: Use]
    }

    /// An app's total over a period, for the ranking.
    struct Total: Identifiable, Equatable {
        let id: String
        let name: String
        let cpuSeconds: Double
        let energy: Double
        let written: Double
        /// Part of all energy used by apps in the period (0…1).
        let energyShare: Double
        /// Average CPU over the period, as a percentage of one core.
        let averageCPU: Double
        var isApp: Bool { id.hasSuffix(".app") }
    }

    private(set) var buckets: [Bucket] = []

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var last: [pid_t: (cpu: UInt64, energy: UInt64, written: UInt64)] = [:]
    @ObservationIgnored private var lastSample: Date?
    @ObservationIgnored private var owners: [pid_t: String] = [:]
    @ObservationIgnored private var names: [String: String] = [:]
    @ObservationIgnored private var unsaved = 0
    @ObservationIgnored private var isPreview = false
    @ObservationIgnored private let timebase: (numer: UInt64, denom: UInt64) = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return (UInt64(info.numer), UInt64(max(info.denom, 1)))
    }()
    private let logger = Logger(subsystem: AppIdentity.subsystem, category: "usage")

    private static var fileURL: URL { AppIdentity.supportDirectory.appendingPathComponent("AppUsage.json") }

    // MARK: - Schedule

    /// Measures while the System tab is on; also called when that setting changes.
    func reschedule() {
        guard !isPreview else { return }
        let wanted = AppSettings.shared.systemStatsEnabled
        if wanted, timer == nil {
            if buckets.isEmpty { load() }
            sample()
            let timer = Timer(timeInterval: Self.interval, repeats: true) { _ in
                MainActor.assumeIsolated { AppUsageHistory.shared.sample() }
            }
            timer.tolerance = 10
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        } else if !wanted, let timer {
            timer.invalidate()
            self.timer = nil
            last = [:]
            lastSample = nil
            save()
        }
    }

    /// Forgets everything measured so far.
    func clear() {
        buckets = []
        try? FileManager.default.removeItem(at: Self.fileURL)
    }

    // MARK: - Reading

    /// Apps ranked by energy used since the given time (CPU time when energy isn't reported).
    func ranking(since start: Date, limit: Int = 12) -> [Total] {
        var sums: [String: Use] = [:]
        for bucket in buckets where bucket.start >= start {
            for (owner, use) in bucket.apps {
                sums[owner, default: Use()].cpu += use.cpu
                sums[owner, default: Use()].energy += use.energy
                sums[owner, default: Use()].written += use.written
            }
        }
        let totalEnergy = sums.values.reduce(0) { $0 + $1.energy }
        let seconds = max(Self.interval, Date.now.timeIntervalSince(max(start, buckets.first?.start ?? start)))
        let useEnergy = totalEnergy > 0
        return sums.map { owner, use in
            Total(id: owner, name: name(for: owner), cpuSeconds: use.cpu, energy: use.energy, written: use.written,
                  energyShare: useEnergy ? use.energy / totalEnergy : 0, averageCPU: use.cpu / seconds * 100)
        }
        .filter { $0.cpuSeconds >= 0.5 || $0.energy > 0 }
        .sorted { useEnergy ? $0.energy > $1.energy : $0.cpuSeconds > $1.cpuSeconds }
        .prefix(limit)
        .map { $0 }
    }

    /// Total CPU use of all apps per time slot since the given time (for the chart), in percent of one core.
    func timeline(since start: Date, slots: Int) -> [Double] {
        let span = Date.now.timeIntervalSince(start)
        guard slots > 0, span > 0 else { return [] }
        var values = [Double](repeating: 0, count: slots)
        var counts = [Int](repeating: 0, count: slots)
        for bucket in buckets where bucket.start >= start {
            let index = min(slots - 1, Int(bucket.start.timeIntervalSince(start) / span * Double(slots)))
            values[index] += bucket.apps.values.reduce(0) { $0 + $1.cpu } / Self.interval * 100
            counts[index] += 1
        }
        return zip(values, counts).map { $1 > 0 ? $0 / Double($1) : -1 }
    }

    /// Since when there is data (the first measurement after the System tab was turned on).
    var recordingSince: Date? { buckets.first?.start }

    // MARK: - Measuring

    private func sample() {
        let now = Date.now
        var pids = [pid_t](repeating: 0, count: 4096)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        guard count > 0 else { return }
        var current: [pid_t: (cpu: UInt64, energy: UInt64, written: UInt64)] = [:]
        var minute: [String: Use] = [:]
        let ownPath = Bundle.main.bundlePath
        for pid in pids.prefix(count) where pid > 0 {
            var info = rusage_info_v6()
            let result = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V6, $0) }
            }
            guard result == 0 else { continue }
            let cpu = (info.ri_user_time + info.ri_system_time) * timebase.numer / timebase.denom
            let energy = info.ri_energy_nj > 0 ? info.ri_energy_nj : info.ri_billed_energy
            let reading = (cpu: cpu, energy: energy, written: info.ri_diskio_byteswritten)
            current[pid] = reading
            // Processes that started since the last reading count from zero; their earlier use is unknown.
            guard let before = last[pid], lastSample != nil, let owner = owner(of: pid), owner != ownPath else { continue }
            var use = minute[owner, default: Use()]
            if reading.cpu > before.cpu { use.cpu += Double(reading.cpu - before.cpu) / 1e9 }
            if reading.energy > before.energy { use.energy += Double(reading.energy - before.energy) / 1e9 }
            if reading.written > before.written { use.written += Double(reading.written - before.written) }
            minute[owner] = use
        }
        let hadBaseline = lastSample != nil
        last = current
        owners = owners.filter { current[$0.key] != nil }
        defer { lastSample = now }
        // After sleep the gap holds hours of use; it is dropped instead of being put in one minute.
        guard hadBaseline, let lastSample, now.timeIntervalSince(lastSample) < Self.interval * 3 else { return }
        let kept = minute.filter { $0.value.cpu >= 0.05 || $0.value.energy > 0.05 }
        buckets.append(Bucket(start: lastSample, apps: kept))
        let cutoff = now.addingTimeInterval(-Self.keep)
        if let first = buckets.firstIndex(where: { $0.start >= cutoff }), first > 0 { buckets.removeFirst(first) }
        unsaved += 1
        if unsaved >= 15 { save() }
    }

    /// Helper processes count toward their app: the first .app bundle in the path.
    private func owner(of pid: pid_t) -> String? {
        if let cached = owners[pid] { return cached }
        var buffer = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        let path = String(cString: buffer)
        let owner = path.range(of: ".app/").map { String(path[..<$0.lowerBound]) + ".app" } ?? path
        owners[pid] = owner
        return owner
    }

    func name(for owner: String) -> String {
        if let cached = names[owner] { return cached }
        let url = URL(fileURLWithPath: owner)
        let name = url.pathExtension == "app"
            ? FileManager.default.displayName(atPath: owner).replacingOccurrences(of: ".app", with: "")
            : url.lastPathComponent
        names[owner] = name
        return name
    }

    // MARK: - Storage

    /// On disk, app paths are listed once and each minute refers to them by number (a day is a few hundred KB).
    private struct Saved: Codable {
        var owners: [String]
        /// Start of the minute (seconds since 2001), then per app: owner index, CPU ms, energy mJ, KB written.
        var minutes: [Minute]

        struct Minute: Codable {
            let t: Int
            let u: [[Int]]
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: Self.fileURL), let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        let cutoff = Date.now.addingTimeInterval(-Self.keep)
        buckets = saved.minutes.compactMap { minute in
            let start = Date(timeIntervalSinceReferenceDate: TimeInterval(minute.t))
            guard start >= cutoff else { return nil }
            var apps: [String: Use] = [:]
            for row in minute.u where row.count == 4 && saved.owners.indices.contains(row[0]) {
                apps[saved.owners[row[0]]] = Use(cpu: Double(row[1]) / 1000, energy: Double(row[2]) / 1000, written: Double(row[3]) * 1024)
            }
            return Bucket(start: start, apps: apps)
        }
    }

    func save() {
        guard !isPreview else { return }
        unsaved = 0
        var owners: [String] = []
        var index: [String: Int] = [:]
        let minutes = buckets.map { bucket in
            Saved.Minute(t: Int(bucket.start.timeIntervalSinceReferenceDate), u: bucket.apps.map { owner, use in
                let number = index[owner] ?? {
                    owners.append(owner)
                    index[owner] = owners.count - 1
                    return owners.count - 1
                }()
                return [number, Int((use.cpu * 1000).rounded()), Int((use.energy * 1000).rounded()), Int((use.written / 1024).rounded())]
            })
        }
        do {
            let data = try JSONEncoder().encode(Saved(owners: owners, minutes: minutes))
            try data.write(to: Self.fileURL, options: .atomic)
        } catch {
            logger.error("save failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Preview

    /// Made-up day of use for preview rendering (`--render-previews`).
    func loadPreview() {
        isPreview = true
        let apps: [(String, Double, Double)] = [
            ("/Applications/Xcode.app", 9, 30), ("/Applications/Safari.app", 4, 12), ("/Applications/Slack.app", 2.2, 7),
            ("/Applications/Spotify.app", 1.1, 4), ("/Applications/Figma.app", 3, 9), ("/usr/local/bin/node", 2.5, 5),
            ("/System/Applications/Mail.app", 0.4, 1.2),
        ]
        let now = Date.now
        buckets = (0..<(24 * 60)).map { index in
            let start = now.addingTimeInterval(Double(index - 24 * 60) * Self.interval)
            let hour = Calendar.current.component(.hour, from: start)
            let active = (9...12).contains(hour) || (14...19).contains(hour) ? 1.0 : 0.12
            let wave = 0.6 + 0.4 * sin(Double(index) / 37)
            var map: [String: Use] = [:]
            for (owner, cpu, energy) in apps {
                map[owner] = Use(cpu: cpu * active * wave, energy: energy * active * wave, written: 40_000 * cpu * active)
            }
            return Bucket(start: start, apps: map)
        }
    }
}
