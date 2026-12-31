import AppKit
import Observation
import SwiftUI

/// `Eave --showcase <folder> [tour reach search shelf music stills]` films the README's pictures: the real panel over a made-up
/// desktop, in slow motion, saved as numbered frames with their durations. `docs/film.sh` turns them into animations.
@MainActor
enum Showcase {
    nonisolated static var requested: Bool { CommandLine.arguments.contains("--showcase") }

    nonisolated static let stage = CGSize(width: 1000, height: 590)
    nonisolated private static let bezel: CGFloat = 15
    /// Pixels in the finished picture for each point on the stage.
    nonisolated private static let density: CGFloat = 2

    private static var folder = URL(fileURLWithPath: ".")
    private static var backdrop: NSWindow!
    private static let props = Props()
    private static var notch: NotchController { NotchController.shared }
    private static var model: NotchModel { NotchModel.shared }

    static func run() {
        let arguments = CommandLine.arguments
        guard let i = arguments.firstIndex(of: "--showcase"), arguments.indices.contains(i + 1) else { return NSApp.terminate(nil) }
        let top = URL(fileURLWithPath: arguments[i + 1])
        let wanted = arguments.dropFirst(i + 2)
        // Behind every other window, and deaf to the real mouse.
        notch.panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 2)
        notch.panel.ignoresMouseEvents = true
        setStage()
        Task {
            Samples.fill()
            AppIndex.shared.refresh()
            try? await Task.sleep(for: .seconds(1.5))
            for (name, scene) in [("tour", tour), ("reach", reach), ("search", search), ("shelf", shelf), ("music", music), ("stills", stills)] as [(String, () async -> Void)] where wanted.isEmpty || wanted.contains(name) {
                folder = top.appendingPathComponent(name)
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                frames = []
                await scene()
                while saving.operationCount > 0 { try? await Task.sleep(for: .milliseconds(20)) }
                let list = frames.map { "\($0.name) \(max(Int(($0.seconds * 1000).rounded()), 10))" }.joined(separator: "\n")
                try? list.write(to: folder.appendingPathComponent("frames.txt"), atomically: true, encoding: .utf8)
            }
            NSApp.terminate(nil)
        }
    }

    private static func setStage() {
        guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main else { return }
        let frame = NSRect(x: screen.frame.midX - stage.width / 2, y: screen.frame.maxY - stage.height, width: stage.width, height: stage.height)
        backdrop = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        backdrop.isReleasedWhenClosed = false
        backdrop.ignoresMouseEvents = true
        backdrop.level = NSWindow.Level(rawValue: notch.panel.level.rawValue - 1)
        backdrop.contentView = NSHostingView(rootView: Stage(props: props, bar: model.notch.height))
        backdrop.setFrame(frame, display: true)
        backdrop.orderFrontRegardless()
    }

    // MARK: Scenes

    private static let middle = CGPoint(x: stage.width / 2, y: 20)

    /// Where a tab's name is, on the stage.
    private static func tab(_ tab: Tab) -> CGPoint {
        let x: CGFloat = switch tab { case .home: 170; case .clipboard: 236; case .shelf: 303; case .system: 362; case .settings: 844; case .search: 770 }
        return CGPoint(x: x, y: 22)
    }

    private static func tour() async {
        cursor = CGPoint(x: 640, y: 330)
        await hold(0.7)
        await glide(to: CGPoint(x: 560, y: 116), seconds: 0.55)
        notch.motion.slowness = 9
        await lead(through: [CGPoint(x: 560, y: 116), CGPoint(x: 530, y: 66), middle], seconds: 0.42)
        notch.makeRoom(for: model.closedSize)
        notch.motion.swell(model.closedSize, true)
        await film(0.10)
        notch.open(.home, byKeyboard: true)
        await film(0.95)
        await hold(1.3)
        for next in [Tab.clipboard, .shelf, .system, .home] {
            await glide(to: tab(next), seconds: 0.38)
            await hold(0.08)
            notch.open(next, byKeyboard: true)
            await film(0.62)
            await hold(next == .home ? 0.8 : 1.3)
        }
        await glide(to: CGPoint(x: 640, y: 330), seconds: 0.5)
        notch.close()
        await film(0.55)
        await hold(0.8)
        notch.motion.slowness = 1
    }

    private static func search() async {
        cursor = nil
        props.keys = ["⌘", "space"]
        try? await Task.sleep(for: .seconds(0.3))
        await hold(0.8)
        props.pressed = true
        try? await Task.sleep(for: .seconds(0.2))
        await hold(0.14)
        notch.motion.slowness = 9
        notch.open(.search, byKeyboard: true)
        await film(0.25)
        props.keys = []
        await film(0.70)
        props.pressed = false
        await hold(0.7)
        for (text, pause) in [("cal", 1.3), ("15% of 240", 1.2), ("10 km to miles", 1.3), ("dark", 1.3)] {
            for i in 1...text.count {
                SearchModel.shared.query = String(text.prefix(i))
                await film(i == text.count ? 0.6 : 0.075)
            }
            await hold(pause)
        }
        notch.close()
        await film(0.55)
        await hold(0.6)
        notch.motion.slowness = 1
    }

    private static func shelf() async {
        ShelfStore.shared.clear()
        Samples.shelve([Samples.list])
        let file = CGPoint(x: 838, y: 446)
        let image = NSImage(contentsOf: Samples.photo)
        props.file = image
        cursor = CGPoint(x: 700, y: 330)
        try? await Task.sleep(for: .seconds(0.5))
        await hold(0.5)
        await glide(to: file, seconds: 0.5)
        await hold(0.15)
        ghost = image
        await glide(to: middle, seconds: 0.85)
        notch.motion.slowness = 9
        notch.open(.shelf, byKeyboard: true)
        withAnimation(.smooth(duration: 1.8)) { model.dropTargeted = true }
        await film(0.80)
        await glide(to: CGPoint(x: 500, y: 100), seconds: 0.4)
        await hold(0.35)
        ghost = nil
        withAnimation(.smooth(duration: 1.6)) {
            ShelfStore.shared.addFile(Samples.photo)
            model.dropTargeted = false
        }
        await film(0.45)
        await hold(1.7)
        await glide(to: CGPoint(x: 700, y: 330), seconds: 0.5)
        notch.close()
        await film(0.55)
        await hold(0.5)
        notch.motion.slowness = 1
        props.file = nil
        Samples.shelve([Samples.photo, Samples.list])
    }

    /// The closed notch while a song plays, in real time because the bars keep their own.
    private static func music() async {
        cursor = nil
        crop = CGRect(x: stage.width / 2 - 260, y: 0, width: 520, height: 96)
        card = true
        props.menus = false
        defer { crop = nil; card = false; props.menus = true }
        try? await Task.sleep(for: .seconds(0.5))
        // Once round, so the picture repeats without a jump.
        await film(8)
    }

    /// The closed notch leaning towards the mouse as it's led around it.
    private static func reach() async {
        crop = CGRect(x: stage.width / 2 - 260, y: 0, width: 520, height: 136)
        card = true
        props.menus = false
        defer { crop = nil; card = false; cursor = nil; props.menus = true }
        let away = CGPoint(x: 706, y: 122)
        cursor = away
        try? await Task.sleep(for: .seconds(0.5))
        notch.motion.slowness = 3
        await lead(through: [away, CGPoint(x: 662, y: 62), CGPoint(x: 600, y: 56), CGPoint(x: 500, y: 60), CGPoint(x: 410, y: 56), CGPoint(x: 346, y: 48), CGPoint(x: 332, y: 20),
                             CGPoint(x: 318, y: 60), CGPoint(x: 400, y: 122), CGPoint(x: 560, y: 128), away], seconds: 4.6)
        notch.motion.slowness = 1
    }

    private static func stills() async {
        cursor = nil
        props.menus = false
        card = true
        for (tab, height) in [(Tab.home, 350), (.system, 350), (.clipboard, 400), (.settings, 400)] as [(Tab, CGFloat)] {
            if tab == .settings { model.settingsPage = .look }
            notch.open(tab, byKeyboard: true)
            try? await Task.sleep(for: .seconds(0.6))
            try? await Task.sleep(for: .seconds(1.2))
            crop = CGRect(x: 80, y: 0, width: 840, height: height)
            take(tab.rawValue)
        }
        crop = nil
        card = false
        props.menus = true
        notch.close()
        try? await Task.sleep(for: .seconds(1))
    }

    // MARK: Filming

    private static var frames: [(name: String, seconds: Double)] = []
    private static var cursor: CGPoint?
    /// What the cursor is dragging.
    private static var ghost: NSImage?
    /// Part of the stage to keep, with the bezel above it.
    private static var crop: CGRect?
    /// A plain rounded picture, without the lid around it.
    private static var card = false
    private static let saving: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 6
        return queue
    }()

    /// Films what's moving. Time on film runs slower than the clock by the panel's slowness, which leaves room to take every picture.
    private static func film(_ seconds: Double) async {
        let start = Date(), slowness = notch.motion.slowness
        var last = 0.0
        while true {
            let now = Date().timeIntervalSince(start) / slowness
            if now > 0 { take(String(format: "%05d", frames.count)) }
            let next = last + 0.02
            let wait = (next - Date().timeIntervalSince(start) / slowness) * slowness
            try? await Task.sleep(for: .seconds(max(wait, 0.004)))
            let spent = Date().timeIntervalSince(start) / slowness
            if now > 0, !frames.isEmpty { frames[frames.count - 1].seconds = spent - last }
            last = spent
            if spent >= seconds { return }
        }
    }

    /// Films while the cursor goes smoothly through some places, with the notch feeling it as it would a real mouse.
    private static func lead(through places: [CGPoint], seconds: Double) async {
        let start = Date(), slowness = notch.motion.slowness
        let mouse = Task {
            while !Task.isCancelled {
                let t = min(Date().timeIntervalSince(start) / slowness / seconds, 1), eased = t * t * (3 - 2 * t)
                let along = eased * Double(places.count - 1), i = min(Int(along), places.count - 2), u = along - Double(i)
                let a = places[max(i - 1, 0)], b = places[i], c = places[i + 1], d = places[min(i + 2, places.count - 1)]
                func curve(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
                    0.5 * (2 * b + (c - a) * u + (2 * a - 5 * b + 4 * c - d) * u * u + (3 * b - a - 3 * c + d) * u * u * u)
                }
                let point = CGPoint(x: curve(a.x, b.x, c.x, d.x), y: curve(a.y, b.y, c.y, d.y))
                cursor = point
                notch.mouseMoved(to: NSPoint(x: backdrop.frame.minX + point.x, y: backdrop.frame.maxY - point.y))
                try? await Task.sleep(for: .milliseconds(8))
            }
        }
        await film(seconds)
        mouse.cancel()
    }

    /// One picture, shown for a while. Waits for everything to stop first.
    private static func hold(_ seconds: Double) async {
        while notch.motion.isMoving { try? await Task.sleep(for: .milliseconds(20)) }
        try? await Task.sleep(for: .milliseconds(120))
        take(String(format: "%05d", frames.count))
        if !frames.isEmpty { frames[frames.count - 1].seconds = seconds }
    }

    /// Moves the cursor over a still picture, slowing down as a hand does.
    private static func glide(to end: CGPoint, seconds: Double) async {
        guard let start = cursor, let still = Snapshots.picture(of: [notch.panel, backdrop]) else { return }
        let steps = Int(seconds / 0.02)
        for i in 1...steps {
            let t = Double(i) / Double(steps), eased = t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
            let arc = sin(eased * .pi) * 14
            cursor = CGPoint(x: start.x + (end.x - start.x) * eased, y: start.y + (end.y - start.y) * eased + arc)
            take(String(format: "%05d", frames.count), still)
            frames[frames.count - 1].seconds = 0.02
        }
        while saving.operationCount > 40 { try? await Task.sleep(for: .milliseconds(20)) }
    }

    private static func take(_ name: String, _ still: CGImage? = nil) {
        guard let image = still ?? Snapshots.picture(of: [notch.panel, backdrop]) else { return NSLog("Eave: no picture for \(name)") }
        frames.append((name, 0.02))
        let url = folder.appendingPathComponent(name + ".png")
        let area = crop ?? CGRect(x: -bezel, y: -bezel, width: stage.width + bezel * 2, height: stage.height + bezel)
        let shot = Shot(image: image, area: area, card: card, notch: model.notch, cursor: cursor, ghost: ghost?.cgImage(forProposedRect: nil, context: nil, hints: nil))
        saving.addOperation { shot.write(to: url) }
    }

    /// One picture and everything drawn over it: the hardware's edge and notch, and the cursor, none of which a Mac can photograph.
    private struct Shot: @unchecked Sendable {
        let image: CGImage, area: CGRect, card: Bool, notch: CGSize, cursor: CGPoint?, ghost: CGImage?
        private static let pointer = NSCursor.arrow.image.cgImage(forProposedRect: nil, context: nil, hints: [.ctm: AffineTransform(scale: 4)])
        private static let pointerSize = NSCursor.arrow.image.size, hotSpot = NSCursor.arrow.hotSpot

        init(image: CGImage, area: CGRect, card: Bool, notch: CGSize, cursor: CGPoint?, ghost: CGImage?) {
            (self.image, self.area, self.card, self.notch, self.cursor, self.ghost) = (image, area, card, notch, cursor, ghost)
            _ = Self.pointer
        }

        func write(to url: URL) {
            let width = Int(area.width * density), height = Int(area.height * density)
            guard let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            c.interpolationQuality = .high
            // Points on the stage, y down.
            c.translateBy(x: 0, y: CGFloat(height))
            c.scaleBy(x: density, y: -density)
            c.translateBy(x: -area.minX, y: -area.minY)
            func draw(_ image: CGImage, _ r: CGRect) {
                c.saveGState()
                c.translateBy(x: 0, y: r.minY + r.maxY)
                c.scaleBy(x: 1, y: -1)
                c.draw(image, in: r)
                c.restoreGState()
            }
            let stage = Showcase.stage, bezel = Showcase.bezel, black = CGColor(gray: 0, alpha: 1)

            if card {
                c.addPath(CGPath(roundedRect: area, cornerWidth: 22, cornerHeight: 22, transform: nil))
                c.clip()
            }
            // The lid: a thin metal edge, the black border, then the screen.
            let lid = CGRect(x: -bezel, y: -bezel, width: stage.width + bezel * 2, height: stage.height + 200)
            let screen = CGRect(x: 0, y: 0, width: stage.width, height: stage.height + 200)
            c.addPath(CGPath(roundedRect: lid, cornerWidth: 26, cornerHeight: 26, transform: nil))
            c.setFillColor(CGColor(gray: 0.42, alpha: 1)); c.fillPath()
            c.addPath(CGPath(roundedRect: lid.insetBy(dx: 1.25, dy: 1.25), cornerWidth: 25, cornerHeight: 25, transform: nil))
            c.setFillColor(black); c.fillPath()
            c.saveGState()
            c.addPath(CGPath(roundedRect: screen, cornerWidth: 12, cornerHeight: 12, transform: nil))
            c.clip()
            draw(image, CGRect(origin: .zero, size: stage))
            c.restoreGState()
            let middle = stage.width / 2
            c.addPath(CGPath(roundedRect: CGRect(x: middle - notch.width / 2, y: -9.5, width: notch.width, height: notch.height + 9.5), cornerWidth: 9, cornerHeight: 9, transform: nil))
            c.setFillColor(black); c.fillPath()
            c.setFillColor(CGColor(srgbRed: 0.09, green: 0.10, blue: 0.17, alpha: 1))
            c.fillEllipse(in: CGRect(x: middle - 3, y: 10, width: 6, height: 6))

            if let cursor {
                if let ghost {
                    c.setAlpha(0.85)
                    draw(ghost, CGRect(x: cursor.x - 30, y: cursor.y - 20, width: 60, height: 40))
                    c.setAlpha(1)
                }
                if let pointer = Self.pointer {
                    draw(pointer, CGRect(x: cursor.x - Self.hotSpot.x * 1.15, y: cursor.y - Self.hotSpot.y * 1.15, width: Self.pointerSize.width * 1.15, height: Self.pointerSize.height * 1.15))
                }
            }

            // Fades away at the bottom, so it sits on a light or a dark page.
            if !card {
                c.setBlendMode(.destinationIn)
                let fade = min(area.height * 0.22, 90)
                let gradient = CGGradient(colorsSpace: nil, colors: [CGColor(gray: 0, alpha: 1), CGColor(gray: 0, alpha: 0)] as CFArray, locations: [0, 1])!
                c.drawLinearGradient(gradient, start: CGPoint(x: 0, y: area.maxY - fade), end: CGPoint(x: 0, y: area.maxY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }

            guard let done = c.makeImage() else { return }
            try? NSBitmapImageRep(cgImage: done).representation(using: .png, properties: [:])?.write(to: url)
        }
    }

    // MARK: The desktop

    @MainActor @Observable
    final class Props {
        var keys: [String] = []
        var pressed = false
        var menus = true
        var file: NSImage?
    }

    private struct Stage: View {
        let props: Props
        let bar: CGFloat

        var body: some View {
            ZStack(alignment: .topLeading) {
                Scenery()
                HStack(spacing: 18) {
                    Text("Finder").fontWeight(.bold)
                    ForEach(["File", "Edit", "View", "Go", "Window"], id: \.self) { Text($0) }
                    Spacer()
                    Image(systemName: "battery.75percent")
                    Image(systemName: "wifi")
                    Text("Wed 9:41 PM")
                }
                .font(.system(size: 13, weight: .medium))
                .padding(.horizontal, 22)
                .frame(height: bar)
                .opacity(props.menus ? 1 : 0)

                if let file = props.file {
                    VStack(spacing: 5) {
                        Image(nsImage: file).resizable().frame(width: 72, height: 48).clipShape(RoundedRectangle(cornerRadius: 4)).shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                        Text("First light").font(.system(size: 12, weight: .medium)).shadow(color: .black.opacity(0.6), radius: 2, y: 1)
                    }
                    .frame(width: 110)
                    .position(x: 838, y: 456)
                }

                HStack(spacing: 12) {
                    ForEach(props.keys, id: \.self) { key in
                        Text(key)
                            .font(.system(size: 26, weight: .medium))
                            .frame(width: key.count > 1 ? 190 : 74, height: 74)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(LinearGradient(colors: [Color(hex: 0x3A3550), Color(hex: 0x231F38)], startPoint: .top, endPoint: .bottom)))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.22)))
                            .shadow(color: .black.opacity(props.pressed ? 0.2 : 0.45), radius: props.pressed ? 3 : 12, y: props.pressed ? 1 : 8)
                            .scaleEffect(props.pressed ? 0.94 : 1)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .foregroundStyle(.white)
            .frame(width: Showcase.stage.width, height: Showcase.stage.height)
            .environment(\.colorScheme, .dark)
        }
    }
}
