import Foundation
import AppKit
import Combine
import ServiceManagement

/// Central settings store backed by UserDefaults.
@MainActor
final class SettingsStore: ObservableObject {

    static let shared = SettingsStore()

    private let defaults: UserDefaults

    enum Appearance: String, CaseIterable, Codable {
        case system, light, dark
    }

    static let historyLimitOptions = [50, 100, 250, 500, 1000]
    static let retentionOptions: [(label: String, days: Int?)] = [
        ("Forever", nil), ("1 week", 7), ("1 month", 30), ("3 months", 90)
    ]

    // MARK: Published settings

    @Published var launchAtLogin: Bool { didSet { syncLaunchAtLogin() } }
    @Published var historyLimit: Int { didSet { defaults.set(historyLimit, forKey: "historyLimit") } }
    @Published var appearance: Appearance { didSet { applyAppearance(); defaults.set(appearance.rawValue, forKey: "appearance") } }
    @Published var monitoringEnabled: Bool { didSet { defaults.set(monitoringEnabled, forKey: "monitoringEnabled") } }
    @Published var pasteAfterSelection: Bool { didSet { defaults.set(pasteAfterSelection, forKey: "pasteAfterSelection") } }
    @Published var restoreClipboardAfterPaste: Bool { didSet { defaults.set(restoreClipboardAfterPaste, forKey: "restoreClipboardAfterPaste") } }
    @Published var retentionDays: Int? { didSet { defaults.set(retentionDays ?? 0, forKey: "retentionDays") } }
    @Published var excludedApps: [String] { didSet { defaults.set(excludedApps, forKey: "excludedApps") } }
    @Published var hotkey: GlobalHotkeyManager.Shortcut { didSet {
        if let data = try? JSONEncoder().encode(hotkey) {
            defaults.set(data, forKey: "hotkey")
        }
    } }
    @Published var hasCompletedWelcome: Bool { didSet { defaults.set(hasCompletedWelcome, forKey: "hasCompletedWelcome") } }

    /// Whether the user ever expressed a launch-at-login preference. New /
    /// no-preference users default to ON; existing preferences are preserved.
    private let hadStoredLaunchPreference: Bool

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        let hotkeyData = defaults.data(forKey: "hotkey")
        let decodedHotkey = hotkeyData.flatMap { try? JSONDecoder().decode(GlobalHotkeyManager.Shortcut.self, from: $0) }
        self.hotkey = decodedHotkey ?? .default
        let storedLaunch = defaults.object(forKey: "launchAtLogin") as? Bool
        self.hadStoredLaunchPreference = (storedLaunch != nil)
        self.launchAtLogin = storedLaunch ?? true // default ON for new users
        self.historyLimit = defaults.object(forKey: "historyLimit") as? Int ?? 250
        self.appearance = Appearance(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .system
        self.monitoringEnabled = defaults.object(forKey: "monitoringEnabled") as? Bool ?? true
        self.pasteAfterSelection = defaults.object(forKey: "pasteAfterSelection") as? Bool ?? true
        self.restoreClipboardAfterPaste = defaults.object(forKey: "restoreClipboardAfterPaste") as? Bool ?? true
        let retention = defaults.object(forKey: "retentionDays") as? Int ?? 0
        self.retentionDays = retention == 0 ? nil : retention
        self.excludedApps = defaults.stringArray(forKey: "excludedApps") ?? []
        self.hasCompletedWelcome = defaults.bool(forKey: "hasCompletedWelcome")
    }

    /// Called once at app start: adopts the launch-at-login default (ON) for
    /// first-run users by registering with SMAppService and persisting the
    /// adopted preference. Users with an existing preference are untouched —
    /// their registration is already whatever they chose.
    func applyInitialLaunchAtLogin() {
        guard !hadStoredLaunchPreference else { return }
        defaults.set(launchAtLogin, forKey: "launchAtLogin")
        syncLaunchAtLogin()
    }

    func applyAppearance() {
        switch appearance {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    private func syncLaunchAtLogin() {
        do {
            if launchAtLogin {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                }
            }
        } catch {
            AppLogger.ui.error("Launch-at-login toggle failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    var launchAtLoginStatusIsStuck: Bool {
        SMAppService.mainApp.status == .requiresApproval
    }
}
