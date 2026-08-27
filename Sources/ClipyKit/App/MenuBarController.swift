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
/// About Clipy / Pause Monitoring / Clear History / Quit Clipy live in
/// Settings → Maintenance instead.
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
            button.setAccessibilityLabel("Clipy clipboard history")
        }
        statusItem = item
        rebuildMenu()
    }

    func refresh() {
        if let button = statusItem?.button {
            button.image = Self.statusImage(paused: !settings.monitoringEnabled)
        }
        rebuildMenu()
    }

    private static func statusImage(paused: Bool) -> NSImage? {
        let name = paused ? "pause.circle" : "list.clipboard"
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "Clipy")
        image?.isTemplate = true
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

        statusItem?.menu = menu
    }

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
