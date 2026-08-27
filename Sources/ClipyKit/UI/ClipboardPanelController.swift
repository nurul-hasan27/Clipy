import AppKit
import SwiftUI

/// Borderless, non-activating floating panel that hosts the clipboard history UI.
final class ClipboardPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor
final class ClipboardPanelController {

    private let panel: ClipboardPanel
    private let viewModel: ClipboardPanelViewModel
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

    init(viewModel: ClipboardPanelViewModel, store: ClipboardStore) {
        self.viewModel = viewModel

        panel = ClipboardPanel(
            contentRect: NSRect(x: 0, y: 0, width: 780, height: 520),
            styleMask: [.borderless, .nonactivatingPanel, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.hasShadow = true
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.appearance = nil

        let hostingView = NSHostingView(rootView: ClipboardHistoryView(
            viewModel: viewModel,
            store: store,
            accessibility: accessibilityMonitor,
            showToken: 0
        ))
        hostingView.autoresizingMask = [.width, .height]
        hostingView.sizingOptions = []
        panel.contentView = hostingView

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
                accessibility: accessibilityMonitor,
                showToken: showToken
            )
        }

        positionPanel()
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        panel.makeKey()

        // Deterministic next-tick check: did anything move the panel after
        // presentation? (Scheduling, not a delay — runs once on the main queue.)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let content = self.panel.contentView
            AppLogger.ui.info("Popup geometry afterShow frame=\(self.panel.frame.debugDescription, privacy: .public) contentBounds=\(content?.bounds.debugDescription ?? "nil", privacy: .public) isKey=\(self.panel.isKeyWindow, privacy: .public)")
        }

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.14
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                self?.isAnimating = false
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
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.panel.orderOut(nil)
                self.panel.alphaValue = 1
                self.isAnimating = false
            }
        })
        AppLogger.ui.info("Clipboard panel hidden")
    }

    // MARK: Positioning (multi-monitor aware)

    /// Sizing + placement. The screen is chosen by pointer location (never
    /// hardcoded to the primary display); the frame is computed by the pure
    /// `PanelPositioning` component and applied atomically.
    private func positionPanel() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let screen else { return }

        let visible = screen.visibleFrame
        let width = min(780, visible.width - 48)
        let rows = CGFloat((viewModel.visibleItems.count + max(viewModel.columns, 1) - 1) / max(viewModel.columns, 1))
        let gridHeight = min(rows, 2.6) * (168 + 12) + 12
        let chrome: CGFloat = 118 // header + filters + footer + padding
        let height = min(max(gridHeight + chrome, 300), visible.height - 60)

        let frameBefore = panel.frame
        let frame = PanelPositioning.frame(mouse: mouse,
                                           visibleFrame: visible,
                                           panelSize: CGSize(width: width, height: height))
        panel.setFrame(frame, display: true)
        // Runtime geometry trace — coordinates only, never clipboard content.
        AppLogger.ui.info("Popup positioning mouse=\(mouse.debugDescription, privacy: .public) screen=\(screen.localizedName, privacy: .public) screenFrame=\(screen.frame.debugDescription, privacy: .public) visibleFrame=\(visible.debugDescription, privacy: .public)")
        AppLogger.ui.info("Popup geometry frameBefore=\(frameBefore.debugDescription, privacy: .public) calculatedFrame=\(frame.debugDescription, privacy: .public) size=\(CGSize(width: width, height: height).debugDescription, privacy: .public) items=\(self.viewModel.visibleItems.count, privacy: .public) columns=\(self.viewModel.columns, privacy: .public)")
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
