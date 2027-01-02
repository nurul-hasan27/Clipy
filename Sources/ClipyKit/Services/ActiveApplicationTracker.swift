import AppKit

/// Remembers the most recent *external* (non-Clipy) frontmost application so we
/// know where to paste, even while our own panel or settings window is focused.
final class ActiveApplicationTracker {

    private(set) var lastExternalApp: (pid: pid_t, bundleID: String?, name: String?)?
    private var observer: NSObjectProtocol?
    /// Exclusion must work even when the bundle identifier is unavailable
    /// (bare-executable launches), so the own process ID is checked too.
    private let ownPID = ProcessInfo.processInfo.processIdentifier

    init() {
        observe()
        sampleCurrent()
    }

    deinit {
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    private func isOwnApp(_ app: NSRunningApplication) -> Bool {
        if app.processIdentifier == ownPID { return true }
        if let own = Bundle.main.bundleIdentifier, app.bundleIdentifier == own { return true }
        return false
    }

    private func observe() {
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self,
                  let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  !isOwnApp(app) else { return }
            lastExternalApp = (app.processIdentifier, app.bundleIdentifier, app.localizedName)
            AppLogger.paste.debug("Target tracked: pid=\(app.processIdentifier, privacy: .public) bundle=\(app.bundleIdentifier ?? "nil", privacy: .public)")
        }
    }

    private func sampleCurrent() {
        if let app = NSWorkspace.shared.frontmostApplication, !isOwnApp(app) {
            lastExternalApp = (app.processIdentifier, app.bundleIdentifier, app.localizedName)
        }
    }

    /// The app to paste into: current frontmost if external, else last remembered.
    func pasteTarget() -> (pid: pid_t, bundleID: String?, name: String?)? {
#if DEBUG && APPSTORE
        // Testing: pastes into this app, whatever is in front.
        if let pid = ProcessInfo.processInfo.environment["CLIPS_TARGET"].flatMap(pid_t.init) { return (pid, nil, nil) }
#endif
        let frontmost = NSWorkspace.shared.frontmostApplication
        if let current = frontmost, !isOwnApp(current), !current.isTerminated {
            return (current.processIdentifier, current.bundleIdentifier, current.localizedName)
        }
        if let last = lastExternalApp, !isDead(last.pid) {
            return (last.pid, last.bundleID, last.name)
        }
        return nil
    }

    private func isDead(_ pid: pid_t) -> Bool {
        kill(pid, 0) == -1 && errno == ESRCH
    }
}
