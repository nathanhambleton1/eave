import AppKit

@main
enum Main {
    @MainActor static func main() {
        if CommandLine.arguments.contains("--status") { return printStatus() }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    /// What macOS currently allows, for when something isn't working. Changes nothing and asks for nothing.
    @MainActor private static func printStatus() {
        let prefs = Prefs.shared
        print("opens at login:", prefs.opensAtLogin ? "yes" : prefs.loginNeedsApproval ? "waiting for approval in System Settings" : "no")
        for player in Music.Player.allCases where player.isInstalled {
            print("controls \(player.name):", player.isRunning ? "\(Scripts.permission(for: player.rawValue))" : "not running")
        }
        print("clipboard access:", NSPasteboard.general.accessBehavior == .alwaysDeny ? "denied" : NSPasteboard.general.accessBehavior == .ask ? "asks each time" : "allowed")
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        if Snapshots.requested {
            NotchController.shared.start()
            if Benchmark.requested { Benchmark.run() } else if Showcase.requested { Showcase.run() } else { Snapshots.run() }
            return
        }
        Prefs.shared.start()
        Music.shared.start()
        ClipboardStore.shared.start()
        AppIndex.shared.refresh()
        NotchController.shared.start()
        HotKey.shared.onPress = { NotchController.shared.toggleSearch() }
        HotKey.shared.start()
        Prefs.shared.registerAtFirstLaunch()
    }

    /// eave://clipboard, eave://search?q=notes and so on. These only ever open the panel; nothing runs by itself.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first, let tab = Tab(rawValue: url.host ?? "") else { return }
        NotchController.shared.open(tab, byKeyboard: true)
        if tab == .search, let text = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "q" })?.value {
            DispatchQueue.main.async { SearchModel.shared.query = String(text.prefix(200)) }
        }
    }

    /// Opening the app again while it's running shows the panel, since there is no icon in the Dock.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        NotchController.shared.open(NotchModel.shared.firstTab, byKeyboard: true)
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        if !Snapshots.requested { ClipboardStore.shared.saveNow() }
    }
}
