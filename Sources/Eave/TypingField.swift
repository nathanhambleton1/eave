import AppKit
import Observation
import SwiftUI

/// A place to type inside the panel.
///
/// What's drawn here is only a likeness while the panel moves. A real text field anywhere inside it has to be drawn again,
/// and waited for, for every frame of an animation, and opening search missed about eight frames each time because of it.
/// So the real one sits still on top of everything (see `Typist`), out of sight until the panel has come to rest. It takes
/// the keyboard from the start, so nothing typed in the meantime is lost, and this shows it.
struct TypingField: View {
    @Binding var text: String
    let prompt: String
    let font: NSFont
    /// Whether the panel is open on the tab this is in.
    let shown: Bool
    /// Whether to start typing right away, instead of waiting for a click.
    let focus: Bool
    @State private var id = UUID()
    @State private var place = CGRect.zero

    /// Every tab's contents name themselves this, so places can be told without whatever the tab is doing as it comes and goes.
    static let space = "tab"

    var body: some View {
        let typist = Typist.shared, mine = typist.owner == id
        Text(text.isEmpty ? prompt : text)
            .font(Font(font))
            .foregroundStyle(text.isEmpty ? Theme.faint : Theme.ink)
            .lineLimit(1)
            .truncationMode(.head)
            .overlay(alignment: text.isEmpty ? .leading : .trailing) {
                if mine, typist.typing, NotchController.shared.panel.isKeyWindow { Theme.accent.frame(width: 2) }
            }
            .opacity(mine && typist.settled ? 0 : 1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHidden(true)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: {
                place = $0
                typist.move(to: $0, for: id)
            }
            .onChange(of: text) { typist.show(text, for: id) }
            .onChange(of: shown, initial: true) {
                if shown {
                    typist.begin(for: id, text: text, prompt: prompt, font: font, at: place, focus: focus) { text = $0 }
                } else {
                    typist.end(for: id)
                }
            }
            .onDisappear { typist.end(for: id) }
    }
}

/// The one real text field, lent to whichever tab is showing. It's only in the window while one is, so it can't catch
/// what's typed anywhere else.
@MainActor @Observable
final class Typist: NSObject, NSTextFieldDelegate {
    static let shared = Typist()

    private(set) var owner: UUID?
    /// The panel has come to rest and the real field can be seen.
    private(set) var settled = false
    /// The field has the keyboard.
    private(set) var typing = false

    @ObservationIgnored private let field = Field()
    @ObservationIgnored private var changed: (String) -> Void = { _ in }
    @ObservationIgnored private var turn = 0

    private override init() {
        super.init()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.textColor = NSColor(Theme.ink)
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.isAutomaticTextCompletionEnabled = false
        field.appearance = NSAppearance(named: .darkAqua)
        field.delegate = self
        field.onFocus = { [weak self] in self?.typing = true }
    }

    func begin(for id: UUID, text: String, prompt: String, font: NSFont, at place: CGRect, focus: Bool, changed: @escaping (String) -> Void) {
        owner = id
        settled = false
        self.changed = changed
        field.font = font
        field.placeholderAttributedString = NSAttributedString(string: prompt, attributes: [.font: font, .foregroundColor: NSColor(Theme.faint)])
        field.setAccessibilityLabel(prompt)
        field.stringValue = text
        field.alphaValue = 0
        move(to: place, for: id)
        if focus { NotchController.shared.panel.makeFirstResponder(field) }
        turn += 1
        let turn = turn
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5 * NotchController.shared.motion.slowness) {
            MainActor.assumeIsolated {
                guard self.owner == id, self.turn == turn else { return }
                self.settled = true
                self.field.alphaValue = 1
            }
        }
    }

    func end(for id: UUID) {
        guard owner == id else { return }
        owner = nil
        settled = false
        typing = false
        changed = { _ in }
        if field.currentEditor() != nil { field.window?.makeFirstResponder(nil) }
        field.removeFromSuperview()
    }

    /// `place` is within the tab's contents, which start under the notch.
    func move(to place: CGRect, for id: UUID) {
        guard owner == id, place.width > 0, let container = NotchController.shared.panel.contentView as? NotchContainer else { return }
        let height = field.intrinsicContentSize.height
        // AppKit leaves two points on either side of the text.
        container.pin(field, at: CGRect(x: place.minX - NotchModel.openWidth / 2 + NotchModel.openFlare + 20 - 2, y: NotchModel.shared.notch.height + place.midY - height / 2,
                                        width: place.width + 4, height: height))
    }

    /// Changed by something other than typing.
    func show(_ text: String, for id: UUID) {
        guard owner == id, field.stringValue != text else { return }
        field.stringValue = text
        continueAtEnd()
    }

    func controlTextDidChange(_ notification: Notification) { changed(field.stringValue) }

    /// A click on something else in the panel shouldn't stop the typing.
    func controlTextDidEndEditing(_ notification: Notification) {
        typing = false
        guard let owner else { return }
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                guard self.owner == owner, let window = self.field.window, window.isKeyWindow, self.field.currentEditor() == nil else { return }
                window.makeFirstResponder(self.field)
                self.continueAtEnd()
            }
        }
    }

    /// Otherwise everything is selected, and the next letter would replace it.
    private func continueAtEnd() {
        field.currentEditor()?.selectedRange = NSRange(location: (field.stringValue as NSString).length, length: 0)
    }

    private final class Field: NSTextField {
        var onFocus: () -> Void = {}

        override func becomeFirstResponder() -> Bool {
            guard super.becomeFirstResponder() else { return false }
            (currentEditor() as? NSTextView)?.insertionPointColor = NSColor(Theme.accent)
            onFocus()
            return true
        }
    }
}
