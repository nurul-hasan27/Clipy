import AppKit
import Combine
import SwiftUI

/// Composition root: wires store, monitor, hotkey, paste service, panel,
/// menu bar, settings and onboarding together.
@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {

    // Core
    private var settings: SettingsStore!
    private var store: ClipboardStore!
    private var monitor: ClipboardMonitor!
    private var appTracker: ActiveApplicationTracker!
    private var pasteService: PasteService!
    private var captureService: CaptureService!
    private var hotkeyManager: GlobalHotkeyManager!
    private var panelController: ClipboardPanelController!
    private var menuBar: MenuBarController!
    private var toast: ToastController!

    // Windows
    private var settingsWindow: SettingsWindowController?
    private var setupGuide: SetupGuideController?
    private var cancellables = Set<AnyCancellable>()
    private var screenRecordingWait: Task<Void, Never>?
    private var settingsLeftObserver: NSObjectProtocol?

    private var retentionTimer: Timer?

    public func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory) // menu bar app, no Dock icon
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        settings = .shared

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let storeDir = appSupport.appendingPathComponent("Clipy", isDirectory: true)

        store = ClipboardStore(directory: storeDir,
                               limit: settings.historyLimit == 0 ? nil : settings.historyLimit,
                               retentionDays: settings.retentionDays)

        appTracker = ActiveApplicationTracker()
        monitor = ClipboardMonitor()
        pasteService = PasteService(store: store, monitor: monitor, appTracker: appTracker)
        captureService = CaptureService(store: store, monitor: monitor)
        hotkeyManager = GlobalHotkeyManager()
        toast = ToastController()

        let viewModel = ClipboardPanelViewModel(store: store, pasteService: pasteService)
        panelController = ClipboardPanelController(viewModel: viewModel, store: store, settings: settings)

        viewModel.onOpenSettings = { [weak self] in
            self?.panelController.hide()
            self?.showSettings()
        }

        menuBar = MenuBarController(settings: settings)
        menuBar.onTogglePanel = { [weak self] in self?.panelController.toggle() }
        menuBar.onOpenSettings = { [weak self] in self?.showSettings() }
        menuBar.onOpenScreenshotsFolder = { [weak self] in self?.captureService.openCapturesFolder() }
        menuBar.install()

        wireMonitor()
        wirePasteFallback()
        registerHotkey(settings.hotkey)
        installScreenshotShortcut()
        prepareFocusedCapture()
        wireSettings()
        installEditMenu()

        settings.applyAppearance()
        // Adopt the launch-at-login default for first-run users (existing
        // preferences are preserved untouched).
        settings.applyInitialLaunchAtLogin()

        Task {
            await store.load()
            // Capture whatever is already on the clipboard at launch.
            if settings.monitoringEnabled { monitor.checkPasteboard(force: true) }
            // Start watching native screenshot / screen-recording locations.
            captureService.start()
        }

        applyMonitoring(settings.monitoringEnabled)

        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(wokeUp),
                                                          name: NSWorkspace.didWakeNotification, object: nil)

        URLSchemeHandler.install(toggle: { [weak self] in self?.panelController.toggle() },
                                 settings: { [weak self] in self?.showSettings() },
                                 guide: { [weak self] in self?.showSetupGuide() },
                                 diagnosticPaste: { [weak self] in self?.runDiagnosticPaste() },
                                 diagnosticKeyV: { [weak self] in
                                     self?.panelController.routeDiagnosticSearchPaste()
                                 })

        scheduleRetentionCheck()

        if !settings.hasCompletedWelcome {
            showSetupGuide()
        }

        AppLogger.ui.info("Clipy finished launching")
    }

    public func applicationWillTerminate(_ notification: Notification) {
        captureService?.stop()
        hotkeyManager?.unregister()
        hotkeyManager?.unregisterScreenshotShortcut()
        store?.flush()
    }

    // MARK: Edit menu

    /// The panel is borderless and the app is accessory, so while the history
    /// popup is key the application stays inactive and AppKit never dispatches
    /// menu key equivalents on its own — the panel's local key monitor routes
    /// ⌘C/⌘V/⌘X/⌘A to the field editor instead (PanelKeyboardRouter). This
    /// menu remains as the responder-chain target when the app IS active
    /// (e.g. settings windows) and for standard Edit semantics generally.
    /// The global ⌘⇧V hotkey is Carbon-registered and unaffected by this menu.
    private func installEditMenu() {
        let mainMenu = NSMenu()
        let editItem = NSMenuItem()
        editItem.title = "Edit"

        let edit = NSMenu(title: "Edit")
        let undo = NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(undo)
        let redo = NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(redo)
        edit.addItem(.separator())

        func add(_ title: String, action: Selector, key: String) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            edit.addItem(item)
        }
        add("Cut", action: #selector(NSText.cut(_:)), key: "x")
        add("Copy", action: #selector(NSText.copy(_:)), key: "c")
        add("Paste", action: #selector(NSText.paste(_:)), key: "v")
        add("Select All", action: #selector(NSText.selectAll(_:)), key: "a")

        editItem.submenu = edit
        mainMenu.addItem(editItem)
        NSApp.mainMenu = mainMenu
    }

    // MARK: Monitor wiring

    private func wireMonitor() {
        monitor.onCapture = { [weak self] capture, sourceApp in
            guard let self else { return }
            Task { @MainActor in
                _ = await self.store.record(capture, sourceApp: sourceApp)
            }
        }
    }

    /// Applies every setting now and whenever it changes. (`@Published` fires
    /// before the property is set, so the delivered value is used throughout.)
    private func wireSettings() {
        settings.$excludedApps
            .sink { [weak self] in self?.monitor.excludedBundleIDs = Set($0) }
            .store(in: &cancellables)
        // The store was created with the current limits; only follow changes.
        settings.$historyLimit.dropFirst().removeDuplicates()
            .sink { [weak self] in self?.store.setLimit($0 == 0 ? nil : $0) }
            .store(in: &cancellables)
        settings.$retentionDays.dropFirst().removeDuplicates()
            .sink { [weak self] in self?.store.setRetention(days: $0) }
            .store(in: &cancellables)
        settings.$hotkey.dropFirst().removeDuplicates()
            .sink { [weak self] in self?.registerHotkey($0) }
            .store(in: &cancellables)
        settings.$monitoringEnabled.dropFirst().removeDuplicates()
            .receive(on: DispatchQueue.main) // the menu bar icon reads the setting itself
            .sink { [weak self] in self?.applyMonitoring($0) }
            .store(in: &cancellables)
    }

    private func wirePasteFallback() {
        pasteService.onFallbackCopy = { [weak self] message in
            self?.toast.show(message: message)
        }
    }

    private func applyMonitoring(_ enabled: Bool) {
        if enabled {
            monitor.start()
        } else {
            monitor.stop()
        }
        menuBar.refresh()
    }

    // MARK: Hotkey

    private func registerHotkey(_ shortcut: GlobalHotkeyManager.Shortcut) {
        if let error = hotkeyManager.register(shortcut) {
            AppLogger.hotkey.error("Hotkey registration issue: \(error.localizedDescription, privacy: .public)")
            DispatchQueue.main.async {
                self.toast.show(message: "Clipy: \(error.localizedDescription)")
            }
        }
        hotkeyManager.onKeyDown = { [weak self] in
            // The guide asks people to try the shortcut and answers it itself.
            if self?.setupGuide?.shortcutPressed() == true { return }
            self?.panelController.toggle()
        }
    }

    /// ⌘⇧3 with several displays captures only the one in use, then shows the
    /// native preview; otherwise macOS handles it (⌘⇧4 / ⌘⇧5 are always
    /// native). The event tap needs Accessibility, so it is retried as soon as
    /// that is granted.
    private func installScreenshotShortcut() {
        hotkeyManager.shouldInterceptScreenshot = { [weak self] in
            let displays = NSScreen.screens.count
            let intercept = CaptureService.shouldTakeOverFullScreenShortcut(
                displayCount: displays, canRecordScreen: PermissionManager.canRecordScreen)
            if !intercept && displays > 1 {
                DispatchQueue.main.async { self?.suggestScreenRecording() }
            }
            AppLogger.capture.info("⌘⇧3 displays=\(displays, privacy: .public) oneDisplayOnly=\(intercept, privacy: .public)")
            return intercept
        }
        hotkeyManager.onScreenshotKeyDown = { [weak self] pointerUsedLast in
            guard let self else { return }
            Task { await self.captureService.captureFocusedScreen(pointerUsedLast: pointerUsedLast) }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.hotkeyManager.appActivated() }
        }
        hotkeyManager.registerScreenshotShortcut()
        DistributedNotificationCenter.default().addObserver(
            forName: AccessibilityMonitor.trustChangedNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.hotkeyManager.isScreenshotRegistered else { return }
                self.hotkeyManager.registerScreenshotShortcut()
            }
        }
    }

    /// Native ⌘⇧3 captured every display. Says why, and asks again.
    private func suggestScreenRecording() {
        // Wait for the native capture, so neither message ends up in it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            self?.toast.show(message: "macOS captured every display. Turn on Clipy under Screen Recording to capture only the one you're using.")
            PermissionManager.requestScreenRecording()
            self?.awaitScreenRecording()
        }
    }

    /// With several displays, asks for Screen Recording up front, not on the
    /// first ⌘⇧3 that goes wrong.
    private func prepareFocusedCapture() {
        guard settings.hasCompletedWelcome, NSScreen.screens.count > 1, !PermissionManager.canRecordScreen else { return }
        PermissionManager.promptForScreenRecording()
        awaitScreenRecording()
    }

    /// Notices the permission as soon as it's granted; no restart needed.
    /// Looks often at first, and later whenever System Settings is left.
    private func awaitScreenRecording() {
        if settingsLeftObserver == nil {
            settingsLeftObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didDeactivateApplicationNotification, object: nil, queue: .main
            ) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard app?.bundleIdentifier == "com.apple.systempreferences" else { return }
                Task { @MainActor [weak self] in await self?.checkScreenRecording() }
            }
        }
        guard screenRecordingWait == nil else { return }
        screenRecordingWait = Task { [weak self] in
            for _ in 0..<200 {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard let self, await !self.checkScreenRecording() else { break }
            }
            self?.screenRecordingWait = nil
        }
    }

    @discardableResult
    private func checkScreenRecording() async -> Bool {
        guard !PermissionManager.canRecordScreen else { return true }
        guard await PermissionManager.refreshScreenRecording() else { return false }
        AppLogger.capture.info("Screen Recording granted while running")
        toast.show(message: "⌘⇧3 now captures only the display you're using.")
        return true
    }

    @objc private func wokeUp() {
        if settings.monitoringEnabled { monitor.checkPasteboard() }
        // Directory vnodes can go stale across sleep; re-check capture
        // locations and any recordings that finished while asleep.
        captureService?.rescan()
    }

    /// TEMPORARY diagnostic: drives the REAL production paste pipeline on the
    /// newest history item, without any UI. Used only for runtime verification.
    private func runDiagnosticPaste() {
        guard let newest = store.items.first else {
            AppLogger.paste.warning("Diag stage=diagPasteAborted reason=emptyHistory")
            return
        }
        AppLogger.paste.info("Diag stage=diagPasteRunning itemCount=\(self.store.items.count, privacy: .public)")
        pasteService.paste(item: newest)
    }

    // MARK: Settings & setup guide

    func showSettings() {
        if settingsWindow == nil {
            settingsWindow = SettingsWindowController(
                settings: settings,
                onClearHistory: { [weak self] in self?.store.clearAll(keepingPinned: true) },
                onRecordingShortcut: { [weak self] recording in
                    guard let self else { return }
                    // Let the recorder see the current shortcut instead of firing it.
                    if recording { self.hotkeyManager.unregister() } else { self.registerHotkey(self.settings.hotkey) }
                })
        }
        settingsWindow?.show()
    }

    private func showSetupGuide() {
        if setupGuide == nil {
            setupGuide = SetupGuideController(settings: settings, home: { [weak self] in self?.menuBar.iconFrame }, onClosed: { [weak self] in
                guard let self else { return }
                self.setupGuide = nil
                guard self.settings.hasCompletedWelcome else { return }
                let keys = GlobalHotkeyManager.keycaps(for: self.settings.hotkey).joined()
                self.toast.show(title: "Clipy lives up here.", message: "Press \(keys) any time.", below: self.menuBar.iconFrame)
            })
        }
        setupGuide?.show()
    }

    // MARK: Retention

    private func scheduleRetentionCheck() {
        retentionTimer?.invalidate()
        retentionTimer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                _ = self?.store.applyRetention()
            }
        }
    }
}

