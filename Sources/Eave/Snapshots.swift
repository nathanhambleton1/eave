import AppKit
import SwiftUI

/// `Eave --snapshots <folder>` (add `--motion` for only the opening, switching and closing) saves pictures of every tab, and of the
/// opening frame by frame, over a made-up desktop. It only ever captures Eave's own two windows, so it needs no screen recording permission.
@MainActor
enum Snapshots {
    nonisolated static var requested: Bool { CommandLine.arguments.contains("--snapshots") || Showcase.requested || Benchmark.requested }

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
                Samples.fill()
                try? await Task.sleep(for: .seconds(0.8))
                if !light {
                    capture("closed")
                    let notch = NotchController.shared, spot = notch.rect(for: NotchModel.shared.closedSize)
                    for (name, x, y) in [("left", spot.minX - 22, spot.midY - 4), ("corner", spot.minX - 8, spot.minY - 22), ("below", spot.midX + 30, spot.minY - 24), ("right", spot.maxX + 30, spot.minY - 12)] {
                        notch.mouseMoved(to: NSPoint(x: x, y: y))
                        try? await Task.sleep(for: .seconds(0.7))
                        capture("reach-\(name)")
                    }
                    notch.mouseMoved(to: .zero)
                    try? await Task.sleep(for: .seconds(0.8))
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
                        try? await Task.sleep(for: .seconds(0.1))
                        SearchModel.shared.query = "safari and more"
                        try? await Task.sleep(for: .seconds(0.32))
                        capture("search-likeness-\(name)")
                        try? await Task.sleep(for: .seconds(0.3))
                        capture("search-field-\(name)")
                        SearchModel.shared.query = "s"
                    }
                    try? await Task.sleep(for: .seconds(tab == .system ? 2.4 : 0.9))
                    capture("\(tab.rawValue)-\(name)")
                    if tab == .settings { await turnPages(name) }
                }
                NotchController.shared.close()
                try? await Task.sleep(for: .seconds(0.8))
            }
            NSApp.terminate(nil)
        }
    }

    /// Every page of the settings, and every way to choose a color.
    private static func turnPages(_ name: String) async {
        func show(_ page: SettingsPage, _ what: String) async {
            NotchModel.shared.settingsPage = page
            try? await Task.sleep(for: .seconds(0.5))
            capture("settings-\(what)-\(name)")
        }
        for page in SettingsPage.allCases { await show(page, page.rawValue) }
        for accent in Settings.Accent.allCases {
            Prefs.shared.settings.accent = accent
            if accent == .custom { Prefs.shared.settings.customColor = 0x7A5CFF }
            await show(.look, "look-\(accent.rawValue)")
        }
        for glass in Settings.Glass.allCases {
            Prefs.shared.settings.glass = glass
            await show(.speed, "glass-\(glass.rawValue)")
        }
        Prefs.shared.reset()
        NotchModel.shared.settingsPage = .general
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

    /// The window server's own rendering of just these windows, which is the only way to see real glass.
    static func picture(of windows: [NSWindow]) -> CGImage? {
        typealias Create = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImageFromArray") else { return nil }
        var ids = windows.map { UnsafeRawPointer(bitPattern: UInt($0.windowNumber)) }
        guard let list = CFArrayCreate(nil, &ids, ids.count, nil) else { return nil }
        return unsafeBitCast(symbol, to: Create.self)(.null, list, 0)?.takeRetainedValue()
    }

    private static func capture(_ name: String) {
        guard let backdrop, let image = picture(of: [NotchController.shared.panel, backdrop]) else { return NSLog("Eave: no picture for \(name)") }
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
