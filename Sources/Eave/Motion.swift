import AppKit

/// One damped spring. It keeps its speed when it's sent somewhere new, so interrupting a move never jolts.
struct Spring {
    var value: Double
    var velocity = 0.0
    private(set) var target: Double
    private var response = 0.35
    private var damping = 0.8
    private var wait = 0.0

    init(_ value: Double) { self.value = value; target = value }

    /// `response` is roughly how long it takes in seconds. `damping` of 1 stops dead; lower swings past first.
    mutating func go(to target: Double, response: Double, damping: Double, after wait: Double = 0) {
        self.target = target
        self.response = response
        self.damping = damping
        self.wait = wait
    }

    mutating func jump(to value: Double) { self.value = value; target = value; velocity = 0; wait = 0 }

    mutating func step(_ time: Double) {
        var time = time
        if wait > 0 {
            let waited = min(wait, time)
            wait -= waited
            time -= waited
        }
        let pull = 2 * Double.pi / response
        while time > 0 {
            let dt = min(time, 1.0 / 960)
            velocity += (-pull * pull * (value - target) - 2 * damping * pull * velocity) * dt
            value += velocity * dt
            time -= dt
        }
    }

    /// `closeness` is how near counts as there.
    func isResting(within closeness: Double) -> Bool { wait <= 0 && abs(value - target) < closeness && abs(velocity) < closeness * 20 }
}

/// Moves the panel's outline. Every part has a spring of its own, which is what makes it look liquid: the drop
/// falls before it spreads, and its underside wobbles after both have stopped.
///
/// SwiftUI's own animations can't do this. Given several at once with different timing it blends them, and the
/// panel closed to two thirds of the notch before growing back. The display only calls while something is moving.
@MainActor
final class Motion: NSObject {
    var width = Spring(0), height = Spring(0), flare = Spring(NotchModel.closedFlare), corner = Spring(NotchModel.closedCorner)
    var bulge = Spring(0), ink = Spring(1), glint = Spring(0)
    /// Which way the closed notch is drawn, how far, and from where round its outline. The springs are on the pull and not
    /// on the mouse, so however it moves, even flicked past a corner, the outline can't jolt.
    var pullX = Spring(0), pullY = Spring(0), along = Spring(0.5)
    /// Called once everything has come to rest.
    var onRest: () -> Void = {}
    /// How much longer everything takes, as chosen in the settings. While being filmed, long enough to look at each frame.
    var slowness = 1.0

