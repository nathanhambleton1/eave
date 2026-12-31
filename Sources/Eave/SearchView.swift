import SwiftUI

struct SearchView: View {
    @Environment(NotchModel.self) private var model
    @State private var search = SearchModel.shared
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(">").font(Theme.mono(20, .bold)).foregroundStyle(Theme.accent)
                TextField("", text: $search.query, prompt: Text("Search apps, files and commands").foregroundStyle(Theme.faint))
                    .textFieldStyle(.plain).font(Theme.mono(18, .medium)).focused($typing)
            }
            .padding(.horizontal, 6)
            .frame(height: 58)

            if !search.results.isEmpty {
                ScrollViewReader { scroll in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(search.results.enumerated()), id: \.element.id) { i, result in
                                ResultRow(result: result, selected: i == search.selection, confirming: search.confirming == result.id)
                                    .onContinuousHover { phase in if case .active = phase, MouseMoved.really { search.selection = i } }
                                    .onTapGesture { search.selection = i; search.run(result) }
                            }
                        }
                    }
                    .scrollIndicators(.never)
                    .onChange(of: search.selection) { _, i in
                        if search.results.indices.contains(i) { scroll.scrollTo(search.results[i].id) }
                    }
                    .onChange(of: search.query) { if let first = search.results.first { scroll.scrollTo(first.id, anchor: .top) } }
                }
                HStack(spacing: 18) {
                    Spacer()
                    hint("return", "open")
                    if search.results.indices.contains(search.selection), search.results[search.selection].path != nil { hint("⌘return", "show in Finder") }
                    hint("esc", "close")
                }
                .frame(height: 34)
            }
        }
        .onChange(of: height, initial: true) { _, height in NotchController.shared.searchHeightChanged(height) }
        .onAppear {
            search.reset()
            DispatchQueue.main.async { typing = true }
        }
    }

    private var height: CGFloat {
        let rows = min(search.results.count, SearchModel.visibleRows)
        return rows == 0 ? 64 : 58 + CGFloat(rows) * SearchModel.rowHeight + 34
    }

    private func hint(_ key: String, _ what: String) -> some View {
        HStack(spacing: 6) {
            Text(key).font(Theme.mono(11, .medium)).foregroundStyle(Theme.dim)
            Text(what).font(.system(size: 11)).foregroundStyle(Theme.dim)
        }
    }
}

/// Rows sliding under a still mouse shouldn't take the selection from the keyboard.
@MainActor
enum MouseMoved {
    private static var last = NSPoint.zero
    static var really: Bool {
        let now = NSEvent.mouseLocation
        defer { last = now }
        return hypot(now.x - last.x, now.y - last.y) > 0.5
    }
}

private struct ResultRow: View {
    let result: SearchResult
    let selected: Bool
    let confirming: Bool

    var body: some View {
        HStack(spacing: 12) {
            switch result.icon {
            case .file(let path): Image(nsImage: Icons.icon(path)).resizable().frame(width: 26, height: 26)
            case .symbol(let name): Image(systemName: name).font(.system(size: 15, weight: .medium)).foregroundStyle(selected ? Theme.accent : Theme.dim).frame(width: 26, height: 26)
            }
            Text(result.title)
                .font(result.kind == "answer" ? Theme.mono(17, .semibold) : .system(size: 14, weight: .medium))
                .lineLimit(1).truncationMode(.middle).layoutPriority(1)
            Text(confirming ? result.confirm ?? "" : result.detail)
                .font(.system(size: 12)).foregroundStyle(confirming ? Color(hex: 0xFFD60A) : Theme.dim)
                .lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            Text(result.kind).font(Theme.mono(11)).foregroundStyle(selected ? Theme.dim : Theme.faint)
        }
        .padding(.horizontal, 10)
        .frame(height: SearchModel.rowHeight)
        .background {
            if selected {
                let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
                shape.fill(.clear).inset(shape, lit: true)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}
