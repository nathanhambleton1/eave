import AppKit
import Observation
import ServiceManagement

/// Everything that can be chosen in the settings. What's here to begin with is how Eave comes.
///
/// Each one is saved under its own name, so adding one never disturbs what somebody chose before.
struct Settings: Codable, Equatable {
    enum Accent: String, Codable, CaseIterable { case month, season, mac, custom }
    enum Glass: String, Codable, CaseIterable { case clear, normal, dark }
    enum Shortcut: String, Codable, CaseIterable { case automatic, option }

    enum Pace: String, Codable, CaseIterable {
        case relaxed, normal, snappy, none

        /// How many times longer than usual everything takes.
        var slowness: Double {
            switch self { case .relaxed: 1.35; case .normal: 1; case .snappy: 0.7; case .none: 0.5 }
        }
    }

    enum Engine: String, Codable, CaseIterable {
        case google, duckduckgo, bing, ecosia, kagi

        var name: String {
            switch self { case .google: "Google"; case .duckduckgo: "DuckDuckGo"; case .bing: "Bing"; case .ecosia: "Ecosia"; case .kagi: "Kagi" }
        }

        func url(for text: String) -> URL? {
            let page = switch self {
            case .google: "https://www.google.com/search"
            case .duckduckgo: "https://duckduckgo.com/"
            case .bing: "https://www.bing.com/search"
            case .ecosia: "https://www.ecosia.org/search"
            case .kagi: "https://kagi.com/search"
            }
            var parts = URLComponents(string: page)
            parts?.queryItems = [URLQueryItem(name: "q", value: text)]
            return parts?.url
        }
    }

    // Look
    var accent = Accent.month
    var customColor: UInt32 = 0xFF7B72
    var southern = Palette.livesInTheSouth
    var glass = Glass.normal

    // Notch
    var openOnHover = true
    /// Seconds the mouse has to stay before it opens. The shortest is long enough that a mouse passing through to the menu
    /// bar doesn't set it off.
    var hoverDelay = 0.09
    var closeDelay = 0.25
    var leans = true
    var showMusicBesideNotch = true
    var haptics = true
    /// A tab's name, or "last" for wherever it was left.
    var opensTo = Tab.home.rawValue
    var hiddenTabs: [String] = []

    // Clipboard. For amounts and days, 0 is no limit.
    var keepsHistory = true
    var clipLimit = 200
    var clipDays = 0
    var keepsPictures = true
    var pictureMegabytes = 0
    /// Apps whose copies aren't kept: names by bundle identifier.
    var ignoredApps: [String: String] = [:]

    // Shelf
    var shelfLimit = 0
    var shelfDays = 0
    var shelfMegabytes = 0

    // Search
    var shortcut = Shortcut.automatic
    var engine = Engine.google
    var searchesFiles = true

    // Speed
    var pace = Pace.normal
    var readingsEvery = 1.0
    var copyCheckEvery = 0.6
    var barsDance = true
    var easesOff = false

    var tabs: [Tab] { Tab.main.filter { $0 == .home || !hiddenTabs.contains($0.rawValue) } }
    var clipRules: ClipRules { ClipRules(limit: clipLimit, days: clipDays, pictureMegabytes: pictureMegabytes) }

    init() {}

    /// Takes whatever makes sense from what was saved, and leaves the rest as it comes.
    init(saved: [String: Any]) {
        self.init()
        var all = plist
        for key in all.keys {
            guard let value = saved[key] else { continue }
            var tried = all
            tried[key] = value
            if let settings = Self.read(tried) { (self, all) = (settings, tried) }
        }
    }

    var plist: [String: Any] {
        guard let data = try? PropertyListEncoder().encode(self) else { return [:] }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] ?? [:]
    }

    private static func read(_ plist: [String: Any]) -> Settings? {
        guard let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0) else { return nil }
        return try? PropertyListDecoder().decode(Settings.self, from: data)
    }
}

@MainActor @Observable
final class Prefs {
    /// Tests, pictures and measurements start from how Eave comes, and never touch what was really chosen.
    static let shared = Prefs(store: Storage.isReal ? .standard : nil)

    var settings: Settings { didSet { if settings != oldValue { save(oldValue); apply(oldValue) } } }
    /// Worked out ahead, because nearly everything drawn asks for it.
    private(set) var accentHex: UInt32 = 0xFFFFFF
    private(set) var opensAtLogin = Snapshots.requested || SMAppService.mainApp.status == .enabled
    private(set) var loginNeedsApproval = SMAppService.mainApp.status == .requiresApproval
    private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    /// Doing less, because the Mac is saving power.
    var isEased: Bool { settings.easesOff && lowPower }

    @ObservationIgnored private let store: UserDefaults?
    @ObservationIgnored private var housekeeping: Timer?

