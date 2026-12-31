import SwiftUI

struct RootView: View {
    @Environment(NotchModel.self) private var model

    var body: some View {
        let now = model.outline
        let shape = NotchShape(flare: now.flare, corner: now.corner, bulge: now.bulge, reach: now.reach)
        // What's inside never moves; the outline is a window that opens over it. Laying the contents out again in the
        // outline's new size for every frame would be most of the work of opening.
        let opening = Hanging(shape: shape, size: CGSize(width: max(now.width, 1), height: max(now.height, 1)))
        let slowness = NotchController.shared.motion.slowness, glass = Prefs.shared.settings.glass
        ZStack(alignment: .top) {
            if model.glassy {
                ZStack {
                    Color.clear.glassEffect(.regular.tint(.black.opacity(glass.tint)), in: shape)
                    InkCloud(notch: model.notch, glass: glass).clipShape(shape)
                    Rim(shape: shape, glint: now.glint, accent: Theme.accentHex).opacity(1 - now.ink)
                }
                .frame(width: opening.size.width, height: opening.size.height)
            }
            opening.fill(.black).opacity(model.hasNotch || model.glassy ? now.ink : 0)
                .onTapGesture { if !model.isOpen { NotchController.shared.open(.home) } }

            MusicWings()
                .allowsHitTesting(false)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .opacity(model.isOpen ? 0 : 1)
                .animation(.easeOut(duration: model.isOpen ? 0.08 : 0.2).delay(model.isOpen ? 0 : 0.16 * slowness), value: model.isOpen)
                .clipShape(opening)

            // Always here, even while closed: building it takes longer than a frame, which is no way to start
            // an animation. Hidden, nothing in it changes, so it costs nothing to keep.
            OpenPanel()
                .frame(width: NotchModel.openWidth)
                .animation(model.surfaced ? .smooth(duration: 0.32 * slowness).delay(0.10 * slowness) : nil) {
                    $0.modifier(Surfacing(amount: model.surfaced ? 0 : 1, fades: false))
                }
                .animation(model.isOpen ? .smooth(duration: 0.32 * slowness).delay(0.10 * slowness) : .easeOut(duration: 0.10 * slowness)) {
                    $0.opacity(model.isOpen ? 1 : 0)
                }
                .allowsHitTesting(model.isOpen)
                .accessibilityHidden(!model.isOpen)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .clipShape(opening)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(Theme.ink)
        .tint(Theme.accent)
        .environment(\.colorScheme, .dark)
    }
}

private extension Settings.Glass {
    var tint: Double {
        switch self { case .clear: 0.08; case .normal: 0.18; case .dark: 0.40 }
    }

    /// The black over it at the top and at the bottom, which keeps text readable over a white page whatever the glass picks up.
    var shade: (top: CGFloat, bottom: CGFloat) {
        switch self { case .clear: (0.34, 0.20); case .normal: (0.44, 0.32); case .dark: (0.68, 0.60) }
    }
}

/// The outline at its own size, hanging from the top middle of whatever it's given.
private struct Hanging: Shape {
    let shape: NotchShape
    let size: CGSize

    func path(in r: CGRect) -> Path {
        shape.path(in: CGRect(x: r.midX - size.width / 2, y: r.minY, width: size.width, height: size.height))
    }
}

/// Content rises into focus, as if coming up through the glass.
private struct Surfacing: ViewModifier {
    var amount: Double
    /// How far it travels and blurs. It always fades all the way: whatever is left when a transition ends vanishes in one frame.
    var depth = 1.0
    var fades = true

    func body(content: Content) -> some View {
        content
            .blur(radius: amount * depth * 14)
            .scaleEffect(1 - amount * depth * 0.08, anchor: .top)
            .offset(y: amount * depth * -18)
            .opacity(fades ? 1 - amount : 1)
    }
}

/// The notch's black, bleeding out into the glass around it and thinning as it goes.
///
/// Two gradient layers, which the graphics chip paints at whatever size they are. Drawn by the app instead, they had
/// to be painted again for every frame of the panel opening, and that took longer than everything else put together.
private struct InkCloud: NSViewRepresentable {
    let notch: CGSize
    let glass: Settings.Glass

    func makeNSView(context: Context) -> InkView { InkView(notch: notch, glass: glass) }
    func updateNSView(_ view: InkView, context: Context) { (view.notch, view.glass) = (notch, glass) }

