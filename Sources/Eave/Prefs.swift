import Foundation
import Observation
import ServiceManagement

@MainActor @Observable
final class Prefs {
    static let shared = Prefs()

    var showMusicBesideNotch: Bool { didSet { UserDefaults.standard.set(showMusicBesideNotch, forKey: "showMusicBesideNotch") } }
    var openOnHover: Bool { didSet { UserDefaults.standard.set(openOnHover, forKey: "openOnHover") } }
    private(set) var opensAtLogin = Snapshots.requested || SMAppService.mainApp.status == .enabled
    private(set) var loginNeedsApproval = SMAppService.mainApp.status == .requiresApproval

    private init() {
        UserDefaults.standard.register(defaults: ["showMusicBesideNotch": true, "openOnHover": true])
        showMusicBesideNotch = UserDefaults.standard.bool(forKey: "showMusicBesideNotch")
        openOnHover = UserDefaults.standard.bool(forKey: "openOnHover")
    }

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
    static let folder: URL = {
        // Tests and design snapshots get a throwaway folder, so they can never touch the real history.
        let real = Bundle.main.bundleIdentifier == "com.hambleton.eave" && !Snapshots.requested
        let base = real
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
