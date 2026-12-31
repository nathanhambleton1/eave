import SwiftUI

struct HomeView: View {
    var body: some View {
        HStack(spacing: 24) {
            MusicCard().frame(maxWidth: .infinity, alignment: .leading)
            Meters().frame(width: 232)
        }
        .padding(.top, 14)
        .padding(.bottom, 20)
    }
}

private struct MusicCard: View {
    var body: some View {
        let music = Music.shared
        HStack(spacing: 16) {
            Cover(image: music.artwork, size: 112, corner: 14)
                .background {
                    // The cover's own colors, lighting the glass around it.
                    if let glow = music.glow {
                        Image(nsImage: glow).resizable().frame(width: Artwork.glowSize, height: Artwork.glowSize).opacity(0.55)
                    }
                }
                .onTapGesture { if let player = music.player { music.open(player) } }
                .help(music.player.map { "Open \($0.name)" } ?? "")

            if music.hasTrack { track } else { nothing }
        }
        .frame(maxHeight: .infinity)
    }

    private var track: some View {
        let music = Music.shared
        return VStack(alignment: .leading, spacing: 0) {
            Text(music.title).font(.system(size: 16, weight: .semibold)).lineLimit(1).contentTransition(.opacity)
            Text(music.artist).font(.system(size: 13)).foregroundStyle(Theme.dim).lineLimit(1).padding(.top, 2)
            Spacer(minLength: 6)
            if music.blocked != nil {
                TextButton("allow control of \(music.blocked?.name ?? "")") { music.allow() }
                Spacer(minLength: 6)
            } else {
                HStack(spacing: 6) {
                    IconButton(symbol: "backward.fill", label: "Previous", size: 14, box: 32) { music.previous() }
                    PlayButton()
                    IconButton(symbol: "forward.fill", label: "Next", size: 14, box: 32) { music.next() }
                    Spacer(minLength: 0)
                    IconButton(symbol: "shuffle", label: music.shuffling ? "Turn off shuffle" : "Shuffle", size: 12, on: music.shuffling) { music.toggleShuffle() }
                }
                .padding(.leading, -6)
                Spacer(minLength: 4)
                Scrubber()
            }
        }
        .frame(height: 112)
    }

    private var nothing: some View {
        let music = Music.shared
        return VStack(alignment: .leading, spacing: 6) {
            if let blocked = music.blocked {
                Text("Control \(blocked.name) from here").font(.system(size: 14, weight: .semibold))
                Text("macOS needs your OK once.").font(.system(size: 12)).foregroundStyle(Theme.dim)
                TextButton("allow") { music.allow() }.padding(.top, 4)
            } else {
                Text("Nothing playing").font(.system(size: 14, weight: .semibold))
                Text("Start a song and it shows up here.").font(.system(size: 12)).foregroundStyle(Theme.dim)
                HStack(spacing: 6) {
                    ForEach(Music.Player.allCases.filter(\.isInstalled).prefix(1), id: \.self) { player in
                        TextButton("open \(player.name)") { music.open(player) }
                    }
                }
                .padding(.top, 4)
            }
        }
    }
}

private struct PlayButton: View {
    @State private var hovering = false

    var body: some View {
        let playing = Music.shared.isPlaying
        Button { Music.shared.playPause() } label: {
            Image(systemName: playing ? "pause.fill" : "play.fill")
                .font(.system(size: 16, weight: .bold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 38, height: 38)
                .inset(Circle(), lit: true)
                .overlay { if hovering { Circle().fill(.white.opacity(0.10)) } }
                .contentShape(Circle())
        }
        .buttonStyle(Press())
        .onHover { hovering = $0 }
        .help(playing ? "Pause" : "Play")
        .accessibilityLabel(playing ? "Pause" : "Play")
    }
}

/// How far into the song it is. Click or drag to move through it.
private struct Scrubber: View {
    @Environment(NotchModel.self) private var model
    @State private var dragging: Double?

    var body: some View {
        let music = Music.shared
        // Only while it can be seen: home stays built when it is hidden.
        TimelineView(.periodic(from: .now, by: music.isPlaying && dragging == nil && model.isOpen && model.tab == .home ? 0.5 : 3600)) { context in
            let position = dragging.map { $0 * music.duration } ?? music.position(at: context.date)
            HStack(spacing: 10) {
                Text(Format.clock(position))
                GeometryReader { geo in
                    CellBar(value: music.duration > 0 ? position / music.duration : 0, cells: 24, height: 8)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0)
                            .onChanged { dragging = min(max($0.location.x / geo.size.width, 0), 1) }
                            .onEnded { _ in
                                if let dragging { music.seek(to: dragging * music.duration) }
                                dragging = nil
                            })
                }
                .frame(height: 18)
                Text(Format.clock(music.duration))
            }
            .font(Theme.mono(10.5, .medium))
            .foregroundStyle(Theme.dim)
        }
        .accessibilityElement()
        .accessibilityLabel("Position")
        .accessibilityValue(Format.clock(music.position(at: .now)))
    }
}

/// The four readings at a glance. Click for more.
private struct Meters: View {
    @State private var hovering = false

    var body: some View {
        let stats = SystemStats.shared
        Button { NotchController.shared.open(.system, byKeyboard: NotchModel.shared.byKeyboard) } label: {
            VStack(alignment: .leading, spacing: 0) {
                row("cpu", stats.cpu, Format.percent(stats.cpu))
                row("gpu", stats.gpu, Format.percent(stats.gpu))
                row("mem", stats.memory, Format.percent(stats.memory))
                HStack(spacing: 0) {
                    Text("net").foregroundStyle(Theme.dim).frame(width: 34, alignment: .leading)
                    Text("↓ \(Format.rate(stats.down))").frame(maxWidth: .infinity, alignment: .leading)
                    Text("↑ \(Format.rate(stats.up))")
                }
                .frame(maxHeight: .infinity)
            }
            .font(Theme.mono(11.5, .medium))
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .frame(maxHeight: .infinity)
            .inset(RoundedRectangle(cornerRadius: 16, style: .continuous), lit: hovering)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .help("Show more")
    }

    private func row(_ name: String, _ value: Double, _ text: String) -> some View {
        HStack(spacing: 0) {
            Text(name).foregroundStyle(Theme.dim).frame(width: 34, alignment: .leading)
            CellBar(value: value, cells: 18, height: 9, color: value > 0.85 ? Color(hex: 0xFFD60A) : Theme.accent)
            Text(text).frame(width: 42, alignment: .trailing)
        }
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}
