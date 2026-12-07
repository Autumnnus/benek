import SwiftUI

/// MacBook notch shape: top corners with concave outward "ears",
/// bottom corners rounded. Radii can be animated.
nonisolated struct NotchShape: Shape {
    var earRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(earRadius, bottomRadius) }
        set { earRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        let e = min(earRadius, w / 4)
        let b = min(bottomRadius, (w - 2 * e) / 2, h - e)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: e, y: e), control: CGPoint(x: e, y: 0))
        p.addLine(to: CGPoint(x: e, y: h - b))
        p.addQuadCurve(to: CGPoint(x: e + b, y: h), control: CGPoint(x: e, y: h))
        p.addLine(to: CGPoint(x: w - e - b, y: h))
        p.addQuadCurve(to: CGPoint(x: w - e, y: h - b), control: CGPoint(x: w - e, y: h))
        p.addLine(to: CGPoint(x: w - e, y: e))
        p.addQuadCurve(to: CGPoint(x: w, y: 0), control: CGPoint(x: w - e, y: 0))
        p.closeSubpath()
        return p.offsetBy(dx: rect.minX, dy: rect.minY)
    }
}

/// Style-independent notch/island shape.
nonisolated struct IslandShape: Shape {
    var style: NotchStyle
    var earRadius: CGFloat
    var cornerRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(earRadius, cornerRadius) }
        set { earRadius = newValue.first; cornerRadius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        switch style {
        case .notch:
            NotchShape(earRadius: earRadius, bottomRadius: cornerRadius).path(in: rect)
        case .island:
            RoundedRectangle(cornerRadius: min(cornerRadius, rect.height / 2), style: .continuous).path(in: rect)
        }
    }
}
