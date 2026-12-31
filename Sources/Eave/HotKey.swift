import AppKit
import Carbon.HIToolbox
import os

/// The search shortcut. Command-Space, unless Spotlight, Raycast or Alfred already has it: then Option-Space
/// until it's free, so one key press never opens both. The settings can keep it on Option-Space.
@MainActor
final class HotKey {
    static let shared = HotKey()
    var onPress: () -> Void = {}
    private(set) var usesCommand = true
    private(set) var registered = false
    var label: String { usesCommand ? "⌘space" : "⌥space" }

    private static let log = Logger(subsystem: "com.hambleton.eave", category: "shortcut")
    private var ref: EventHotKeyRef?
    private var started = false
    private var watch: NSKeyValueObservation?
    private static let rivals = ["com.raycast.macos": "Raycast", "com.runningwithcrayons.Alfred": "Alfred"]
    /// What has Command-Space instead, if anything.
    private(set) var rival: String?

    func start() {
        started = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            MainActor.assumeIsolated { HotKey.shared.onPress() }
            return noErr
        }, 1, &spec, nil, nil)

        // The launch and quit notices leave out apps without a Dock icon, which is what Raycast is. This list has them all.
        watch = NSWorkspace.shared.observe(\.runningApplications) { _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { HotKey.shared.choose() } }
        }
        choose()
    }

    /// Picks the shortcut for whatever is running now, and only registers it again if that changed.
    func choose() {
        guard started else { return }  // tests and snapshots leave the keyboard alone
        CFPreferencesAppSynchronize("com.apple.symbolichotkeys" as CFString)
        let shortcuts = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, "com.apple.symbolichotkeys" as CFString) as? [String: Any]
        let running = Self.rivals.first { id, _ in NSRunningApplication.runningApplications(withBundleIdentifier: id).contains { !$0.isTerminated } }
        rival = running?.value ?? (Self.spotlightHasCommandSpace(shortcuts) ? "Spotlight" : nil)
        let command = rival == nil && Prefs.shared.settings.shortcut == .automatic
        guard ref == nil || usesCommand != command else { return }
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
        usesCommand = command
        let status = RegisterEventHotKey(UInt32(kVK_Space), UInt32(usesCommand ? cmdKey : optionKey),
                                         EventHotKeyID(signature: 0x45415645, id: 1), GetApplicationEventTarget(), 0, &ref)
        registered = status == noErr
        Self.log.notice("search shortcut is \(self.label, privacy: .public), status \(status)")
        NotchModel.shared.shortcut = label
    }

    /// From the system's own list of shortcuts, where 64 is "Show Spotlight search". It's only listed once it has been changed.
    static func spotlightHasCommandSpace(_ shortcuts: [String: Any]?) -> Bool {
        guard let entry = shortcuts?["64"] as? [String: Any] else { return true }
        guard (entry["enabled"] as? NSNumber)?.boolValue ?? true else { return false }
        guard let keys = (entry["value"] as? [String: Any])?["parameters"] as? [NSNumber], keys.count == 3 else { return true }
        return keys[1].intValue == kVK_Space && keys[2].intValue == Int(NSEvent.ModifierFlags.command.rawValue)
    }
}
