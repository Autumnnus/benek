import AppKit
import CoreGraphics
import IOKit
import Observation
import OSLog

/// Brightness of external displays. First the monitor's own brightness is set via DDC/CI (Apple Silicon,
/// private IOAVService interface); if the monitor does not support it, the image is dimmed in software (gamma).
@Observable
final class ExternalBrightness {
    static let shared = ExternalBrightness()

    enum Method: String, CaseIterable, Identifiable {
        case ddc, software
        var id: String { rawValue }
        var title: String {
            switch self {
            case .ddc: String(localized: "Monitor’s own brightness (DDC)")
            case .software: String(localized: "Software dimming")
            }
        }
    }

    struct Display: Identifiable, Equatable {
        let id: CGDirectDisplayID
        let name: String
                /// For persistent settings: vendor-model-serial.
        let key: String
        var level: Double
        var method: Method
                /// Whether the monitor allows reading brightness (if not, the last set value is shown).
        var readable: Bool
        var hasDDC: Bool
    }

    private(set) var displays: [Display] = []

    @ObservationIgnored private var services: [CGDirectDisplayID: DDCService] = [:]
    @ObservationIgnored private var started = false
    private let logger = Logger(subsystem: AppIdentity.subsystem, category: "brightness")

    func start() {
        guard !started, !PreviewRenderer.isRendering else { return }
        started = true
        CGDisplayRegisterReconfigurationCallback({ _, flags, _ in
            guard !flags.contains(.beginConfigurationFlag) else { return }
            DispatchQueue.main.async { ExternalBrightness.shared.refresh() }
        }, nil)
        refresh()
    }

        /// Rediscover the connected external displays (when a display is plugged in or out).
    func refresh() {
        let external = Self.onlineDisplays().filter { CGDisplayIsBuiltin($0) == 0 }
        let proxies = DDCService.externalServices()
        var found: [Display] = []
        services = [:]
        for (index, id) in external.enumerated() {
            let key = "\(CGDisplayVendorNumber(id))-\(CGDisplayModelNumber(id))-\(CGDisplaySerialNumber(id))"
                        // With a single external display the match is certain; with several they are matched by order.
            let service = proxies.count == external.count ? proxies[index] : nil
            if let service { services[id] = service }
            let saved = UserDefaults.standard.dictionary(forKey: "externalDisplayLevels")?[key] as? [String: Any]
            let method = (saved?["method"] as? String).flatMap(Method.init) ?? (service == nil ? .software : .ddc)
            let level = displays.first { $0.id == id }?.level ?? saved?["level"] as? Double ?? 0.7
            found.append(Display(id: id, name: Self.name(of: id), key: key, level: level, method: method,
                                 readable: false, hasDDC: service != nil))
        }
        displays = found
        logger.notice("external displays: \(found.count, privacy: .public), ddc: \(found.filter(\.hasDDC).count, privacy: .public)")
        for display in found {
            if display.method == .software { applyGamma(display) }
            guard display.method == .ddc, let service = services[display.id] else { continue }
            Task {
                let reading = await service.readBrightness()
                guard let index = displays.firstIndex(where: { $0.id == display.id }) else { return }
                if let reading {
                    displays[index].level = reading
                    displays[index].readable = true
                }
                logger.notice("ddc read: \(reading.map { "\(Int($0 * 100))" } ?? "unsupported", privacy: .public)")
            }
        }
    }

        /// The external display the pointer is on (or the first external display).
    var displayUnderMouse: Display? {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) }
        let id = screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        return displays.first { $0.id == id } ?? displays.first
    }

    func setLevel(_ level: Double, for id: CGDirectDisplayID) {
        guard let index = displays.firstIndex(where: { $0.id == id }) else { return }
        let level = min(max(level, 0), 1)
        displays[index].level = level
        let display = displays[index]
        switch display.method {
        case .ddc: services[id]?.writeBrightness(level)
        case .software: applyGamma(display)
        }
        save(display)
    }

    func setMethod(_ method: Method, for id: CGDirectDisplayID) {
        guard let index = displays.firstIndex(where: { $0.id == id }) else { return }
        displays[index].method = method
        if method == .ddc {
            CGDisplayRestoreColorSyncSettings()
            for other in displays where other.method == .software { applyGamma(other) }
        }
        setLevel(displays[index].level, for: id)
    }

        /// Remove software dimming (when the app quits).
    func restore() {
        if displays.contains(where: { $0.method == .software }) { CGDisplayRestoreColorSyncSettings() }
    }

    private func applyGamma(_ display: Display) {
                // At least 15% so it never goes fully dark.
        let top = Float(0.15 + 0.85 * display.level)
        CGSetDisplayTransferByFormula(display.id, 0, top, 1, 0, top, 1, 0, top, 1)
    }

    private func save(_ display: Display) {
        var all = UserDefaults.standard.dictionary(forKey: "externalDisplayLevels") ?? [:]
        all[display.key] = ["level": display.level, "method": display.method.rawValue]
        UserDefaults.standard.set(all, forKey: "externalDisplayLevels")
    }

    private static func onlineDisplays() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetOnlineDisplayList(count, &ids, &count)
        return Array(ids.prefix(Int(count))).sorted()
    }

    private static func name(of id: CGDirectDisplayID) -> String {
        let screen = NSScreen.screens.first {
            $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID == id
        }
        return screen?.localizedName ?? String(localized: "External Display")
    }

        // MARK: - Preview

    func loadPreview() {
        displays = [
            Display(id: 1, name: "Studio Display", key: "preview", level: 0.62, method: .ddc, readable: true, hasDDC: true),
            Display(id: 2, name: "LG HDR 4K", key: "preview2", level: 0.4, method: .software, readable: false, hasDDC: false),
        ]
    }
}

