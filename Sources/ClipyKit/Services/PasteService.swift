import AppKit
import CoreGraphics

/// Handles the full paste flow:
///   1. snapshot the user's current clipboard
///   2. write the selected history item to the pasteboard
///   3. send ⌘V to the previously active application
///   4. restore the original clipboard contents
///
/// Logging policy: pipeline stages and geometry/metadata only (pids, bundle
/// IDs, change counts, byte sizes). Clipboard CONTENT is never logged.
@MainActor
final class PasteService {

    struct Configuration {
        /// Time allowed for the target app to consume the pasteboard before restore.
        var restoreDelay: TimeInterval = 0.35
        /// Settle time between writing the pasteboard and sending ⌘V.
        var pasteDelay: TimeInterval = 0.05
    }

    var configuration = Configuration()

    private unowned let store: ClipboardStore
    private unowned let monitor: ClipboardMonitor
    private let appTracker: ActiveApplicationTracker
    /// Shown when auto-paste is impossible (e.g. Accessibility denied).
    var onFallbackCopy: ((String) -> Void)?

    private var pasteInFlight = false

    init(store: ClipboardStore, monitor: ClipboardMonitor, appTracker: ActiveApplicationTracker) {
        self.store = store
        self.monitor = monitor
        self.appTracker = appTracker
    }

    // MARK: Public API

    /// Pastes a history item into the previously active application.
    func paste(item: ClipboardItem) {
        guard !pasteInFlight else {
            AppLogger.paste.info("Paste stage=skipped reason=pasteAlreadyInFlight")
            return
        }
        pasteInFlight = true
        AppLogger.paste.info("Paste stage=started type=\(item.type.rawValue, privacy: .public)")

        Task { [weak self] in
            await self?.performPaste(item: item)
            self?.pasteInFlight = false
            AppLogger.paste.info("Paste stage=completed")
        }
    }

    /// Copies the item to the clipboard without pasting (context menu action,
    /// and the fallback when Accessibility is unavailable).
    func copyToClipboard(item: ClipboardItem) async {
        guard let payload = await store.payload(for: item) else {
            AppLogger.paste.error("Payload missing for copy action")
            return
        }
        monitor.suppressNextChange()
        ClipboardWriter.write(payload)
        store.touch(item.id)
    }

    // MARK: Paste pipeline

