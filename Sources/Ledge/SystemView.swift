import AppKit
import SwiftUI

struct SystemView: View {
    @State private var byMemory = false

    var body: some View {
        let stats = SystemStats.shared
        HStack(alignment: .top, spacing: 28) {
            VStack(alignment: .leading, spacing: 0) {
                meter("cpu", stats.cpu, Format.percent(stats.cpu))
                meter("gpu", stats.gpu, Format.percent(stats.gpu))
                meter("memory", stats.memory, "\(Format.gigabytes(stats.memoryUsed)) of \(Format.gigabytes(stats.memoryTotal))")
                HStack {
                    fact("down", Format.rate(stats.down))
                    fact("up", Format.rate(stats.up))
                }
                .padding(.top, 4)
                HStack {
                    if let battery = stats.battery { fact(battery.charging ? "charging" : "battery", "\(battery.percent)%") }
                    fact("disk free", String(format: "%.0f GB", stats.diskFree / 1_000_000_000))
                }
                .padding(.top, 10)
            }
            .frame(width: 280)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text("using the most").font(Theme.mono(11.5, .medium)).foregroundStyle(Theme.dim)
                    Spacer()
                    sort("cpu", false)
                    sort("memory", true)
                }
                .padding(.bottom, 4)
                let apps = stats.apps.sorted { byMemory ? $0.memory > $1.memory : $0.cpu > $1.cpu }.prefix(6)
                if apps.isEmpty { Text("Measuring…").font(.system(size: 12)).foregroundStyle(Theme.dim).padding(.top, 8) }
                ForEach(Array(apps)) { AppRow(app: $0, byMemory: byMemory) }
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.top, 16)
    }

    private func meter(_ name: String, _ value: Double, _ text: String) -> some View {
        VStack(spacing: 6) {
            HStack {
                Text(name).foregroundStyle(Theme.dim)
                Spacer()
                Text(text)
            }
            .font(Theme.mono(12, .medium))
            CellBar(value: value, cells: 36, height: 12, color: value > 0.85 ? Color(hex: 0xFFD60A) : Theme.accent)
        }
        .frame(height: 44, alignment: .top)
        .accessibilityElement(children: .combine)
    }

    private func fact(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(Theme.mono(11)).foregroundStyle(Theme.dim)
            Text(value).font(Theme.mono(13, .semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func sort(_ title: String, _ memory: Bool) -> some View {
        Button { byMemory = memory } label: {
            Text(title).font(Theme.mono(11, .medium))
                .foregroundStyle(byMemory == memory ? Theme.accent : Theme.dim)
                .padding(.horizontal, 9).frame(height: 22)
                .background { if byMemory == memory { Capsule().fill(.clear).inset(Capsule(), lit: true, deep: true) } }
                .contentShape(Capsule())
        }
        .buttonStyle(Press())
        .accessibilityAddTraits(byMemory == memory ? .isSelected : [])
    }
}

private struct AppRow: View {
    let app: AppUsage
    let byMemory: Bool
    @State private var hovering = false

    var body: some View {
        // Only things that can be asked to quit get a quit button; never the system's own.
        let running = NSWorkspace.shared.runningApplications.first { $0.bundleURL?.path == app.id && $0.activationPolicy == .regular && $0.bundleIdentifier != "com.apple.finder" }
        HStack(spacing: 9) {
            if app.isApp {
                Image(nsImage: Icons.icon(app.id)).resizable().frame(width: 20, height: 20)
            } else {
                Image(systemName: "gearshape.2").font(.system(size: 11)).foregroundStyle(Theme.dim).frame(width: 20, height: 20).help("Runs in the background")
            }
            Text(app.name).font(.system(size: 13)).lineLimit(1)
            Spacer(minLength: 4)
            if hovering, let running { TextButton("quit", danger: true) { running.terminate() } }
            Text(byMemory ? Format.gigabytes(app.memory) : String(format: "%.0f%%", app.cpu * 100))
                .font(Theme.mono(12, .medium)).foregroundStyle(Theme.dim).frame(width: 62, alignment: .trailing)
        }
        .padding(.horizontal, 8)
        .frame(height: 32)
        .background(hovering ? Theme.fillSoft : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}

@MainActor
enum Icons {
    private static let cache = NSCache<NSString, NSImage>()

    static func icon(_ path: String) -> NSImage {
        if let icon = cache.object(forKey: path as NSString) { return icon }
        let icon = NSWorkspace.shared.icon(forFile: path)
        icon.size = NSSize(width: 32, height: 32)
        cache.countLimit = 200
        cache.setObject(icon, forKey: path as NSString)
        return icon
    }
}
