#if APPSTORE
import AppKit

/// Whether the Mac lets the app read what is copied. macOS 15.4 added a list
/// under Privacy & Security for it; some versions ask, some allow everyone.
@MainActor
enum ClipboardAccess {
    enum State { case allowed, unasked, blocked }

    private static var tried = false

    static var state: State {
#if DEBUG
        if let wanted = ProcessInfo.processInfo.environment["CLIPS_ACCESS"] { return wanted == "ask" ? .unasked : .blocked }
#endif
        guard #available(macOS 15.4, *) else { return .allowed }
        switch NSPasteboard.general.accessBehavior {
        case .alwaysAllow: return .allowed
        // Still "default" after reading: this Mac doesn't ask.
        case .default: return tried ? .allowed : .unasked
        default: return .blocked
        }
    }

    /// Reads once, so macOS asks if it wants to and puts the app in its list.
    static func ask() {
        guard state == .unasked else { return }
        _ = NSPasteboard.general.string(forType: .string)
        tried = true
    }

    static func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard")!)
    }
}
#endif
