import SwiftUI
import Observation

/// What's typed and chosen in the clipboard list, shared with the keyboard handling.
@MainActor @Observable
final class ClipboardList {
    static let shared = ClipboardList()
    var query = "" { didSet { selection = 0 } }
    var selection = 0
    var copied: UUID?
    /// When the list was last brought up, which is what "2 minutes ago" is measured from.
    private(set) var asOf = Date()

    var items: [ClipItem] { ClipboardStore.shared.matching(query) }

    func move(_ step: Int) {
        let count = items.count
        if count > 0 { selection = min(max(selection + step, 0), count - 1) }
    }

    func copySelected() {
        let items = items
        guard items.indices.contains(selection) else { return }
        copy(items[selection])
        if NotchModel.shared.byKeyboard { NotchController.shared.close() }
    }

    func copy(_ item: ClipItem) {
        ClipboardStore.shared.copy(item)
        copied = item.id
        selection = items.firstIndex { $0.id == item.id } ?? 0
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { if self.copied == item.id { self.copied = nil } }
    }

    func reset() { query = ""; selection = 0; copied = nil; asOf = .now }
}

struct ClipboardView: View {
    @Environment(NotchModel.self) private var model
    @State private var list = ClipboardList.shared
    @FocusState private var typing: Bool
    /// Whether the search field is a real one yet.
    @State private var canType = false

    /// The view stays when the panel closes or changes tabs, so it has to be told.
    private var shown: Bool { model.isOpen && model.tab == .clipboard }

    var body: some View {
        let items = list.items
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Text(">").font(Theme.mono(13, .bold)).foregroundStyle(Theme.accent)
                ZStack(alignment: .leading) {
                    // A real field is slow to start, and draws itself again and again while the panel moves, so words that look
                    // the same stand in for it until then. Hidden, it's gone, or it could catch what's typed somewhere else.
                    if canType {
                        TextField("", text: $list.query, prompt: Text("Search what you copied").foregroundStyle(Theme.faint))
                            .textFieldStyle(.plain).font(.system(size: 13)).focused($typing)
                    } else {
                        Text("Search what you copied").font(.system(size: 13)).foregroundStyle(Theme.faint)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .onTapGesture { startTyping() }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text("\(items.count)").font(Theme.mono(11)).foregroundStyle(Theme.faint)
            }
            .padding(.horizontal, 14)
            .frame(height: 34)
            .inset(Capsule(), lit: typing)

            if items.isEmpty {
                if ClipboardStore.shared.denied {
                    EmptyNote(title: "Eave can't read the clipboard", detail: "Allow it in System Settings, Privacy & Security, Paste from Other Apps.")
                } else if list.query.isEmpty {
                    EmptyNote(title: "Nothing copied yet", detail: "Copy something and it's kept here. Passwords are skipped.")
                } else {
                    EmptyNote(title: "No matches", detail: "Nothing you copied contains “\(list.query)”.")
                }
            } else {
                ScrollViewReader { scroll in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                                ClipRow(item: item, selected: i == list.selection, copied: list.copied == item.id, asOf: list.asOf)
                                    .onHover { if $0 { list.selection = i } }
                            }
                        }
                        .padding(.bottom, 16)
                    }
                    .scrollIndicators(.never)
                    .fadedEdge()
                    .onChange(of: list.asOf) { if let first = items.first { scroll.scrollTo(first.id, anchor: .top) } }
                    .onChange(of: list.selection) { _, i in
                        if model.byKeyboard, items.indices.contains(i) { scroll.scrollTo(items[i].id) }
                    }
                }
            }
        }
        .padding(.top, 12)
        .task(id: shown) {
            guard shown else { (typing, canType) = (false, false); return }
            list.reset()
            // From the keyboard, typing may follow at once.
            if model.byKeyboard { return startTyping() }
            try? await Task.sleep(for: .seconds(0.5))
            if !Task.isCancelled { canType = true }
        }
    }

    private func startTyping() {
        canType = true
        DispatchQueue.main.async { typing = true }
    }
}

private struct ClipRow: View {
    let item: ClipItem
    let selected: Bool
    let copied: Bool
    /// Changes when the list is brought up, so that the times are worked out again.
    let asOf: Date

    var body: some View {
        HStack(spacing: 12) {
            icon.frame(width: 38, height: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.preview).font(.system(size: 13)).lineLimit(1).truncationMode(.tail)
                HStack(spacing: 6) {
                    if !item.app.isEmpty { Text(item.app) }
                    Text(item.date.formatted(.relative(presentation: .named)))
                }
                .font(.system(size: 11)).foregroundStyle(Theme.dim)
            }
            Spacer(minLength: 8)
            if copied {
                Label("copied", systemImage: "checkmark").font(Theme.mono(11, .semibold)).foregroundStyle(Theme.accent)
                    .transition(.scale(scale: 0.7).combined(with: .opacity))
            } else if selected {
                HStack(spacing: 2) {
                    IconButton(symbol: item.pinned ? "pin.slash.fill" : "pin", label: item.pinned ? "Unpin" : "Keep at the top", size: 12) { ClipboardStore.shared.togglePin(item) }
                    IconButton(symbol: "xmark", label: "Forget this", size: 11) { ClipboardStore.shared.remove(item) }
                }
            } else if item.pinned {
                Image(systemName: "pin.fill").font(.system(size: 11)).foregroundStyle(Theme.accent).frame(width: 28)
            }
        }
        .padding(.leading, 8).padding(.trailing, 6)
        .frame(height: 46)
        .background { if selected { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.clear).inset(RoundedRectangle(cornerRadius: 12, style: .continuous)) } }
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { ClipboardList.shared.copy(item) } }
        .onDrag { provider }
        .help(item.kind == .text ? String(item.text.prefix(600)) : "")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Copies it again")
    }

    @ViewBuilder private var icon: some View {
        switch item.kind {
        case .image:
            if let image = ClipboardStore.shared.thumbnail(item) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill).frame(width: 38, height: 32)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else { symbol("photo") }
        case .files:
            if let path = item.files.first, item.files.count == 1 { Image(nsImage: Icons.icon(path)).resizable().frame(width: 28, height: 28) } else { symbol("doc.on.doc") }
        case .link: symbol("link")
        case .text: symbol("text.alignleft")
        }
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.dim)
    }

    private var provider: NSItemProvider {
        switch item.kind {
        case .files: item.files.first.map { NSItemProvider(object: URL(fileURLWithPath: $0) as NSURL) } ?? NSItemProvider()
        case .image: ClipboardStore.shared.imageURL(item).flatMap { NSItemProvider(contentsOf: $0) } ?? NSItemProvider()
        case .link: URL(string: item.text.trimmingCharacters(in: .whitespacesAndNewlines)).map { NSItemProvider(object: $0 as NSURL) } ?? NSItemProvider(object: item.text as NSString)
        case .text: NSItemProvider(object: item.text as NSString)
        }
    }
}

extension View {
    /// Lets a list run out under the panel's rounded bottom instead of being cut off by it.
    func fadedEdge() -> some View {
        mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.86), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
    }
}