/// DDC/CI connection of a single monitor. I2C operations are slow (tens of ms); on a separate queue, the latest value wins.
nonisolated final class DDCService: @unchecked Sendable {
    private typealias CreateFunction = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias I2CFunction = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn

    nonisolated(unsafe) private static let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY)
    private static let create: CreateFunction? = symbol("IOAVServiceCreateWithService")
    private static let readI2C: I2CFunction? = symbol("IOAVServiceReadI2C")
    private static let writeI2C: I2CFunction? = symbol("IOAVServiceWriteI2C")

    private static func symbol<T>(_ name: String) -> T? {
        guard let handle, let pointer = dlsym(handle, name) else { return nil }
        return unsafeBitCast(pointer, to: T.self)
    }

    private static let chipAddress: UInt32 = 0x37
    private static let dataAddress: UInt32 = 0x51
    private static let brightnessCode: UInt8 = 0x10

    private let service: CFTypeRef
    private let queue = DispatchQueue(label: "\(AppIdentity.bundleID).ddc")
    private let lock = NSLock()
    private var pending: Double?
    private var writing = false
        /// Highest value reported by the monitor (100 if it cannot be read).
    private var maximum: Double = 100

    private init(service: CFTypeRef) {
        self.service = service
    }

        /// AV services of the external displays connected to this Mac (in registry order).
    static func externalServices() -> [DDCService] {
        guard let create else { return [] }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var services: [DDCService] = []
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            let location = IORegistryEntryCreateCFProperty(entry, "Location" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String
            guard location == "External", let service = create(kCFAllocatorDefault, entry)?.takeRetainedValue() else { continue }
            services.append(DDCService(service: service))
        }
        return services
    }

        /// 0...1; nil if the monitor does not support reading.
    func readBrightness() async -> Double? {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: self.read()) }
        }
    }

    func writeBrightness(_ level: Double) {
        lock.lock()
        pending = level
        let start = !writing
        writing = true
        lock.unlock()
        guard start else { return }
        queue.async { self.drain() }
    }

    private func drain() {
        while true {
            lock.lock()
            guard let level = pending else { writing = false; lock.unlock(); return }
            pending = nil
            lock.unlock()
            let value = UInt16((level * maximum).rounded())
            var packet: [UInt8] = [0x84, 0x03, Self.brightnessCode, UInt8(value >> 8), UInt8(value & 0xFF), 0]
            packet[5] = checksum(packet[0..<5])
                        // Some monitors miss the first packet; send it a second time.
            for _ in 0..<2 {
                _ = Self.writeI2C?(service, Self.chipAddress, Self.dataAddress, &packet, UInt32(packet.count))
                usleep(12_000)
            }
            usleep(20_000)
        }
    }

    private func read() -> Double? {
        guard let writeI2C = Self.writeI2C, let readI2C = Self.readI2C else { return nil }
        for attempt in 0..<3 {
            var request: [UInt8] = [0x82, 0x01, Self.brightnessCode, 0]
            request[3] = checksum(request[0..<3])
            guard writeI2C(service, Self.chipAddress, Self.dataAddress, &request, UInt32(request.count)) == kIOReturnSuccess else { continue }
            usleep(UInt32(40_000 + attempt * 30_000))
            var reply = [UInt8](repeating: 0, count: 12)
            guard readI2C(service, Self.chipAddress, Self.dataAddress, &reply, UInt32(reply.count)) == kIOReturnSuccess else { continue }
                        // Reply: 6E 88 02 <result> 10 <type> <maxH> <maxL> <curH> <curL> <checksum>
            guard reply[1] == 0x88, reply[2] == 0x02, reply[3] == 0x00, reply[4] == Self.brightnessCode else { continue }
            let maximum = Double(UInt16(reply[6]) << 8 | UInt16(reply[7]))
            let current = Double(UInt16(reply[8]) << 8 | UInt16(reply[9]))
            guard maximum > 0 else { continue }
            self.maximum = maximum
            return min(1, current / maximum)
        }
        return nil
    }

    private func checksum(_ bytes: ArraySlice<UInt8>) -> UInt8 {
        bytes.reduce(UInt8(0x6E) ^ UInt8(Self.dataAddress)) { $0 ^ $1 }
    }
}
