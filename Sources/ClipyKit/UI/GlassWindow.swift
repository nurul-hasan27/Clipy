import AppKit
import SwiftUI

/// Borderless window for Clipy's glass surfaces: movable by its background,
/// closed with Esc or ⌘W.
final class GlassWindow: NSWindow {
    static let corner: CGFloat = 28
    var onClose: (() -> Void)?
    private let radius: CGFloat
    private lazy var shadowBeneath = SoftShadow(host: self, radius: radius)

    init(size: NSSize, radius: CGFloat = corner) {
        self.radius = radius
        super.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    /// Opens with nothing focused, so no control wears a focus ring until the
    /// user presses Tab.
    override func makeKeyAndOrderFront(_ sender: Any?) {
        let opening = !isVisible
        super.makeKeyAndOrderFront(sender)
        shadowBeneath.show()
        guard opening else { return }
        DispatchQueue.main.async { [weak self] in self?.makeFirstResponder(nil) }
    }

    /// A closed window's views would go on drawing their cats. Waits a moment,
    /// because the click that closed the window is still being handled.
    func dropContent() {
        DispatchQueue.main.async { [self] in
            if !isVisible { contentView = nil }
        }
    }

    override func orderOut(_ sender: Any?) {
        shadowBeneath.hide()
        super.orderOut(sender)
    }

    override func cancelOperation(_ sender: Any?) { onClose?() }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command,
           event.charactersIgnoringModifiers == "w", let onClose {
            onClose()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// Hosts Settings in a glass window with the cat on top.
@MainActor
final class SettingsWindowController {
    private let window: GlassWindow
    private let cat: CatCompanion
    private let settings: SettingsStore
    private var makeContent: () -> NSView

    init(settings: SettingsStore, onClearHistory: @escaping () -> Void, onRecordingShortcut: @escaping (Bool) -> Void) {
        self.settings = settings
        window = GlassWindow(size: NSSize(width: SettingsView.width, height: SettingsCategory.general.height))
        window.title = "\(Edition.name) Settings"
        cat = CatCompanion(host: window, settings: settings)
        makeContent = { NSView() }
        window.onClose = { [weak self] in self?.close() }
        makeContent = { [weak self] in
            let hosting = NSHostingView(rootView: SettingsView(
                settings: settings,
                onClose: { self?.close() },
                onSelect: { self?.resize(to: $0.height) },
                onClearHistory: onClearHistory,
                onRecordingShortcut: onRecordingShortcut))
            hosting.sizingOptions = []
            return hosting
        }
    }

    func show() {
        if !window.isVisible {
            // A new window each time, so nothing in it runs while it's closed.
            window.contentView = makeContent()
            window.setContentSize(NSSize(width: SettingsView.width, height: SettingsCategory.general.height))
            window.center()
            let screen = (window.screen ?? NSScreen.main)?.visibleFrame ?? .zero
            // Leave room for the cat above.
            let top = min(window.frame.maxY, screen.maxY - CatCompanion.rise)
            window.setFrameTopLeftPoint(NSPoint(x: window.frame.minX, y: top))
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        cat.show()
    }

    private func close() {
        settings.catPreview = nil
        cat.hide()
        window.orderOut(nil)
        window.dropContent()
    }

    /// Pages differ in height; the top edge stays put.
    private func resize(to height: CGFloat) {
        var frame = window.frame
        frame.origin.y += frame.height - height
        frame.size.height = height
        window.setFrame(frame, display: true, animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }
}
