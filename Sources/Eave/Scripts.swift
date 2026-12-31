import AppKit

/// Runs AppleScript off the main thread, one at a time, and keeps compiled scripts for next time.
final class Scripts: @unchecked Sendable {
    static let shared = Scripts()
    private let queue = DispatchQueue(label: "eave.scripts", qos: .userInitiated)
    private var compiled: [String: NSAppleScript] = [:]

    enum Failure: Error { case notAllowed, failed(String) }

    func run(_ source: String, keep: Bool = true, _ done: (@MainActor (Result<NSAppleEventDescriptor, Failure>) -> Void)? = nil) {
        queue.async {
            let script = self.compiled[source] ?? NSAppleScript(source: source)
            if keep { self.compiled[source] = script }
            var error: NSDictionary?
            let value = script?.executeAndReturnError(&error)
            let result: Result<NSAppleEventDescriptor, Failure>
            if let value, error == nil {
                result = .success(value)
            } else {
                let code = error?[NSAppleScript.errorNumber] as? Int
                let message = error?[NSAppleScript.errorMessage] as? String ?? "The script did not run"
                NSLog("Eave: script failed (\(code ?? 0)): \(message)")
                result = .failure(code == -1743 ? .notAllowed : .failed(message))
            }
            if let done { DispatchQueue.main.async { MainActor.assumeIsolated { done(result) } } }
        }
    }

    /// Finds out off the main thread, because asking means waiting for another process.
    func permission(for bundleID: String, _ done: @escaping @MainActor (Permission) -> Void) {
        queue.async {
            let permission = Self.permission(for: bundleID)
            DispatchQueue.main.async { MainActor.assumeIsolated { done(permission) } }
        }
    }

    enum Permission { case allowed, denied, notAsked, unknown }

    /// Whether Eave may control an app, without making macOS ask.
    static func permission(for bundleID: String) -> Permission {
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        guard let desc = target.aeDesc else { return .unknown }
        switch AEDeterminePermissionToAutomateTarget(desc, typeWildCard, typeWildCard, false) {
        case noErr: return .allowed
        case OSStatus(errAEEventNotPermitted): return .denied
        case OSStatus(errAEEventWouldRequireUserConsent): return .notAsked
        default: return .unknown
        }
    }
}
