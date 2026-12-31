import SwiftUI

struct RootView: View {
    @Environment(NotchModel.self) private var model

    var body: some View {
        let shape = NotchShape(flare: model.flare, corner: model.corner, bulge: model.bulge)
        let slowness = NotchController.shared.motion.slowness
        ZStack(alignment: .top) {
            if model.glassy {
                Color.clear.glassEffect(.regular.tint(.black.opacity(0.18)), in: shape)
                InkCloud(notch: model.notch).clipShape(shape)
                Rim(shape: shape, glint: model.glint).opacity(1 - model.ink)
            }
            shape.fill(.black).opacity(model.hasNotch || model.glassy ? model.ink : 0)
                .onTapGesture { if !model.isOpen { NotchController.shared.open(.home) } }

            MusicWings()
                .allowsHitTesting(false)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .frame(width: model.width, height: model.height)
                .opacity(model.isOpen ? 0 : 1)
                .animation(.easeOut(duration: model.isOpen ? 0.08 : 0.2).delay(model.isOpen ? 0 : 0.16 * slowness), value: model.isOpen)
                .clipShape(shape)

            // The outline clips from outside the condition: a view on its way out no longer hears about changes,
            // so clipping itself it would keep its old size and show outside the shrinking glass.
            ZStack(alignment: .top) {
                if model.isOpen {
                    OpenPanel()
                        .frame(width: NotchModel.openWidth)
                        .transition(.asymmetric(
                            insertion: .modifier(active: Surfacing(amount: 1), identity: Surfacing(amount: 0)).animation(.smooth(duration: 0.32 * slowness).delay(0.10 * slowness)),
                            removal: .opacity.animation(.easeOut(duration: 0.10 * slowness))))
                }
            }
            .frame(width: max(model.width, 1), height: max(model.height, 1), alignment: .top)
            .clipShape(shape)
        }
        .frame(width: max(model.width, 1), height: max(model.height, 1))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(Theme.ink)
        .tint(Theme.accent)
        .environment(\.colorScheme, .dark)
    }
}

/// Content rises into focus, as if coming up through the glass.
private struct Surfacing: ViewModifier {
    var amount: Double
    /// How far it travels and blurs. It always fades all the way: whatever is left when a transition ends vanishes in one frame.
    var depth = 1.0

    func body(content: Content) -> some View {
        content
            .blur(radius: amount * depth * 14)
            .scaleEffect(1 - amount * depth * 0.08, anchor: .top)
            .offset(y: amount * depth * -18)
            .opacity(1 - amount)
    }
}

/// The notch's black, bleeding out into the glass around it and thinning as it goes.
private struct InkCloud: View {
    let notch: CGSize

    var body: some View {
        ZStack(alignment: .top) {
            // Keeps text readable over a white page, whatever the glass picks up.
            LinearGradient(colors: [.black.opacity(0.44), .black.opacity(0.32)], startPoint: .top, endPoint: .bottom)
            Canvas { context, size in
                // A circle of ink squashed flat, so it spreads along the top further than it runs down.
                let reach = max(size.width * 0.60, notch.width), squash = min(size.height * 0.85, 150) / reach
                context.scaleBy(x: 1, y: squash)
                let center = CGPoint(x: size.width / 2, y: 0)
                let edge = min(notch.width / 2 / reach, 0.6)
                context.fill(Path(ellipseIn: CGRect(x: center.x - reach, y: -reach, width: reach * 2, height: reach * 2)),
                             with: .radialGradient(Gradient(stops: [
                                .init(color: .black, location: 0), .init(color: .black.opacity(0.88), location: edge),
                                .init(color: .black.opacity(0.5), location: edge + (1 - edge) * 0.35),
                                .init(color: .black.opacity(0.16), location: edge + (1 - edge) * 0.7), .init(color: .clear, location: 1),
                             ]), center: center, startRadius: 0, endRadius: reach))
            }
        }
        .allowsHitTesting(false)
    }
}

/// Light on the edge of the glass, and one glint that runs from the notch down both sides as it opens.
private struct Rim: View {
    let shape: NotchShape
    var glint: Double

    var body: some View {
        ZStack {
            shape.stroke(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .white.opacity(0.16), location: 0.35),
                                                .init(color: .white.opacity(0.55), location: 1)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
            if glint > 0, glint < 1 {
                shape.stroke(LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing), lineWidth: 2)
                    .blur(radius: 1.5)
                    .opacity(1 - glint * glint)
                    .blendMode(.plusLighter)
            }
        }
        .allowsHitTesting(false)
    }

    /// Two bright spots leaving the middle for the edges.
    private var stops: [Gradient.Stop] {
        let spread = glint * 0.5, w = 0.09
        let spots = [0.5 - spread, 0.5 + spread]
        var stops: [Gradient.Stop] = []
        for (i, spot) in spots.enumerated() {
            let color = Theme.accent
            let low = i == 0 ? 0.0 : 0.5, high = i == 0 ? 0.5 : 1.0
            func at(_ x: Double) -> CGFloat { min(max(x, low), high) }
            stops += [.init(color: color.opacity(0), location: at(spot - w)), .init(color: .white, location: at(spot)), .init(color: color.opacity(0), location: at(spot + w))]
        }
        return stops
    }
}

