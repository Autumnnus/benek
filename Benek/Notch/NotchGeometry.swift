import AppKit

/// The closed/open dimensions of the notch for a screen.
struct NotchGeometry: Equatable {
    var screenFrame: CGRect
    var hasPhysicalNotch: Bool
    var style: NotchStyle
    /// Size of the notch body when closed (excluding the ears).
    var closedBody: CGSize
    /// The island's gap from the top edge (0 in notch style).
    var topInset: CGFloat
    /// Open body width (from settings).
    var openWidth: CGFloat

    static var openBodyWidth: CGFloat { AppSettings.shared.openWidth.points }
    /// With a hardware notch the middle of the top row is unusable (camera), so the open notch grows by its width
    /// and both sides keep the room they have on a Mac without a notch.
    static func openBodyWidth(besideNotch notch: CGSize) -> CGFloat { openBodyWidth + notch.width }
    static let openContentHeight: CGFloat = 148
    static let windowPadding: CGFloat = 40

    static func make(for screen: NSScreen, style preferred: NotchStyle) -> NotchGeometry {
        let settings = AppSettings.shared
        if let notch = screen.physicalNotchSize {
            return NotchGeometry(screenFrame: screen.frame, hasPhysicalNotch: true, style: .notch,
                                 closedBody: notch, topInset: 0, openWidth: openBodyWidth(besideNotch: notch))
        }
        switch preferred {
        case .notch:
            let height = max(screen.menuBarHeight.rounded(), 24) + settings.closedHeightOffset
            return NotchGeometry(screenFrame: screen.frame, hasPhysicalNotch: false, style: .notch,
                                 closedBody: CGSize(width: 190 + settings.closedWidthOffset, height: max(height, 20)),
                                 topInset: 0, openWidth: openBodyWidth)
        case .island:
            return NotchGeometry(screenFrame: screen.frame, hasPhysicalNotch: false, style: .island,
                                 closedBody: CGSize(width: 124 + settings.closedWidthOffset,
                                                    height: max(32 + settings.closedHeightOffset, 22)),
                                 topInset: 5, openWidth: openBodyWidth)
        }
    }

    var closedEar: CGFloat { style == .notch ? 6 : 0 }
    var openEar: CGFloat { style == .notch ? 14 : 0 }
    var closedCorner: CGFloat { style == .notch ? (hasPhysicalNotch ? 10 : 9) : closedBody.height / 2 }
    var openCorner: CGFloat { style == .notch ? 26 : 30 }

    /// Height of the top row when open; sits next to the physical notch.
    var headerHeight: CGFloat { max(closedBody.height, 30) }

    var openSize: CGSize {
        CGSize(width: openWidth + 2 * openEar,
               height: headerHeight + Self.openContentHeight + (style == .island ? 6 : 0))
    }

    var windowSize: CGSize {
        CGSize(width: openSize.width + 2 * Self.windowPadding,
               height: openSize.height + topInset + Self.windowPadding)
    }

    var windowFrame: CGRect {
        let size = windowSize
        return CGRect(x: screenFrame.midX - size.width / 2, y: screenFrame.maxY - size.height,
                      width: size.width, height: size.height)
    }
}