/// Small HUD toast for fallback messages (e.g. "copied, paste manually").
@MainActor
final class ToastController {
    private var panel: NSPanel?
    private var shadow: SoftShadow?
    private var hideTask: Task<Void, Never>?

    /// Shows a message at the bottom of the screen, or just under `anchor`.
    func show(title: String? = nil, message: String, below anchor: NSRect? = nil) {
        hideTask?.cancel()

        if panel == nil {
            let p = NSPanel(contentRect: .zero,
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
            p.isOpaque = false
            p.backgroundColor = .clear
            p.level = .floating
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel = p
            shadow = SoftShadow(host: p, radius: 24)
        }

        let content = ToastView(title: title, message: message, hasLogo: anchor == nil)
        let hosting = NSHostingView(rootView: content)
        let size = hosting.fittingSize
        hosting.sizingOptions = [] // or it stretches the window to fit its narrowest wrapping
        panel?.contentView = hosting
        panel?.setContentSize(size)

        if let anchor, let screen = NSScreen.screens.first(where: { $0.frame.intersects(anchor) })?.visibleFrame {
            panel?.setFrameOrigin(NSPoint(x: min(anchor.midX - size.width / 2, screen.maxX - size.width - 24),
                                          y: screen.maxY - size.height - 12))
        } else if let screen = NSScreen.main?.visibleFrame {
            panel?.setFrameOrigin(NSPoint(x: screen.midX - size.width / 2, y: screen.minY + 60))
        }
        panel?.alphaValue = 0
        panel?.orderFrontRegardless()
        shadow?.show()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            panel?.animator().alphaValue = 1
            shadow?.fade(to: 1)
        }

        hideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.25
                self?.panel?.animator().alphaValue = 0
                self?.shadow?.fade(to: 0)
            }, completionHandler: {
                self?.shadow?.hide()
                self?.panel?.orderOut(nil)
            })
        }
    }
}

private struct ToastView: View {
    var title: String?
    let message: String
    var hasLogo = true
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 12) {
            if hasLogo { LogoView(size: 34) }
            (Text(title.map { $0 + " " } ?? "").fontWeight(.semibold) + Text(message))
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(colorScheme.palette.ink)
                .frame(maxWidth: 340, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.leading, hasLogo ? 14 : 18)
        .padding(.trailing, hasLogo ? 22 : 18)
        .padding(.vertical, 12)
        .background(GlassBackground(radius: 24))
        .accessibilityElement()
        .accessibilityLabel([title, message].compactMap { $0 }.joined(separator: " "))
    }
}
