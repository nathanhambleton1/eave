import AppKit
import SwiftUI

/// Made-up music, copies and files for pictures, so nobody's real ones end up in them.
@MainActor
enum Samples {
    /// Stands in for the home folder.
    static let home = Storage.subfolder("Home")
    static let photo = home.appendingPathComponent("Pictures/First light.png")
    static let list = home.appendingPathComponent("Documents/Packing list.pdf")
    private static let files = [photo, list, home.appendingPathComponent("Documents/Trail map.pdf"), home.appendingPathComponent("Documents/Calendar 2027.pdf")]

    static func fill() {
        guard ClipboardStore.shared.items.isEmpty else { return }
        for file in files { try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true) }
        if let data = render(Scenery(sun: 0.36, morning: true).frame(width: 480, height: 320), scale: 2) { try? data.write(to: photo) }
        for (file, title, lines) in [(list, "Packing list", 9), (files[2], "Trail map", 6), (files[3], "Calendar 2027", 12)] { page(title, lines: lines, to: file) }

        Music.shared.showSample(cover: render(Scenery(sun: 0.5).frame(width: 300, height: 300), scale: 2).flatMap(NSImage.init(data:)) ?? NSImage())
        SystemStats.shared.showSample(cpu: 0.34, gpu: 0.22, down: 2_400_000, up: 180_000)

        let store = ClipboardStore.shared
        let board = NSPasteboard.withUniqueName()
        board.clearContents()
        if let data = try? Data(contentsOf: photo) { board.setData(data, forType: .png) }
        var copies = [ClipItem(kind: .text, text: "Trailhead at 6:30, bring the good thermos", app: "Messages", key: "1"),
                      ClipItem(kind: .link, text: "https://developer.apple.com/design", app: "Safari", key: "2")]
        if var image = store.read(board) { image.app = "Preview"; copies.append(image) }
        copies += [ClipItem(kind: .text, text: "swift build -c release", app: "Terminal", key: "3"),
                   ClipItem(kind: .files, files: [list.path], app: "Finder", key: "4"),
                   ClipItem(kind: .text, text: "#FF7B72", app: "Notes", key: "5"),
                   ClipItem(kind: .text, text: "1 Ferry Building, San Francisco", app: "Maps", key: "6"),
                   ClipItem(kind: .text, text: "Let the dough rest for forty minutes", app: "Safari", key: "7")]
        for (i, copy) in copies.enumerated().reversed() {
            var copy = copy
            copy.date = Date(timeIntervalSinceNow: -40 - Double(i * i) * 260)
            store.add(copy)
        }
        if let pinned = store.items.first(where: { $0.key == "3" }) { store.togglePin(pinned) }
        shelve([photo, list])
    }

    static func shelve(_ files: [URL]) {
        ShelfStore.shared.clear()
        files.forEach { ShelfStore.shared.addFile($0) }
        let board = NSPasteboard.withUniqueName()
        board.clearContents()
        board.setString("https://github.com", forType: .string)
        _ = ShelfStore.shared.add(from: board)
    }

    static func find(_ text: String) -> [FileHit] {
        files.compactMap { file in
            let name = file.lastPathComponent
            return Fuzzy.score(Fuzzy.fold(text), name).map { FileHit(name: name, path: file.path, lastUsed: nil, score: $0) }
        }
    }

    private static func render(_ view: some View, scale: CGFloat) -> Data? {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        return renderer.cgImage.flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
    }

    /// A page with a title and gray lines, enough for a thumbnail.
    private static func page(_ title: String, lines: Int, to url: URL) {
        var box = CGRect(x: 0, y: 0, width: 420, height: 540)
        guard let context = CGContext(url as CFURL, mediaBox: &box, nil) else { return }
        context.beginPDFPage(nil)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        NSColor.white.setFill()
        box.fill()
        (title as NSString).draw(at: NSPoint(x: 40, y: 450), withAttributes: [.font: NSFont.systemFont(ofSize: 38, weight: .bold), .foregroundColor: NSColor.black])
        for i in 0..<lines {
            NSColor(white: 0.8, alpha: 1).setFill()
            NSBezierPath(roundedRect: NSRect(x: 40, y: 410 - i * 32, width: 190 + (i * 97) % 150, height: 13), xRadius: 6, yRadius: 6).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        context.endPDFPage()
        context.closePDF()
    }
}

