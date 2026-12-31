import AppKit

/// Where the accent color comes from.
enum Palette {
    static let months: [UInt32] = [
        0x9BD8FF, 0xFF7A9C, 0x5EE08A, 0x8AB4FF, 0xFF9FF3, 0xFFD60A,
        0xFF6B61, 0xFFB340, 0xF0A04B, 0xFF9F43, 0xFF9D5C, 0xFF7B72,
    ]

    enum Season: String, CaseIterable {
        case winter, spring, summer, autumn

        var hex: UInt32 {
            switch self { case .winter: 0x9BD8FF; case .spring: 0x8FE388; case .summer: 0xFFD60A; case .autumn: 0xFF9D5C }
        }

        /// By whole months, winter starting in December, or in June south of the equator.
        init(_ date: Date, southern: Bool) {
            let month = Palette.month(date) + (southern ? 6 : 0)
            self = Self.allCases[month % 12 / 3]
        }
    }

    /// From 1 to 12.
    static func month(_ date: Date) -> Int { Calendar(identifier: .gregorian).component(.month, from: date) }

    /// A first guess, which the settings can change.
    static var livesInTheSouth: Bool {
        ["AR", "AU", "BO", "BR", "BW", "CL", "FJ", "LS", "MG", "MU", "MZ", "NA", "NZ", "PE", "PY", "SZ", "UY", "ZA", "ZM", "ZW"].contains(Locale.current.region?.identifier ?? "")
    }

    static func accent(for settings: Settings, on date: Date) -> UInt32 {
        switch settings.accent {
        case .month: months[month(date) - 1]
        case .season: Season(date, southern: settings.southern).hex
        case .mac: readable(hex(.controlAccentColor))
        case .custom: readable(settings.customColor)
        }
    }

    /// Text and thin lines are drawn in the accent, on dark glass. Anything too dark for that is mixed with white until it isn't.
    static func readable(_ hex: UInt32) -> UInt32 {
        for step in 0...20 {
            let mix = Double(step) / 20
            let lighter = pack(parts(hex).map { $0 + (1 - $0) * mix })
            if luminance(lighter) >= 0.30 { return lighter }
        }
        return 0xFFFFFF
    }

    /// How bright it looks, from 0 to 1. The same measure web pages are checked for contrast with.
    static func luminance(_ hex: UInt32) -> Double {
        let light = parts(hex).map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 0.2126 * light[0] + 0.7152 * light[1] + 0.0722 * light[2]
    }

    /// "#FF7B72", "ff7b72" or "#F77", however it was copied.
    static func parse(_ text: String) -> UInt32? {
        var digits = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if digits.hasPrefix("#") { digits.removeFirst() }
        guard digits.allSatisfy(\.isHexDigit) else { return nil }
        if digits.count == 3 { digits = digits.map { "\($0)\($0)" }.joined() }
        return digits.count == 6 ? UInt32(digits, radix: 16) : nil
    }

    static func text(_ hex: UInt32) -> String { String(format: "#%06X", hex) }

    static func hex(_ color: NSColor) -> UInt32 {
        guard let c = color.usingColorSpace(.sRGB) else { return 0xFFFFFF }
        return pack([c.redComponent, c.greenComponent, c.blueComponent])
    }

    static func hex(hue: Double, strength: Double, brightness: Double) -> UInt32 {
        // Not `NSColor(hue:…)`, which is in another color space and comes back slightly different.
        func part(_ offset: Double) -> Double {
            let k = (offset + hue * 6).truncatingRemainder(dividingBy: 6)
            return brightness * (1 - strength * max(0, min(k, 4 - k, 1)))
        }
        return pack([part(5), part(3), part(1)])
    }

    static func wheel(_ hex: UInt32) -> (hue: Double, strength: Double, brightness: Double) {
        let p = parts(hex), high = p.max()!, range = high - p.min()!
        guard range > 0 else { return (0, 0, high) }
        let turn = high == p[0] ? (p[1] - p[2]) / range : high == p[1] ? 2 + (p[2] - p[0]) / range : 4 + (p[0] - p[1]) / range
        return ((turn < 0 ? turn + 6 : turn) / 6, range / high, high)
    }

    private static func parts(_ hex: UInt32) -> [Double] { [16, 8, 0].map { Double((hex >> $0) & 0xFF) / 255 } }
    private static func pack(_ parts: [Double]) -> UInt32 { parts.reduce(0) { $0 << 8 | UInt32((min(max($1, 0), 1) * 255).rounded()) } }
}
