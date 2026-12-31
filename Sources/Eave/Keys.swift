import AppKit
import Carbon.HIToolbox

/// Keys while the panel has the keyboard. Returns whether the key was used.
@MainActor
enum Keys {
    static func handle(_ event: NSEvent) -> Bool {
        let model = NotchModel.shared
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        let code = Int(event.keyCode)

        // Mid-composition (accents, Japanese and so on) the keys belong to the input method.
        if (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() == true { return false }

        if flags == .command, let key = event.charactersIgnoringModifiers {
            // There's no menu bar to provide these.
            let edits: [String: Selector] = ["v": #selector(NSText.paste(_:)), "c": #selector(NSText.copy(_:)), "x": #selector(NSText.cut(_:)), "a": #selector(NSText.selectAll(_:)), "z": Selector(("undo:"))]
            if let edit = edits[key] { return NSApp.sendAction(edit, to: nil, from: nil) }
            let tabs = Prefs.shared.settings.tabs
            if let number = Int(key), tabs.indices.contains(number - 1) {
                NotchController.shared.open(tabs[number - 1], byKeyboard: true)
                return true
            }
            if key == "," { NotchController.shared.open(.settings, byKeyboard: true); return true }
        }

        var step: Int?
        if code == kVK_DownArrow || (flags == .control && code == kVK_ANSI_N) { step = 1 }
        if code == kVK_UpArrow || (flags == .control && code == kVK_ANSI_P) { step = -1 }
        let isReturn = code == kVK_Return || code == kVK_ANSI_KeypadEnter

        if code == kVK_Escape {
            if model.tab == .search, !SearchModel.shared.query.isEmpty { SearchModel.shared.query = ""; return true }
            if model.tab == .clipboard, !ClipboardList.shared.query.isEmpty { ClipboardList.shared.query = ""; return true }
            NotchController.shared.close()
            return true
        }
        switch model.tab {
        case .search:
            if let step { SearchModel.shared.move(step); return true }
            if isReturn { SearchModel.shared.runSelected(reveal: flags == .command); return true }
        case .clipboard:
            if let step { ClipboardList.shared.move(step); return true }
            if isReturn { ClipboardList.shared.copySelected(); return true }
        default: break
        }
        return false
    }
}
