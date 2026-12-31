import AppKit
import CoreImage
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
    /// The cover, blurred until only its colors are left.
    private(set) var glow: NSImage?
    private(set) var shuffling = false
    /// Set while macOS hasn't been told that Eave may control this player.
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
        glow = nil
        duration = 0
    }

    /// Only when it's different. The panel asks as it opens, and the answer is nearly always what's already
    /// showing; setting it anyway would draw everything again halfway through the animation.
    private func set<Value: Equatable>(_ path: ReferenceWritableKeyPath<Music, Value>, _ value: Value) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }

    // MARK: Asking

    /// Asks the player directly. Never causes a permission prompt; that waits for a click (see `allow`).
    func refresh() {
        guard !Snapshots.requested else { return }
        let candidates = ([player].compactMap { $0 } + Player.allCases.filter { $0 != player }).filter(\.isRunning)
        guard let source = candidates.first else { return clear() }
        Scripts.shared.permission(for: source.rawValue) { permission in
            switch permission {
            case .allowed: self.set(\.blocked, nil); self.ask(source)
            case .notAsked, .denied: self.set(\.blocked, source)
            case .unknown: break
            }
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
                self.set(\.blocked, nil)
                guard list.numberOfItems >= 9 else {
                    if self.player == source || self.player == nil { self.clear() }
                    return
                }
                func text(_ i: Int) -> String { list.atIndex(i)?.stringValue ?? "" }
                self.set(\.player, source)
                self.set(\.isPlaying, text(1) == "playing")
                self.set(\.title, text(2))
                self.set(\.artist, text(3))
                self.set(\.album, text(4))
                self.set(\.duration, list.atIndex(5)?.doubleValue ?? 0)
                self.anchor = (list.atIndex(6)?.doubleValue ?? 0, .now)
                self.set(\.shuffling, list.atIndex(7)?.booleanValue ?? false)
                self.trackID = text(8)
                self.loadArtwork(for: text(8), url: text(9), source: source)
            }
        }
    }

    private func loadArtwork(for id: String, url: String, source: Player) {
        guard artworkFor != id else { return }
        artworkFor = id
        if source == .spotify {
            guard let url = URL(string: url), url.scheme == "https" else { artwork = nil; glow = nil; return }
            Task {
                let data = try? await URLSession.shared.data(from: url).0
                await self.show(data, for: id)
                if self.artworkFor == id, self.artwork == nil { self.artworkFor = "" }
            }
        } else {
            Scripts.shared.run("tell application id \"com.apple.Music\" to return raw data of artwork 1 of current track") { result in
                let data = (try? result.get())?.data
                Task { await self.show(data, for: id) }
            }
        }
    }

    private func show(_ data: Data?, for id: String) async {
        let art = await Task.detached(priority: .userInitiated) { data.flatMap(Artwork.init) }.value
        guard artworkFor == id else { return }
        artwork = art?.cover
        glow = art?.glow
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
        title = "Slow Light"; artist = "Paper Satellites"; album = "Ridgelines"
        trackID = "sample"; artworkFor = "sample"
        artwork = cover
        glow = cover.tiffRepresentation.flatMap(Artwork.init)?.glow
        duration = 243
        anchor = (97, .now)
        blocked = nil
        isPlaying = true
    }

    func pauseSample() { isPlaying = false }
    func resumeSample() { isPlaying = true }
}

/// A cover made ready for the screen once, when the song changes. Players hand over pictures up to 3000 pixels across,
/// far more than is ever shown, and blurring one again for every frame is work the graphics chip needn't do.
struct Artwork: @unchecked Sendable {
    let cover: NSImage
    let glow: NSImage

    /// The cover's size in the glow, and how far it's blurred, in points.
    static let glowCover: CGFloat = 150, glowBlur: CGFloat = 34
    /// Room for the blur to fade out completely.
    static let glowSize = glowCover + glowBlur * 5

    init?(_ data: Data) {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 336, kCGImageSourceShouldCacheImmediately: true]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let small = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        cover = NSImage(cgImage: small, size: .zero)

        // There's no detail left in it, so a quarter of the pixels look the same.
        let scale: CGFloat = 0.5, side = Self.glowCover * scale, all = Self.glowSize * scale, margin = (all - side) / 2
        let picture = CIImage(cgImage: small)
            .transformed(by: CGAffineTransform(scaleX: side / CGFloat(small.width), y: side / CGFloat(small.height)))
            .transformed(by: CGAffineTransform(translationX: margin, y: margin))
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: Self.glowBlur * scale])
        guard let blurred = CIContext(options: [.useSoftwareRenderer: true, .cacheIntermediates: false]).createCGImage(picture, from: CGRect(x: 0, y: 0, width: all, height: all)) else { return nil }
        glow = NSImage(cgImage: blurred, size: NSSize(width: Self.glowSize, height: Self.glowSize))
    }
}
