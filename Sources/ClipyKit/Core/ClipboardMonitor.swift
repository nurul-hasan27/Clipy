import AppKit
import Combine

/// Monitors the general pasteboard for changes using a low-frequency
/// changeCount check (the standard, efficient approach — no busy loops).
/// Captures happen off the main actor so the UI never blocks.
@MainActor
final class ClipboardMonitor {

    /// Poll interval. changeCount reads are a single syscall; 0.5s is imperceptible
    /// to users and costs effectively zero CPU.
    static let pollInterval: TimeInterval = 0.5

    var onCapture: ((ClipboardCapture.Result, _ sourceApp: (bundleID: String, name: String)?) -> Void)?

    private(set) var isPaused = false
    private var lastChangeCount: Int
    private var timer: Timer?
    /// ChangeCount values produced by our own writes (paste swap, restore,
    /// copy-again). Exact matching — not counters — so several of our writes
    /// landing between two polls can never swallow a later genuine user copy.
    private var suppressedChangeCounts: Set<Int> = []

    /// Source-app exclusion list (privacy feature).
    var excludedBundleIDs: Set<String> = []

    /// When non-nil, captures are attributed to this app instead of the current frontmost app.
    private var frontmostProvider: () -> (bundleID: String, name: String)?

    init(frontmostProvider: @escaping () -> (bundleID: String, name: String)? = {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        return (app.bundleIdentifier ?? "unknown", app.localizedName ?? "Unknown")
    }) {
        self.lastChangeCount = NSPasteboard.clips.changeCount
        self.frontmostProvider = frontmostProvider
    }

    func start() {
        guard timer == nil else { return }
        lastChangeCount = NSPasteboard.clips.changeCount
        let t = Timer(timeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.checkPasteboard()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        AppLogger.clipboard.info("Clipboard monitoring started")
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        AppLogger.clipboard.info("Clipboard monitoring stopped")
    }

    func setPaused(_ paused: Bool) {
        isPaused = paused
        if !paused {
            // Re-sync so we don't capture everything that happened while paused.
            lastChangeCount = NSPasteboard.clips.changeCount
        }
    }

    /// Call before writing to the pasteboard ourselves so we don't record our own write.
    /// `ClipboardWriter.write` starts with `clearContents`, which bumps the
    /// changeCount exactly once — that resulting count is what we expect to see.
    func suppressNextChange() {
        suppressedChangeCounts.insert(NSPasteboard.clips.changeCount + 1)
    }

    /// Immediately checks for changes (also used on wake from sleep).
    func checkPasteboard(force: Bool = false) {
        guard !isPaused else { return }
        let pasteboard = NSPasteboard.clips
        let count = pasteboard.changeCount
        guard count != lastChangeCount || force else { return }
        lastChangeCount = count

        if suppressedChangeCounts.remove(count) != nil {
            AppLogger.clipboard.debug("Change suppressed (own write)")
            return
        }
        // Entries at or below the observed count can never match again.
        suppressedChangeCounts = suppressedChangeCounts.filter { $0 > count }

        // Capture off the main actor; pasteboard reads are thread-safe.
        let excluded = excludedBundleIDs
        let source = frontmostProvider()
        Task.detached(priority: .userInitiated) { [weak self] in
            if let source, excluded.contains(source.bundleID) {
                AppLogger.clipboard.info("Capture skipped: source app excluded")
                return
            }
            if Edition.isAppStore, !NSPasteboard.privateTypes.isDisjoint(with: pasteboard.types ?? []) {
                AppLogger.clipboard.info("Capture skipped: marked private by its app")
                return
            }
            guard let result = ClipboardCapture.capture(from: pasteboard) else {
                AppLogger.clipboard.info("Pasteboard changed but nothing capturable (empty or unsupported)")
                return
            }
            await MainActor.run { [weak self] in
                self?.onCapture?(result, source)
            }
        }
    }
}
