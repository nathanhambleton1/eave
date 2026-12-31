import SwiftUI

struct ShelfView: View {
    @Environment(NotchModel.self) private var model

    var body: some View {
        let shelf = ShelfStore.shared
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        VStack(spacing: 8) {
            Group {
                if shelf.items.isEmpty {
                    EmptyNote(title: shelf.refusal ?? (model.dropTargeted ? "Let go to keep it here" : "The shelf is empty"),
                              detail: "Drag files, pictures, links or text onto the notch, then drag them out wherever you need them.")
                        .padding(.horizontal, 40)
                } else {
                    ScrollView(.horizontal) {
                        HStack(spacing: 4) { ForEach(shelf.items) { ShelfTile(item: $0) } }.padding(.horizontal, 8)
                    }
                    .scrollIndicators(.never)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 112)
            .inset(shape, lit: model.dropTargeted)
            .overlay { if model.dropTargeted { shape.strokeBorder(Theme.accent, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])) } }
            .clipShape(shape)

            if !shelf.items.isEmpty {
                HStack(spacing: 6) {
                    Text(shelf.refusal ?? count(shelf.items.count)).font(Theme.mono(11)).foregroundStyle(shelf.refusal == nil ? Theme.dim : Theme.warning)
                    Spacer()
                    TextButton("copy all") { shelf.copy(shelf.items) }
                    TextButton("airdrop") { shelf.airDrop() }
                    TextButton("clear", danger: true) { withAnimation(.smooth) { shelf.clear() } }
                }
            }
        }
        .padding(.top, 14)
    }

    private func count(_ count: Int) -> String {
        let limit = Prefs.shared.settings.shelfLimit
        return limit > 0 ? "\(count) of \(limit)" : count == 1 ? "1 item" : "\(count) items"
    }
}

private struct ShelfTile: View {
    let item: ShelfItem
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 6) {
            picture.frame(width: 60, height: 60)
            Text(item.name).font(.system(size: 11)).lineLimit(1).truncationMode(.middle).frame(width: 84)
        }
        .frame(width: 96, height: 98)
        .background { if hovering { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.fillSoft) } }
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button { withAnimation(.smooth(duration: 0.2)) { ShelfStore.shared.remove(item) } } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 16)).symbolRenderingMode(.palette).foregroundStyle(.black, Theme.ink)
                }
                .buttonStyle(Press()).padding(4).help("Take off the shelf").accessibilityLabel("Take \(item.name) off the shelf")
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { ShelfStore.shared.open(item) }
        .onDrag { ShelfStore.shared.provider(for: item) }
        .contextMenu {
            Button("Open") { ShelfStore.shared.open(item) }
            Button("Copy") { ShelfStore.shared.copy([item]) }
            if item.kind == .file { Button("Show in Finder") { ShelfStore.shared.reveal(item) } }
            Divider()
            Button("Take Off Shelf") { ShelfStore.shared.remove(item) }
        }
        .task(id: item.id) { await ShelfStore.shared.loadThumbnail(for: item) }
        .help(item.kind == .file ? item.path : item.text)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var picture: some View {
        switch item.kind {
        case .file:
            if let image = ShelfStore.shared.thumbnails[item.id] {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            }
        case .link: Image(systemName: "link").font(.system(size: 24, weight: .medium)).foregroundStyle(Theme.accent)
        case .text:
            Text(item.text.prefix(120)).font(.system(size: 7.5)).foregroundStyle(Theme.dim).padding(6)
                .frame(width: 52, height: 60, alignment: .topLeading)
                .inset(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }
}
