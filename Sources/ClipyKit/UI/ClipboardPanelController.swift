import AppKit
import Combine
import SwiftUI

/// Borderless, non-activating floating panel that hosts the clipboard history UI.
final class ClipboardPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor
final class ClipboardPanelController {

    private let panel: ClipboardPanel
    private let viewModel: ClipboardPanelViewModel
    private let settings: SettingsStore
    private let cat: CatCompanion
    private let shadow: SoftShadow
    private var layoutObserver: AnyCancellable?
    private var showToken = 0
    /// Holds event monitors in a non-actor-isolated box so deinit can remove them.
    private final class MonitorBox {
        var local: Any?
        var global: Any?
    }

    private let monitors = MonitorBox()
    private let accessibilityMonitor = AccessibilityMonitor()
    private var resignObserver: NSObjectProtocol?
    private var workspaceObserver: NSObjectProtocol?
    private var isAnimating = false

    var isVisible: Bool { panel.isVisible }

    init(viewModel: ClipboardPanelViewModel, store: ClipboardStore, settings: SettingsStore) {
        self.viewModel = viewModel
        self.settings = settings

        panel = ClipboardPanel(
            contentRect: NSRect(x: 0, y: 0, width: PanelLayout.width, height: 520),
            styleMask: [.borderless, .nonactivatingPanel, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.appearance = nil

        let hostingView = NSHostingView(rootView: ClipboardHistoryView(
            viewModel: viewModel,
            store: store,
            settings: settings,
            accessibility: accessibilityMonitor,
            showToken: 0
        ))
        hostingView.autoresizingMask = [.width, .height]
        hostingView.sizingOptions = []
        panel.contentView = hostingView
        cat = CatCompanion(host: panel, settings: settings)
        shadow = SoftShadow(host: panel, radius: PanelLayout.corner)

        viewModel.onPaste = { [weak self] in
            self?.hide()
        }
        viewModel.onDismiss = { [weak self] in
            self?.hide()
        }

        installObservers()
    }

    private func installObservers() {
        // Hide when the panel loses key status (user clicked another app / cmd-tab).
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.hide()
            }
        }
        // The panel hugs its content as search, tabs or deletions change it.
        layoutObserver = Publishers.CombineLatest(
            viewModel.$visibleItems.map(\.count).removeDuplicates(),
            accessibilityMonitor.$isTrusted.removeDuplicates()
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] _ in self?.fitToContent() }
    }

    // MARK: Show / hide

    func toggle() {
        if panel.isVisible {
            hide()
        } else {
            show()
        }
    }

    func show() {
        guard !isAnimating else { return }
        isAnimating = true
        showToken += 1

        // Reset query/filters/selection BEFORE sizing so the panel height
        // reflects the unfiltered list, not the stale state from last time.
        viewModel.prepareForShowing()

        let hosting = panel.contentView as? NSHostingView<ClipboardHistoryView>
        if let hosting {
            hosting.rootView = ClipboardHistoryView(
                viewModel: viewModel,
                store: hosting.rootView.store,
                settings: settings,
                accessibility: accessibilityMonitor,
                showToken: showToken
            )
        }

        accessibilityMonitor.refresh()
        let frame = targetFrame()
        // Drops in from slightly above and settles, like the design.
        let lift: CGFloat = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 14
        panel.setFrame(frame.offsetBy(dx: 0, dy: lift), display: true)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        panel.makeKey()
        shadow.show()
        settings.drawRandomCat()
        cat.show()

        // Deterministic next-tick check: did anything move the panel after
        // presentation? (Scheduling, not a delay — runs once on the main queue.)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let content = self.panel.contentView
            AppLogger.ui.info("Popup geometry afterShow frame=\(self.panel.frame.debugDescription, privacy: .public) contentBounds=\(content?.bounds.debugDescription ?? "nil", privacy: .public) isKey=\(self.panel.isKeyWindow, privacy: .public)")
        }

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.28
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 1.35, 0.45, 1)
            panel.animator().alphaValue = 1
            panel.animator().setFrame(frame, display: true)
            cat.fade(to: 1)
            shadow.fade(to: 1)
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                self?.isAnimating = false
                self?.fitToContent() // anything that changed mid-animation
            }
        })

        installKeyMonitor()
        AppLogger.ui.info("Clipboard panel shown")
    }

    func hide() {
        guard panel.isVisible else { return }
        removeKeyMonitor()
        isAnimating = true
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.10
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
            cat.fade(to: 0)
            shadow.fade(to: 0)
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.cat.hide()
                self.shadow.hide()
                self.panel.orderOut(nil)
                self.panel.alphaValue = 1
                self.isAnimating = false
            }
        })
        AppLogger.ui.info("Clipboard panel hidden")
    }

    // MARK: Positioning (multi-monitor aware)

    private var contentHeight: CGFloat {
        PanelLayout.height(itemCount: viewModel.visibleItems.count, columns: viewModel.columns,
                           showsBanner: !accessibilityMonitor.isTrusted)
    }

    /// Sizing + placement. The screen is chosen by pointer location (never
    /// hardcoded to the primary display); the frame is computed by the pure
    /// `PanelPositioning` component.
    private func targetFrame() -> NSRect {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let screen else { return panel.frame }

        var visible = screen.visibleFrame
        // Keep the cat below the menu bar.
        if settings.showCat { visible.size.height -= CatCompanion.rise - PanelPositioning.defaultScreenMargin }
        let size = CGSize(width: min(PanelLayout.width, visible.width - 48),
                          height: min(contentHeight, visible.height - 24))
        let frame = PanelPositioning.frame(mouse: mouse, visibleFrame: visible, panelSize: size)
        // Runtime geometry trace — coordinates only, never clipboard content.
        AppLogger.ui.info("Popup geometry mouse=\(mouse.debugDescription, privacy: .public) screen=\(screen.localizedName, privacy: .public) visibleFrame=\(visible.debugDescription, privacy: .public) frame=\(frame.debugDescription, privacy: .public) items=\(self.viewModel.visibleItems.count, privacy: .public)")
        return frame
    }

    /// Resizes the visible panel to its content, keeping the top edge (and the
    /// cat sitting on it) where it is.
    private func fitToContent() {
        guard panel.isVisible, !isAnimating else { return }
        let current = panel.frame
        let bottom = (panel.screen ?? NSScreen.main)?.visibleFrame.minY ?? 0
        let height = contentHeight
        var top = current.maxY
        if top - height < bottom + PanelPositioning.defaultScreenMargin {
            // No room to grow downwards: move up only as far as needed.
            top = min(bottom + PanelPositioning.defaultScreenMargin + height,
                      (panel.screen?.visibleFrame.maxY ?? top) - (settings.showCat ? CatCompanion.rise : PanelPositioning.defaultScreenMargin))
        }
        let fitted = min(height, top - bottom - PanelPositioning.defaultScreenMargin)
        let frame = NSRect(x: current.minX, y: top - fitted, width: current.width, height: fitted)
        guard frame != current else { return }
        panel.setFrame(frame, display: true)
        cat.show()
    }

    // MARK: Keyboard handling

    private func installKeyMonitor() {
        guard monitors.local == nil else { return }
        monitors.local = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            guard Thread.isMainThread else { return event }
            // handleKeyDown returns nil when it CONSUMED the event (routed
            // action performed). That nil must be honored — coalescing it
            // back into the original event re-delivered every consumed
            // keystroke natively, so e.g. ⌘V pasted twice.
            return MainActor.assumeIsolated {
                self.handleKeyDown(event)
            }
        }
        monitors.global = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.hide()
            }
        }
    }

    private func removeKeyMonitor() {
        if let localKeyMonitor = monitors.local {
            NSEvent.removeMonitor(localKeyMonitor)
            monitors.local = nil
        }
        if let globalClickMonitor = monitors.global {
            NSEvent.removeMonitor(globalClickMonitor)
            monitors.global = nil
        }
    }

    private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
        guard panel.isVisible, panel.isKeyWindow else { return event }

        // ⌘, opens Settings, as everywhere on the Mac.
        if event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command,
           event.charactersIgnoringModifiers == "," {
            viewModel.onOpenSettings?()
            return nil
        }

        let searchIsFocused = isSearchFieldFocused()
        let action = PanelKeyboardRouter.action(
            forKeyCode: Int(event.keyCode),
            charactersIgnoringModifiers: event.charactersIgnoringModifiers,
            modifiers: event.modifierFlags,
            searchFocused: searchIsFocused,
            queryIsEmpty: viewModel.query.isEmpty,
            itemCount: viewModel.visibleItems.count
        )

        switch action {
        case .moveGrid(let direction):
            viewModel.move(direction)
            return nil
        case .pasteSelection:
            viewModel.pasteSelection()
            return nil
        case .clearQuery:
            viewModel.query = ""
            return nil
        case .dismiss:
            hide()
            return nil
        case .selectIndex(let index):
            viewModel.selectedIndex = index
            return nil
        case .page(let delta):
            viewModel.page(delta)
            return nil
        case .jumpToItem(let number):
            viewModel.selectVisibleItem(at: number)
            return nil
        case .deleteSelected:
            viewModel.deleteSelected()
            return nil
        case .routeEditCommand(let command):
            // The app is inactive while this non-activating panel is key, so
            // menu key equivalents never fire on their own. Route the standard
            // NSText action through the responder chain — the field editor then
            // performs the native edit (paste/copy/cut/select all).
            let charsBefore = viewModel.query.count
            let handled = NSApp.sendAction(command.selector, to: nil, from: nil)
            // Metadata only (selector name + counts) — never the text itself.
            AppLogger.ui.debug("Search key routing selector=\(NSStringFromSelector(command.selector), privacy: .public) handled=\(handled, privacy: .public) charsBefore=\(charsBefore, privacy: .public) charsAfter=\(self.viewModel.query.count, privacy: .public)")
            // Safety net: if nothing claimed the action, keep normal dispatch.
            return handled ? nil : event
        case .passThrough:
            return event
        }
    }

    private func isSearchFieldFocused() -> Bool {
        // The search field hosts the only editable text in the panel, so any
        // active text view here is its field editor. SwiftUI's text view does
        // not register itself like an NSSearchField field editor would, so a
        // delegate-based check is unreliable here.
        panel.firstResponder is NSTextView
    }

    // MARK: Diagnostics (CLIPY_DIAG=1 only)

    /// Routes a synthetic ⌘V keyDown through the production key handler so
    /// runtime verification can assert single-insertion behavior.
    func routeDiagnosticSearchPaste() {
        guard let event = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [.command],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: panel.windowNumber,
            context: nil,
            characters: "v",
            charactersIgnoringModifiers: "v",
            isARepeat: false,
            keyCode: 9) else {
            AppLogger.ui.error("Diag stage=diagKeyVFailed reason=eventCreationFailed")
            return
        }
        AppLogger.ui.info("Diag stage=diagKeyVDispatching")
        _ = handleKeyDown(event)
    }

    deinit {
        if let resignObserver {
            NotificationCenter.default.removeObserver(resignObserver)
        }
        if let local = monitors.local { NSEvent.removeMonitor(local) }
        if let global = monitors.global { NSEvent.removeMonitor(global) }
    }
}
