import AppKit

#if !APPSTORE

/// Tracks accessibility (AX) permission status, which is required to send
/// synthetic ⌘V keystrokes to other applications.
public enum PermissionManager {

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

    // MARK: Screen Recording (⌘⇧3 with several displays)

    /// macOS answers this once per process, so a "no" from launch would stick
    /// until Clipy restarts. `refreshScreenRecording` asks afresh.
    static var canRecordScreen: Bool { CGPreflightScreenCaptureAccess() || grantedSinceLaunch }
    private static var grantedSinceLaunch = false
    private static let statusArgument = "--screen-recording-status"

    /// For `main`: answers a status question from a running Clipy, then exits.
    public static func answerStatusQuestion() {
        guard CommandLine.arguments.contains(statusArgument) else { return }
        exit(CGPreflightScreenCaptureAccess() ? 0 : 1)
    }

    /// Looks up the current permission through a fresh copy of Clipy. macOS
    /// attributes it, like the capture itself, to this app.
    @MainActor
    static func refreshScreenRecording() async -> Bool {
        if canRecordScreen { return true }
        guard let executable = Bundle.main.executableURL else { return false }
        let granted = await Task.detached { () -> Bool in
            let process = Process()
            process.executableURL = executable
            process.arguments = [statusArgument]
            guard (try? process.run()) != nil else { return false }
            process.waitUntilExit()
            return process.terminationStatus == 0
        }.value
        if granted { grantedSinceLaunch = true }
        return granted
    }

    /// Shows the system prompt, if macOS still has one to show.
    static func promptForScreenRecording() { _ = CGRequestScreenCaptureAccess() }

    /// Shows the system prompt once, and registers Clipy in the settings list.
    static func requestScreenRecording() {
        guard !CGRequestScreenCaptureAccess() else { return }
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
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
#elseif PASTE_FOR_YOU
/// The App Store version may only ask to send ⌘V ("post events"). Unlike full
/// Accessibility access, macOS allows that in the sandbox, and it lets the app
/// read nothing. It's listed under Accessibility in System Settings too.
enum PermissionManager {
    static func status() -> Bool {
#if DEBUG
        if ProcessInfo.processInfo.environment["CLIPS_CANPASTE"] != nil { return true }
#endif
        return CGPreflightPostEventAccess()
    }

    @discardableResult
    static func promptForAccessibility() -> Bool { CGRequestPostEventAccess() }

    static func openAccessibilitySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
}
#endif
