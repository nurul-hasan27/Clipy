#if APPSTORE
import AppKit

/// Starts the app again, because macOS sometimes tells only a new launch that
/// a permission was given.
@MainActor
enum Relaunch {
    private static let key = "returnPage"
    /// Saves everything that isn't on disk yet. Set at launch.
    static var flush: () -> Void = {}

    static func now(backTo page: String) {
        UserDefaults.standard.set(page, forKey: key)
        flush()
        let options = NSWorkspace.OpenConfiguration()
        options.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: options) { _, error in
            let problem = error?.localizedDescription
            Task { @MainActor in
                if let problem {
                    UserDefaults.standard.removeObject(forKey: key)
                    AppLogger.ui.error("Restart failed: \(problem, privacy: .public)")
                } else {
                    NSApp.terminate(nil)
                }
            }
        }
    }

    /// The page to go back to, once.
    static func takeReturnPage() -> String? {
        let page = UserDefaults.standard.string(forKey: key)
        UserDefaults.standard.removeObject(forKey: key)
        return page
    }
}
#endif