    init(store: UserDefaults?) {
        self.store = store
        settings = Settings(saved: store?.dictionaryRepresentation() ?? [:])
        recolor()
    }

    func start() {
        func on(_ name: Notification.Name, _ action: @escaping @MainActor () -> Void) {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated { action() } }
        }
        on(.NSCalendarDayChanged) { Prefs.shared.recolor() }
        on(NSColor.systemColorsDidChangeNotification) { Prefs.shared.recolor() }
        on(.NSProcessInfoPowerStateDidChange) { Prefs.shared.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled }
        keepHouse()
    }

    func reset() { settings = Settings() }

    private func save(_ old: Settings) {
        guard let store else { return }
        let before = old.plist
        for (key, value) in settings.plist where !(before[key] as? NSObject == value as? NSObject) { store.set(value, forKey: key) }
    }

    /// Most settings are read when they're needed. These are the ones something has to be told about.
    private func apply(_ old: Settings) {
        recolor()
        guard self === Prefs.shared else { return }
        let new = settings
        if new.pace != old.pace { NotchController.shared.motion.slowness = new.pace.slowness }
        if new.shortcut != old.shortcut { HotKey.shared.choose() }
        if new.keepsHistory != old.keepsHistory { ClipboardStore.shared.historyChanged() }
        if new.clipRules != old.clipRules { ClipboardStore.shared.tidy() }
        if new.clipDays != old.clipDays || new.shelfDays != old.shelfDays { keepHouse() }
    }

    func recolor(_ date: Date = .now) {
        let hex = Palette.accent(for: settings, on: date)
        if hex != accentHex { accentHex = hex }
    }

    /// Forgets what's old enough, now and every ten minutes or so. With nothing set to be forgotten, nothing runs.
    private func keepHouse() {
        housekeeping?.invalidate()
        housekeeping = nil
        ClipboardStore.shared.tidy()
        ShelfStore.shared.tidy()
        guard settings.clipDays > 0 || settings.shelfDays > 0 else { return }
        let timer = Timer(timeInterval: 600, repeats: true) { _ in
            MainActor.assumeIsolated { ClipboardStore.shared.tidy(); ShelfStore.shared.tidy() }
        }
        timer.tolerance = 300
        RunLoop.main.add(timer, forMode: .common)
        housekeeping = timer
    }

    // MARK: Opening at login

    /// Opening at login is the point of the app, so it's on from the first launch. Turning it off sticks.
    func registerAtFirstLaunch() {
        guard !UserDefaults.standard.bool(forKey: "askedForLogin"), ["/Applications/", NSHomeDirectory() + "/Applications/"].contains(where: Bundle.main.bundlePath.hasPrefix) else { return }
        UserDefaults.standard.set(true, forKey: "askedForLogin")
        setOpensAtLogin(true)
    }

    func setOpensAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Eave: could not change open at login: \(error.localizedDescription)")
        }
        refreshLogin()
    }

    func refreshLogin() {
        opensAtLogin = Snapshots.requested || SMAppService.mainApp.status == .enabled
        loginNeedsApproval = SMAppService.mainApp.status == .requiresApproval
    }
}

/// Where the clipboard history and shelf live. Only this account can read it.
enum Storage {
    /// Tests and design snapshots get a throwaway folder and settings, so they can never touch the real ones.
    static let isReal = Bundle.main.bundleIdentifier == "com.hambleton.eave" && !Snapshots.requested

    static let folder: URL = {
        let base = isReal
            ? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Eave")
            : FileManager.default.temporaryDirectory.appendingPathComponent("Eave-\(ProcessInfo.processInfo.processIdentifier)")
        make(base)
        return base
    }()

    static func subfolder(_ name: String) -> URL {
        let url = folder.appendingPathComponent(name)
        make(url)
        return url
    }

    private static func make(_ url: URL) {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    static func load<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(name)) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    /// How much room a file, or everything in a folder, takes up.
    static func bytes(at url: URL) -> Int {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .isRegularFileKey]
        func size(_ file: URL) -> Int { (try? file.resourceValues(forKeys: keys)).flatMap { $0.isRegularFile == true ? $0.fileSize : nil } ?? 0 }
        let inside = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys))
        return size(url) + (inside?.compactMap { $0 as? URL }.map(size).reduce(0, +) ?? 0)
    }

    private static let queue = DispatchQueue(label: "eave.storage", qos: .utility)

    static func save<T: Encodable & Sendable>(_ value: T, to name: String) {
        let url = folder.appendingPathComponent(name)
        queue.async { write(value, to: url) }
    }

    /// For quitting, when there is no later.
    static func saveNow<T: Encodable & Sendable>(_ value: T, to name: String) {
        let url = folder.appendingPathComponent(name)
        queue.sync { write(value, to: url) }
    }

    private static func write<T: Encodable>(_ value: T, to url: URL) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
