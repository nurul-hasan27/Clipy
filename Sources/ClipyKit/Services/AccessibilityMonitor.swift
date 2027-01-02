import AppKit

/// Publishes live Accessibility-trust state so the UI (and paste flow) always
/// reflect the current permission without polling loops.
///
/// macOS posts the distributed notification `com.apple.accessibility.api`
/// whenever the Accessibility trust state changes (e.g. the user re-launches
/// after granting access in System Settings). We observe it and additionally
/// refresh whenever the panel is shown.
@MainActor
final class AccessibilityMonitor: ObservableObject {

    @Published private(set) var isTrusted: Bool

    private var observer: NSObjectProtocol?

    static let trustChangedNotification = Notification.Name("com.apple.accessibility.api")

    init() {
#if APPSTORE
        isTrusted = true // nothing to ask for
#else
        isTrusted = PermissionManager.status()
        startObserving()
#endif
    }

    deinit {
        if let observer {
            DistributedNotificationCenter.default().removeObserver(observer)
        }
    }

    func refresh() {
#if !APPSTORE
        let trusted = PermissionManager.status()
        if trusted != isTrusted {
            AppLogger.ui.info("Accessibility trusted: \(trusted, privacy: .public)")
        }
        isTrusted = trusted
#endif
    }

    private func startObserving() {
        observer = DistributedNotificationCenter.default().addObserver(
            forName: Self.trustChangedNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
    }
}
