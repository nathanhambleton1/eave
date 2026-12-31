import AppKit
import Observation

struct SearchResult: Identifiable {
    enum Icon { case file(String), symbol(String) }

    let id: String
    let title: String
    var detail = ""
    let kind: String
    let icon: Icon
    var score = 0.0
    /// Present for things that exist on disk, which can be shown in the Finder.
    var path: String?
    var confirm: String?
    var keepsOpen = false
    let run: @MainActor () -> Void
}

/// Turns what's typed into a ranked list: apps and commands at once, files a moment later.
@MainActor @Observable
final class SearchModel {
    static let shared = SearchModel()
    static let rowHeight: CGFloat = 44
    static let visibleRows = 8

    var query = "" { didSet { if query != oldValue { update() } } }
    private(set) var results: [SearchResult] = []
    var selection = 0
    /// The result waiting for a second press of return.
    private(set) var confirming: String?

    @ObservationIgnored private var instant: [SearchResult] = []
    @ObservationIgnored private var files: [SearchResult] = []
    @ObservationIgnored private var fileTask: Task<Void, Never>?
    @ObservationIgnored private var uses = Snapshots.requested ? [:] : UserDefaults.standard.dictionary(forKey: "uses") as? [String: Int] ?? [:]
    /// What was picked last time for the same few letters.
    @ObservationIgnored private var picks = Snapshots.requested ? [:] : UserDefaults.standard.dictionary(forKey: "picks") as? [String: String] ?? [:]

    func reset() {
        query = ""
        update()
        AppIndex.shared.refresh { SearchModel.shared.update() }
    }

    func move(_ step: Int) {
        guard !results.isEmpty else { return }
        confirming = nil
        selection = (selection + step + results.count) % results.count
    }

    func runSelected(reveal: Bool = false) {
        guard results.indices.contains(selection) else { return }
        run(results[selection], reveal: reveal)
    }

    func run(_ result: SearchResult, reveal: Bool = false) {
        if reveal, let path = result.path {
            NotchController.shared.close()
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
            return
        }
        if result.confirm != nil, confirming != result.id { confirming = result.id; return }
        confirming = nil
        remember(result)
        if !result.keepsOpen { NotchController.shared.close() }
        result.run()
    }

    private func remember(_ result: SearchResult) {
        guard result.kind != "answer", result.kind != "web" else { return }
        uses[result.id, default: 0] += 1
        let typed = Fuzzy.fold(query.trimmingCharacters(in: .whitespaces))
        if !typed.isEmpty {
            for end in 1...min(typed.count, 6) { picks[String(typed.prefix(end))] = result.id }
            UserDefaults.standard.set(picks, forKey: "picks")
        }
        UserDefaults.standard.set(uses, forKey: "uses")
    }

    /// How many things it has learned are opened from here.
    var learned: Int { uses.count }

    func forget() {
        (uses, picks) = ([:], [:])
        guard Storage.isReal else { return }
        for key in ["uses", "picks"] { UserDefaults.standard.removeObject(forKey: key) }
    }

    // MARK: Finding