    private weak var view: NSView?
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || Prefs.shared.settings.pace == .none }

    init(view: NSView) { self.view = view }

    /// The notch lets go of a drop: it falls, spreads, and clears from ink to glass on the way.
    func pour(to size: CGSize) {
        guard !reduce else { return plain(to: size, open: true) }
        height.go(to: size.height, response: 0.40, damping: 0.70)
        width.go(to: size.width, response: 0.43, damping: 0.74, after: 0.05)
        corner.go(to: NotchModel.openCorner, response: 0.40, damping: 0.85)
        ink.go(to: 0, response: 0.42, damping: 1, after: 0.07)
        // A push rather than a destination: the underside sags, then swings back past flat before it settles.
        bulge.go(to: 0, response: 0.46, damping: 0.30)
        bulge.velocity = 640
        flare.go(to: NotchModel.openFlare, response: 0.42, damping: 0.55)
        flare.velocity = 260
        glint.jump(to: 0)
        glint.go(to: 1, response: 1.0, damping: 1, after: 0.12)
        pullX.go(to: 0, response: 0.16, damping: 1)
        pullY.go(to: 0, response: 0.16, damping: 1)
        start()
    }

    /// Drawn back up into the notch, narrowing before it lifts.
    func retract(to size: CGSize) {
        guard !reduce else { return plain(to: size, open: false) }
        width.go(to: size.width, response: 0.30, damping: 0.92)
        height.go(to: size.height, response: 0.32, damping: 0.88, after: 0.03)
        corner.go(to: NotchModel.closedCorner, response: 0.32, damping: 1)
        flare.go(to: NotchModel.closedFlare, response: 0.32, damping: 1)
        bulge.go(to: 0, response: 0.24, damping: 0.8)
        ink.go(to: 1, response: 0.20, damping: 1)
        glint.jump(to: 0)
        start()
    }

    /// From one tab's size to another's, with a small ripple.
    func morph(to size: CGSize) {
        guard !reduce else { return plain(to: size, open: true) }
        let change = size.height - height.value
        height.go(to: size.height, response: 0.34, damping: 0.80)
        width.go(to: size.width, response: 0.34, damping: 0.85)
        if abs(change) > 30 {
            bulge.go(to: 0, response: 0.36, damping: 0.38)
            bulge.velocity += min(max(change * 1.6, -220), 260)
        }
        start()
    }

    /// The closed notch swells under the mouse, before anything opens.
    func swell(_ size: CGSize, _ on: Bool) {
        guard !reduce else { return }
        width.go(to: size.width + (on ? 10 : 0), response: 0.30, damping: 0.85)
        height.go(to: size.height + (on ? 5 : 0), response: 0.30, damping: 0.85)
        bulge.go(to: on ? 5 : 0, response: 0.30, damping: 0.85)
        start()
    }

    /// Leans towards the mouse, a little behind it, or lets go when there's nowhere to lean. Thick and slow: it
    /// gathers and sinks back without ever springing.
    func lean(toward point: CGPoint?) {
        guard !reduce else { return }
        if let point {
            let reach = NotchShape.Reach(toward: point, from: CGSize(width: width.target, height: height.target))
            // Starting out, it's drawn straight at the mouse instead of rolling round from wherever it was last.
            if hypot(pullX.value, pullY.value) < 0.5 { along.jump(to: reach.along) }
            along.go(to: reach.along, response: 0.5, damping: 1)
            pullX.go(to: reach.pull.dx, response: 0.65, damping: 1)
            pullY.go(to: reach.pull.dy, response: 0.65, damping: 1)
        } else {
            guard pullX.target != 0 || pullY.target != 0 else { return }
            pullX.go(to: 0, response: 0.75, damping: 1)
            pullY.go(to: 0, response: 0.75, damping: 1)
        }
        start()
    }

    func widen(to width: Double) {
        self.width.go(to: width, response: reduce ? 0.15 : 0.42, damping: reduce ? 1 : 0.74)
        start()
    }

    /// With Reduce Motion on: straight there, quickly.
    private func plain(to size: CGSize, open: Bool) {
        width.go(to: size.width, response: 0.16, damping: 1)
        height.go(to: size.height, response: 0.16, damping: 1)
        corner.go(to: open ? NotchModel.openCorner : NotchModel.closedCorner, response: 0.16, damping: 1)
        flare.go(to: open ? NotchModel.openFlare : NotchModel.closedFlare, response: 0.16, damping: 1)
        ink.go(to: open ? 0 : 1, response: 0.16, damping: 1)
        pullX.jump(to: 0)
        pullY.jump(to: 0)
        bulge.jump(to: 0)
        glint.jump(to: 0)
        start()
    }

    func rest(at size: CGSize) {
        width.jump(to: size.width)
        height.jump(to: size.height)
        publish()
    }

    var isMoving: Bool { link != nil }

    private func start() {
        guard link == nil, let view else { return }
        last = 0
        let link = view.displayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        // A stall, such as waking from sleep, shouldn't make the panel leap.
        let passed = last == 0 ? 1.0 / 120 : min(link.targetTimestamp - last, 1.0 / 30)
        last = link.targetTimestamp
        advance(by: passed / slowness)
        publish()
        if isResting {
            link.invalidate()
            self.link = nil
            for part in [\Motion.width, \.height, \.flare, \.corner, \.bulge, \.ink, \.glint, \.pullX, \.pullY, \.along] { self[keyPath: part].jump(to: self[keyPath: part].target) }
            publish()
            onRest()
        }
    }

    func advance(by time: Double) {
        width.step(time); height.step(time); flare.step(time); corner.step(time)
        bulge.step(time); ink.step(time); glint.step(time)
        pullX.step(time); pullY.step(time); along.step(time)
    }

    var isResting: Bool {
        width.isResting(within: 0.25) && height.isResting(within: 0.25) && flare.isResting(within: 0.1) && corner.isResting(within: 0.1)
            && bulge.isResting(within: 0.15) && ink.isResting(within: 0.004) && glint.isResting(within: 0.01)
            && pullX.isResting(within: 0.1) && pullY.isResting(within: 0.1) && along.isResting(within: 0.002)
    }

    private func publish() {
        let outline = NotchModel.Outline(
            width: width.value, height: height.value, flare: flare.value, corner: corner.value, bulge: bulge.value,
            reach: .init(along: along.value, pull: CGVector(dx: pullX.value, dy: pullY.value)),
            ink: min(max(ink.value, 0), 1), glint: min(max(glint.value, 0), 1))
        if NotchModel.shared.outline != outline { NotchModel.shared.outline = outline }
    }
}
