import AppKit
import SwiftUI

enum SettingsPage: String, CaseIterable {
    case general, look, notch, clipboard, shelf, search, speed
}

struct SettingsView: View {
    @Environment(NotchModel.self) private var model

    var body: some View {
        HStack(alignment: .top, spacing: 22) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(SettingsPage.allCases, id: \.self) { PageButton(page: $0) }
                Spacer(minLength: 0)
                TextButton("quit Eave") { NSApp.terminate(nil) }
            }
            .frame(width: 112, alignment: .leading)
            .padding(.bottom, 20)

            ScrollView {
                VStack(spacing: 0) { page }.padding(.bottom, 22)
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            // A page that's too long runs out under the rounded bottom instead of being cut off by it.
            .mask(VStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 22) })
            .id(model.settingsPage)
            .transition(.opacity)
        }
        .padding(.top, 12)
        .animation(.easeOut(duration: 0.15), value: model.settingsPage)
    }

    @ViewBuilder private var page: some View {
        switch model.settingsPage {
        case .general: GeneralPage()
        case .look: LookPage()
        case .notch: NotchPage()
        case .clipboard: ClipboardPage()
        case .shelf: ShelfPage()
        case .search: SearchPage()
        case .speed: SpeedPage()
        }
    }
}

private struct PageButton: View {
    let page: SettingsPage
    @Environment(NotchModel.self) private var model
    @State private var hovering = false

    var body: some View {
        let on = model.settingsPage == page
        Button { model.settingsPage = page } label: {
            Text(page.rawValue)
                .font(Theme.mono(12, on ? .bold : .medium))
                .foregroundStyle(on ? Theme.accent : hovering ? Theme.ink : Theme.dim)
                .padding(.horizontal, 11)
                .frame(width: 112, height: 28, alignment: .leading)
                .background { if on { Capsule().fill(.clear).inset(Capsule(), lit: true, deep: true) } }
                .contentShape(Capsule())
        }
        .buttonStyle(Press())
        .onHover { hovering = $0 }
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: Pages

private struct GeneralPage: View {
    @State private var prefs = Prefs.shared

    var body: some View {
        let settings = prefs.settings
        Switch("Open at login", prefs.loginNeedsApproval ? "Waiting for you to allow it in System Settings, Login Items" : nil,
               Binding(get: { prefs.opensAtLogin }, set: { prefs.setOpensAtLogin($0) }))
        Row("Opens to") {
            Choice("Opens to", settings.tabs.map { ($0.rawValue, $0.rawValue) } + [("last used", "last")],
                   Binding(get: { settings.opensTo == "last" || settings.tabs.contains { $0.rawValue == settings.opensTo } ? settings.opensTo : "home" },
                           set: { prefs.settings.opensTo = $0 }))
        }
        Row("Tabs", "Home always stays") {
            HStack(spacing: 1) {
                ForEach(Tab.main.filter { $0 != .home }, id: \.self) { tab in
                    let on = !settings.hiddenTabs.contains(tab.rawValue)
                    Chip(tab.rawValue, on: on) { if on { prefs.settings.hiddenTabs.append(tab.rawValue) } else { prefs.settings.hiddenTabs.removeAll { $0 == tab.rawValue } } }
                }
            }
        }
        Switch("Tap back when it opens", "Felt on a trackpad", $prefs.settings.haptics)
        Row("Start over", startOverNote) {
            ConfirmButton("reset settings", sure: "really reset?") { prefs.reset() }.disabled(settings == Settings()).opacity(settings == Settings() ? 0.45 : 1)
        }
        if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
            Row("Version") { Text(version).font(Theme.mono(12)).foregroundStyle(Theme.dim) }
        }
    }

    private var startOverNote: String {
        let lost = ClipboardStore.shared.outdated(by: Settings().clipRules).count
        return lost == 0 ? "Puts every setting back to how Eave comes" : "Puts every setting back, and forgets \(copies(lost))"
    }
}

private struct LookPage: View {
    @State private var prefs = Prefs.shared

