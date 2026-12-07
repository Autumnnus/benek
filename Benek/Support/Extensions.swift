import AppKit
import SwiftUI

extension NSScreen {
    /// The screen's CoreGraphics ID; to tell screens apart reliably.
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    var isBuiltIn: Bool { CGDisplayIsBuiltin(displayID) != 0 }

    /// The size of the physical notch if there is one, otherwise nil.
    var physicalNotchSize: CGSize? {
        guard safeAreaInsets.top > 0,
              let left = auxiliaryTopLeftArea,
              let right = auxiliaryTopRightArea else { return nil }
        return CGSize(width: frame.width - left.width - right.width, height: safeAreaInsets.top)
    }

    var menuBarHeight: CGFloat {
        let height = frame.maxY - visibleFrame.maxY
        return height > 0 ? height : NSStatusBar.system.thickness
    }
}

extension NSWindow.Level {
    static let notch = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
}

extension Animation {
    private static var speed: Double { min(max(AppSettings.shared.animationSpeed, 0.5), 1.6) }
    /// Opening: lightly bouncy, lively.
    static var notchOpen: Animation { .spring(response: 0.42 * speed, dampingFraction: 0.74) }
    /// Closing: no bounce (critically damped), settles onto the hardware notch without wobbling.
    static var notchClose: Animation { .spring(response: 0.36 * speed, dampingFraction: 1.0) }
    /// Compact live activity transitions.
    static var notchActivity: Animation { .spring(response: 0.45 * speed, dampingFraction: 0.8) }
}

extension Double {
    var timeString: String {
        guard isFinite, self >= 0 else { return "0:00" }
        let total = Int(self.rounded(.down))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

extension View {
    @ViewBuilder func `if`<T: View>(_ condition: Bool, transform: (Self) -> T) -> some View {
        if condition { transform(self) } else { self }
    }
}