private struct OpenPanel: View {
    @Environment(NotchModel.self) private var model

    var body: some View {
        let slowness = NotchController.shared.motion.slowness
        let sunk = AnyTransition.modifier(active: Surfacing(amount: 1, depth: 0.6), identity: Surfacing(amount: 0))
        VStack(spacing: 0) {
            TopBar().frame(height: model.notch.height)
            content
                .padding(.horizontal, NotchModel.openFlare + 20)
                .frame(maxWidth: .infinity, alignment: .top)
                .id(model.tab)
                // The old tab is nearly gone before the new one is readable, so their words never tangle.
                .transition(.asymmetric(insertion: sunk.animation(.smooth(duration: 0.30 * slowness).delay(0.05 * slowness)),
                                        removal: sunk.animation(.easeOut(duration: 0.18 * slowness))))
        }
    }

    @ViewBuilder private var content: some View {
        let height = model.tab == .search ? model.searchHeight : model.tab.contentHeight
        Group {
            switch model.tab {
            case .home: HomeView()
            case .clipboard: ClipboardView()
            case .shelf: ShelfView()
            case .system: SystemView()
            case .settings: SettingsView()
            case .search: SearchView()
            }
        }
        .frame(height: height, alignment: .top)
    }
}

/// Tabs to the left of the notch, tools to the right.
private struct TopBar: View {
    @Environment(NotchModel.self) private var model
    @Namespace private var glass

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 1) {
                ForEach(Tab.main, id: \.self) { tab in TabButton(tab: tab, glass: glass) }
            }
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
                .padding(.horizontal, 8)
                .frame(height: 24)
                .background { if on { Capsule().fill(.clear).inset(Capsule(), lit: true, deep: true).matchedGeometryEffect(id: "tab", in: glass) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(Press())
        .onHover { hovering = $0 }
        .accessibilityAddTraits(on ? .isSelected : [])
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
        let music = Music.shared
        if model.showsMusic {
            HStack(spacing: 0) {
                Cover(image: music.artwork, size: model.notch.height - 12, corner: 5)
                Spacer(minLength: 0)
                Bars(color: NSColor(Theme.accent)).frame(width: 18, height: 13)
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

/// Bars that step like a terminal's, a few times a second. Core Animation runs them, so the app itself does nothing.
struct Bars: NSViewRepresentable {
    let color: NSColor

    func makeNSView(context: Context) -> BarsView { BarsView(color: color) }
    func updateNSView(_ view: BarsView, context: Context) {}

    final class BarsView: NSView {
        private var bars: [CALayer] = []
        private static let steps: [[CGFloat]] = [
            [0.4, 0.8, 0.5, 1.0, 0.6, 0.3, 0.7, 0.4], [0.9, 0.5, 0.7, 0.3, 0.8, 1.0, 0.4, 0.9],
            [0.5, 1.0, 0.3, 0.6, 0.9, 0.5, 0.8, 0.5], [0.7, 0.4, 0.9, 0.5, 0.3, 0.7, 1.0, 0.7],
        ]

        init(color: NSColor) {
            super.init(frame: .zero)
            wantsLayer = true
            for _ in Self.steps {
                let bar = CALayer()
                bar.backgroundColor = color.cgColor
                bar.anchorPoint = CGPoint(x: 0.5, y: 0)
                layer?.addSublayer(bar)
                bars.append(bar)
            }
        }

        required init?(coder: NSCoder) { fatalError() }

        override func layout() {
            super.layout()
            let step = bounds.width / CGFloat(bars.count)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (i, bar) in bars.enumerated() {
                bar.bounds = CGRect(x: 0, y: 0, width: (step - 1.5).rounded(), height: bounds.height)
                bar.position = CGPoint(x: (CGFloat(i) + 0.5) * step, y: 0)
            }
            CATransaction.commit()
            animate()
        }

        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window != nil { animate() } }

        private func animate() {
            let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            for (bar, steps) in zip(bars, Self.steps) {
                bar.transform = CATransform3DMakeScale(1, steps[0], 1)
                bar.removeAllAnimations()
                guard !still, window != nil else { continue }
                let animation = CAKeyframeAnimation(keyPath: "transform.scale.y")
                animation.values = steps
                animation.calculationMode = .discrete
                animation.duration = 1.6
                animation.repeatCount = .infinity
                animation.isRemovedOnCompletion = false
                animation.preferredFrameRateRange = CAFrameRateRange(minimum: 5, maximum: 10, preferred: 5)
                bar.add(animation, forKey: "bars")
            }
        }
    }
}