    private func update() {
        fileTask?.cancel()
        confirming = nil
        selection = 0
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            files = []
            instant = suggestions()
            return publish()
        }
        instant = immediate(text)
        // Two letters match thousands of files and never the one that's wanted.
        let looks = text.count >= 3 && Prefs.shared.settings.searchesFiles
        if !looks { files = [] }
        publish()
        guard looks else { return }
        fileTask = Task {
            // Wait for a pause in the typing.
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled else { return }
            let hits = Snapshots.requested ? Samples.find(text) : await Task.detached(priority: .userInitiated) { FileSearch.find(text) }.value
            guard !Task.isCancelled else { return }
            self.files = hits.map { hit in
                let folder = (hit.path as NSString).deletingLastPathComponent.replacingOccurrences(of: Snapshots.requested ? Samples.home.path : NSHomeDirectory(), with: "~")
                return self.ranked(SearchResult(id: hit.path, title: hit.name, detail: folder, kind: "file", icon: .file(hit.path),
                                                score: hit.score - 260, path: hit.path) { NSWorkspace.shared.open(URL(fileURLWithPath: hit.path)) }, text)
            }
            self.publish()
        }
    }

    private func publish() {
        let old = results.indices.contains(selection) && selection > 0 ? results[selection].id : nil
        let web = instant.filter { $0.kind == "web" }
        let ranked = (instant.filter { $0.kind != "web" } + files).sorted { $0.score > $1.score }
        results = Array(ranked.prefix(24)) + web
        // Files arriving late shouldn't move the choice out from under the arrow keys.
        if let old, let i = results.firstIndex(where: { $0.id == old }) { selection = i }
    }

    /// Before anything is typed: the apps used most and most recently.
    private func suggestions() -> [SearchResult] {
        AppIndex.shared.apps.map { app in
            let own = Double(uses[app.path] ?? 0)
            return appResult(app, score: FileSearch.recency(app.lastUsed) + log2(1 + Double(app.uses)) * 6 + own * 5)
        }
        .sorted { $0.score > $1.score }.prefix(6).map { $0 }
    }

    private func appResult(_ app: AppEntry, score: Double) -> SearchResult {
        SearchResult(id: app.path, title: app.name, kind: "app", icon: .file(app.path), score: score, path: app.path) {
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: app.path), configuration: .init())
        }
    }

    private func ranked(_ result: SearchResult, _ text: String) -> SearchResult {
        var result = result
        result.score += min(Double(uses[result.id] ?? 0) * 6, 60)
        if picks[Fuzzy.fold(text)] == result.id { result.score += 260 }
        return result
    }

    private func immediate(_ text: String) -> [SearchResult] {
        let query = Fuzzy.fold(text)
        var found: [SearchResult] = []

        for app in AppIndex.shared.apps {
            guard let score = Fuzzy.score(query, app.name) else { continue }
            found.append(appResult(app, score: score + 40 + min(log2(1 + Double(app.uses)) * 8, 70) + FileSearch.recency(app.lastUsed) / 2))
        }
        for command in SystemCommands.all {
            let scores = [Fuzzy.score(query, command.name)] + command.words.map { Fuzzy.score(query, $0).map { $0 - 120 } }
            guard let score = scores.compactMap({ $0 }).max(), score > 450 else { continue }
            let opens = ["cmd.clipboard", "cmd.shelf", "cmd.system", "cmd.settings"].contains(command.id)
            found.append(SearchResult(id: command.id, title: command.name, detail: command.detail, kind: "command", icon: .symbol(command.symbol),
                                      score: score - 30, confirm: command.confirm, keepsOpen: opens, run: command.run))
        }
        for pane in SystemCommands.panes {
            let scores = [Fuzzy.score(query, pane.name)] + pane.words.map { Fuzzy.score(query, $0).map { $0 - 120 } }
            guard let score = scores.compactMap({ $0 }).max(), score > 450 else { continue }
            found.append(SearchResult(id: pane.id, title: pane.name, detail: "System Settings", kind: "setting", icon: .file("/System/Applications/System Settings.app"), score: score - 60) {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:\(pane.id)")!)
            })
        }
        if query.hasPrefix("quit") {
            let name = query.dropFirst(4).trimmingCharacters(in: .whitespaces)
            for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
                guard let title = app.localizedName, name.isEmpty || Fuzzy.score(name, title) != nil else { continue }
                found.append(SearchResult(id: "quit.\(app.processIdentifier)", title: "Quit \(title)", detail: "It can still ask to save", kind: "command",
                                          icon: app.bundleURL.map { .file($0.path) } ?? .symbol("xmark.app"), score: 1100) { app.terminate() })
            }
        }
        found = found.map { ranked($0, text) }

        if let answer = Calculator.answer(text) {
            found.append(SearchResult(id: "answer", title: answer, detail: "Return copies it", kind: "answer", icon: .symbol("equal"), score: 5000) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(answer, forType: .string)
            })
        }
        if let url = Self.address(text) {
            found.append(SearchResult(id: "address", title: "Open \(url.host ?? text)", detail: url.absoluteString, kind: "link", icon: .symbol("globe"), score: 4000) { NSWorkspace.shared.open(url) })
        }
        let engine = Prefs.shared.settings.engine
        if let url = engine.url(for: text) {
            found.append(SearchResult(id: "web", title: "Search \(engine.name) for “\(text)”", kind: "web", icon: .symbol("magnifyingglass")) { NSWorkspace.shared.open(url) })
        }
        return found
    }

    /// A web address typed with or without https, and not just any two words with a dot between them.
    static func address(_ text: String) -> URL? {
        guard !text.contains(" "), text.contains(".") || text.hasPrefix("localhost") else { return nil }
        let full = text.contains("://") ? text : (text.hasPrefix("localhost") ? "http://" : "https://") + text
        guard let url = URL(string: full), ["http", "https"].contains(url.scheme ?? ""), let host = url.host else { return nil }
        if host == "localhost" { return url }
        let endings: Set<String> = ["com", "org", "net", "io", "dev", "app", "tech", "ai", "co", "edu", "gov", "me", "tv", "us", "uk", "ca", "gg", "xyz", "info", "so", "sh", "fm", "to"]
        guard let last = host.split(separator: ".").last, host.split(separator: ".").count > 1 else { return nil }
        return text.contains("://") || endings.contains(last.lowercased()) ? url : nil
    }
}
