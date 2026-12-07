import AppKit
import Observation
import SwiftUI

/// Whether a window is really visible. Closed windows stay in memory and the `TimelineView`s inside them
/// keep drawing; measured: the closed Settings › Pet page used a third of a core.
/// Live drawings read this from the environment and stop when the window is closed, minimized or fully covered.
@Observable
final class WindowVisibility {
    private(set) var isVisible = true
    @ObservationIgnored private var tokens: [NSObjectProtocol] = []

    func attach(to window: NSWindow) {
        let names: [Notification.Name] = [
            NSWindow.didChangeOcclusionStateNotification, NSWindow.willCloseNotification,
            NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification, NSWindow.didBecomeKeyNotification,
        ]
        for name in names {
            tokens.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self, weak window] note in
                let closing = note.name == NSWindow.willCloseNotification
                MainActor.assumeIsolated {
                    guard let self, let window else { return }
                    let visible = !closing && window.isVisible && !window.isMiniaturized && window.occlusionState.contains(.visible)
                    if visible != self.isVisible { self.isVisible = visible }
                }
            })
        }
    }
}

extension NSWindow {
        /// Sets up SwiftUI content with an environment that knows the window's visibility. Since the content size
        /// is given by the window, recomputing the ideal size on every update is also turned off
        /// (it was the most expensive step on pages with live drawings).
    convenience init<Content: View>(tracking content: Content) {
        let visibility = WindowVisibility()
        let hosting = NSHostingController(rootView: content.environment(visibility))
        hosting.sizingOptions = []
        self.init(contentViewController: hosting)
        visibility.attach(to: self)
    }
}

/// For the `paused:` value of live drawings: true if the window is not visible. Usage: `@WindowHidden private var hidden`.
@propertyWrapper
struct WindowHidden: DynamicProperty {
    @Environment(WindowVisibility.self) private var visibility: WindowVisibility?

    init() {}

    var wrappedValue: Bool { !(visibility?.isVisible ?? true) }
}
