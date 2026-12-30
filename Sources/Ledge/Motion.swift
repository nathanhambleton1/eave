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
    /// Called once everything has come to rest.
    var onRest: () -> Void = {}
    /// 1 except while being filmed, when time runs slower so each frame can be looked at.
    var slowness = 1.0

    private weak var view: NSView?
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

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
        width.go(to: size.width + (on ? 10 : 0), response: 0.24, damping: 0.6)
        height.go(to: size.height + (on ? 5 : 0), response: 0.22, damping: 0.6)
        bulge.go(to: on ? 5 : 0, response: 0.24, damping: 0.6)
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
        let passed = last == 0 ? 1.0 / 120 : min(link.targetTimestamp - last, 1.0 / 20)
        last = link.targetTimestamp
        advance(by: passed / slowness)
        publish()
        if isResting {
            link.invalidate()
            self.link = nil
            for part in [\Motion.width, \.height, \.flare, \.corner, \.bulge, \.ink, \.glint] { self[keyPath: part].jump(to: self[keyPath: part].target) }
            publish()
            onRest()
        }
    }

    func advance(by time: Double) {
        width.step(time); height.step(time); flare.step(time); corner.step(time)
        bulge.step(time); ink.step(time); glint.step(time)
    }

    var isResting: Bool {
        width.isResting(within: 0.25) && height.isResting(within: 0.25) && flare.isResting(within: 0.1) && corner.isResting(within: 0.1)
            && bulge.isResting(within: 0.15) && ink.isResting(within: 0.004) && glint.isResting(within: 0.01)
    }

    private func publish() {
        let model = NotchModel.shared
        model.width = width.value
        model.height = height.value
        model.flare = flare.value
        model.corner = corner.value
        model.bulge = bulge.value
        model.ink = min(max(ink.value, 0), 1)
        model.glint = min(max(glint.value, 0), 1)
    }
}
