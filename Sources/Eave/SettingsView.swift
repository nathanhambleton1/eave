import AppKit
import SwiftUI

struct SettingsView: View {
    @Environment(NotchModel.self) private var model
    @State private var prefs = Prefs.shared
    @State private var confirmingClear = false

    var body: some View {
        VStack(spacing: 0) {
            toggle("Open at login", prefs.loginNeedsApproval ? "Waiting for you to allow it in System Settings, Login Items" : nil,
                   Binding(get: { prefs.opensAtLogin }, set: { prefs.setOpensAtLogin($0) }))
            toggle("Open when the mouse touches the notch", nil, $prefs.openOnHover)
            toggle("Show music beside the notch", nil, $prefs.showMusicBesideNotch)
            row("Search shortcut", shortcutNote) {
                Text(model.shortcut).font(Theme.mono(12, .semibold)).padding(.horizontal, 10).frame(height: 24).inset(Capsule())
            }
            row("Clipboard history", "\(ClipboardStore.shared.items.count) kept, on this Mac only") {
                TextButton(confirmingClear ? "really clear?" : "clear", danger: true) {
                    if confirmingClear { ClipboardStore.shared.clear() }
                    confirmingClear.toggle()
                }
            }
            HStack {
                Spacer()
                TextButton("quit Eave") { NSApp.terminate(nil) }
            }
            .padding(.top, 6)
        }
        .padding(.top, 10)
    }

    private var shortcutNote: String? {
        guard !model.shortcut.hasPrefix("⌘"), let rival = HotKey.shared.rival else { return nil }
        return rival == "Spotlight" ? "Turn off Spotlight's shortcut in Keyboard settings to use ⌘space" : "Becomes ⌘space when \(rival) quits"
    }

    private func toggle(_ title: String, _ detail: String?, _ value: Binding<Bool>) -> some View {
        row(title, detail) {
            Toggle(title, isOn: value).toggleStyle(GlassSwitch())
        }
    }

    private func row(_ title: String, _ detail: String?, @ViewBuilder _ control: () -> some View) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .medium))
                if let detail { Text(detail).font(.system(size: 11)).foregroundStyle(Theme.dim) }
            }
            Spacer()
            control()
        }
        .frame(height: 42)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 0.5) }
    }
}
