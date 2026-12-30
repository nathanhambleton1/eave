import AppKit
import Observation

/// What Spotify or Apple Music is playing. Both announce every change, so there is nothing to poll:
/// they are only asked directly when the panel opens.
@MainActor @Observable
final class Music {
    static let shared = Music()

    enum Player: String, CaseIterable {
        case spotify = "com.spotify.client"
        case apple = "com.apple.Music"
        var name: String { self == .spotify ? "Spotify" : "Music" }
        var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: rawValue).isEmpty }
        var isInstalled: Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: rawValue) != nil }
    }

    private(set) var player: Player?
    private(set) var isPlaying = false
    private(set) var title = ""
    private(set) var artist = ""
    private(set) var album = ""
    private(set) var duration = 0.0
    private(set) var artwork: NSImage?
    private(set) var shuffling = false
    /// Set while macOS hasn't been told that Ledge may control this player.
    private(set) var blocked: Player?
    private var anchor = (position: 0.0, at: Date())

    @ObservationIgnored private var trackID = ""
    @ObservationIgnored private var artworkFor = ""

    var hasTrack: Bool { !title.isEmpty }

    func position(at date: Date) -> Double {
        let moved = isPlaying ? date.timeIntervalSince(anchor.at) : 0
        return min(max(anchor.position + moved, 0), max(duration, 0))
    }

    // MARK: Listening

    func start() {
        let center = DistributedNotificationCenter.default()
        center.addObserver(self, selector: #selector(spotifyChanged), name: .init("com.spotify.client.PlaybackStateChanged"),
                           object: nil, suspensionBehavior: .deliverImmediately)
        center.addObserver(self, selector: #selector(musicChanged), name: .init("com.apple.Music.playerInfo"),
                           object: nil, suspensionBehavior: .deliverImmediately)
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { note in
            let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated { if id == Music.shared.player?.rawValue { Music.shared.clear() } }
        }
        refresh()
    }

    @objc private func spotifyChanged(_ note: Notification) { heard(note, from: .spotify, durationKey: "Duration") }
    @objc private func musicChanged(_ note: Notification) { heard(note, from: .apple, durationKey: "Total Time") }

    private func heard(_ note: Notification, from source: Player, durationKey: String) {
        let info = note.userInfo ?? [:]
        let state = info["Player State"] as? String ?? ""
        // One player pausing says nothing about the other.
        if state != "Playing", let player, player != source { return }
        guard state != "Stopped", let name = info["Name"] as? String else { return clear() }
        let artistName = info["Artist"] as? String ?? ""
        let id = info["Track ID"] as? String ?? "\(name)|\(artistName)"
        let changed = id != trackID || player != source
        player = source
        trackID = id
        title = name
        artist = artistName
        album = info["Album"] as? String ?? ""
        duration = (info[durationKey] as? Double ?? duration * 1000) / 1000
        if let position = info["Playback Position"] as? Double {
            anchor = (position, .now)
        } else {
            anchor = (changed ? 0 : position(at: .now), .now)
        }
        isPlaying = state == "Playing"
        if changed || artworkFor != id { refresh() }
    }

    private func clear() {
        player = nil
        isPlaying = false
        title = ""; artist = ""; album = ""; trackID = ""; artworkFor = ""
        artwork = nil
        duration = 0
    }

    // MARK: Asking

    /// Asks the player directly. Never causes a permission prompt; that waits for a click (see `allow`).
    func refresh() {
        guard !Snapshots.requested else { return }
        let candidates = ([player].compactMap { $0 } + Player.allCases.filter { $0 != player }).filter(\.isRunning)
        guard let source = candidates.first else { return clear() }
        switch Scripts.permission(for: source.rawValue) {
        case .allowed: blocked = nil; ask(source)
        case .notAsked, .denied: blocked = source
        case .unknown: break
        }
    }

    /// Has macOS ask for permission, or opens the place to change it if the answer was no.
    func allow() {
        guard let blocked else { return }
        if Scripts.permission(for: blocked.rawValue) == .denied {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Automation")!)
        } else {
            ask(blocked)
        }
    }

    private func ask(_ source: Player) {
        let extras = source == .spotify
            ? "(duration of t) / 1000, player position, shuffling, id of t, artwork url of t"
            : "duration of t, player position, shuffle enabled, persistent ID of t, \"\""
        let script = """
        tell application id "\(source.rawValue)"
            set s to player state as string
            if s is "stopped" then return {s}
            set t to current track
            return {s, name of t, artist of t, album of t, \(extras)}
        end tell
        """
        Scripts.shared.run(script) { result in
            switch result {
            case .failure(.notAllowed): self.blocked = source
            case .failure: break
            case .success(let list):
                self.blocked = nil
                guard list.numberOfItems >= 9 else {
                    if self.player == source || self.player == nil { self.clear() }
                    return
                }
                func text(_ i: Int) -> String { list.atIndex(i)?.stringValue ?? "" }
                self.player = source
                self.isPlaying = text(1) == "playing"
                self.title = text(2)
                self.artist = text(3)
                self.album = text(4)
                self.duration = list.atIndex(5)?.doubleValue ?? 0
                self.anchor = (list.atIndex(6)?.doubleValue ?? 0, .now)
                self.shuffling = list.atIndex(7)?.booleanValue ?? false
                self.trackID = text(8)
                self.loadArtwork(for: text(8), url: text(9), source: source)
            }
        }
    }

    private func loadArtwork(for id: String, url: String, source: Player) {
        guard artworkFor != id else { return }
        artworkFor = id
        if source == .spotify {
            guard let url = URL(string: url), url.scheme == "https" else { artwork = nil; return }
            Task {
                let data = try? await URLSession.shared.data(from: url).0
                guard self.artworkFor == id else { return }
                self.artwork = data.flatMap(NSImage.init(data:))
                if self.artwork == nil { self.artworkFor = "" }
            }
        } else {
            Scripts.shared.run("tell application id \"com.apple.Music\" to return raw data of artwork 1 of current track") { result in
                guard self.artworkFor == id else { return }
                self.artwork = (try? result.get()).flatMap { NSImage(data: $0.data) }
            }
        }
    }

    // MARK: Controls

    func playPause() {
        anchor = (position(at: .now), .now)
        isPlaying.toggle()
        tell("playpause")
    }

    func next() { tell("next track") }
    func previous() { tell("previous track") }

    func seek(to seconds: Double) {
        anchor = (seconds, .now)
        tell("set player position to \(String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), seconds))", keep: false)
    }

    func toggleShuffle() {
        shuffling.toggle()
        let property = player == .apple ? "shuffle enabled" : "shuffling"
        tell("set \(property) to \(shuffling)")
    }

    func open(_ player: Player) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: player.rawValue) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    private func tell(_ command: String, keep: Bool = true) {
        guard let player, player.isRunning else { return }
        Scripts.shared.run("tell application id \"\(player.rawValue)\" to \(command)", keep: keep) { result in
            if case .failure(.notAllowed) = result { self.blocked = player }
            if case .failure = result { self.refresh() }
        }
    }

    /// Something to look at in design snapshots.
    func showSample(cover: NSImage) {
        player = .spotify
        title = "Midnight City"; artist = "M83"; album = "Hurry Up, We're Dreaming"
        trackID = "sample"; artworkFor = "sample"
        artwork = cover
        duration = 243
        anchor = (97, .now)
        blocked = nil
        isPlaying = true
    }
}
