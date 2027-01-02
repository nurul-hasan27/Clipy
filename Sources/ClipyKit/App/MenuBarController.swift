import AppKit

/// Pure description of the status-item menu — extracted so the exact
/// structure stays unit-testable without NSStatusItem.
///
/// Final menu (deliberately minimal):
///   Screenshots        → opens the Clipy captures folder in Finder
///   ─────
///   Open Clipboard     ⌘⇧V
///   ─────
///   Settings…
///
/// About Clipy / Clear History / Quit Clipy live in Settings → Maintenance,
/// and pausing in Settings → Privacy, instead.
struct MenuStructure {
    struct Item {
        var title: String
        var keyEquivalent: String
        var modifierMask: NSEvent.ModifierFlags
        var isSeparator: Bool = false
    }

    static func items() -> [Item] {
        [
            Item(title: "Screenshots", keyEquivalent: "", modifierMask: []),
            Item(title: "", keyEquivalent: "", modifierMask: [], isSeparator: true),
            Item(title: "Open Clipboard", keyEquivalent: "v", modifierMask: [.command, .shift]),
            Item(title: "", keyEquivalent: "", modifierMask: [], isSeparator: true),
            Item(title: "Settings…", keyEquivalent: ",", modifierMask: []),
        ]
    }
}

/// Menu bar (status item) controller — the app's primary presence.
@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {

    private var statusItem: NSStatusItem?
    var onTogglePanel: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onOpenScreenshotsFolder: (() -> Void)?

    /// Whether clips are being saved; the icon shows a pause sign if not.
    var isSaving: () -> Bool = { true }

    private let settings: SettingsStore

    init(settings: SettingsStore) {
        self.settings = settings
        super.init()
    }

    func install() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = Self.statusImage(paused: false)
            button.setAccessibilityLabel("\(Edition.name) clipboard history")
        }
        statusItem = item
        rebuildMenu()
    }

    /// Where the icon sits on screen, if it is showing.
    var iconFrame: NSRect? { statusItem?.button?.window?.frame }

    func refresh() {
        if let button = statusItem?.button {
            button.image = Self.statusImage(paused: !isSaving())
        }
        rebuildMenu()
    }

    private static func statusImage(paused: Bool) -> NSImage? {
        if paused {
            let image = NSImage(systemSymbolName: "pause.circle", accessibilityDescription: "\(Edition.name), paused")
            image?.isTemplate = true
            return image
        }
        let art = Glyph.Art.clipboard
        let image = NSImage(size: art.box, flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.addPath(art.strokes.cgPath)
            ctx.setLineWidth(art.lineWidth)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.strokePath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "\(Edition.name)"
        return image
    }

    private func rebuildMenu() {
        let menu = NSMenu()
        menu.delegate = self

        for spec in MenuStructure.items() {
            if spec.isSeparator {
                menu.addItem(.separator())
                continue
            }
            let item = NSMenuItem(title: spec.title,
                                  action: #selector(menuAction(_:)),
                                  keyEquivalent: spec.keyEquivalent)
            item.keyEquivalentModifierMask = spec.modifierMask.isEmpty ? [] : spec.modifierMask
            item.target = self
            item.representedObject = spec.title
            menu.addItem(item)
        }

#if APPSTORE
        menu.insertItem(privateItem(), at: 3)
#if DEBUG
        if Shop.shared.isPractice {
            let practice = NSMenu()
            for (index, title) in ["First day", "Day 6, with the reminder", "After day 7, trial ended", "Start over, before the trial"].enumerated() {
                let entry = NSMenuItem(title: title, action: #selector(movePractice(_:)), keyEquivalent: "")
                entry.tag = index
                entry.target = self
                practice.addItem(entry)
            }
            let item = NSMenuItem(title: "Practice: Jump To", action: nil, keyEquivalent: "")
            item.submenu = practice
            menu.insertItem(item, at: 4)
        }
#endif
#endif
        statusItem?.menu = menu
    }

#if APPSTORE
    // MARK: Private mode

    private func privateItem() -> NSMenuItem {
        let item = NSMenuItem(title: "Private Mode", action: nil, keyEquivalent: "")
        let choices = NSMenu()
        if settings.isPrivate {
            if let left = PrivateMode.left(settings.privateUntil) { choices.addItem(NSMenuItem(title: "\(left) left", action: nil, keyEquivalent: "")) }
            let off = NSMenuItem(title: "Turn Off", action: #selector(stopPrivateMode), keyEquivalent: "")
            off.target = self
            choices.addItem(off)
            item.state = .on
        } else {
            for (index, choice) in PrivateMode.choices.enumerated() {
                let entry = NSMenuItem(title: choice.title, action: #selector(startPrivateMode(_:)), keyEquivalent: "")
                entry.target = self
                entry.tag = index
                choices.addItem(entry)
            }
        }
        item.submenu = choices
        return item
    }

    /// The time left is worked out each time the menu opens.
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let index = menu.items.firstIndex(where: { $0.title == "Private Mode" }) else { return }
        menu.removeItem(at: index)
        menu.insertItem(privateItem(), at: index)
    }

    @objc private func startPrivateMode(_ sender: NSMenuItem) {
        settings.privateUntil = PrivateMode.end(after: PrivateMode.choices[sender.tag].minutes)
    }

#if DEBUG
    @objc private func movePractice(_ sender: NSMenuItem) { Shop.shared.practice(daysAgo: [0, 5.5, 7.1, nil][sender.tag]) }
#endif

    @objc private func stopPrivateMode() { settings.privateUntil = nil }
#endif

    // MARK: Actions

    @objc private func menuAction(_ sender: NSMenuItem) {
        switch sender.title {
        case "Screenshots":
            onOpenScreenshotsFolder?()
        case "Open Clipboard":
            onTogglePanel?()
        case "Settings…":
            onOpenSettings?()
        default:
            break
        }
    }
}