    final class InkView: NSView {
        var notch: CGSize { didSet { if notch != oldValue { needsLayout = true } } }
        var glass: Settings.Glass { didSet { if glass != oldValue { darken() } } }
        private let shade = CAGradientLayer(), cloud = CAGradientLayer()

        init(notch: CGSize, glass: Settings.Glass) {
            (self.notch, self.glass) = (notch, glass)
            super.init(frame: .zero)
            wantsLayer = true
            layerContentsRedrawPolicy = .never
            func black(_ opacity: CGFloat) -> CGColor { CGColor(gray: 0, alpha: opacity) }
            darken()
            shade.startPoint = CGPoint(x: 0.5, y: 0)
            shade.endPoint = CGPoint(x: 0.5, y: 1)
            cloud.type = .radial
            cloud.colors = [black(1), black(0.88), black(0.5), black(0.16), black(0)]
            cloud.startPoint = CGPoint(x: 0.5, y: 0)
            layer?.addSublayer(shade)
            layer?.addSublayer(cloud)
        }

        required init?(coder: NSCoder) { fatalError() }
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        private func darken() { shade.colors = [glass.shade.top, glass.shade.bottom].map { CGColor(gray: 0, alpha: $0) } }

        override func layout() {
            super.layout()
            let size = bounds.size
            guard size.width > 1, size.height > 1 else { return }
            // A circle of ink squashed flat, so it spreads along the top further than it runs down.
            let reach = max(size.width * 0.60, notch.width), edge = min(notch.width / 2 / reach, 0.6)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            shade.frame = bounds
            cloud.frame = bounds
            cloud.endPoint = CGPoint(x: 0.5 + reach / size.width, y: min(size.height * 0.85, 150) / size.height)
            cloud.locations = [0, edge, edge + (1 - edge) * 0.35, edge + (1 - edge) * 0.7, 1].map { NSNumber(value: Double($0)) }
            CATransaction.commit()
        }
    }
}

/// Light on the edge of the glass, and one glint that runs from the notch down both sides as it opens.
///
/// Gradient layers seen through an outline, for the same reason as the ink: a gradient stroke drawn by the app
/// repaints the whole panel for every frame.
private struct Rim: NSViewRepresentable {
    let shape: NotchShape
    var glint: Double
    let accent: UInt32

    func makeNSView(context: Context) -> RimView { RimView(accent: accent) }
    func updateNSView(_ view: RimView, context: Context) { view.accent = accent; view.show(shape, glint) }

    final class RimView: NSView {
        private let rim = CAGradientLayer(), rimLine = CAShapeLayer()
        private let shine = CAGradientLayer(), shineLine = CAShapeLayer(), haze = CAGradientLayer(), hazeLine = CAShapeLayer()
        private var shape = NotchShape(flare: 0, corner: 0), glint = 0.0
        var accent: UInt32 { didSet { if accent != oldValue { color() } } }
        /// The outline sags, swings and flares past its frame.
        private static let room: CGFloat = 80

        init(accent: UInt32) {
            self.accent = accent
            super.init(frame: .zero)
            wantsLayer = true
            layerContentsRedrawPolicy = .never
            rim.colors = [0, 0.16, 0.55].map { CGColor(gray: 1, alpha: $0) }
            rim.startPoint = CGPoint(x: 0.5, y: 0)
            rim.endPoint = CGPoint(x: 0.5, y: 1)
            color()
            for (light, line, width) in [(rim, rimLine, 1.0), (haze, hazeLine, 5.0), (shine, shineLine, 2.0)] {
                line.fillColor = nil
                line.strokeColor = .black
                line.lineWidth = width
                light.mask = line
                layer?.addSublayer(light)
            }
            for light in [shine, haze] {
                light.startPoint = CGPoint(x: 0, y: 0.5)
                light.endPoint = CGPoint(x: 1, y: 0.5)
            }
        }

        required init?(coder: NSCoder) { fatalError() }
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        private func color() {
            let accent = NSColor(Color(hex: accent)), clear = accent.withAlphaComponent(0).cgColor
            shine.colors = [clear, CGColor(gray: 1, alpha: 0.75), clear, clear, CGColor(gray: 1, alpha: 0.75), clear]
            // Wide and faint around thin and bright passes for a blur, and costs nothing.
            let soft = accent.withAlphaComponent(0.28).cgColor
            haze.colors = [clear, soft, clear, clear, soft, clear]
        }

