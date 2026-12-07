import AppKit
import SwiftUI

/// Manages the panel + SwiftUI content for a screen.
final class NotchWindowController {
    let displayID: CGDirectDisplayID
    let viewModel: NotchViewModel
    let panel: NotchPanel
    /// In game mode the panel is removed from the screen entirely.
    private(set) var isSuppressed = false

    init(screen: NSScreen) {
        displayID = screen.displayID
        let geometry = NotchGeometry.make(for: screen, style: AppSettings.shared.notchStyle)
        viewModel = NotchViewModel(geometry: geometry)
        panel = NotchPanel(frame: geometry.windowFrame)

        let hosting = NSHostingView(rootView: NotchRootView(vm: viewModel))
        hosting.sizingOptions = []
        hosting.frame = NSRect(origin: .zero, size: geometry.windowFrame.size)
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting

        viewModel.onWantsMouseChange = { [weak panel] wants in
            panel?.ignoresMouseEvents = !wants
        }
        applySharing()
        panel.orderFrontRegardless()
    }

    private func applySharing() {
        panel.sharingType = AppSettings.shared.hideFromScreenRecording ? .none : .readOnly
    }

    func update(screen: NSScreen) {
        let geometry = NotchGeometry.make(for: screen, style: AppSettings.shared.notchStyle)
        viewModel.updateGeometry(geometry)
        if panel.frame != geometry.windowFrame {
            panel.setFrame(geometry.windowFrame, display: true)
        }
        applySharing()
        if !isSuppressed { panel.orderFrontRegardless() }
    }

    func setSuppressed(_ suppressed: Bool) {
        guard suppressed != isSuppressed else { return }
        isSuppressed = suppressed
        if suppressed {
            viewModel.close()
            viewModel.resetMouseCapture()
            panel.orderOut(nil)
        } else {
            panel.orderFrontRegardless()
        }
    }

    func close() {
        panel.orderOut(nil)
        panel.close()
    }
}
