import AppKit
import OSLog
import Observation
import SwiftUI

/// "Eject" island in the notch when a disk is mounted, one click.
@Observable
final class DiskMonitor {
    static let shared = DiskMonitor()

    enum State: Equatable { case mounted, ejecting, ejected, busy }

    struct Disk: Equatable {
        let url: URL
        let name: String
        let size: Int64?
        let isImage: Bool
    }

    private(set) var disk: Disk?
    private(set) var state: State = .mounted

    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    private let logger = Logger(subsystem: AppIdentity.subsystem, category: "disks")

    func start() {
        guard observers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { note in
            let url = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL
            MainActor.assumeIsolated { if let url { DiskMonitor.shared.mounted(url) } }
        })
        observers.append(center.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) { note in
            let url = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL
            MainActor.assumeIsolated { if let url { DiskMonitor.shared.unmounted(url) } }
        })
    }

    private func mounted(_ url: URL) {
        guard AppSettings.shared.diskActivity else { return }
        let values = try? url.resourceValues(forKeys: [.volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsInternalKey,
                                                       .volumeLocalizedNameKey, .volumeTotalCapacityKey, .volumeIsBrowsableKey])
        // Not network shares or system volumes; only ejectable disks and disk images.
        guard values?.volumeIsBrowsable != false,
              values?.volumeIsEjectable == true || values?.volumeIsRemovable == true || values?.volumeIsInternal == false,
              url.isFileURL, url.path.hasPrefix("/Volumes/") else { return }
        let isImage = Self.isDiskImage(url)
        logger.notice("mounted: image=\(isImage, privacy: .public)")
        disk = Disk(url: url, name: values?.volumeLocalizedName ?? url.lastPathComponent,
                    size: values?.volumeTotalCapacity.map(Int64.init), isImage: isImage)
        state = .mounted
        LiveActivityCenter.shared.show(.disk, for: 8)
    }

    private func unmounted(_ url: URL) {
        guard disk?.url == url, state != .ejected else { return }
        state = .ejected
        LiveActivityCenter.shared.show(.disk, for: 3)
    }

    func eject() {
        guard let disk, state == .mounted || state == .busy else { return }
        state = .ejecting
        LiveActivityCenter.shared.show(.disk, for: 15)
        Task.detached {
            let ok = (try? NSWorkspace.shared.unmountAndEjectDevice(at: disk.url)) != nil
            await MainActor.run {
                let monitor = DiskMonitor.shared
                guard monitor.disk == disk else { return }
                monitor.state = ok ? .ejected : .busy
                monitor.logger.notice("eject: \(ok, privacy: .public)")
                LiveActivityCenter.shared.show(.disk, for: ok ? 3 : 6)
            }
        }
    }

    func reveal() {
        guard let disk else { return }
        NSWorkspace.shared.open(disk.url)
        LiveActivityCenter.shared.dismissTransient()
    }

    /// Images mounted with hdiutil carry the "Disk Image" device model.
    private static func isDiskImage(_ url: URL) -> Bool {
        guard let session = DASessionCreate(kCFAllocatorDefault),
              let disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, session, url as CFURL),
              let description = DADiskCopyDescription(disk) as? [CFString: Any] else { return false }
        return (description[kDADiskDescriptionDeviceModelKey] as? String)?.contains("Disk Image") == true
    }

    func loadPreview(state: State = .mounted) {
        disk = Disk(url: URL(fileURLWithPath: "/Volumes/Yedek"), name: "Yedek", size: 1_000_000_000_000, isImage: false)
        self.state = state
    }
}

/// Left wing: disk icon.
struct DiskLeading: View {
    let iconSize: CGFloat
    @State private var monitor = DiskMonitor.shared

    var body: some View {
        Group {
            switch monitor.state {
            case .ejected:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            case .busy:
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            default:
                if let disk = monitor.disk, !PreviewRenderer.isRendering {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: disk.url.path))
                        .resizable()
                        .frame(width: iconSize, height: iconSize)
                } else {
                    Image(systemName: "externaldrive.fill").foregroundStyle(.white)
                }
            }
        }
        .font(.system(size: 14, weight: .semibold))
        .symbolEffect(.bounce, value: monitor.state)
    }
}

/// Right wing: status.
struct DiskTrailing: View {
    @State private var monitor = DiskMonitor.shared

    var body: some View {
        Text(title)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(monitor.state == .ejected ? Color.green.mix(with: .white, by: 0.3)
                             : monitor.state == .busy ? .orange.mix(with: .white, by: 0.3) : .white.opacity(0.85))
            .lineLimit(1)
    }

    private var title: String {
        switch monitor.state {
        case .mounted: monitor.disk?.isImage == true ? String(localized: "Mounted") : String(localized: "disk.state.connected", defaultValue: "Connected")
        case .ejecting: String(localized: "Ejecting…")
        case .ejected: String(localized: "Ejected")
        case .busy: String(localized: "In use")
        }
    }
}

/// Bottom row: name, size and the Open / Eject buttons.
struct DiskBanner: View {
    @State private var monitor = DiskMonitor.shared

    var body: some View {
        HStack(spacing: 8) {
            if let disk = monitor.disk {
                Text(disk.name)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(detail(disk))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if monitor.state == .mounted || monitor.state == .busy {
                    PillButton(title: String(localized: "Open"), tint: .white.opacity(0.12), text: .white) { monitor.reveal() }
                    PillButton(title: String(localized: "Eject"), tint: .white, text: .black, symbol: "eject.fill") { monitor.eject() }
                }
            }
        }
        .padding(.bottom, 4)
    }

    private func detail(_ disk: DiskMonitor.Disk) -> String {
        switch monitor.state {
        case .ejected: String(localized: "Safe to disconnect")
        case .busy: String(localized: "An app is using it; quit the app and try again")
        default: disk.size.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? ""
        }
    }
}

struct PillButton: View {
    let title: String
    let tint: Color
    let text: Color
    var symbol: String?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                if let symbol { Image(systemName: symbol).font(.system(size: 8.5, weight: .bold)) }
                Text(title)
            }
            .font(.system(size: 10.5, weight: .bold))
            .fixedSize()
            .foregroundStyle(text)
            .padding(.horizontal, 9)
            .frame(height: 20)
            .background(Capsule().fill(tint.opacity(hovering ? 1 : 0.88)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
