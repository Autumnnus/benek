import AppKit
import SwiftUI

/// When the screen locks, opens separate windows above the lock screen: a closed notch (lock icon and live activities)
/// and a music / info card in the middle of the screen. When unlocked the windows close and the real notch continues where it left off.
final class LockScreenController {
    static let shared = LockScreenController()

    static let cardWidth: CGFloat = 380
    static let cardMargin: CGFloat = 24

    private var panels: [NSPanel] = []
    private var previewTask: Task<Void, Never>?

    var isShowing: Bool { !panels.isEmpty }

    func show() {
        previewTask?.cancel()
        hide()
        guard LockScreenSpace.isAvailable else { return }
        let geometries = NotchManager.shared.controllers.values.map(\.viewModel.geometry)
        for geometry in geometries {
            panels.append(makeNotchPanel(geometry: geometry))
        }
        // The card goes on a single screen: the one with the menu bar (the password field is there too), or the first if none has it.
        let primary = NSScreen.screens.first?.frame
        if let screenFrame = geometries.first(where: { $0.screenFrame == primary })?.screenFrame ?? geometries.first?.screenFrame {
            panels.append(makeCardPanel(screenFrame: screenFrame))
        }
        for panel in panels {
            panel.orderFrontRegardless()
            LockScreenSpace.adopt(panel)
        }
    }

    func hide() {
        for panel in panels {
            panel.orderOut(nil)
            panel.close()
        }
        panels.removeAll()
    }

    /// Preview in settings: show for a few seconds without locking.
    func preview(for seconds: Double = 6) {
        LiveActivityCenter.shared.lockedActive = true
        show()
        previewTask = Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, !NotchManager.shared.isScreenLocked else { return }
            hide()
            withAnimation(.notchActivity) { LiveActivityCenter.shared.lockedActive = false }
        }
    }

    private func makeNotchPanel(geometry: NotchGeometry) -> NSPanel {
        let vm = NotchViewModel(geometry: geometry)
        vm.isScreenLocked = true
        let panel = NotchPanel(frame: geometry.windowFrame)
        let hosting = NSHostingView(rootView: NotchRootView(vm: vm))
        hosting.sizingOptions = []
        hosting.frame = NSRect(origin: .zero, size: geometry.windowFrame.size)
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting
        prepare(panel)
        panel.ignoresMouseEvents = true
        return panel
    }

    private func makeCardPanel(screenFrame: NSRect) -> NSPanel {
        let size = NSSize(width: Self.cardWidth + Self.cardMargin * 2, height: 320)
        // Below the clock, above the password field: about 36% from the top of the screen.
        let top = screenFrame.maxY - screenFrame.height * 0.36 + Self.cardMargin
        let frame = NSRect(x: screenFrame.midX - size.width / 2, y: top - size.height,
                           width: size.width, height: size.height)
        let panel = NotchPanel(frame: frame)
        let hosting = NSHostingView(rootView: LockScreenOverlay())
        hosting.sizingOptions = []
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting
        prepare(panel)
        // Transparent areas let clicks through; the mouse is enabled so the buttons work.
        panel.ignoresMouseEvents = false
        return panel
    }

    private func prepare(_ panel: NSPanel) {
        panel.level = .screenSaver
        panel.canBecomeVisibleWithoutLogin = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.sharingType = AppSettings.shared.hideFromScreenRecording ? .none : .readOnly
    }
}
