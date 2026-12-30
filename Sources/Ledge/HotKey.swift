import AppKit
import Carbon.HIToolbox
import os

/// The search shortcut. Command-Space, unless Raycast is running and already has it: then Option-Space
/// until Raycast quits, so one key press never opens both.
@MainActor
final class HotKey {
    static let shared = HotKey()
    var onPress: () -> Void = {}
    private(set) var usesCommand = true
    private(set) var registered = false
    var label: String { usesCommand ? "⌘space" : "⌥space" }

    private static let log = Logger(subsystem: "com.hambleton.ledge", category: "shortcut")
    private var ref: EventHotKeyRef?
    private var started = false
    private var watch: NSKeyValueObservation?
    private static let rivals: Set<String> = ["com.raycast.macos", "com.runningwithcrayons.Alfred"]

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
        let rival = Self.rivals.contains { id in
            NSRunningApplication.runningApplications(withBundleIdentifier: id).contains { !$0.isTerminated }
        }
        guard ref == nil || usesCommand == rival else { return }
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
        usesCommand = !rival
        let status = RegisterEventHotKey(UInt32(kVK_Space), UInt32(usesCommand ? cmdKey : optionKey),
                                         EventHotKeyID(signature: 0x4C444745, id: 1), GetApplicationEventTarget(), 0, &ref)
        registered = status == noErr
        Self.log.notice("search shortcut is \(self.label, privacy: .public), status \(status)")
        NotchModel.shared.shortcut = label
    }
}
