import AppKit

/// Clipy ships twice from this code: the full version from the website, and an
/// App Store version (built with APPSTORE) that lives in Apple's sandbox. The
/// App Store one pastes only if the user chose and allowed it, copies otherwise, leaves
/// ⌘⇧3 to macOS, and finds screenshots only in a folder the user picked.
///
/// Pasting in the App Store version is built in with PASTE_FOR_YOU (see
/// AppStore/Config.xcconfig), so it can be left out if App Review objects.
enum Edition {
#if APPSTORE
    static let isAppStore = true
#else
    static let isAppStore = false
#endif

    /// Whether the user has allowed pasting.
    /// macOS takes a few milliseconds to answer and every clip on the panel
    /// needs to know, so one answer serves for a second.
    static var canPaste: Bool {
#if !APPSTORE || PASTE_FOR_YOU
        let now = ProcessInfo.processInfo.systemUptime
        if let (answer, time) = lastAnswer, now - time < 1 { return answer }
        let answer = PermissionManager.status()
        lastAnswer = (answer, now)
        return answer
#else
        return false
#endif
    }

#if !APPSTORE || PASTE_FOR_YOU
    nonisolated(unsafe) private static var lastAnswer: (Bool, TimeInterval)?
#endif

    /// Whether picking a clip pastes it. The website version always tries.
    static var pastes: Bool { !isAppStore || (wantsPasting && canPaste) }

    /// App Store version: "Paste it for me" (true) or "I'll press ⌘V".
    /// Off until the user picks it.
    static var wantsPasting: Bool {
        get {
#if PASTE_FOR_YOU
            return UserDefaults.standard.bool(forKey: "pasteForMe")
#else
            return false
#endif
        }
        set { UserDefaults.standard.set(newValue, forKey: "pasteForMe") }
    }

    /// The app's name as people see it; comes from Info.plist.
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Clipy"

    static let privacyPolicy = (Bundle.main.object(forInfoDictionaryKey: "PrivacyPolicyURL") as? String).flatMap(URL.init(string:))
}

extension NSPasteboard {
    /// The clipboard the app watches and writes to. Debug builds of the App
    /// Store version can be pointed at a private one, for testing.
    static let clips: NSPasteboard = {
#if APPSTORE && DEBUG
        if let name = ProcessInfo.processInfo.environment["CLIPS_BOARD"] { return NSPasteboard(name: .init(name)) }
#endif
        return .general
    }()

    /// Passwords and other content an app marked as not to be kept (nspasteboard.org).
    static let privateTypes: Set<PasteboardType> = [.init("org.nspasteboard.ConcealedType"), .init("org.nspasteboard.TransientType")]
}
