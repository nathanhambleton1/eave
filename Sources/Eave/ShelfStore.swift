import AppKit
import Observation
import QuickLookThumbnailing

struct ShelfItem: Codable, Identifiable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case file, text, link }

    var id = UUID()
    var kind: Kind
    var name: String
    var text = ""
    /// Finds the file again after it has been moved or renamed.
    var bookmark: Data?
    var path = ""
    /// Eave's own copy, for things that never were a file on this Mac.
    var owned = false
    /// Missing on things put down before this was kept.
    var added: Date?
}

/// Things dropped on the notch, held until they're dragged out or removed. Files stay where they are.
@MainActor @Observable
final class ShelfStore {
    static let shared = ShelfStore()

    private(set) var items: [ShelfItem] = Storage.load([ShelfItem].self, from: "shelf.json") ?? []
    private(set) var thumbnails: [UUID: NSImage] = [:]
    /// Why the last thing dropped wasn't kept, for a few seconds.
    private(set) var refusal: String?
    @ObservationIgnored private let folder = Storage.subfolder("Shelf")
    @ObservationIgnored private let promiseQueue = OperationQueue()

    func add(from board: NSPasteboard) -> Bool {
        if let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            // All of them, not only up to the first that's kept.
            return urls.map { addFile($0) }.contains(true)
        }
        // Photos, Mail and browsers hand over a promise and write the file when asked.
        if let promises = board.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver], !promises.isEmpty {
            guard hasPlace() else { return false }
            for promise in promises {
                let place = folder.appendingPathComponent(UUID().uuidString)
                try? FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
                promise.receivePromisedFiles(atDestination: place, options: [:], operationQueue: promiseQueue) { url, error in
                    guard error == nil else { return }
                    DispatchQueue.main.async { MainActor.assumeIsolated { _ = ShelfStore.shared.addFile(url, owned: true) } }
                }
            }
            return true
        }
        if let link = board.string(forType: .URL) ?? board.string(forType: .string), ClipboardStore.isLink(link) {
            let link = link.trimmingCharacters(in: .whitespacesAndNewlines)
            return append(ShelfItem(kind: .link, name: URL(string: link)?.host ?? link, text: link))
        }
        if let text = board.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return append(ShelfItem(kind: .text, name: String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80)), text: text))
        }
        if let data = board.data(forType: .png) ?? board.data(forType: .tiff).flatMap({ NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }) {
            let place = folder.appendingPathComponent(UUID().uuidString)
            try? FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
            let url = place.appendingPathComponent("Image.png")
            guard (try? data.write(to: url)) != nil else { return false }
            return addFile(url, owned: true)
        }
        return false
    }

    /// Whether it's on the shelf now, even if it already was.
    @discardableResult func addFile(_ url: URL, owned: Bool = false) -> Bool {
        guard !items.contains(where: { self.url(for: $0)?.standardizedFileURL == url.standardizedFileURL }) else { return true }
        if hasPlace(), !owned || fits(), append(ShelfItem(kind: .file, name: url.lastPathComponent, bookmark: try? url.bookmarkData(), path: url.path, owned: owned)) { return true }
        // It was copied here to be kept, and it isn't going to be. Wherever it was dragged from still has it.
        if owned, url.path.hasPrefix(folder.path + "/") { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        return false
    }

    private func append(_ item: ShelfItem) -> Bool {
        if item.kind != .file, items.contains(where: { $0.text == item.text && $0.kind == item.kind }) { return true }
        guard hasPlace() else { return false }
        var item = item
        item.added = .now
        items.append(item)
        Storage.save(items, to: "shelf.json")
        return true
    }

    /// A full shelf turns new things away. Making room by itself could throw out the only copy of something.
    private func hasPlace() -> Bool {
        let limit = Prefs.shared.settings.shelfLimit
        if limit == 0 || items.count < limit { return true }
        refuse("The shelf is full")
        return false
    }

    /// Whether Eave's own copies, the newest already among them, are within what they may take up.
    private func fits() -> Bool {
        let limit = Prefs.shared.settings.shelfMegabytes
        if limit == 0 || Storage.bytes(at: folder) <= limit * 1_000_000 { return true }
        refuse("That's more than the shelf may hold")
        return false
    }

    private func refuse(_ reason: String) {
        refusal = reason
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { MainActor.assumeIsolated { if self.refusal == reason { self.refusal = nil } } }
    }

    func outdated(days: Int, now: Date = .now) -> [ShelfItem] {
        days == 0 ? [] : items.filter { now.timeIntervalSince($0.added ?? now) > Double(days) * 86_400 }
    }

    /// Takes off what has been there for longer than it may.
    func tidy(now: Date = .now) {
        let days = Prefs.shared.settings.shelfDays
        guard days > 0 else { return }
        if items.contains(where: { $0.added == nil }) {
            // Counted from today, since nothing says how long they've been there.
            for i in items.indices where items[i].added == nil { items[i].added = now }
            Storage.save(items, to: "shelf.json")
        }
        outdated(days: days, now: now).forEach(remove)
    }

    /// The room Eave's own copies take up. Files dropped here stay where they are and take none.
    nonisolated static func bytes() -> Int { Storage.bytes(at: Storage.folder.appendingPathComponent("Shelf")) }

    func url(for item: ShelfItem) -> URL? {
        switch item.kind {
        case .link: return URL(string: item.text)
        case .text: return nil
        case .file:
            if FileManager.default.fileExists(atPath: item.path) { return URL(fileURLWithPath: item.path) }
            var stale = false
            guard let bookmark = item.bookmark, let url = try? URL(resolvingBookmarkData: bookmark, options: .withoutMounting, bookmarkDataIsStale: &stale),
                  FileManager.default.fileExists(atPath: url.path) else { return nil }
            return url
        }
    }

    func provider(for item: ShelfItem) -> NSItemProvider {
        if item.kind == .text { return NSItemProvider(object: item.text as NSString) }
        guard let url = url(for: item) else { return NSItemProvider() }
        let provider = NSItemProvider(object: url as NSURL)
        provider.suggestedName = item.name
        return provider
    }

    func open(_ item: ShelfItem) {
        if let url = url(for: item) { NSWorkspace.shared.open(url) } else if item.kind == .text { copy([item]) }
    }

    func reveal(_ item: ShelfItem) {
        if item.kind == .file, let url = url(for: item) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    func copy(_ chosen: [ShelfItem]) {
        let objects: [NSPasteboardWriting] = chosen.compactMap { item in
            item.kind == .file ? url(for: item).map { $0 as NSURL } : item.text as NSString
        }
        guard !objects.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(objects)
    }

    func airDrop() {
        let things: [Any] = items.compactMap { item in item.kind == .text ? item.text as Any : url(for: item) as Any? }
        guard !things.isEmpty, let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: things) else { return }
        service.perform(withItems: things)
    }

    func remove(_ item: ShelfItem) {
        items.removeAll { $0.id == item.id }
        thumbnails[item.id] = nil
        // Only ever Eave's own copy; a file that was dropped here stays where it is.
        if item.owned, item.path.hasPrefix(folder.path + "/") {
            try? FileManager.default.removeItem(at: URL(fileURLWithPath: item.path).deletingLastPathComponent())
        }
        Storage.save(items, to: "shelf.json")
    }

    func clear() { items.forEach(remove) }

    func loadThumbnail(for item: ShelfItem) async {
        guard thumbnails[item.id] == nil, item.kind == .file, let url = url(for: item) else { return }
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 72, height: 72), scale: 2, representationTypes: .all)
        let image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
        thumbnails[item.id] = image ?? NSWorkspace.shared.icon(forFile: url.path)
    }
}
