import AppKit
import SwiftUI

/// `Ledge --snapshots <folder>` (add `--motion` for only the opening, switching and closing) saves pictures of every tab, and of the opening frame by frame, over a made-up
/// desktop. It only ever captures Ledge's own two windows, so it needs no screen recording permission.
@MainActor
enum Snapshots {
    nonisolated static var requested: Bool { CommandLine.arguments.contains("--snapshots") }

    private static var backdrop: NSWindow?
    private static var folder = URL(fileURLWithPath: ".")

    static func run() {
        let arguments = CommandLine.arguments
        if let i = arguments.firstIndex(of: "--snapshots"), arguments.indices.contains(i + 1) { folder = URL(fileURLWithPath: arguments[i + 1]) }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Behind every other window, so it never gets in the way of someone using the Mac.
        NotchController.shared.panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 2)
        Task {
            for (name, light) in [("photo", false), ("white", true)] {
                showBackdrop(light: light)
                samples()
                try? await Task.sleep(for: .seconds(0.8))
                if !light {
                    capture("closed")
                    // A sixth of the speed, because taking a picture is slower than a frame.
                    NotchController.shared.motion.slowness = 6
                    NotchController.shared.open(.home, byKeyboard: true)
                    await film("open", seconds: 0.68)
                    try? await Task.sleep(for: .seconds(1.5))
                    for (from, to) in [(Tab.home, Tab.system), (.system, .home), (.home, .clipboard), (.clipboard, .shelf)] {
                        NotchController.shared.open(from, byKeyboard: true)
                        try? await Task.sleep(for: .seconds(3.5))
                        NotchController.shared.open(to, byKeyboard: true)
                        await film("\(from.rawValue)-to-\(to.rawValue)", seconds: 0.55)
                    }
                    NotchController.shared.open(.home, byKeyboard: true)
                    try? await Task.sleep(for: .seconds(3.5))
                    NotchController.shared.close()
                    await film("close", seconds: 0.36)
                    try? await Task.sleep(for: .seconds(2))
                    NotchController.shared.motion.slowness = 1
                }
                if arguments.contains("--motion") { break }
                for tab in Tab.allCases {
                    NotchController.shared.open(tab, byKeyboard: true)
                    if tab == .search {
                        AppIndex.shared.refresh()
                        try? await Task.sleep(for: .seconds(0.7))
                        SearchModel.shared.query = "s"
                    }
                    try? await Task.sleep(for: .seconds(tab == .system ? 2.4 : 0.9))
                    capture("\(tab.rawValue)-\(name)")
                }
                NotchController.shared.close()
                try? await Task.sleep(for: .seconds(0.8))
            }
            NSApp.terminate(nil)
        }
    }

    private static func film(_ name: String, seconds: Double) async {
        let start = Date()
        var frame = 0
        while true {
            let now = Date().timeIntervalSince(start) / NotchController.shared.motion.slowness
            guard now < seconds else { return }
            if now >= Double(frame) * 0.045 {
                capture(String(format: "%@-%03dms", name, Int(now * 1000)))
                frame += 1
            }
            try? await Task.sleep(for: .milliseconds(12))
        }
    }

    private static func samples() {
        let cover = NSImage(size: NSSize(width: 300, height: 300), flipped: false) { r in
            NSGradient(colors: [.systemPurple, .systemPink, .systemOrange])?.draw(in: r, angle: 60)
            NSColor.white.withAlphaComponent(0.85).setFill()
            NSBezierPath(ovalIn: NSRect(x: 95, y: 110, width: 110, height: 110)).fill()
            return true
        }
        Music.shared.showSample(cover: cover)
        guard ClipboardStore.shared.items.isEmpty else { return }
        for (kind, text, app) in [(ClipItem.Kind.text, "Pick up the 3D printer filament on the way home", "Notes"), (.text, "git push -u origin main", "Terminal"),
                                  (.link, "https://nathanham.tech/games", "Google Chrome"), (.text, "Meeting moved to 3:30, same room", "Slack"),
                                  (.link, "https://developer.apple.com/design", "Safari"), (.text, "#ff7b72", "Visual Studio Code"), (.text, "1600 Amphitheatre Parkway", "Google Chrome")].reversed() {
            ClipboardStore.shared.add(ClipItem(kind: kind, text: text, app: app, key: text))
        }
        ClipboardStore.shared.togglePin(ClipboardStore.shared.items[1])
        for path in ["/System/Library/CoreServices/Finder.app", "/etc/hosts", "/System/Library/Fonts/Menlo.ttc"] { ShelfStore.shared.addFile(URL(fileURLWithPath: path)) }
        let board = NSPasteboard.withUniqueName()
        board.clearContents()
        board.setString("https://github.com", forType: .string)
        _ = ShelfStore.shared.add(from: board)
    }

    private static func showBackdrop(light: Bool) {
        backdrop?.orderOut(nil)
        guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main else { return }
        let size = NSSize(width: 900, height: 520)
        let window = NSWindow(contentRect: NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height, width: size.width, height: size.height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.level = NSWindow.Level(rawValue: NotchController.shared.panel.level.rawValue - 1)
        window.contentView = NSHostingView(rootView: Backdrop(light: light))
        window.orderFrontRegardless()
        backdrop = window
    }

    private struct Backdrop: View {
        let light: Bool
        var body: some View {
            ZStack {
                if light { Color.white } else { LinearGradient(colors: [.blue, .teal, .orange, .pink], startPoint: .topLeading, endPoint: .bottomTrailing) }
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(0..<18, id: \.self) { i in Text("A page of ordinary text behind the panel, line \(i), to see how well the glass keeps its own words readable.").font(.system(size: 15)) }
                }
                .foregroundStyle(light ? .black : .white)
            }
            .frame(width: 900, height: 520)
        }
    }

    /// The window server's own rendering of these two windows, which is the only way to see real glass.
    private static func capture(_ name: String) {
        typealias Create = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
        guard let backdrop, let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImageFromArray") else { return }
        var ids: [UnsafeRawPointer?] = [NotchController.shared.panel, backdrop].map { UnsafeRawPointer(bitPattern: UInt($0.windowNumber)) }
        guard let list = CFArrayCreate(nil, &ids, ids.count, nil),
              let image = unsafeBitCast(symbol, to: Create.self)(.null, list, 0)?.takeRetainedValue() else { return NSLog("Ledge: no picture for \(name)") }
        // The hardware notch isn't in any picture the Mac can take, so it's drawn in, to see what it covers.
        let picture = NSBitmapImageRep(cgImage: image), notch = NotchModel.shared.notch, scale = CGFloat(image.width) / backdrop.frame.width
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: picture)
        NSColor.black.setFill()
        let spot = NSRect(x: (backdrop.frame.width - notch.width) / 2 * scale, y: CGFloat(image.height) - notch.height * scale, width: notch.width * scale, height: (notch.height + 20) * scale)
        NSBezierPath(roundedRect: spot, xRadius: 10 * scale, yRadius: 10 * scale).fill()
        NSGraphicsContext.restoreGraphicsState()
        try? picture.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name + ".png"))
    }
}
