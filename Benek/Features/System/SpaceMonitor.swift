import AppKit
import Observation
import SwiftUI

/// When the desktop (Space) changes, shows briefly in the notch which desktop you are on.
/// macOS does not name desktops, so names can be given in Settings; if none is given, "Desktop 2".
@Observable
final class SpaceMonitor {
    static let shared = SpaceMonitor()

    /// Position starting from 1 among all spaces on screen (including full-screen apps).
    private(set) var index = 1
    private(set) var count = 1
    private(set) var title = ""
    private(set) var isFullscreen = false
    /// Names given in Settings; "Desktop N" for the empty ones.
    var names: [String] = UserDefaults.standard.stringArray(forKey: "spaceNames") ?? [] {
        didSet { UserDefaults.standard.set(names, forKey: "spaceNames") }
    }

    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored private var lastSpace: UInt64 = 0

    /// Number of desktops on the screen where the mouse pointer is (for the name fields in settings).
    var desktopCount: Int { SkyLight.desktopCount() }

    func start() {
        guard observer == nil, !PreviewRenderer.isRendering else { return }
        lastSpace = SkyLight.activeSpace()
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { SpaceMonitor.shared.changed() }
        }
    }

    func name(forDesktop number: Int) -> String {
        let custom = names.indices.contains(number - 1) ? names[number - 1].trimmingCharacters(in: .whitespaces) : ""
        return custom.isEmpty ? String(localized: "Desktop \(number)") : custom
    }

    private func changed() {
        let active = SkyLight.activeSpace()
        guard active != lastSpace else { return }
        lastSpace = active
        guard AppSettings.shared.spaceIndicator, let position = SkyLight.position(of: active) else { return }
        Task {
            // Wait for the frontmost app to update in a full-screen space.
            if position.isFullscreen { try? await Task.sleep(for: .milliseconds(150)) }
            index = position.index
            count = position.count
            isFullscreen = position.isFullscreen
            title = position.isFullscreen ? (NSWorkspace.shared.frontmostApplication?.localizedName ?? String(localized: "Full Screen"))
                                          : name(forDesktop: position.desktopNumber)
            LiveActivityCenter.shared.show(.space, for: 1.6)
        }
    }

    func loadPreview() {
        index = 2
        count = 4
        isFullscreen = false
        title = PreviewSample.text("Work", tr: "İş")
    }
}

/// SkyLight's (WindowServer) desktop information. There is no public API; the functions are looked up at runtime.
nonisolated enum SkyLight {
    struct Position {
        let index: Int
        let count: Int
        /// Position among normal desktops only.
        let desktopNumber: Int
        let isFullscreen: Bool
    }

    private typealias ConnectionFunction = @convention(c) () -> Int32
    private typealias ActiveSpaceFunction = @convention(c) (Int32) -> UInt64
    private typealias CopySpacesFunction = @convention(c) (Int32) -> Unmanaged<CFArray>?

    nonisolated(unsafe) private static let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static let connection: ConnectionFunction? = symbol("SLSMainConnectionID") ?? symbol("CGSMainConnectionID")
    private static let getActiveSpace: ActiveSpaceFunction? = symbol("SLSGetActiveSpace") ?? symbol("CGSGetActiveSpace")
    private static let copySpaces: CopySpacesFunction? = symbol("SLSCopyManagedDisplaySpaces") ?? symbol("CGSCopyManagedDisplaySpaces")

    private static func symbol<T>(_ name: String) -> T? {
        guard let pointer = dlsym(handle ?? UnsafeMutableRawPointer(bitPattern: -2), name) else { return nil }
        return unsafeBitCast(pointer, to: T.self)
    }

    static func activeSpace() -> UInt64 {
        guard let connection, let getActiveSpace else { return 0 }
        return getActiveSpace(connection())
    }

    private static func displays() -> [[String: Any]] {
        guard let connection, let copySpaces, let array = copySpaces(connection())?.takeRetainedValue() else { return [] }
        return array as? [[String: Any]] ?? []
    }

    /// type 0: desktop, 4: full-screen app.
    private static func spaces(of display: [String: Any]) -> [(id: UInt64, type: Int)] {
        ((display["Spaces"] as? [[String: Any]]) ?? []).map { space in
            ((space["ManagedSpaceID"] as? NSNumber)?.uint64Value ?? (space["id64"] as? NSNumber)?.uint64Value ?? 0,
             (space["type"] as? NSNumber)?.intValue ?? 0)
        }
    }

    static func position(of space: UInt64) -> Position? {
        for display in displays() {
            let list = spaces(of: display)
            guard let index = list.firstIndex(where: { $0.id == space }) else { continue }
            let desktops = list[...index].filter { $0.type == 0 }.count
            return Position(index: index + 1, count: list.count, desktopNumber: max(1, desktops), isFullscreen: list[index].type != 0)
        }
        return nil
    }

    static func desktopCount() -> Int {
        displays().map { spaces(of: $0).filter { $0.type == 0 }.count }.max() ?? 1
    }
}

/// Left wing: dots for the spaces, the active one filled.
struct SpaceLeading: View {
    @State private var monitor = SpaceMonitor.shared

    var body: some View {
        HStack(spacing: 4) {
            ForEach(1...max(1, min(monitor.count, 8)), id: \.self) { position in
                Capsule()
                    .fill(.white.opacity(position == monitor.index ? 0.95 : 0.3))
                    .frame(width: position == monitor.index ? 12 : 5, height: 5)
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: monitor.index)
    }
}

/// Right wing: the desktop's name.
struct SpaceTrailing: View {
    @State private var monitor = SpaceMonitor.shared

    var body: some View {
        HStack(spacing: 4) {
            if monitor.isFullscreen {
                Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 9, weight: .bold))
            }
            Text(monitor.title)
                .lineLimit(1)
                .contentTransition(.interpolate)
        }
        .font(.system(size: 11.5, weight: .semibold))
        .foregroundStyle(.white.opacity(0.9))
    }
}
