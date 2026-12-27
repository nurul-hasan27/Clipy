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

    init(settings: SettingsStore, onClearHistory: @escaping () -> Void, onRecordingShortcut: @escaping (Bool) -> Void) {
        self.settings = settings
        window = GlassWindow(size: NSSize(width: SettingsView.width, height: SettingsCategory.general.height))
        window.title = "Clipy Settings"
        cat = CatCompanion(host: window, settings: settings)
        window.onClose = { [weak self] in self?.close() }

        let hosting = NSHostingView(rootView: SettingsView(
            settings: settings,
            onClose: { [weak self] in self?.close() },
            onSelect: { [weak self] in self?.resize(to: $0.height) },
            onClearHistory: onClearHistory,
            onRecordingShortcut: onRecordingShortcut))
        hosting.sizingOptions = []
        window.contentView = hosting
    }

    func show() {
        if !window.isVisible {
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
    }

    /// Pages differ in height; the top edge stays put.
    private func resize(to height: CGFloat) {
        var frame = window.frame
        frame.origin.y += frame.height - height
        frame.size.height = height
        window.setFrame(frame, display: true, animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }
}
