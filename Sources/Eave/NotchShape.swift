import SwiftUI

/// The notch's outline: square to the top of the screen, with the corners that meet the edge flaring outwards.
/// `bulge` lets the bottom edge sag like a drop about to fall, and `reach` draws the whole of it out towards the mouse.
struct NotchShape: Shape, Equatable {
    var flare: CGFloat
    var corner: CGFloat
    var bulge: CGFloat = 0
    var reach = Reach()

    /// The outline drawn out towards something, like slime towards a finger.
    struct Reach: Equatable {
        /// Where it's drawn from, all the way round the outline: 0 where it leaves the top of the screen on the left, 1 on the right.
        var along: CGFloat = 0.5
        /// Which way, and how far.
        var pull = CGVector.zero

        /// How close the mouse has to be before anything happens.
        static let range: CGFloat = 110
        /// How readily it stretches. It never gets this far: it's always short of the mouse, and tires with distance.
        static let give: CGFloat = 100
        /// The furthest any part of the outline moves.
        static let most: CGFloat = 21

        init() {}

        init(along: CGFloat, pull: CGVector) { (self.along, self.pull) = (along, pull) }

        /// How a notch of this size is drawn to the mouse, which is measured from the middle of its top edge.
        init(toward mouse: CGPoint, from size: CGSize) {
            let half = size.width / 2 - NotchModel.closedFlare, round = size.height * 2 + half * 2
            let from = CGPoint(x: min(max(mouse.x, -half), half), y: min(max(mouse.y, 0), size.height))
            let way = from.y < size.height ? (from.x > 0 ? round - from.y : from.y) : size.height + from.x + half
            // Never right at the top, where there'd be nothing on one side of it to bring along.
            along = min(max(way / round, 0.13), 0.87)

            let away = CGVector(dx: mouse.x - from.x, dy: mouse.y - from.y), distance = hypot(away.dx, away.dy)
            guard distance > 0.01, distance < Self.range else { return }
            // Swells from nothing at the edge of its range, and eases off again as the mouse arrives. Always less than
            // the distance left, so the mouse does the touching.
            let near = 1 - distance / Self.range, eased = near * near * (3 - 2 * near)
            let share = Self.give * eased / (distance + Self.give)
            pull = CGVector(dx: away.dx * share, dy: away.dy * share)
        }
    }

    func path(in r: CGRect) -> Path {
        guard r.width > 1, r.height > 1 else { return Path() }
        let still = Still(shape: self, r: r)
        return still.pulled(by: reach) ?? still.path()
    }

    /// The outline before anything pulls on it.
    private struct Still {
        let r: CGRect, flare: CGFloat, corner: CGFloat, left: CGFloat, right: CGFloat, bulge: CGFloat

        init(shape: NotchShape, r: CGRect) {
            self.r = r
            flare = max(0, min(shape.flare, r.height / 2, r.width / 4))
            corner = max(0, min(shape.corner, (r.width - flare * 2) / 2, r.height - flare))
            (left, right, bulge) = (r.minX + flare, r.maxX - flare, shape.bulge)
        }

