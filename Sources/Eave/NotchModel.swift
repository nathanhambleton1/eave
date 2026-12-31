import SwiftUI
import Observation

enum Tab: String, CaseIterable {
    case home, clipboard, shelf, system, settings, search

    /// The ones listed beside the notch. Settings and search have their own buttons.
    static let main: [Tab] = [.home, .clipboard, .shelf, .system]

    /// Stays built while it isn't showing, because building it takes longer than a frame.
    var isKept: Bool { self == .home || self == .clipboard }

    var contentHeight: CGFloat {
        switch self {
        case .home: 152
        case .clipboard: 336
        case .shelf: 178
        case .system: 272
        case .settings: 336
        case .search: 64
        }
    }
}

@MainActor @Observable
final class NotchModel {
    static let shared = NotchModel()

    nonisolated static let openWidth: CGFloat = 750
    nonisolated static let openFlare: CGFloat = 14
    nonisolated static let closedFlare: CGFloat = 6
    nonisolated static let openCorner: CGFloat = 30
    nonisolated static let closedCorner: CGFloat = 11

    var isOpen = false
    /// The contents have come up into the glass. They stay up until the panel has closed over them.
    var surfaced = false
    var tab: Tab = .home
    /// Bumped each time the panel opens, so views can reset themselves.
    var session = 0
    /// Opened from the keyboard: stays until dismissed, whatever the mouse does.
    var byKeyboard = false
    var dropTargeted = false
    /// Where it was left, for those who want to come back to that.
    @ObservationIgnored var lastTab = Tab.home
    var settingsPage = SettingsPage.general
    var shortcut = "⌘space"
    var searchHeight: CGFloat = 64

    /// The shape on screen right now, set frame by frame by Motion. One value, so each frame is one change.
    struct Outline: Equatable {
        var width: CGFloat = 197
        var height: CGFloat = 33
        var flare = closedFlare
        var corner = closedCorner
        var bulge: CGFloat = 0
        var reach = NotchShape.Reach()
        /// 1 is the notch's solid black, 0 is clear glass.
        var ink: Double = 1
        /// Light running along the rim as the panel opens.
        var glint: Double = 0
    }

    var outline = Outline()
    /// The glass only exists while the panel is open or moving; closed, there is nothing to draw but black.
    var glassy = false

    /// The hardware notch on the panel's screen. Without one, this is a stand-in and nothing shows while closed.
    var notch = CGSize(width: 185, height: 33)
    var hasNotch = true

    var showsMusic: Bool { hasNotch && Prefs.shared.settings.showMusicBesideNotch && Music.shared.isPlaying }

    /// How far the music's cover and bars reach out on each side of the closed notch.
    var wing: CGFloat { notch.height + 4 }

    var closedSize: CGSize {
        CGSize(width: notch.width + (showsMusic ? wing * 2 : 0) + Self.closedFlare * 2, height: hasNotch ? notch.height : 3)
    }

    /// What opens when nothing in particular was asked for.
    var firstTab: Tab {
        let settings = Prefs.shared.settings
        let wanted = settings.opensTo == "last" ? lastTab : Tab(rawValue: settings.opensTo) ?? .home
        return settings.tabs.contains(wanted) ? wanted : .home
    }

    var openSize: CGSize { openSize(for: tab) }

    func openSize(for tab: Tab) -> CGSize {
        CGSize(width: Self.openWidth, height: notch.height + (tab == .search ? searchHeight : tab.contentHeight))
    }
}