/// Dusk over ridgelines: our own wallpaper, so the pictures owe nothing to anyone.
struct Scenery: View {
    /// Where the sun sits, from left to right.
    var sun = 0.70
    var morning = false

    private var sky: [UInt32] { morning ? [0x0E4A6B, 0x1E8A9A, 0x6CC7B4, 0xF3E2A9, 0xFFF1CC] : [0x1B1B4B, 0x5B3A9E, 0xD9568C, 0xFF8E66, 0xFFD08A] }
    private var hills: [(top: UInt32, bottom: UInt32)] {
        morning ? [(0x7DBFAE, 0xA9D3B4), (0x4A9A92, 0x6DB3A0), (0x2B7378, 0x3F8A86), (0x174F5C, 0x20606A), (0x0B2F3C, 0x0B2F3C)]
            : [(0xC8618F, 0xE98A86), (0x8A4591, 0xB45C92), (0x562F7C, 0x6F3B86), (0x2C1C55, 0x3B2466), (0x130E30, 0x130E30)]
    }

    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                Gradient(stops: zip(sky, [0, 0.24, 0.48, 0.64, 0.80]).map { .init(color: Color(hex: $0), location: $1) }),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
            var seed: UInt64 = 7
            func random() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 33) / Double(1 << 31) }
            for _ in 0..<(morning ? 0 : 90) {
                let y = random() * random() * 0.42, r = 0.4 + random() * 0.9
                context.fill(Path(ellipseIn: CGRect(x: random() * w, y: y * h, width: r * 2, height: r * 2)), with: .color(.white.opacity((0.75 - y * 1.6) * (0.4 + random() * 0.6))))
            }
            let center = CGPoint(x: w * sun, y: h * 0.63), radius = min(w, h) * 0.095
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(Gradient(colors: [Color(hex: 0xFFE9B8).opacity(0.75), Color(hex: 0xFFB37A).opacity(0.25), .clear]),
                                                                                       center: center, startRadius: radius * 0.6, endRadius: radius * 5.5))
            context.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                         with: .linearGradient(Gradient(colors: [Color(hex: 0xFFF7DF), Color(hex: 0xFFDC9A)]), startPoint: CGPoint(x: 0, y: center.y - radius), endPoint: CGPoint(x: 0, y: center.y + radius)))

            let ridges: [(base: Double, rise: Double, phase: Double)] = [
                (0.70, 0.070, 0.4), (0.76, 0.085, 2.1), (0.83, 0.085, 4.4), (0.91, 0.075, 1.2), (0.985, 0.055, 5.3),
            ]
            for (ridge, hill) in zip(ridges, hills) {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: h))
                for i in 0...240 {
                    let x = Double(i) / 240, a = x * 6.283
                    let peaks = 0.52 * sin(a * 0.8 + ridge.phase) + 0.30 * abs(sin(a * 1.7 + ridge.phase * 2)) + 0.13 * abs(sin(a * 4.3 + ridge.phase * 3)) + 0.05 * abs(sin(a * 11 + ridge.phase * 5))
                    path.addLine(to: CGPoint(x: x * w, y: (ridge.base - ridge.rise * peaks) * h))
                }
                path.addLine(to: CGPoint(x: w, y: h))
                context.fill(path, with: .linearGradient(Gradient(colors: [Color(hex: hill.top), Color(hex: hill.bottom)]), startPoint: CGPoint(x: 0, y: (ridge.base - ridge.rise) * h), endPoint: CGPoint(x: 0, y: (ridge.base + 0.12) * h)))
            }
        }
    }
}
