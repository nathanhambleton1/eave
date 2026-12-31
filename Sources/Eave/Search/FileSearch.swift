import Foundation
import CoreServices

struct FileHit: Sendable {
    let name: String
    let path: String
    let lastUsed: Date?
    let score: Double
}

/// Finds files by name in the home folder with Spotlight's index, so there is nothing of our own to build or keep fresh.
enum FileSearch {
    static func find(_ query: String, limit: Int = 12) -> [FileHit] {
        let folded = Fuzzy.fold(query)
        let terms = folded.split(separator: " ").map { $0.filter { !"\"\\*?'".contains($0) } }.filter { !$0.isEmpty }
        guard !terms.isEmpty else { return [] }
        let expression = terms.map { "kMDItemFSName == \"*\($0)*\"cd" }.joined(separator: " && ")
            + " && kMDItemContentType != \"com.apple.application-bundle\""
        guard let search = MDQueryCreate(nil, expression as CFString, nil, nil) else { return [] }
        MDQuerySetSearchScope(search, [NSHomeDirectory()] as CFArray, 0)
        MDQuerySetMaxCount(search, 600)
        guard MDQueryExecute(search, CFOptionFlags(kMDQuerySynchronous.rawValue)) else { return [] }
        defer { MDQueryStop(search) }

        var hits: [FileHit] = []
        for i in 0..<MDQueryGetResultCount(search) {
            guard let raw = MDQueryGetResultAtIndex(search, i) else { continue }
            let item = Unmanaged<MDItem>.fromOpaque(raw).takeUnretainedValue()
            guard let path = MDItemCopyAttribute(item, kMDItemPath) as? String, !isNoise(path) else { continue }
            let name = (path as NSString).lastPathComponent
            guard let match = Fuzzy.score(folded, name) ?? Fuzzy.score(folded, (name as NSString).deletingPathExtension) else { continue }
            let last = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
            let depth = Double(path.split(separator: "/").count)
            hits.append(FileHit(name: name, path: path, lastUsed: last, score: match + recency(last) - depth * 4))
        }
        return Array(hits.sorted { $0.score > $1.score }.prefix(limit))
    }

    static func recency(_ date: Date?) -> Double {
        guard let date else { return 0 }
        let days = max(0, -date.timeIntervalSinceNow / 86_400)
        return 120 * exp(-days / 14)
    }

    /// Caches, build output and other places nobody is looking for by name.
    static func isNoise(_ path: String) -> Bool {
        let home = NSHomeDirectory()
        if path.hasPrefix(home + "/Library/"), !path.hasPrefix(home + "/Library/Mobile Documents/"), !path.hasPrefix(home + "/Library/CloudStorage/") { return true }
        return ["/node_modules/", "/.", "/DerivedData/", "/build/intermediates/", ".app/", ".photoslibrary/", ".xcassets/", "/__pycache__/",
                "/Pods/", "/site-packages/", "/tizen-studio/", "/Android/sdk/", "/esp-idf/", "/build/"].contains { path.contains($0) }
    }
}
