import AppKit
import CoreWLAN
import Darwin
import IOKit
import Observation
import SwiftUI

/// CPU, GPU, memory, network, disk and app usage.
/// Frequent and detailed while the System tab is open; sparse samples if the closed-notch indicator or warnings are on.
@Observable
final class SystemStats {
    static let shared = SystemStats()

    enum Section: String, CaseIterable, Identifiable {
        case cpu, memory, network, disk, apps, sound, display
        var id: String { rawValue }
    }

    enum AppSort { case cpu, memory }
    enum Pressure { case normal, warning, critical }

    struct AppUsage: Identifiable, Equatable {
        /// App bundle or executable path (helper processes are grouped under the main app).
        let id: String
        let name: String
        /// In terms of a single core's percentage (like Activity Monitor; can exceed 100).
        let cpu: Double
        let memory: UInt64
        var isApp: Bool { id.hasSuffix(".app") }
    }

    struct MemoryBreakdown: Equatable {
        var app: UInt64 = 0
        var wired: UInt64 = 0
        var compressed: UInt64 = 0
        var cached: UInt64 = 0
        var free: UInt64 = 0
        var swap: UInt64 = 0
        var used: UInt64 { app + wired + compressed }
    }

    struct Volume: Identifiable, Equatable {
        let id: URL
        let name: String
        let free: Int64
        let total: Int64
        let ejectable: Bool
    }

    struct Alert: Equatable {
        let symbol: String
        let title: String
        let detail: String
        let section: Section
    }

    /// Section selected in the System tab (clicking a warning opens the relevant section).
    var section: Section = .cpu
    var appSort: AppSort = .cpu { didSet { sortApps() } }

    private(set) var cpu: Double = 0
    private(set) var cpuUser: Double = 0
    private(set) var cpuSystem: Double = 0
    private(set) var cores: [Double] = []
    private(set) var gpu: Double?
    private(set) var loadAverage: [Double] = []
    private(set) var memory = MemoryBreakdown()
    let memoryTotal = ProcessInfo.processInfo.physicalMemory
    private(set) var pressure: Pressure = .normal
    /// Bytes/second.
    private(set) var download: Double = 0
    private(set) var upload: Double = 0
    /// Total through physical interfaces since boot.
    private(set) var totalIn: UInt64 = 0
    private(set) var totalOut: UInt64 = 0
    private(set) var interfaceName: String?
    private(set) var interfaceKind: String?
    private(set) var localAddress: String?
    private(set) var diskFree: Int64 = 0
    private(set) var diskTotal: Int64 = 0
    private(set) var diskRead: Double = 0
    private(set) var diskWrite: Double = 0
    private(set) var volumes: [Volume] = []
    private(set) var apps: [AppUsage] = []
    private(set) var alert: Alert?

    /// Recent samples (newest last), for line charts.
    private(set) var cpuHistory: [Double] = []
    private(set) var gpuHistory: [Double] = []
    private(set) var memoryHistory: [Double] = []
    private(set) var downloadHistory: [Double] = []
    private(set) var uploadHistory: [Double] = []
    static let historyLength = 40

