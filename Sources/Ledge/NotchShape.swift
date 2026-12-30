import SwiftUI

/// The notch's outline: square to the top of the screen, with the corners that meet the edge flaring outwards.
/// `bulge` lets the bottom edge sag like a drop about to fall.
struct NotchShape: Shape {
    var flare: CGFloat
    var corner: CGFloat
    var bulge: CGFloat = 0

    func path(in r: CGRect) -> Path {
        guard r.width > 1, r.height > 1 else { return Path() }
        let flare = max(0, min(flare, r.height / 2, r.width / 4))
        let corner = max(0, min(corner, (r.width - flare * 2) / 2, r.height - flare))
        let left = r.minX + flare, right = r.maxX - flare
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: left, y: r.minY + flare), control: CGPoint(x: left, y: r.minY))
        p.addLine(to: CGPoint(x: left, y: r.maxY - corner))
        p.addQuadCurve(to: CGPoint(x: left + corner, y: r.maxY), control: CGPoint(x: left, y: r.maxY))
        // A flat edge at rest. Sagging, it leaves both corners level and is level again at its lowest, so there is never a kink.
        let start = left + corner, end = right - corner, middle = (start + end) / 2, lean = (end - start) / 4
        let lowest = r.maxY + bulge
        p.addCurve(to: CGPoint(x: middle, y: lowest), control1: CGPoint(x: start + lean, y: r.maxY), control2: CGPoint(x: middle - lean, y: lowest))
        p.addCurve(to: CGPoint(x: end, y: r.maxY), control1: CGPoint(x: middle + lean, y: lowest), control2: CGPoint(x: end - lean, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: right, y: r.maxY - corner), control: CGPoint(x: right, y: r.maxY))
        p.addLine(to: CGPoint(x: right, y: r.minY + flare))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: right, y: r.minY))
        p.closeSubpath()
        return p
    }
}