    var body: some View {
        let settings = prefs.settings
        Row("Accent color", note) {
            Choice("Accent color", [("monthly", .month), ("seasons", .season), ("from macOS", .mac), ("my own", .custom)], $prefs.settings.accent)
        }
        switch settings.accent {
        case .month:
            Row("Twelve colors a year") { dots(Palette.months, chosen: Palette.month(.now) - 1) }
        case .season:
            let now = Palette.Season(.now, southern: settings.southern)
            Row("Four colors a year") {
                HStack(spacing: 14) {
                    ForEach(Palette.Season.allCases, id: \.self) { season in
                        HStack(spacing: 6) {
                            Dot(hex: season.hex, chosen: season == now)
                            Text(season.rawValue).font(Theme.mono(11, .medium)).foregroundStyle(season == now ? Theme.ink : Theme.dim)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            Row("Seasons of") { Choice("Seasons of", [("the north", false), ("the south", true)], $prefs.settings.southern) }
        case .mac: EmptyView()
        case .custom: CustomColor()
        }
        Row("Glass", "Darker is easier to read over busy windows") {
            Choice("Glass", [("clear", .clear), ("normal", .normal), ("dark", .dark)], $prefs.settings.glass)
        }
    }

    private var note: String? {
        switch prefs.settings.accent {
        case .month: "Changes with the month"
        case .season: "Changes with the season"
        case .mac: "The one in Appearance settings"
        case .custom: nil
        }
    }

    private func dots(_ colors: [UInt32], chosen: Int) -> some View {
        HStack(spacing: 7) { ForEach(Array(colors.enumerated()), id: \.offset) { i, hex in Dot(hex: hex, chosen: i == chosen) } }
            .accessibilityHidden(true)
    }
}

private struct Dot: View {
    let hex: UInt32
    var chosen = false

    var body: some View {
        Circle().fill(Color(hex: hex)).frame(width: 14, height: 14).padding(3)
            .overlay { if chosen { Circle().strokeBorder(Theme.ink, lineWidth: 1.5) } }
    }
}

/// Any color: from the twelve, from the sliders, from anything on the screen, or from a code that was copied.
private struct CustomColor: View {
    @State private var prefs = Prefs.shared
    // Kept apart from the color itself, which forgets its hue as soon as it's white.
    @State private var hue = 0.0
    @State private var strength = 0.0
    @State private var brightness = 1.0
    @State private var nothingCopied = false

    private static let darkest = 0.4

    var body: some View {
        let hex = prefs.settings.customColor
        Row(Palette.text(hex), nothingCopied ? "What you copied last isn't a color, like #FF7B72" : hex == prefs.accentHex ? nil : "Shown a little lighter, so it can be read") {
            HStack(spacing: 6) {
                TextButton("pick from screen") { NotchController.shared.pickColor() }
                TextButton("paste") { paste() }
            }
        }
        Row("Start from") {
            HStack(spacing: 3) {
                ForEach(Palette.months, id: \.self) { month in
                    Button { prefs.settings.customColor = month } label: { Dot(hex: month, chosen: month == hex).contentShape(Circle()) }
                        .buttonStyle(Press()).accessibilityLabel(Palette.text(month))
                }
            }
        }
        HStack(spacing: 18) {
            Slider("Hue", $hue, stride(from: 0.0, through: 1, by: 1.0 / 6).map { color($0, max(strength, 0.35), 1) }, mix)
            Slider("Strength", $strength, [color(hue, 0, brightness), color(hue, 1, brightness)], mix)
            Slider("Brightness", Binding(get: { (brightness - Self.darkest) / (1 - Self.darkest) }, set: { brightness = Self.darkest + $0 * (1 - Self.darkest) }),
                   [color(hue, strength, Self.darkest), color(hue, strength, 1)], mix)
        }
        .frame(height: 56)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 0.5) }
        .onChange(of: hex, initial: true) {
            // Only when it was changed by something else than the sliders.
            if hex != mixed { (hue, strength, brightness) = Palette.wheel(hex) }
        }
    }

    private var mixed: UInt32 { Palette.hex(hue: hue, strength: strength, brightness: brightness) }
    private func mix() { prefs.settings.customColor = mixed }
    private func color(_ hue: Double, _ strength: Double, _ brightness: Double) -> Color { Color(hex: Palette.hex(hue: hue, strength: strength, brightness: brightness)) }

    private func paste() {
        if let hex = NSPasteboard.general.string(forType: .string).flatMap(Palette.parse) {
            nothingCopied = false
            prefs.settings.customColor = hex
        } else {
            nothingCopied = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { nothingCopied = false }
        }
    }
}

private struct NotchPage: View {
    @State private var prefs = Prefs.shared

    var body: some View {
        Switch("Open when the mouse touches the notch", prefs.settings.openOnHover ? nil : "Click it instead", $prefs.settings.openOnHover)
        if prefs.settings.openOnHover {
            Row("Wait before opening") { Choice("Wait before opening", [("hardly", 0.09), ("a moment", 0.25), ("longer", 0.5)], $prefs.settings.hoverDelay) }
        }
        Row("Close after the mouse leaves") { Choice("Close after the mouse leaves", [("at once", 0.25), ("a moment", 0.7), ("longer", 1.5)], $prefs.settings.closeDelay) }
        Switch("Lean towards the mouse", nil, $prefs.settings.leans)
        Switch("Show music beside the notch", nil, $prefs.settings.showMusicBesideNotch)
    }
}

private struct ClipboardPage: View {
    @State private var prefs = Prefs.shared
    @State private var bytes: Int?

    var body: some View {
        let store = ClipboardStore.shared, settings = prefs.settings
        Switch("Keep what I copy", settings.keepsHistory ? "Passwords are always skipped" : "Nothing new is kept. What's here already stays", $prefs.settings.keepsHistory)
        LimitRow("How many", nil, [("50", 50), ("200", 200), ("500", 500), ("1000", 1000)], $prefs.settings.clipLimit) { limit in loss { $0.limit = limit } }
        LimitRow("Forget after", nil, [("a day", 1), ("a week", 7), ("a month", 30), ("never", 0)], $prefs.settings.clipDays) { days in loss { $0.days = days } }
        Switch("Keep pictures too", nil, $prefs.settings.keepsPictures)
        if settings.keepsPictures {
            LimitRow("Room for pictures", nil, [("100 MB", 100), ("500 MB", 500), ("2 GB", 2000), ("no limit", 0)], $prefs.settings.pictureMegabytes) { size in loss { $0.pictureMegabytes = size } }
        }
        Row("Never keep copies from", ignored) { IgnoredApps() }
        Row("Kept now", "\(copies(store.items.count))\(bytes.map { ", " + Format.size($0) } ?? ""), on this Mac only") {
            ConfirmButton("clear", sure: "really clear?") { store.clear() }.help("Pinned ones stay")
        }
        .task(id: store.items.count) { bytes = await Task.detached { ClipboardStore.bytes() }.value }
    }

    private var ignored: String {
        let names = prefs.settings.ignoredApps.values.sorted()
        return names.isEmpty ? "Every app's are kept" : names.joined(separator: ", ")
    }

    /// What a stricter rule would forget, before it does.
    private func loss(_ change: (inout ClipRules) -> Void) -> String? {
        var rules = prefs.settings.clipRules
        change(&rules)
        let count = ClipboardStore.shared.outdated(by: rules).count
        return count == 0 ? nil : "Forgets \(copies(count)). Click again to do it"
    }
}

/// The apps that are open, to choose from, and the ones chosen already.
private struct IgnoredApps: View {
    @State private var prefs = Prefs.shared

    var body: some View {
        let ignored = prefs.settings.ignoredApps
        Menu {
            let open = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
                .compactMap { app in app.bundleIdentifier.map { (id: $0, name: app.localizedName ?? $0) } }
            let all = Dictionary(ignored.map { ($0.key, $0.value) } + open.map { ($0.id, $0.name) }) { first, _ in first }
            ForEach(all.sorted { $0.value.localizedStandardCompare($1.value) == .orderedAscending }, id: \.key) { id, name in
                Toggle(name, isOn: Binding(get: { ignored[id] != nil }, set: { prefs.settings.ignoredApps[id] = $0 ? name : nil }))
            }
        } label: {
            Text("choose apps").font(Theme.mono(11.5, .medium)).foregroundStyle(Theme.dim).padding(.horizontal, 9).frame(height: 24).inset(Capsule()).contentShape(Capsule())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
    }
}

private struct ShelfPage: View {
    @State private var prefs = Prefs.shared
    @State private var bytes: Int?

    var body: some View {
        let shelf = ShelfStore.shared
        Row("How many", "A full shelf turns new things away") {
            Choice("How many", [("10", 10), ("25", 25), ("50", 50), ("no limit", 0)], $prefs.settings.shelfLimit)
        }
        LimitRow("Take off after", nil, [("a day", 1), ("a week", 7), ("a month", 30), ("never", 0)], $prefs.settings.shelfDays) { days in
            let count = shelf.outdated(days: days).count
            return count == 0 ? nil : "Takes \(things(count)) off the shelf. Click again to do it"
        }
        Row("Room for copies", "Files aren't copied. Things from web pages are") {
            Choice("Room for copies", [("100 MB", 100), ("1 GB", 1000), ("no limit", 0)], $prefs.settings.shelfMegabytes)
        }
        Row("On the shelf now", things(shelf.items.count) + (bytes.map { $0 > 0 ? ", \(Format.size($0)) of copies" : "" } ?? "")) {
            ConfirmButton("clear", sure: "really clear?") { shelf.clear() }
        }
        .task(id: shelf.items.count) { bytes = await Task.detached { ShelfStore.bytes() }.value }
    }

    private func things(_ count: Int) -> String { count == 1 ? "1 thing" : "\(count) things" }
}

private struct SearchPage: View {
    @Environment(NotchModel.self) private var model
    @State private var prefs = Prefs.shared
    @State private var learned = SearchModel.shared.learned

    var body: some View {
        Row("Shortcut", shortcutNote) {
            Choice("Shortcut", [("⌘space", .automatic), ("⌥space", .option)], $prefs.settings.shortcut)
        }
        Switch("Find files", "Not only apps, commands and settings", $prefs.settings.searchesFiles)
        Row("Search the web with") { Choice("Search the web with", Settings.Engine.allCases.map { ($0.name.lowercased(), $0) }, $prefs.settings.engine) }
        Row("What it has learned", learned == 0 ? "Nothing yet. What you open most comes first" : "What you open most comes first, from \(learned) things so far") {
            ConfirmButton("forget", sure: "really forget?") { SearchModel.shared.forget(); learned = 0 }
        }
    }

    private var shortcutNote: String? {
        guard prefs.settings.shortcut == .automatic, !model.shortcut.hasPrefix("⌘"), let rival = HotKey.shared.rival else { return nil }
        return rival == "Spotlight" ? "It's ⌥space until Spotlight's shortcut is off in Keyboard settings" : "It's ⌥space until \(rival) quits"
    }
}

private struct SpeedPage: View {
    @State private var prefs = Prefs.shared

    var body: some View {
        Row("Animations", prefs.settings.pace == .none ? "Straight there, without the pouring and leaning" : nil) {
            Choice("Animations", [("relaxed", .relaxed), ("normal", .normal), ("snappy", .snappy), ("none", .none)], $prefs.settings.pace)
        }
        Row("Measure the Mac every", "Only while the readings are showing") {
            Choice("Measure the Mac every", [("second", 1), ("2 s", 2), ("5 s", 5)], $prefs.settings.readingsEvery)
        }
        Row("Notice copies", "Slower does less in the background, but can miss quick ones") {
            Choice("Notice copies", [("fast", 0.3), ("normal", 0.6), ("slow", 1.5)], $prefs.settings.copyCheckEvery)
        }
        Switch("Dancing bars while music plays", nil, $prefs.settings.barsDance)
        Switch("Do less in Low Power Mode", "Holds the bars still, and measures and checks less often", $prefs.settings.easesOff)
    }
}

private func copies(_ count: Int) -> String { count == 1 ? "1 copy" : "\(count) copies" }

// MARK: Parts

private struct Row<Control: View>: View {
    let title: String
    let detail: String?
    var warns = false
    let control: Control

    init(_ title: String, _ detail: String? = nil, warns: Bool = false, @ViewBuilder _ control: () -> Control) {
        (self.title, self.detail, self.warns, self.control) = (title, detail, warns, control())
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                if let detail { Text(detail).font(.system(size: 11)).foregroundStyle(warns ? Theme.warning : Theme.dim).lineLimit(1).truncationMode(.tail).help(detail) }
            }
            Spacer(minLength: 0)
            control.fixedSize()
        }
        .frame(height: 42)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 0.5) }
    }
}