        func show(_ shape: NotchShape, _ glint: Double) {
            guard shape != self.shape || glint != self.glint else { return }
            self.shape = shape
            self.glint = glint
            needsLayout = true
        }

        override func layout() {
            super.layout()
            let size = bounds.size, room = Self.room
            guard size.width > 1, size.height > 1 else { return }
            let outline = shape.path(in: CGRect(x: room, y: 0, width: size.width, height: size.height)).cgPath
            let area = CGRect(x: -room, y: 0, width: size.width + room * 2, height: size.height + room)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let shining = glint > 0 && glint < 1
            shine.isHidden = !shining
            haze.isHidden = !shining
            for (light, line) in [(rim, rimLine), (shine, shineLine), (haze, hazeLine)] where !light.isHidden {
                light.frame = area
                line.frame = light.bounds
                line.path = outline
            }
            let bottom = size.height / area.height
            rim.locations = [0, NSNumber(value: 0.35 * bottom), NSNumber(value: bottom)]
            if shining {
                // Two bright spots leaving the middle for the edges.
                let spread = glint * 0.5, w = 0.09
                func at(_ x: Double, _ low: Double) -> NSNumber {
                    NSNumber(value: (Double(room) + min(max(x, low), low + 0.5) * size.width) / area.width)
                }
                let places = [(0.5 - spread, 0.0), (0.5 + spread, 0.5)].flatMap { spot, low in [at(spot - w, low), at(spot, low), at(spot + w, low)] }
                for light in [shine, haze] {
                    light.locations = places
                    light.opacity = Float(1 - glint * glint)
                }
            }
            CATransaction.commit()
        }
    }
}

private struct OpenPanel: View {
    @Environment(NotchModel.self) private var model

    var body: some View {
        let slowness = NotchController.shared.motion.slowness
        let sunk = AnyTransition.modifier(active: Surfacing(amount: 1, depth: 0.6), identity: Surfacing(amount: 0))
        VStack(spacing: 0) {
            TopBar().frame(height: model.notch.height)
            ZStack(alignment: .top) {
                kept(.home) { HomeView() }
                kept(.clipboard) { ClipboardView() }
                if !model.tab.isKept {
                    content
                        .frame(height: model.tab == .search ? model.searchHeight : model.tab.contentHeight, alignment: .top)
                        .coordinateSpace(.named(TypingField.space))
                        // Opened again, it starts afresh.
                        .id("\(model.tab.rawValue) \(model.session)")
                        // The old tab is nearly gone before the new one is readable, so their words never tangle.
                        .transition(.asymmetric(insertion: sunk.animation(.smooth(duration: 0.30 * slowness).delay(0.05 * slowness)),
                                                removal: sunk.animation(.easeOut(duration: 0.18 * slowness))))
                }
            }
            .padding(.horizontal, NotchModel.openFlare + 20)
            .frame(maxWidth: .infinity, alignment: .top)
        }
    }

    /// Comes and goes just as the others do, but is only ever hidden.
    private func kept(_ tab: Tab, @ViewBuilder _ view: () -> some View) -> some View {
        let shown = model.tab == tab, slowness = NotchController.shared.motion.slowness
        return view()
            .frame(height: tab.contentHeight, alignment: .top)
            .coordinateSpace(.named(TypingField.space))
            .animation(shown ? .smooth(duration: 0.30 * slowness).delay(0.05 * slowness) : .easeOut(duration: 0.18 * slowness)) {
                $0.modifier(Surfacing(amount: shown ? 0 : 1, depth: 0.6))
            }
            .allowsHitTesting(shown)
            .accessibilityHidden(!shown)
    }

    @ViewBuilder private var content: some View {
        switch model.tab {
        case .home, .clipboard: EmptyView()
        case .shelf: ShelfView()
        case .system: SystemView()
        case .settings: SettingsView()
        case .search: SearchView()
        }
    }
}

/// Tabs to the left of the notch, tools to the right.
private struct TopBar: View {
    @Environment(NotchModel.self) private var model
    @Namespace private var glass

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 1) {
                ForEach(Prefs.shared.settings.tabs, id: \.self) { tab in TabButton(tab: tab, glass: glass) }
            }
            .animation(.smooth(duration: 0.28 * NotchController.shared.motion.slowness), value: model.tab)
            .frame(maxWidth: .infinity, alignment: .leading)

