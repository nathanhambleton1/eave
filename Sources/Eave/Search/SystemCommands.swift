import AppKit

struct SystemCommand {
    let id: String
    let name: String
    let detail: String
    let symbol: String
    var words: [String] = []
    /// Asked for a second time before it runs, because it can't be undone.
    var confirm: String?
    let run: @MainActor () -> Void
}

@MainActor
enum SystemCommands {
    static let all: [SystemCommand] = [
        .init(id: "cmd.clipboard", name: "Clipboard history", detail: "Everything you copied lately", symbol: "doc.on.clipboard", words: ["paste", "copy", "clips"]) {
            NotchController.shared.open(.clipboard, byKeyboard: true)
        },
        .init(id: "cmd.shelf", name: "Shelf", detail: "Things you dropped on the notch", symbol: "tray", words: ["files", "drop"]) {
            NotchController.shared.open(.shelf, byKeyboard: true)
        },
        .init(id: "cmd.system", name: "System monitor", detail: "Processor, graphics, memory and network", symbol: "cpu", words: ["cpu", "gpu", "memory", "ram", "network", "activity"]) {
            NotchController.shared.open(.system, byKeyboard: true)
        },
        .init(id: "cmd.settings", name: "Eave settings", detail: "Colors, limits, shortcut and speed", symbol: "gearshape", words: ["preferences", "accent color", "theme"]) {
            NotchController.shared.open(.settings, byKeyboard: true)
        },
        .init(id: "cmd.playpause", name: "Play or pause music", detail: "Whatever is in the notch", symbol: "playpause", words: ["resume", "stop", "song"]) { Music.shared.playPause() },
        .init(id: "cmd.next", name: "Next song", detail: "Skip ahead", symbol: "forward.end", words: ["skip", "track"]) { Music.shared.next() },
        .init(id: "cmd.previous", name: "Previous song", detail: "Go back", symbol: "backward.end", words: ["back", "track"]) { Music.shared.previous() },
        .init(id: "cmd.lock", name: "Lock screen", detail: "Lock this Mac now", symbol: "lock") { lock() },
        .init(id: "cmd.sleep", name: "Sleep", detail: "Put this Mac to sleep", symbol: "moon") { launch("/usr/bin/pmset", ["sleepnow"]) },
        .init(id: "cmd.displayoff", name: "Turn off display", detail: "The Mac stays awake", symbol: "display", words: ["screen", "sleep"]) { launch("/usr/bin/pmset", ["displaysleepnow"]) },
        .init(id: "cmd.screensaver", name: "Start screen saver", detail: "Any key ends it", symbol: "sparkles.tv") {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Library/CoreServices/ScreenSaverEngine.app"))
        },
        .init(id: "cmd.appearance", name: "Switch dark or light mode", detail: "Changes the whole Mac", symbol: "circle.lefthalf.filled", words: ["dark mode", "light mode", "appearance", "theme"]) {
            Scripts.shared.run("tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode")
        },
        .init(id: "cmd.trash", name: "Empty Trash", detail: "Deletes what's in it for good", symbol: "trash", words: ["bin", "delete"], confirm: "Press return again to delete everything in the Trash for good") {
            Scripts.shared.run("tell application \"Finder\" to empty trash")
        },
        // These three show the system's own "are you sure" window.
        .init(id: "cmd.restart", name: "Restart", detail: "macOS asks first", symbol: "arrow.clockwise", words: ["reboot"]) { loginWindow("rrst") },
        .init(id: "cmd.shutdown", name: "Shut down", detail: "macOS asks first", symbol: "power", words: ["power off", "turn off"]) { loginWindow("rsdn") },
        .init(id: "cmd.logout", name: "Log out", detail: "macOS asks first", symbol: "rectangle.portrait.and.arrow.right", words: ["sign out"]) { loginWindow("logo") },
    ]

    static let panes: [(name: String, id: String, words: [String])] = [
        ("Wi-Fi", "com.apple.wifi-settings-extension", ["wifi", "wireless", "internet"]),
        ("Bluetooth", "com.apple.BluetoothSettings", ["airpods"]),
        ("Network", "com.apple.Network-Settings.extension", ["ethernet", "dns"]),
        ("VPN", "com.apple.NetworkExtensionSettingsUI.NESettingsUIExtension", []),
        ("Notifications", "com.apple.Notifications-Settings.extension", ["alerts"]),
        ("Sound", "com.apple.Sound-Settings.extension", ["volume", "audio", "microphone", "speaker"]),
        ("Focus", "com.apple.Focus-Settings.extension", ["do not disturb"]),
        ("Screen Time", "com.apple.Screen-Time-Settings.extension", []),
        ("General", "com.apple.systempreferences.GeneralSettings", []),
        ("Appearance", "com.apple.Appearance-Settings.extension", ["dark mode", "accent"]),
        ("Accessibility", "com.apple.Accessibility-Settings.extension", []),
        ("Control Center", "com.apple.ControlCenter-Settings.extension", ["menu bar"]),
        ("Siri", "com.apple.Siri-Settings.extension", []),
        ("Spotlight", "com.apple.Spotlight-Settings.extension", []),
        ("Privacy & Security", "com.apple.settings.PrivacySecurity.extension", ["permissions"]),
        ("Desktop & Dock", "com.apple.Desktop-Settings.extension", ["stage manager", "hot corners"]),
        ("Displays", "com.apple.Displays-Settings.extension", ["monitor", "resolution", "screen"]),
        ("Wallpaper", "com.apple.Wallpaper-Settings.extension", ["background"]),
        ("Battery", "com.apple.Battery-Settings.extension", ["power", "energy"]),
        ("Lock Screen", "com.apple.Lock-Screen-Settings.extension", []),
        ("Touch ID & Password", "com.apple.Touch-ID-Settings.extension", ["fingerprint"]),
        ("Users & Groups", "com.apple.Users-Groups-Settings.extension", ["accounts"]),
        ("Internet Accounts", "com.apple.Internet-Accounts-Settings.extension", ["mail"]),
        ("Keyboard", "com.apple.Keyboard-Settings.extension", ["shortcuts"]),
        ("Trackpad", "com.apple.Trackpad-Settings.extension", ["gestures"]),
        ("Mouse", "com.apple.Mouse-Settings.extension", []),
        ("Printers & Scanners", "com.apple.Print-Scan-Settings.extension", []),
        ("Software Update", "com.apple.Software-Update-Settings.extension", ["macos"]),
        ("Storage", "com.apple.settings.Storage", ["disk", "space"]),
        ("Login Items", "com.apple.LoginItems-Settings.extension", ["startup"]),
        ("Date & Time", "com.apple.Date-Time-Settings.extension", ["clock", "timezone"]),
        ("Language & Region", "com.apple.Localization-Settings.extension", []),
        ("Sharing", "com.apple.Sharing-Settings.extension", ["ssh", "remote"]),
        ("Time Machine", "com.apple.Time-Machine-Settings.extension", ["backup"]),
        ("About This Mac", "com.apple.SystemProfiler.AboutExtension", ["version", "serial"]),
    ]

    private static func launch(_ path: String, _ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        try? process.run()
    }

    private static func lock() {
        typealias Lock = @convention(c) () -> Int32
        guard let framework = dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_LAZY),
              let symbol = dlsym(framework, "SACLockScreenImmediate") else { return launch("/usr/bin/pmset", ["displaysleepnow"]) }
        _ = unsafeBitCast(symbol, to: Lock.self)()
    }

    private static func loginWindow(_ event: String) {
        Scripts.shared.run("tell application id \"com.apple.loginwindow\" to «event aevt\(event)»")
    }
}
