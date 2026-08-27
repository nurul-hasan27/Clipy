import AppKit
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
    private var settingsWindow: NSWindow?
    private var welcomeWindow: NSWindow?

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
        captureService.onScreenRecordingPermissionNeeded = { [weak self] in
            self?.toast.show(message: "Clipy needs Screen Recording access for ⌘⇧3 focused-display captures. Enable it in System Settings.")
        }
        hotkeyManager = GlobalHotkeyManager()
        toast = ToastController()

        let viewModel = ClipboardPanelViewModel(store: store, pasteService: pasteService)
        panelController = ClipboardPanelController(viewModel: viewModel, store: store)

        menuBar = MenuBarController(settings: settings)
        menuBar.onTogglePanel = { [weak self] in self?.panelController.toggle() }
        menuBar.onOpenSettings = { [weak self] in self?.showSettings() }
        menuBar.onOpenScreenshotsFolder = { [weak self] in self?.captureService.openCapturesFolder() }
        menuBar.install()

        wireMonitor()
        wirePasteFallback()
        registerHotkey(settings.hotkey)
        installEditMenu()

        settings.applyAppearance()
        // Adopt the launch-at-login default for first-run users (existing
        // preferences are preserved untouched).
        settings.applyInitialLaunchAtLogin()

        Task {
            await store.load()
            // Capture whatever is already on the clipboard at launch.
            monitor.checkPasteboard(force: true)
            // Start watching native screenshot / screen-recording locations.
            captureService.start()
        }

        monitor.start()
        applyMonitoringSetting()

        NotificationCenter.default.addObserver(self, selector: #selector(hotkeySettingChanged),
                                               name: .clipyHotkeyChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(clearHistoryRequested),
                                               name: .clipyClearHistory, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(monitoringSettingChanged),
                                               name: .clipyMonitoringChanged, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(wokeUp),
                                                          name: NSWorkspace.didWakeNotification, object: nil)

        URLSchemeHandler.install(toggle: { [weak self] in self?.panelController.toggle() },
                                 settings: { [weak self] in self?.showSettings() },
                                 diagnosticPaste: { [weak self] in self?.runDiagnosticPaste() },
                                 diagnosticKeyV: { [weak self] in
                                     self?.panelController.routeDiagnosticSearchPaste()
                                 })

        scheduleRetentionCheck()

        if !settings.hasCompletedWelcome {
            showWelcome()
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
        monitor.excludedBundleIDs = Set(settings.excludedApps)
    }

    private func wirePasteFallback() {
        pasteService.onFallbackCopy = { [weak self] message in
            self?.toast.show(message: message)
        }
    }

    private func applyMonitoringSetting() {
        if settings.monitoringEnabled {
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
            self?.panelController.toggle()
        }
        // ⌘⇧3 takeover: capture only the focused display (⌘⇧4 / ⌘⇧5 stay
        // fully native). Requires Accessibility for the consuming event tap;
        // retried automatically once the user grants it (below).
        if hotkeyManager.registerScreenshotShortcut() != nil {
            AppLogger.hotkey.warning("Screenshot hotkey not taken over")
            DispatchQueue.main.async {
                self.toast.show(message: "⌘⇧3 focused-display capture needs Accessibility — re-enable Clipy in System Settings.")
            }
        }
        hotkeyManager.onScreenshotKeyDown = { [weak self] in
            guard let self else { return }
            Task { await self.captureService.captureFocusedScreen() }
        }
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

    @objc private func hotkeySettingChanged() {
        registerHotkey(settings.hotkey)
    }

    /// Pause/Resume toggled from Settings → Maintenance.
    @objc private func monitoringSettingChanged() {
        applyMonitoringSetting()
    }

    @objc private func wokeUp() {
        monitor.checkPasteboard()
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

    @objc private func clearHistoryRequested() {
        store.clearAll(keepingPinned: true)
    }

    // MARK: Settings & welcome windows

    func showSettings(tab: Int = 0) {
        if settingsWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 420),
                                  styleMask: [.titled, .closable],
                                  backing: .buffered, defer: false)
            window.title = "Clipy Settings"
            window.isReleasedWhenClosed = false
            window.center()
            let view = SettingsView(settings: settings)
            window.contentView = NSHostingView(rootView: view)
            settingsWindow = window
        }
        settingsWindow?.center()
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func showWelcome() {
        if welcomeWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 400),
                                  styleMask: [.titled, .closable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.center()

            let view = WelcomeView(
                onGetStarted: { [weak self] in
                    self?.settings.hasCompletedWelcome = true
                    self?.welcomeWindow?.orderOut(nil)
                    if !PermissionManager.status() {
                        PermissionManager.promptForAccessibility()
                    }
                },
                onOpenAccessibility: {
                    PermissionManager.openAccessibilitySettings()
                }
            )
            window.contentView = NSHostingView(rootView: view)
            welcomeWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        welcomeWindow?.makeKeyAndOrderFront(nil)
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

private struct SettingsTabKey: EnvironmentKey {
    static let defaultValue = 0
}

extension EnvironmentValues {
    var settingsTab: Int {
        get { self[SettingsTabKey.self] }
        set { self[SettingsTabKey.self] = newValue }
    }
}

/// Small HUD toast for fallback messages (e.g. "copied, paste manually").
@MainActor
final class ToastController {
    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?

    func show(message: String) {
        hideTask?.cancel()

        if panel == nil {
            let p = NSPanel(contentRect: .zero,
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
            p.isOpaque = false
            p.backgroundColor = .clear
            p.level = .floating
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.hasShadow = true
            panel = p
        }

        let content = ToastView(message: message)
        let hosting = NSHostingView(rootView: content)
        panel?.contentView = hosting
        panel?.setContentSize(NSSize(width: 360, height: 56))

        if let screen = NSScreen.main?.visibleFrame {
            panel?.setFrameOrigin(NSPoint(x: screen.midX - 180, y: screen.minY + 60))
        }
        panel?.alphaValue = 0
        panel?.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            panel?.animator().alphaValue = 1
        }

        hideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.25
                self?.panel?.animator().alphaValue = 0
            }, completionHandler: {
                self?.panel?.orderOut(nil)
            })
        }
    }
}

private struct ToastView: View {
    let message: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "doc.on.clipboard.fill")
                .font(.system(size: 14))
                .foregroundStyle(Color.accentColor)
            Text(message)
                .font(.system(size: 12.5, weight: .medium))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.regularMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08))
        )
        .accessibilityElement()
        .accessibilityLabel(message)
    }
}