            Color.clear.frame(width: model.notch.width)

            HStack(spacing: 4) {
                SearchButton()
                IconButton(symbol: "gearshape.fill", label: "Settings", size: 12, box: 24, on: model.tab == .settings) {
                    NotchController.shared.open(.settings, byKeyboard: model.byKeyboard)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, NotchModel.openFlare + 10)
        .padding(.top, 4)
    }
}

private struct TabButton: View {
    let tab: Tab
    let glass: Namespace.ID
    @Environment(NotchModel.self) private var model
    @State private var hovering = false

    var body: some View {
        let on = model.tab == tab
        Button { NotchController.shared.open(tab, byKeyboard: model.byKeyboard) } label: {
            Text(tab.rawValue)
                .font(Theme.mono(11, on ? .bold : .medium))
                .foregroundStyle(on ? Theme.accent : hovering ? Theme.ink : Theme.dim)
                .fixedSize()
                // The capsule slides; the word just changes. Animated, it would be drawn again letter by letter for every frame.
                .transaction { $0.animation = nil }
                .padding(.horizontal, 8)
                .frame(height: 24)
                .background { if on { Capsule().fill(.black.opacity(0.38)).overlay(CapsuleEdge()).matchedGeometryEffect(id: "tab", in: glass) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(Press())
        .onHover { hovering = $0 }
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The lit edge of an inset capsule, as in Theme, for one that changes size as it slides. Redrawing even something this
/// small for every frame means waiting each time for the screen to be done with the last one, so it's layers instead.
private struct CapsuleEdge: NSViewRepresentable {
    func makeNSView(context: Context) -> EdgeView { EdgeView() }
    func updateNSView(_ view: EdgeView, context: Context) {}

    final class EdgeView: NSView {
        private let light = CAGradientLayer(), line = CAShapeLayer()

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            layerContentsRedrawPolicy = .never
            light.colors = [CGColor(gray: 1, alpha: 0.45), CGColor(gray: 1, alpha: 0.04)]
            light.startPoint = CGPoint(x: 0.5, y: 0)
            light.endPoint = CGPoint(x: 0.5, y: 1)
            line.fillColor = nil
            line.strokeColor = .black
            line.lineWidth = 0.75
            light.mask = line
            layer?.addSublayer(light)
        }

        required init?(coder: NSCoder) { fatalError() }
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            let edge = bounds.insetBy(dx: 0.375, dy: 0.375)
            guard edge.width > 0, edge.height > 0 else { return }
            let round = min(edge.width, edge.height) / 2
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            light.frame = bounds
            line.frame = light.bounds
            line.path = CGPath(roundedRect: edge, cornerWidth: round, cornerHeight: round, transform: nil)
            CATransaction.commit()
        }
    }
}

private struct SearchButton: View {
    @Environment(NotchModel.self) private var model
    @State private var hovering = false

    var body: some View {
        let on = model.tab == .search
        Button { NotchController.shared.open(.search, byKeyboard: true) } label: {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 11, weight: .bold))
                Text("search").font(Theme.mono(11, .medium))
                Text(model.shortcut).font(Theme.mono(10.5)).opacity(0.7)
            }
            .foregroundStyle(on ? Theme.accent : hovering ? Theme.ink : Theme.dim)
            .fixedSize()
            .padding(.horizontal, 10)
            .frame(height: 24)
            .inset(Capsule(), lit: on || hovering, deep: on)
            .contentShape(Capsule())
        }
        .buttonStyle(Press())
        .onHover { hovering = $0 }
    }
}

// MARK: Closed

/// The cover and moving bars on either side of the closed notch while something plays.
private struct MusicWings: View {
    @Environment(NotchModel.self) private var model

    var body: some View {
        let music = Music.shared, prefs = Prefs.shared
        if model.showsMusic {
            HStack(spacing: 0) {
                Cover(image: music.artwork, size: model.notch.height - 12, corner: 5)
                Spacer(minLength: 0)
                Bars(color: Theme.accentHex, moving: !model.isOpen && prefs.settings.barsDance && !prefs.isEased).frame(width: 18, height: 13)
            }
            .padding(.horizontal, NotchModel.closedFlare + 9)
            .frame(width: model.closedSize.width, height: model.notch.height)
            .transition(.opacity.combined(with: .scale(scale: 0.6)))
            .accessibilityElement()
            .accessibilityLabel("Playing \(music.title) by \(music.artist)")
        }
    }
}

