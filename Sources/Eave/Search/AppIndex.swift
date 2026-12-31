import AppKit

struct AppEntry: Sendable {
    let name: String
    let path: String
    /// How often it has been opened on this Mac, from Spotlight, so the ranking is useful from day one.
    let uses: Int
    let lastUsed: Date?
}

/// Every app on this Mac.
@MainActor
final class AppIndex {
    static let shared = AppIndex()
    private(set) var apps: [AppEntry] = []
    private var readAt = Date.distantPast

    /// Reads the folders again if it's been a while. Quick, and off the main thread.
    func refresh(_ done: @escaping @MainActor () -> Void = {}) {
        guard Date().timeIntervalSince(readAt) > 20 else { return }
        readAt = .now
        Task.detached(priority: .userInitiated) {
            let found = Self.scan()
            await MainActor.run {
                AppIndex.shared.apps = found
                done()
            }
        }
    }

    nonisolated static func scan() -> [AppEntry] {
        // Pictures only show what comes with every Mac.
        let folders = (Snapshots.requested ? [] : ["/Applications", NSHomeDirectory() + "/Applications"]) + ["/System/Applications", "/System/Cryptexes/App/System/Applications"]
        var paths: Set<String> = ["/System/Library/CoreServices/Finder.app"]
        for folder in folders { collect(folder, depth: 0, into: &paths) }
        // Safari is really in a cryptex; show it once.
        if paths.contains("/Applications/Safari.app") { paths.remove("/System/Cryptexes/App/System/Applications/Safari.app") }
        return paths.map { path in
            var name = FileManager.default.displayName(atPath: path)
            if name.hasSuffix(".app") { name.removeLast(4) }
            if Snapshots.requested {
                let place = ["Safari", "Music", "Notes", "Calendar", "Photos", "Maps"].firstIndex(of: name)
                return AppEntry(name: name, path: path, uses: place.map { 900 >> $0 } ?? 0, lastUsed: nil)
            }
            let item = MDItemCreate(nil, path as CFString)
            let uses = item.flatMap { MDItemCopyAttribute($0, "kMDItemUseCount" as CFString) as? Int } ?? 0
            let last = item.flatMap { MDItemCopyAttribute($0, kMDItemLastUsedDate) as? Date }
            return AppEntry(name: name, path: path, uses: uses, lastUsed: last)
        }
    }

    nonisolated private static func collect(_ folder: String, depth: Int, into paths: inout Set<String>) {
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] where !name.hasPrefix(".") {
            let path = folder + "/" + name
            if name.hasSuffix(".app") {
                paths.insert(path)
            } else if depth < 2, !name.contains(".") || name.hasSuffix(".localized") {
                var isFolder: ObjCBool = false
                if FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), isFolder.boolValue { collect(path, depth: depth + 1, into: &paths) }
            }
        }
    }
}
