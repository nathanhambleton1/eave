import SwiftUI

/// The look of nathanham.tech: true black, monospaced type and an accent that changes with the month,
/// unless something else was chosen. The closed notch is exactly black, so it can't be told from the hardware; open, it is glass.
@MainActor
enum Theme {
    static let ink = Color(hex: 0xF5F5F7)
    static let dim = Color.white.opacity(0.70)
    static let faint = Color.white.opacity(0.48)
    static let line = Color.white.opacity(0.12)
    static let fill = Color.white.opacity(0.10)
    static let fillSoft = Color.white.opacity(0.06)

    static let warning = Color(hex: 0xFFD60A)

    static var accentHex: UInt32 { Prefs.shared.accentHex }
    static var accent: Color { Color(hex: accentHex) }

    /// For the prompt, tabs and numbers. Anything longer that has to be read uses the system font.
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// A piece of glass set into the panel: a faint fill with light catching its top edge. Drawn, rather than
/// another live glass layer, because glass can't refract glass and stacking it only turns muddy.
struct Inset<S: InsettableShape>: ViewModifier {
    let shape: S
    var lit = false
    /// Darker, for accent-colored text, which washes out on glass over a white page.
    var deep = false

    func body(content: Content) -> some View {
        content
            .background(shape.fill(deep ? .black.opacity(0.38) : .white.opacity(lit ? 0.17 : 0.07)))
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(lit ? 0.45 : 0.22), .white.opacity(0.04)],
                                                       startPoint: .top, endPoint: .bottom), lineWidth: 0.75))
    }
}

extension View {
    func inset(_ shape: some InsettableShape, lit: Bool = false, deep: Bool = false) -> some View { modifier(Inset(shape: shape, lit: lit, deep: deep)) }
}

/// A level drawn in character cells: solid up to the value, dots after it.
struct CellBar: View {
    var value: Double
    var cells = 24
    var height: CGFloat = 10
    var color = Theme.accent

    var body: some View {
        Canvas { context, size in
            let step = size.width / CGFloat(cells)
            let level = min(max(value, 0), 1) * Double(cells)
            let lit = value > 0.005 ? max(1, Int(level.rounded())) : 0
            for i in 0..<cells {
                let x = (CGFloat(i) * step).rounded()
                let width = (CGFloat(i + 1) * step).rounded() - x - 1.5
                if i < lit {
                    context.fill(Path(CGRect(x: x, y: 0, width: width, height: size.height)), with: .color(color))
                } else {
                    let dot = CGRect(x: x + width / 2 - 1, y: size.height / 2 - 1, width: 2, height: 2)
                    context.fill(Path(dot), with: .color(.white.opacity(0.28)))
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// A symbol button with a comfortable target and a visible hover.
struct IconButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = 13
    var box: CGFloat = 28
    var on = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(on ? Theme.accent : hovering ? Theme.ink : Theme.dim)
                .frame(width: box, height: box)
                .background { if hovering { Circle().fill(.clear).inset(Circle(), lit: true) } }
                .contentShape(Circle())
        }
        .buttonStyle(Press())
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// A text button, quiet until the mouse is on it.
struct TextButton: View {
    let title: String
    var danger = false
    let action: () -> Void
    @State private var hovering = false

    init(_ title: String, danger: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.danger = danger
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Theme.mono(11.5, .medium))
                .foregroundStyle(hovering ? (danger ? Color(hex: 0xFF6B61) : Theme.accent) : Theme.dim)
                .padding(.horizontal, 9)
                .frame(height: 24)
                .inset(Capsule(), lit: hovering)
                .contentShape(Capsule())
        }
        .buttonStyle(Press())
        .onHover { hovering = $0 }
    }
}

/// A switch that keeps its color. The system's turns gray whenever the panel doesn't have the keyboard, which is
/// most of the time, and then on and off look the same.
struct GlassSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        let on = configuration.isOn
        Button { withAnimation(.spring(response: 0.26, dampingFraction: 0.72)) { configuration.isOn.toggle() } } label: {
            Capsule()
                .fill(on ? Theme.accent : .black.opacity(0.35))
                .overlay(Capsule().strokeBorder(.white.opacity(on ? 0.35 : 0.22), lineWidth: 0.75))
                .overlay(alignment: on ? .trailing : .leading) {
                    // White would vanish on the palest accents.
                    Circle().fill(!on ? Theme.dim : Palette.luminance(Theme.accentHex) > 0.8 ? .black.opacity(0.75) : .white).padding(3).shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
                }
                .frame(width: 40, height: 23)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// What to do when there is nothing to show yet.
struct EmptyNote: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 5) {
            Text(title).font(Theme.mono(13, .semibold)).foregroundStyle(Theme.ink)
            Text(detail).font(.system(size: 12)).foregroundStyle(Theme.dim)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