    var memoryFraction: Double { memoryTotal > 0 ? Double(memory.used) / Double(memoryTotal) : 0 }
    var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }

    @ObservationIgnored private var pageVisible = false
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var interval: TimeInterval?
    @ObservationIgnored private var lastTicks: (user: UInt64, system: UInt64, idle: UInt64, nice: UInt64)?
    @ObservationIgnored private var lastCoreTicks: [(busy: UInt64, total: UInt64)] = []
    @ObservationIgnored private var lastNetwork: (bytesIn: UInt64, bytesOut: UInt64, at: TimeInterval)?
    @ObservationIgnored private var lastDisk: (read: UInt64, write: UInt64, at: TimeInterval)?
    @ObservationIgnored private var lastDiskSpace: TimeInterval = 0
    @ObservationIgnored private var lastProcessTimes: [pid_t: UInt64] = [:]
    @ObservationIgnored private var lastProcessSample: TimeInterval = 0
    @ObservationIgnored private var owners: [pid_t: String] = [:]
    @ObservationIgnored private var displayNames: [String: String] = [:]
    /// Were processes measured in this sample (if not, `allApps` is stale and is not used for warnings).
    @ObservationIgnored private var processesSampled = false
    @ObservationIgnored private var allApps: [AppUsage] = []
    @ObservationIgnored private var hotSince: [String: TimeInterval] = [:]
    @ObservationIgnored private var lastAlerts: [String: TimeInterval] = [:]
    @ObservationIgnored private var isPreview = false
    @ObservationIgnored private let timebase: (numer: UInt64, denom: UInt64) = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return (UInt64(info.numer), UInt64(max(info.denom, 1)))
    }()

    // MARK: - Sampling schedule

    func setPageVisible(_ visible: Bool) {
        guard !isPreview else { return }
        pageVisible = visible
        reschedule()
    }

    /// Also called when settings change.
    func reschedule() {
        let settings = AppSettings.shared
        let background = settings.systemStatsInNotch || settings.systemAlerts
        let wanted: TimeInterval? = pageVisible ? 1.5 : (background ? 3 : nil)
        let showMeter = settings.systemStatsInNotch
        if LiveActivityCenter.shared.systemStatsActive != showMeter {
            withAnimation(.notchActivity) { LiveActivityCenter.shared.systemStatsActive = showMeter }
        }
        guard wanted != interval else { return }
        interval = wanted
        timer?.invalidate()
        timer = nil
        guard let wanted else { return }
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: wanted, repeats: true) { _ in
            MainActor.assumeIsolated { SystemStats.shared.sample() }
        }
    }

    /// One-off measurement for an AI tool (get_status). If nothing is measuring already, measures twice a second apart,
    /// since CPU use is the difference between two readings.
    func measureOnce() async {
        guard interval == nil, !isPreview else { return }
        sampleCPU()
        sampleProcesses()
        try? await Task.sleep(for: .seconds(1))
        sampleCPU()
        sampleMemory()
        sampleDisk()
        sampleProcesses()
    }

    /// Busiest apps from the last measurement, by CPU or memory.
    func topApps(by sort: AppSort, limit: Int = 8) -> [AppUsage] {
        let sorted = switch sort {
        case .cpu: allApps.sorted { $0.cpu > $1.cpu }
        case .memory: allApps.sorted { $0.memory > $1.memory }
        }
        return Array(sorted.prefix(limit))
    }

    private func sample() {
        let detailed = pageVisible
        sampleCPU()
        if detailed { sampleCores() }
        gpu = Self.gpuUtilization()
        sampleMemory()
        sampleNetwork()
        sampleDisk()
        if detailed {
            sampleDiskIO()
            sampleVolumes()
            sampleInterface()
            var load = [Double](repeating: 0, count: 3)
            if getloadavg(&load, 3) == 3 { loadAverage = load }
        }
        // Processes are measured only while displayed (System tab) or when a "high CPU" warning is possible:
        // if the total load of all cores is not approaching 90% of one core, no app can
        // cross the threshold (90%). A margin is left because the two measurements come from different counters (75%).
        // The first measurement after skipped samples is the average over a longer interval; the next ones return to normal.
        // The first sampling is always done so that the list is full right away when the tab opens.
        let anyAppCouldBeHot = cpu * Double(ProcessInfo.processInfo.activeProcessorCount) >= 0.75
        processesSampled = detailed
            || (AppSettings.shared.systemAlerts && (anyAppCouldBeHot || lastProcessTimes.isEmpty))
        if processesSampled { sampleProcesses() }
        append(cpu, to: &cpuHistory)
        if let gpu { append(gpu, to: &gpuHistory) }
        append(memoryFraction, to: &memoryHistory)
        append(download, to: &downloadHistory)
        append(upload, to: &uploadHistory)
        checkAlerts()
    }

    private func append(_ value: Double, to history: inout [Double]) {
        history.append(value)
        if history.count > Self.historyLength { history.removeFirst(history.count - Self.historyLength) }
    }

    // MARK: - CPU

    private func sampleCPU() {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }
        let ticks = (user: UInt64(info.cpu_ticks.0), system: UInt64(info.cpu_ticks.1),
                     idle: UInt64(info.cpu_ticks.2), nice: UInt64(info.cpu_ticks.3))
        defer { lastTicks = ticks }
        guard let last = lastTicks else { return }
        let user = Double(ticks.user &- last.user + ticks.nice &- last.nice)
        let system = Double(ticks.system &- last.system)
        let idle = Double(ticks.idle &- last.idle)
        let total = user + system + idle
        guard total > 0 else { return }
        cpuUser = user / total
        cpuSystem = system / total
        cpu = cpuUser + cpuSystem
    }

    private func sampleCores() {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount)
                == KERN_SUCCESS, let info else { return }
        defer {
            vm_deallocate(Self.taskPort, vm_address_t(bitPattern: info),
                          vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }
        var ticks: [(busy: UInt64, total: UInt64)] = []
        for core in 0..<Int(cpuCount) {
            let base = Int(CPU_STATE_MAX) * core
            let user = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]))
            let system = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]))
            let nice = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]))
            let idle = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]))
            ticks.append((user + system + nice, user + system + nice + idle))
        }
        defer { lastCoreTicks = ticks }
        guard lastCoreTicks.count == ticks.count else { return }
        cores = zip(ticks, lastCoreTicks).map { now, last in
            let total = now.total &- last.total
            return total > 0 ? Double(now.busy &- last.busy) / Double(total) : 0
        }
    }

    /// Since `mach_task_self_` is considered concurrency-unsafe in Swift 6, it is read once from the symbol.
    private static let taskPort: mach_port_t = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "mach_task_self_") else { return 0 }
        return symbol.load(as: mach_port_t.self)
    }()

    /// Apple Silicon and most GPUs publish a usage percentage in IOAccelerator.
    private static func gpuUtilization() -> Double? {
        var best: Double?
        forEachService(matching: "IOAccelerator") { properties in
            guard let stats = properties["PerformanceStatistics"] as? [String: Any],
                  let value = stats["Device Utilization %"] as? NSNumber else { return }
            best = max(best ?? 0, value.doubleValue / 100)
        }
        return best
    }

    private static func forEachService(matching name: String, _ body: ([String: Any]) -> Void) {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(name), &iterator)
                == KERN_SUCCESS else { return }
        defer { IOObjectRelease(iterator) }
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            var properties: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let dict = properties?.takeRetainedValue() as? [String: Any] else { continue }
            body(dict)
        }
    }

    // MARK: - Memory

    private func sampleMemory() {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }
        let page = UInt64(getpagesize())
        var breakdown = MemoryBreakdown()
        // "Memory Used" in Activity Monitor = app + wired + compressed.
        breakdown.app = (UInt64(stats.internal_page_count) &- UInt64(stats.purgeable_count)) * page
        breakdown.wired = UInt64(stats.wire_count) * page
        breakdown.compressed = UInt64(stats.compressor_page_count) * page
        breakdown.cached = (UInt64(stats.external_page_count) + UInt64(stats.purgeable_count)) * page
        let accounted = breakdown.used + breakdown.cached
        breakdown.free = memoryTotal > accounted ? memoryTotal - accounted : 0

        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 { breakdown.swap = swap.xsu_used }
        memory = breakdown

        var level: Int32 = 0
        size = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 {
            pressure = level >= 4 ? .critical : (level >= 2 ? .warning : .normal)
        }
    }

    // MARK: - Network

    private func sampleNetwork() {
        guard let totals = Self.networkBytes() else { return }
        let now = ProcessInfo.processInfo.systemUptime
        totalIn = totals.0
        totalOut = totals.1
        defer { lastNetwork = (totals.0, totals.1, now) }
        guard let last = lastNetwork, now > last.at else { return }
        let elapsed = now - last.at
        // If the interface is reset, the counter can go backward.
        download = totals.0 >= last.bytesIn ? Double(totals.0 - last.bytesIn) / elapsed : 0
        upload = totals.1 >= last.bytesOut ? Double(totals.1 - last.bytesOut) / elapsed : 0
    }

    /// 64-bit counters of the physical interfaces (en*). Only en* so that VPN (utun) traffic is not counted twice.
    private static func networkBytes() -> (UInt64, UInt64)? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, 6, nil, &length, nil, 0) == 0, length > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, 6, &buffer, &length, nil, 0) == 0 else { return nil }
        var bytesIn: UInt64 = 0
        var bytesOut: UInt64 = 0
        var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
        buffer.withUnsafeBytes { raw in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                guard header.ifm_msglen > 0 else { break }
                if Int32(header.ifm_type) == RTM_IFINFO2,
                   offset + MemoryLayout<if_msghdr2>.size <= length,
                   header.ifm_flags & IFF_LOOPBACK == 0,
                   if_indextoname(UInt32(header.ifm_index), &name) != nil,
                   String(cString: name).hasPrefix("en") {
                    let full = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    bytesIn += full.ifm_data.ifi_ibytes
                    bytesOut += full.ifm_data.ifi_obytes
                }
                offset += Int(header.ifm_msglen)
            }
        }
        return (bytesIn, bytesOut)
    }

    /// First en* interface with a local IPv4 address; the Wi-Fi name is not known without asking permission, only its type is shown.
    private func sampleInterface() {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return }
        defer { freeifaddrs(list) }
        var found: (String, String)?
        var pointer: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = pointer {
            defer { pointer = entry.pointee.ifa_next }
            let name = String(cString: entry.pointee.ifa_name)
            guard name.hasPrefix("en"), let address = entry.pointee.ifa_addr,
                  address.pointee.sa_family == UInt8(AF_INET),
                  entry.pointee.ifa_flags & UInt32(IFF_UP) != 0 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count),
                              nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let ip = String(cString: host)
            guard !ip.hasPrefix("169.254") else { continue }
            if found == nil || name < found!.0 { found = (name, ip) }
        }
        interfaceName = found?.0
        localAddress = found?.1
        if let name = found?.0 {
            interfaceKind = CWWiFiClient.shared().interface()?.interfaceName == name ? "Wi-Fi" : "Ethernet"
        } else {
            interfaceKind = nil
        }
    }

    // MARK: - Disk

    private func sampleDisk() {
        // The free-space query is expensive (CacheDelete, ~40 ms) and does not change often. While the tab is closed it is needed only
        // for the "disk almost full" warning; then it is asked even more rarely.
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastDiskSpace > (pageVisible ? 30 : 120) || diskTotal == 0 else { return }
        lastDiskSpace = now
        let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey,
        ])
        diskFree = values?.volumeAvailableCapacityForImportantUsage ?? 0
        diskTotal = Int64(values?.volumeTotalCapacity ?? 0)
    }

    private func sampleDiskIO() {
        var read: UInt64 = 0
        var write: UInt64 = 0
        Self.forEachService(matching: "IOBlockStorageDriver") { properties in
            guard let stats = properties["Statistics"] as? [String: Any] else { return }
            read += (stats["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
            write += (stats["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
        }
        let now = ProcessInfo.processInfo.systemUptime
        defer { lastDisk = (read, write, now) }
        guard let last = lastDisk, now > last.at else { return }
        diskRead = read >= last.read ? Double(read - last.read) / (now - last.at) : 0
        diskWrite = write >= last.write ? Double(write - last.write) / (now - last.at) : 0
    }

    private func sampleVolumes() {
        let keys: [URLResourceKey] = [.volumeLocalizedNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey,
                                      .volumeAvailableCapacityForImportantUsageKey, .volumeIsLocalKey,
                                      .volumeIsEjectableKey, .volumeIsRootFileSystemKey, .volumeIsBrowsableKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys,
                                                         options: [.skipHiddenVolumes]) ?? []
        volumes = urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.volumeIsLocal == true, values.volumeIsBrowsable != false,
                  let total = values.volumeTotalCapacity, total > 0 else { return nil }
            let root = values.volumeIsRootFileSystem == true
            let free = root ? (values.volumeAvailableCapacityForImportantUsage ?? 0)
                            : Int64(values.volumeAvailableCapacity ?? 0)
            return Volume(id: url, name: values.volumeLocalizedName ?? url.lastPathComponent, free: free,
                          total: Int64(total), ejectable: values.volumeIsEjectable == true && !root)
        }
    }

    func eject(_ volume: Volume) {
        Task.detached {
            try? NSWorkspace.shared.unmountAndEjectDevice(at: volume.id)
            await MainActor.run { SystemStats.shared.sampleVolumes() }
        }
    }

    // MARK: - Apps

    /// The user's processes (root processes need permission), grouped by app bundle.
    private func sampleProcesses() {
        let now = ProcessInfo.processInfo.systemUptime
        var pids = [pid_t](repeating: 0, count: 4096)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        guard count > 0 else { return }
        var times: [pid_t: UInt64] = [:]
        var cpuByOwner: [String: UInt64] = [:]
        var memoryByOwner: [String: UInt64] = [:]
        for pid in pids.prefix(count) where pid > 0 {
            var info = rusage_info_v2()
            let result = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V2, $0)
                }
            }
            guard result == 0, let owner = owner(of: pid) else { continue }
            // On Apple Silicon, times are in mach time units.
            let total = (info.ri_user_time + info.ri_system_time) * timebase.numer / timebase.denom
            times[pid] = total
            memoryByOwner[owner, default: 0] += info.ri_phys_footprint
            if let last = lastProcessTimes[pid], total > last {
                cpuByOwner[owner, default: 0] += total - last
            }
        }
        let elapsed = now - lastProcessSample
        let hasBaseline = !lastProcessTimes.isEmpty
        lastProcessTimes = times
        lastProcessSample = now
        owners = owners.filter { times[$0.key] != nil }
        guard hasBaseline, elapsed > 0 else { return }
        let ownPath = Bundle.main.bundlePath
        allApps = memoryByOwner.compactMap { owner, memory in
            guard owner != ownPath else { return nil }
            return AppUsage(id: owner, name: displayName(for: owner),
                            cpu: Double(cpuByOwner[owner] ?? 0) / (elapsed * 1e9) * 100, memory: memory)
        }
        sortApps()
    }

    private func sortApps() {
        let sorted = switch appSort {
        case .cpu: allApps.sorted { $0.cpu > $1.cpu }
        case .memory: allApps.sorted { $0.memory > $1.memory }
        }
        apps = Array(sorted.prefix(12))
    }

    /// Helper processes are attached to the main app: the first .app bundle in the path.
    private func owner(of pid: pid_t) -> String? {
        if let cached = owners[pid] { return cached }
        var buffer = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        let path = String(cString: buffer)
        let owner = path.range(of: ".app/").map { String(path[..<$0.lowerBound]) + ".app" } ?? path
        owners[pid] = owner
        return owner
    }

    /// The display name is read from the file system (a few system calls per app); it is cached
    /// so it is not asked hundreds of times at every sampling.
    private func displayName(for owner: String) -> String {
        if let cached = displayNames[owner] { return cached }
        let url = URL(fileURLWithPath: owner)
        let name = url.pathExtension == "app"
            ? FileManager.default.displayName(atPath: owner).replacingOccurrences(of: ".app", with: "")
            : url.lastPathComponent
        if displayNames.count > 2000 { displayNames.removeAll() }
        displayNames[owner] = name
        return name
    }

    func runningApplication(for usage: AppUsage) -> NSRunningApplication? {
        guard usage.isApp else { return nil }
        return NSWorkspace.shared.runningApplications.first { $0.bundleURL?.path == usage.id }
    }

    func quit(_ usage: AppUsage, force: Bool) {
        guard let app = runningApplication(for: usage) else { return }
        _ = force ? app.forceTerminate() : app.terminate()
    }

    // MARK: - Warnings

    private func checkAlerts() {
        guard AppSettings.shared.systemAlerts, !isPreview else { return }
        let now = ProcessInfo.processInfo.systemUptime
        // If an app has been using more than one core for a minute.
        let hot = processesSampled ? allApps.filter { $0.cpu >= 90 } : []
        hotSince = hotSince.filter { key, _ in hot.contains { $0.id == key } }
        for app in hot {
            let since = hotSince[app.id] ?? now
            hotSince[app.id] = since
            if now - since >= 60 {
                raise(key: "cpu-\(app.id)", cooldown: 30 * 60,
                      Alert(symbol: "flame.fill", title: String(localized: "High CPU"),
                            detail: String(format: String(localized: "%@ has been using %lld%% CPU for a minute"),
                                           app.name, Int(app.cpu.rounded())),
                            section: .apps))
            }
        }
        if pressure == .critical {
            raise(key: "memory", cooldown: 30 * 60,
                  Alert(symbol: "memorychip.fill", title: String(localized: "Memory full"),
                        detail: String(localized: "Memory pressure is critical — quit apps you’re not using"), section: .memory))
        }
        if diskTotal > 0, diskFree < 5_000_000_000 || Double(diskFree) / Double(diskTotal) < 0.05 {
            raise(key: "disk", cooldown: 6 * 3600,
                  Alert(symbol: "internaldrive.fill", title: String(localized: "Disk almost full"),
                        detail: String(localized: "Only \(ByteCountFormatter.string(fromByteCount: diskFree, countStyle: .file)) of free space left"),
                        section: .disk))
        }
    }

    private func raise(key: String, cooldown: TimeInterval, _ alert: Alert) {
        let now = ProcessInfo.processInfo.systemUptime
        if let last = lastAlerts[key], now - last < cooldown { return }
        lastAlerts[key] = now
        self.alert = alert
        LiveActivityCenter.shared.show(.systemAlert, for: 6)
    }

    // MARK: - Preview

    func loadPreview(alert showAlert: Bool = false) {
        isPreview = true
        cpu = 0.34
        cpuUser = 0.22
        cpuSystem = 0.12
        cores = [0.62, 0.48, 0.55, 0.41, 0.18, 0.12, 0.25, 0.09, 0.06, 0.11, 0.04, 0.08]
        gpu = 0.18
        loadAverage = [2.31, 1.87, 1.64]
        let gb: UInt64 = 1 << 30
        memory = MemoryBreakdown(app: 9 * gb, wired: 3 * gb, compressed: 3 * gb, cached: 6 * gb, free: 3 * gb,
                                 swap: gb / 2)
        download = 2_450_000
        upload = 180_000
        totalIn = 18_400_000_000
        totalOut = 2_100_000_000
        interfaceName = "en1"
        interfaceKind = "Wi-Fi"
        localAddress = "192.168.1.24"
        diskFree = 182_000_000_000
        diskTotal = 494_000_000_000
        diskRead = 12_500_000
        diskWrite = 3_200_000
        volumes = [
            Volume(id: URL(fileURLWithPath: "/"), name: "Macintosh HD", free: 182_000_000_000,
                   total: 494_000_000_000, ejectable: false),
            Volume(id: URL(fileURLWithPath: "/Volumes/Yedek"), name: "Yedek", free: 640_000_000_000,
                   total: 1_000_000_000_000, ejectable: true),
        ]
        let wave = (0..<Self.historyLength).map { Double($0) }
        cpuHistory = wave.map { 0.3 + 0.15 * sin($0 / 3) + 0.05 * sin($0 * 1.7) }
        gpuHistory = wave.map { 0.15 + 0.1 * sin($0 / 5 + 1) }
        memoryHistory = wave.map { 0.6 + 0.03 * sin($0 / 8) }
        downloadHistory = wave.map { 1_500_000 + 1_000_000 * sin($0 / 4) }
        uploadHistory = wave.map { 200_000 + 150_000 * sin($0 / 3 + 2) }
        allApps = [
            AppUsage(id: "/Applications/Safari.app", name: "Safari", cpu: 42, memory: 2 * gb),
            AppUsage(id: "/Applications/Xcode.app", name: "Xcode", cpu: 18.4, memory: 3 * gb),
            AppUsage(id: "/System/Applications/Music.app", name: PreviewSample.text("Music", tr: "Müzik"), cpu: 3.1, memory: gb / 3),
            AppUsage(id: "/System/Applications/Mail.app", name: "Mail", cpu: 0.8, memory: gb / 2),
        ]
        sortApps()
        if showAlert {
            alert = Alert(symbol: "flame.fill", title: String(localized: "High CPU"),
                          detail: String(format: String(localized: "%@ has been using %lld%% CPU for a minute"), "Safari", 142),
                          section: .apps)
        }
    }
}