        /// Each corner can be rounder than usual: `width` further along the bottom, and `height` further up the side.
        func path(rounder a: CGSize = .zero, _ b: CGSize = .zero) -> Path {
            func fit(_ more: CGSize) -> CGSize {
                CGSize(width: min(corner + more.width, (right - left) / 2), height: min(corner + more.height, r.height - flare))
            }
            let a = fit(a), b = fit(b)
            var p = Path()
            p.move(to: CGPoint(x: r.minX, y: r.minY))
            p.addQuadCurve(to: CGPoint(x: left, y: r.minY + flare), control: CGPoint(x: left, y: r.minY))
            p.addLine(to: CGPoint(x: left, y: r.maxY - a.height))
            p.addQuadCurve(to: CGPoint(x: left + a.width, y: r.maxY), control: CGPoint(x: left, y: r.maxY))
            // A flat edge at rest. Sagging, it leaves both corners level and is level again at its lowest, so there is never a kink.
            let start = left + a.width, end = right - b.width, middle = (start + end) / 2, lean = (end - start) / 4
            let lowest = r.maxY + bulge
            p.addCurve(to: CGPoint(x: middle, y: lowest), control1: CGPoint(x: start + lean, y: r.maxY), control2: CGPoint(x: middle - lean, y: lowest))
            p.addCurve(to: CGPoint(x: end, y: r.maxY), control1: CGPoint(x: middle + lean, y: lowest), control2: CGPoint(x: end - lean, y: r.maxY))
            p.addQuadCurve(to: CGPoint(x: right, y: r.maxY - b.height), control: CGPoint(x: right, y: r.maxY))
            p.addLine(to: CGPoint(x: right, y: r.minY + flare))
            p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: right, y: r.minY))
            p.closeSubpath()
            return p
        }

        /// All of it drawn out into one round bubble, or nothing when nothing pulls.
        ///
        /// All of the outline comes along: most where it's drawn from, and less and less all the way round to where it meets
        /// the top of the screen on each side. Moving only what's near the mouse leaves a spike.
        func pulled(by reach: Reach) -> Path? {
            let x = reach.pull.dx, y = reach.pull.dy, length = hypot(x, y), peak = reach.along
            guard length > 0.02 else { return nil }
            // How far round the outline things are, from 0 at one end to 1 at the other.
            let round = r.height * 2 + right - left
            func share(_ t: CGFloat) -> CGFloat {
                let a = t * (1 - peak), b = (1 - t) * peak
                guard a > 0, b > 0 else { return 0 }
                return pow(4 * a * b / ((a + b) * (a + b)), 1.4)
            }

            // Sideways, the top slides along the edge of the screen too: held still, it would pinch into a neck. The far
            // side stays where it is, or it would be dragged in over the notch.
            func shareAcross(_ t: CGFloat) -> CGFloat { share((t + 0.09) / 1.18) * (x > 0 ? t : 1 - t) }
            // A corner that's been stretched is rounder, and runs into the sagging underside without a kink. The notch
            // in the screen has a corner of its own, which this has to stay outside of.
            func rounder(_ t: CGFloat) -> CGSize {
                let s = share(t)
                return CGSize(width: s * (length + 2 * max(y, 0)), height: s * length * 0.4)
            }
            let points = path(rounder: rounder(r.height / round), rounder(1 - r.height / round)).evenly(every: 2)
            var out = Path()
            for (i, p) in points.enumerated() {
                let t = CGFloat(i) / CGFloat(points.count - 1)
                let q = CGPoint(x: p.x + x * shareAcross(t), y: max(p.y + y * share(t), r.minY))
                if i == 0 { out.move(to: q) } else { out.addLine(to: q) }
            }
            out.closeSubpath()
            return out
        }
    }
}

private extension Path {
    /// Points the same distance apart along the first open stretch of the path, both ends included.
    func evenly(every gap: CGFloat) -> [CGPoint] {
        var fine: [CGPoint] = [], at = CGPoint.zero
        func curve(_ steps: Int, _ point: (CGFloat) -> CGPoint) { for i in 1...steps { fine.append(point(CGFloat(i) / CGFloat(steps))) } }
        forEach { element in
            switch element {
            case .move(let p): fine.append(p); at = p
            case .line(let p): fine.append(p); at = p
            case .quadCurve(let p, let c):
                let from = at
                curve(12) { t in
                    let u = 1 - t
                    return CGPoint(x: u * u * from.x + 2 * u * t * c.x + t * t * p.x, y: u * u * from.y + 2 * u * t * c.y + t * t * p.y)
                }
                at = p
            case .curve(let p, let a, let b):
                let from = at
                curve(24) { t in
                    let u = 1 - t, i = u * u * u, j = 3 * u * u * t, k = 3 * u * t * t, l = t * t * t
                    return CGPoint(x: i * from.x + j * a.x + k * b.x + l * p.x, y: i * from.y + j * a.y + k * b.y + l * p.y)
                }
                at = p
            case .closeSubpath: break
            }
        }
        guard let first = fine.first, let last = fine.last else { return [] }
        let lengths = zip(fine, fine.dropFirst()).map { hypot($1.x - $0.x, $1.y - $0.y) }, total = lengths.reduce(0, +)
        let count = max(Int((total / gap).rounded(.up)), 1), step = total / CGFloat(count)
        var points = [first], passed: CGFloat = 0
        for (i, length) in lengths.enumerated() where length > 0 {
            while points.count < count, CGFloat(points.count) * step <= passed + length {
                let t = (CGFloat(points.count) * step - passed) / length
                points.append(CGPoint(x: fine[i].x + (fine[i + 1].x - fine[i].x) * t, y: fine[i].y + (fine[i + 1].y - fine[i].y) * t))
            }
            passed += length
        }
        return points + [last]
    }
}
