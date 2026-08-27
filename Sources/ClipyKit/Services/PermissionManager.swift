import AppKit

/// Tracks accessibility (AX) permission status, which is required to send
/// synthetic ⌘V keystrokes to other applications.
enum PermissionManager {

    static var isAccessibilityGranted: Bool {
        AXIsProcessTrusted()
    }

    /// Returns current status without prompting.
    static func status() -> Bool {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): false] as CFDictionary)
    }

    /// Prompts the user (shows the macOS system dialog once) and returns the result.
    static func promptForAccessibility() -> Bool {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
    }

    /// Opens the Accessibility pane of System Settings.
    static func openAccessibilitySettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(url)
    }

    /// Polls until permission is granted (used after the user clicks "Open System Settings").
    static func observeUntilGranted(timeout: TimeInterval = 60, handler: @escaping (Bool) -> Void) {
        let start = Date()
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { timer in
            if status() {
                timer.invalidate()
                handler(true)
            } else if Date().timeIntervalSince(start) > timeout {
                timer.invalidate()
                handler(false)
            }
        }
    }
}
