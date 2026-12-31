import SwiftUI

/// The notch's outline: square to the top of the screen, with the corners that meet the edge flaring outwards.
/// `bulge` lets the bottom edge sag like a drop about to fall, and `reach` pulls one side of it towards the mouse.
struct NotchShape: Shape, Equatable {
    var flare: CGFloat
    var corner: CGFloat
    var bulge: CGFloat = 0
    var reach = Reach()

    /// The outline leaning towards a point, like slime towards a finger.
    struct Reach: Equatable {
        /// Where it's leaning: across from the middle of the notch, and down from the top of the screen.
        var toward = CGPoint.zero
        /// 0 is not at all, 1 is as far as it goes.
        var amount: CGFloat = 0

        /// How close the mouse has to be before anything happens.
        static let range: CGFloat = 80
        /// The furthest any part of the outline moves.
        static let most: CGFloat = 11
        /// How much of the outline comes along.
        static let breadth: CGFloat = 38
    }

    func path(in r: CGRect) -> Path {
        guard r.width > 1, r.height > 1 else { return Path() }
        let flare = max(0, min(flare, r.height / 2, r.width / 4))
        let corner = max(0, min(corner, (r.width - flare * 2) / 2, r.height - flare))
        let left = r.minX + flare, right = r.maxX - flare
        var p = Pen(pull: Pull(reach, on: r, left: left, right: right))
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
        p.path.closeSubpath()
        return p.path
    }

    /// Which way, and how far, each part of the outline is drawn.
    private struct Pull {
        private let anchor: CGPoint, x: CGFloat, y: CGFloat, top: CGFloat

        /// Nothing when there's nobody to reach for.
        init?(_ reach: Reach, on r: CGRect, left: CGFloat, right: CGFloat) {
            guard abs(reach.amount) > 0.001 else { return nil }
            let mouse = CGPoint(x: r.midX + reach.toward.x, y: r.minY + reach.toward.y)
            anchor = CGPoint(x: min(max(mouse.x, left), right), y: min(max(mouse.y, r.minY + min(14, r.height / 2)), r.maxY))
            let away = CGVector(dx: mouse.x - anchor.x, dy: mouse.y - anchor.y), distance = hypot(away.dx, away.dy)
            guard distance > 0.01, distance < Reach.range else { return nil }
            // Swells from nothing at the edge of its range, and eases off again as the mouse arrives. Always less than
            // the distance left, so the mouse does the touching.
            let near = 1 - distance / Reach.range, eased = near * near * (3 - 2 * near)
            let length = Reach.most * eased * distance / (distance + Reach.most) * reach.amount
            (x, y, top) = (away.dx / distance * length, away.dy / distance * length, r.minY)
        }

        func moved(_ p: CGPoint) -> CGPoint {
            let dx = p.x - anchor.x, dy = p.y - anchor.y
            // The top is stuck to the edge of the screen.
            let free = min(max((p.y - top) / 12, 0), 1)
            let share = exp(-(dx * dx + dy * dy) / (2 * Reach.breadth * Reach.breadth)) * free * free * (3 - 2 * free)
            return CGPoint(x: p.x + x * share, y: max(p.y + y * share, top))
        }
    }

    /// Draws the outline as it's given, or in short steps when it's being pulled out of shape.
    private struct Pen {
        var path = Path()
        let pull: Pull?
        private var at = CGPoint.zero

        init(pull: Pull?) { self.pull = pull }

        mutating func move(to p: CGPoint) { at = p; path.move(to: pull?.moved(p) ?? p) }

        mutating func addLine(to p: CGPoint) {
            guard pull != nil else { at = p; return path.addLine(to: p) }
            let from = at
            step(to: p) { t in CGPoint(x: from.x + (p.x - from.x) * t, y: from.y + (p.y - from.y) * t) }
        }

        mutating func addQuadCurve(to p: CGPoint, control c: CGPoint) {
            guard pull != nil else { at = p; return path.addQuadCurve(to: p, control: c) }
            let from = at
            step(to: p) { t in
                let u = 1 - t
                return CGPoint(x: u * u * from.x + 2 * u * t * c.x + t * t * p.x, y: u * u * from.y + 2 * u * t * c.y + t * t * p.y)
            }
        }

        mutating func addCurve(to p: CGPoint, control1 a: CGPoint, control2 b: CGPoint) {
            guard pull != nil else { at = p; return path.addCurve(to: p, control1: a, control2: b) }
            let from = at
            step(to: p) { t in
                let u = 1 - t, i = u * u * u, j = 3 * u * u * t, k = 3 * u * t * t, l = t * t * t
                return CGPoint(x: i * from.x + j * a.x + k * b.x + l * p.x, y: i * from.y + j * a.y + k * b.y + l * p.y)
            }
        }

        private mutating func step(to end: CGPoint, _ point: (CGFloat) -> CGPoint) {
            guard let pull else { return }
            let steps = max(Int((hypot(end.x - at.x, end.y - at.y) / 2).rounded(.up)), 1)
            for i in 1...steps { path.addLine(to: pull.moved(point(CGFloat(i) / CGFloat(steps)))) }
            at = end
        }
    }
}