struct Cover: View {
    let image: NSImage?
    let size: CGFloat
    let corner: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "music.note").font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(Theme.dim)
            }
        }
        .frame(width: size, height: size)
        .background(.white.opacity(0.08))
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.16), lineWidth: 0.75))
    }
}

/// Bars that rise and fall while something plays. Core Animation runs them, so the app itself does nothing, and
/// they hold still while the panel covers them.
struct Bars: NSViewRepresentable {
    let color: UInt32
    var moving = true

    func makeNSView(context: Context) -> BarsView { BarsView(color: color) }
    func updateNSView(_ view: BarsView, context: Context) { (view.moving, view.color) = (moving, color) }

    final class BarsView: NSView {
        var moving = true { didSet { if moving != oldValue { hold(!moving) } } }
        var color: UInt32 { didSet { if color != oldValue { bars.forEach { $0.backgroundColor = NSColor(Color(hex: color)).cgColor } } } }
        private var bars: [CALayer] = []
        /// How high each bar goes, and how long it takes to get through the list. No two take the same time, so
        /// together they only repeat every eight seconds. Each ends where it starts, so there's no jump when it goes round.
        private static let tunes: [(heights: [CGFloat], seconds: Double)] = [
            ([0.35, 0.85, 0.45, 1.0, 0.55, 0.25, 0.75, 0.35], 2.0), ([0.9, 0.4, 0.7, 0.25, 0.8, 1.0, 0.35, 0.9], 1.6),
            ([0.5, 1.0, 0.3, 0.65, 0.9, 0.4, 0.8, 0.5], 8.0 / 3), ([0.7, 0.3, 0.9, 0.45, 0.25, 0.7, 1.0, 0.7], 4.0 / 3),
        ]

        init(color: UInt32) {
            self.color = color
            super.init(frame: .zero)
            wantsLayer = true
            layerContentsRedrawPolicy = .never
            for _ in Self.tunes {
                let bar = CALayer()
                bar.backgroundColor = NSColor(Color(hex: color)).cgColor
                bar.anchorPoint = CGPoint(x: 0.5, y: 0)
                layer?.addSublayer(bar)
                bars.append(bar)
            }
        }

        required init?(coder: NSCoder) { fatalError() }

        override func layout() {
            super.layout()
            let step = bounds.width / CGFloat(bars.count), width = (step - 1.5).rounded()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (i, bar) in bars.enumerated() {
                bar.bounds = CGRect(x: 0, y: 0, width: width, height: bounds.height)
                // On whole pixels, or the sides blur.
                bar.position = CGPoint(x: (CGFloat(i) * step * 2).rounded() / 2 + width / 2, y: 0)
            }
            CATransaction.commit()
            animate()
        }

        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window != nil { animate() } }

        /// Starts the bars if they aren't going already. Starting them again would make them jump.
        private func animate() {
            let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            for (bar, tune) in zip(bars, Self.tunes) where still || window == nil || bar.animation(forKey: "bars") == nil {
                bar.transform = CATransform3DMakeScale(1, tune.heights[0], 1)
                bar.removeAllAnimations()
                guard !still, window != nil else { continue }
                let animation = CAKeyframeAnimation(keyPath: "transform.scale.y")
                animation.values = tune.heights
                animation.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: tune.heights.count - 1)
                animation.duration = tune.seconds
                animation.repeatCount = .infinity
                animation.isRemovedOnCompletion = false
                // Half of a 60 Hz display's frames: smooth at this size, for half the work.
                animation.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 30, preferred: 30)
                bar.add(animation, forKey: "bars")
            }
        }

        /// Stops the clock for the bars, or picks up from where it stopped.
        private func hold(_ on: Bool) {
            guard let layer, on == (layer.speed != 0) else { return }
            if on {
                let now = layer.convertTime(CACurrentMediaTime(), from: nil)
                layer.speed = 0
                layer.timeOffset = now
            } else {
                let stopped = layer.timeOffset
                layer.speed = 1
                layer.timeOffset = 0
                layer.beginTime = 0
                layer.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) - stopped
            }
        }
    }
}