private struct Switch: View {
    let title: String
    let detail: String?
    let value: Binding<Bool>

    init(_ title: String, _ detail: String?, _ value: Binding<Bool>) { (self.title, self.detail, self.value) = (title, detail, value) }

    var body: some View {
        Row(title, detail) { Toggle(title, isOn: value).toggleStyle(GlassSwitch()) }
    }
}

/// One of a few, side by side.
private struct Choice<Value: Hashable>: View {
    let title: String
    let options: [(name: String, value: Value)]
    @Binding var value: Value

    init(_ title: String, _ options: [(String, Value)], _ value: Binding<Value>) {
        (self.title, self.options, _value) = (title, options.map { (name: $0.0, value: $0.1) }, value)
    }

    var body: some View {
        HStack(spacing: 1) {
            ForEach(options, id: \.value) { option in Chip(option.name, on: option.value == value) { value = option.value } }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

private struct Chip: View {
    let name: String
    let on: Bool
    let action: () -> Void
    @State private var hovering = false

    init(_ name: String, on: Bool, action: @escaping () -> Void) { (self.name, self.on, self.action) = (name, on, action) }

    var body: some View {
        Button(action: action) {
            Text(name).font(Theme.mono(11, .medium))
                .foregroundStyle(on ? Theme.accent : hovering ? Theme.ink : Theme.dim)
                .padding(.horizontal, 9).frame(height: 24)
                .background { if on { Capsule().fill(.clear).inset(Capsule(), lit: true, deep: true) } }
                .contentShape(Capsule())
        }
        .buttonStyle(Press())
        .onHover { hovering = $0 }
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A choice that can throw things away. It says what would go, and waits for a second click.
private struct LimitRow: View {
    let title: String
    let detail: String?
    let options: [(String, Int)]
    @Binding var value: Int
    let loss: (Int) -> String?
    @State private var asking: Int?

    init(_ title: String, _ detail: String?, _ options: [(String, Int)], _ value: Binding<Int>, loss: @escaping (Int) -> String?) {
        (self.title, self.detail, self.options, _value, self.loss) = (title, detail, options, value, loss)
    }

    var body: some View {
        let warning = asking.flatMap(loss)
        Row(title, warning ?? detail, warns: warning != nil) {
            Choice(title, options, Binding(get: { value }, set: { new in
                if new != value, asking != new, loss(new) != nil { asking = new } else { asking = nil; value = new }
            }))
        }
        .task(id: asking) {
            guard asking != nil, (try? await Task.sleep(for: .seconds(6))) != nil else { return }
            asking = nil
        }
    }
}

/// Asks once more before it does anything, and gives up asking after a while.
private struct ConfirmButton: View {
    let title: String
    let sure: String
    let action: () -> Void
    @State private var asking = false

    init(_ title: String, sure: String, action: @escaping () -> Void) { (self.title, self.sure, self.action) = (title, sure, action) }

    var body: some View {
        TextButton(asking ? sure : title, danger: true) {
            if asking { action() }
            asking.toggle()
        }
        .task(id: asking) {
            guard asking, (try? await Task.sleep(for: .seconds(6))) != nil else { return }
            asking = false
        }
    }
}

/// From 0 to 1, over the colors it goes through.
private struct Slider: View {
    let title: String
    @Binding var value: Double
    let colors: [Color]
    let changed: () -> Void

    init(_ title: String, _ value: Binding<Double>, _ colors: [Color], _ changed: @escaping () -> Void) {
        (self.title, _value, self.colors, self.changed) = (title, value, colors, changed)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 11)).foregroundStyle(Theme.dim)
            GeometryReader { geo in
                let knob = geo.size.height, travel = max(geo.size.width - knob, 1), at = min(max(value, 0), 1)
                Capsule().fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 0.75))
                    .overlay(alignment: .leading) {
                        Circle().strokeBorder(.white, lineWidth: 2.5).shadow(color: .black.opacity(0.5), radius: 1.5).frame(width: knob, height: knob).offset(x: at * travel)
                    }
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { value = min(max(($0.location.x - knob / 2) / travel, 0), 1); changed() })
            }
            .frame(height: 16)
        }
        .accessibilityRepresentation { SwiftUI.Slider(value: Binding(get: { value }, set: { value = $0; changed() })) { Text(title) } }
    }
}