    private func performPaste(item: ClipboardItem) async {
        guard Edition.pastes else {
            // Not allowed to paste, which is fine: copy, and say what's next.
            await copyToClipboard(item: item)
            onFallbackCopy?("Copied. Press ⌘V to paste it.")
            return
        }
#if !APPSTORE || PASTE_FOR_YOU
        await pasteIntoTarget(item: item)
#endif
    }

#if !APPSTORE || PASTE_FOR_YOU
    private func pasteIntoTarget(item: ClipboardItem) async {
        let originalChangeCount = NSPasteboard.clips.changeCount

        guard let payload = await store.payload(for: item) else {
            AppLogger.paste.error("Paste stage=aborted reason=payloadMissingFromDisk")
            return
        }
        AppLogger.paste.info("Paste stage=payloadLoaded entries=\(payload.entries.count, privacy: .public) fileURLs=\(payload.fileUrls.count, privacy: .public)")

        // 1. Snapshot the current clipboard so we can restore it afterwards.
        let snapshot = ClipboardCapture.snapshot(from: .clips)
        AppLogger.paste.info("Paste stage=snapshotTaken hasSnapshot=\(snapshot != nil, privacy: .public) originalChangeCount=\(originalChangeCount, privacy: .public)")

        // 2. Resolve the paste target BEFORE hiding the panel.
        let frontmost = NSWorkspace.shared.frontmostApplication
        AppLogger.paste.info("Paste stage=targetResolution frontmostPID=\(frontmost?.processIdentifier ?? -1, privacy: .public) frontmostBundle=\(frontmost?.bundleIdentifier ?? "nil", privacy: .public)")
        let target = appTracker.pasteTarget()
        if let target {
            AppLogger.paste.info("Paste stage=targetResolved pid=\(target.pid, privacy: .public) bundle=\(target.bundleID ?? "nil", privacy: .public)")
        } else {
            AppLogger.paste.warning("Paste stage=targetResolved result=NONE")
        }

        // 3. Write the selected item to the pasteboard (suppressed from history).
        monitor.suppressNextChange()
        let wrote = ClipboardWriter.write(payload)
        guard wrote else {
            AppLogger.paste.error("Paste stage=aborted reason=payloadWriteFailed")
            // clearContents already consumed the user's clipboard — put it back.
            if let snapshot {
                monitor.suppressNextChange()
                ClipboardWriter.write(snapshot)
                AppLogger.paste.info("Paste stage=snapshotRestoredAfterFailedWrite")
            }
            return
        }
        store.touch(item.id)
        // The changeCount produced by OUR write. The restore step must only
        // proceed while the pasteboard still holds exactly what we wrote.
        let expectedChangeCount = NSPasteboard.clips.changeCount
        // Pre-keystroke verification: does the board represent everything the
        // item captured at the exact moment ⌘V is about to be sent?
        let fileUrlsOnBoard = NSPasteboard.clips.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true])?.count ?? -1
        AppLogger.paste.info("Paste stage=itemWritten expectedChangeCount=\(expectedChangeCount, privacy: .public) itemType=\(item.type.rawValue, privacy: .public) capturedFileCount=\(item.fileCount, privacy: .public) fileUrlsOnBoard=\(fileUrlsOnBoard, privacy: .public)")

        let axTrusted = PermissionManager.status()
        if axTrusted {
            guard let target else {
                AppLogger.paste.warning("Paste stage=noTarget itemLeftOnClipboard")
                return
            }
            // Give the pasteboard write a moment to settle, then send ⌘V.
            try? await Task.sleep(nanoseconds: UInt64(configuration.pasteDelay * 1_000_000_000))
            await Self.keysReleased()
            await Self.bringForward(target.pid)
            guard !Self.isProcessDead(target.pid) else {
                AppLogger.paste.warning("Paste stage=aborted reason=targetDied pid=\(target.pid, privacy: .public)")
                onFallbackCopy?("Copied — the previous app closed before it could receive the paste.")
                return
            }
            let frontmostNow = NSWorkspace.shared.frontmostApplication
            AppLogger.paste.info("Paste stage=axCheck axTrusted=true sendingToPID=\(target.pid, privacy: .public) frontmostAtSendPID=\(frontmostNow?.processIdentifier ?? -1, privacy: .public)")
            Self.sendPasteKeystroke(to: target.pid)
        } else {
            // Accessibility missing: refuse to pretend. Surface the permission
            // UI immediately (the system dialog is allowed here because this
            // runs directly on an explicit user paste action).
            AppLogger.paste.notice("Paste stage=fallbackCopyOnly reason=axNotTrusted axTrusted=false")
            PermissionManager.promptForAccessibility()
            onFallbackCopy?("Copied to clipboard. Grant Accessibility access to paste automatically.")
            return // the clip has to stay on the clipboard to be pasted by hand
        }

        // 4. Restore the user's original clipboard.
        if let snapshot {
            try? await Task.sleep(nanoseconds: UInt64(configuration.restoreDelay * 1_000_000_000))
            await restoreSnapshotIfUnchanged(snapshot, expectedChangeCount: expectedChangeCount)
        }
    }

    /// Restores the snapshot only if the user hasn't copied something new meanwhile.
    private func restoreSnapshotIfUnchanged(_ snapshot: PasteboardPayload, expectedChangeCount: Int) async {
        let current = NSPasteboard.clips.changeCount
        guard current == expectedChangeCount else {
            AppLogger.paste.info("Paste stage=restoreSkipped expected=\(expectedChangeCount, privacy: .public) actual=\(current, privacy: .public)")
            return
        }
        monitor.suppressNextChange()
        ClipboardWriter.write(snapshot)
        AppLogger.paste.info("Paste stage=restored")
    }

    /// Waits until Return is up again: a clip picked with the keyboard would
    /// otherwise send ⌘V while the user's own key is still down.
    private static func keysReleased() async {
        let end = Date().addingTimeInterval(0.8)
        while Date() < end, [36, 76].contains(where: { CGEventSource.keyState(.combinedSessionState, key: $0) }) {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    /// With Settings open, this app is in front and the other one wouldn't
    /// take ⌘V, so it goes first.
    private static func bringForward(_ pid: pid_t) async {
        guard NSRunningApplication.current.isActive, let target = NSRunningApplication(processIdentifier: pid) else { return }
        if #available(macOS 14.0, *) { NSApp.yieldActivation(to: target) }
        target.activate(options: [])
        let end = Date().addingTimeInterval(0.6)
        while !target.isActive, Date() < end { try? await Task.sleep(nanoseconds: 20_000_000) }
    }

    // MARK: Keystroke injection

    /// Posts a synthetic ⌘V directly to the target process.
    @discardableResult
    nonisolated static func sendPasteKeystroke(to pid: pid_t) -> Bool {
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false) else {
            AppLogger.paste.error("Paste stage=keyEventCreate failed")
            return false
        }
        down.flags = [.maskCommand]
        up.flags = [.maskCommand]
        down.postToPid(pid)
        up.postToPid(pid)
        // postToPid returns Void; reaching this line means both events were handed to the target queue.
        AppLogger.paste.info("Paste stage=keyEventPosted pid=\(pid, privacy: .public) keyCode=\(kVK_ANSI_V, privacy: .public) flags=command keyDown+keyUp")
        return true
    }
#endif

    nonisolated static func isProcessDead(_ pid: pid_t) -> Bool {
        kill(pid, 0) == -1 && errno == ESRCH
    }
}

private let kVK_ANSI_V: UInt32 = 0x09 // Carbon kVK_ANSI_V
