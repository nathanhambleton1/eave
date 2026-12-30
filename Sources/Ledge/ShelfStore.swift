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
    /// Ledge's own copy, for things that never were a file on this Mac.
    var owned = false
}

/// Things dropped on the notch, held until they're dragged out or removed. Files stay where they are.
@MainActor @Observable
final class ShelfStore {
    static let shared = ShelfStore()

    private(set) var items: [ShelfItem] = Storage.load([ShelfItem].self, from: "shelf.json") ?? []
    private(set) var thumbnails: [UUID: NSImage] = [:]
    @ObservationIgnored private let folder = Storage.subfolder("Shelf")
    @ObservationIgnored private let promiseQueue = OperationQueue()

    func add(from board: NSPasteboard) -> Bool {
        if let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            urls.forEach { addFile($0) }
            return true
        }
        // Photos, Mail and browsers hand over a promise and write the file when asked.
        if let promises = board.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver], !promises.isEmpty {
            for promise in promises {
                let place = folder.appendingPathComponent(UUID().uuidString)
                try? FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
                promise.receivePromisedFiles(atDestination: place, options: [:], operationQueue: promiseQueue) { url, error in
                    guard error == nil else { return }
                    DispatchQueue.main.async { MainActor.assumeIsolated { ShelfStore.shared.addFile(url, owned: true) } }
                }
            }
            return true
        }
        if let link = board.string(forType: .URL) ?? board.string(forType: .string), ClipboardStore.isLink(link) {
            let link = link.trimmingCharacters(in: .whitespacesAndNewlines)
            append(ShelfItem(kind: .link, name: URL(string: link)?.host ?? link, text: link))
            return true
        }
        if let text = board.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            append(ShelfItem(kind: .text, name: String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80)), text: text))
            return true
        }
        if let data = board.data(forType: .png) ?? board.data(forType: .tiff).flatMap({ NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }) {
            let place = folder.appendingPathComponent(UUID().uuidString)
            try? FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
            let url = place.appendingPathComponent("Image.png")
            guard (try? data.write(to: url)) != nil else { return false }
            addFile(url, owned: true)
            return true
        }
        return false
    }

    func addFile(_ url: URL, owned: Bool = false) {
        guard !items.contains(where: { self.url(for: $0)?.standardizedFileURL == url.standardizedFileURL }) else { return }
        append(ShelfItem(kind: .file, name: url.lastPathComponent, bookmark: try? url.bookmarkData(), path: url.path, owned: owned))
    }

    private func append(_ item: ShelfItem) {
        if item.kind != .file, items.contains(where: { $0.text == item.text && $0.kind == item.kind }) { return }
        items.append(item)
        Storage.save(items, to: "shelf.json")
    }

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
        // Only ever Ledge's own copy; a file that was dropped here stays where it is.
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
