import AppKit
import Carbon.HIToolbox

/// The search shortcut. Command-Space, unless Raycast is running and already has it: then Option-Space
/// until Raycast quits, so one key press never opens both.
@MainActor
final class HotKey {
    static let shared = HotKey()
    var onPress: () -> Void = {}
    private(set) var usesCommand = true
    private(set) var registered = false
    var label: String { usesCommand ? "⌘space" : "⌥space" }

    private var ref: EventHotKeyRef?
    private var observers: [NSObjectProtocol] = []
    private static let rivals: Set<String> = ["com.raycast.macos", "com.runningwithcrayons.Alfred"]

    func start() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            MainActor.assumeIsolated { HotKey.shared.onPress() }
            return noErr
        }, 1, &spec, nil, nil)

        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { note in
                let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
                MainActor.assumeIsolated {
                    guard let id, HotKey.rivals.contains(id) else { return }
                    HotKey.shared.register()
                }
            })
        }
        register()
    }

    private func register() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
        usesCommand = !NSWorkspace.shared.runningApplications.contains {
            !$0.isTerminated && HotKey.rivals.contains($0.bundleIdentifier ?? "")
        }
        let status = RegisterEventHotKey(UInt32(kVK_Space), UInt32(usesCommand ? cmdKey : optionKey),
                                         EventHotKeyID(signature: 0x4C444745, id: 1), GetApplicationEventTarget(), 0, &ref)
        registered = status == noErr
        if !registered { NSLog("Ledge: could not register \(label) (\(status))") }
        NotchModel.shared.shortcut = label
    }
}
