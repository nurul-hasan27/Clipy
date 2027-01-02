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

    enum CatCoatChoice: String, CaseIterable {
        case auto, black, cream

        func resolved(dark: Bool) -> CatCoat {
            switch self {
            case .auto: return dark ? .cream : .black
            case .black: return .black
            case .cream: return .cream
            }
        }
    }

    static let historyLimitOptions = [50, 100, 250, 500, 1000]
    static let retentionOptions: [(label: String, days: Int?)] = [
        ("Do not delete", nil), ("1 day", 1), ("1 week", 7), ("1 month", 30), ("3 months", 90)
    ]

    // MARK: Published settings

    @Published var launchAtLogin: Bool { didSet { syncLaunchAtLogin() } }
    @Published var historyLimit: Int { didSet { defaults.set(historyLimit, forKey: "historyLimit") } }
    @Published var appearance: Appearance { didSet { applyAppearance(); defaults.set(appearance.rawValue, forKey: "appearance") } }
    /// Finds the words in pictures, for search (App Store version).
    @Published var readsPictures: Bool { didSet { defaults.set(readsPictures, forKey: "readsPictures") } }
    @Published var monitoringEnabled: Bool { didSet { defaults.set(monitoringEnabled, forKey: "monitoringEnabled") } }
    @Published var retentionDays: Int? { didSet { defaults.set(retentionDays ?? 0, forKey: "retentionDays") } }
    @Published var excludedApps: [String] { didSet { defaults.set(excludedApps, forKey: "excludedApps") } }
    @Published var hotkey: GlobalHotkeyManager.Shortcut { didSet {
        if let data = try? JSONEncoder().encode(hotkey) {
            defaults.set(data, forKey: "hotkey")
        }
    } }
    /// Private mode: nothing is saved until then. `distantFuture` means until it's turned off.
    @Published var privateUntil: Date? { didSet { defaults.set(privateUntil, forKey: "privateUntil") } }
    var isPrivate: Bool { privateUntil.map { $0 > Date() } ?? false }

    /// Whether the setup guide was finished in this install of the app. Putting
    /// a new copy in Applications makes it false again.
    @Published var hasCompletedWelcome: Bool { didSet {
        defaults.set(hasCompletedWelcome, forKey: "hasCompletedWelcome")
        defaults.set(installDate, forKey: "welcomeInstallDate")
    } }
    private let installDate: Date?

    /// When this copy of the app was put in its folder. Nil when macOS runs it
    /// from a temporary place, where the date says nothing about the install.
    nonisolated static func installDate(of bundle: URL = Bundle.main.bundleURL) -> Date? {
        guard !bundle.path.contains("/AppTranslocation/") else { return nil }
        return try? bundle.resourceValues(forKeys: [.addedToDirectoryDateKey]).addedToDirectoryDate
    }

    private static func guideFinished(_ defaults: UserDefaults, installDate: Date?) -> Bool {
        guard defaults.bool(forKey: "hasCompletedWelcome") else { return false }
        guard let installDate else { return true }
        guard let finished = defaults.object(forKey: "welcomeInstallDate") as? Date else { return false }
        return abs(finished.timeIntervalSince(installDate)) < 1
    }

    // MARK: The cat

    @Published var showCat: Bool { didSet { defaults.set(showCat, forKey: "showCat") } }
    @Published var catCoat: CatCoatChoice { didSet { defaults.set(catCoat.rawValue, forKey: "catCoat") } }
    @Published var catMode: CatMode { didSet { defaults.set(catMode.rawValue, forKey: "catMode") } }
    @Published var catFixedPose: CatPose { didSet { defaults.set(catFixedPose.rawValue, forKey: "catFixedPose") } }
    @Published var catSlots: [CatSlot] { didSet {
        if let data = try? JSONEncoder().encode(catSlots) { defaults.set(data, forKey: "catSlots") }
    } }
    /// The mood drawn for `CatMode.random`; never persisted.
    @Published private(set) var catRandomPose: CatPose
    private var previousRandomPose: CatPose?
    /// A mood being tried out in Settings; never persisted.
    @Published var catPreview: CatPose?

    func catPose(at date: Date = Date()) -> CatPose {
        if let catPreview { return catPreview }
        switch catMode {
        case .random: return catRandomPose
        case .clock: return CatClock.current(in: catSlots, at: CatClock.minute(of: date))?.pose ?? catFixedPose
        case .fixed: return catFixedPose
        }
    }

    func drawRandomCat() {
        var rng = SystemRandomNumberGenerator()
        let next = CatMoods.next(after: [previousRandomPose, catRandomPose].compactMap { $0 }, using: &rng)
        previousRandomPose = catRandomPose
        catRandomPose = next
    }

    /// Whether the user ever expressed a launch-at-login preference. New /
    /// no-preference users default to ON; existing preferences are preserved.
    private let hadStoredLaunchPreference: Bool

    init(defaults: UserDefaults = .standard, installDate: Date? = SettingsStore.installDate()) {
        self.defaults = defaults
        self.installDate = installDate

        let hotkeyData = defaults.data(forKey: "hotkey")
        let decodedHotkey = hotkeyData.flatMap { try? JSONDecoder().decode(GlobalHotkeyManager.Shortcut.self, from: $0) }
        self.hotkey = decodedHotkey ?? .default
        let storedLaunch = defaults.object(forKey: "launchAtLogin") as? Bool
        self.hadStoredLaunchPreference = (storedLaunch != nil)
        self.launchAtLogin = storedLaunch ?? !Edition.isAppStore // the App Store wants people asked first
        self.historyLimit = defaults.object(forKey: "historyLimit") as? Int ?? 250
        self.appearance = Appearance(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .system
        self.readsPictures = defaults.object(forKey: "readsPictures") as? Bool ?? true
        self.monitoringEnabled = defaults.object(forKey: "monitoringEnabled") as? Bool ?? true
        let retention = defaults.object(forKey: "retentionDays") as? Int ?? 0
        self.retentionDays = retention == 0 ? nil : retention
        self.privateUntil = (defaults.object(forKey: "privateUntil") as? Date).flatMap { $0 > Date() ? $0 : nil }
        self.excludedApps = defaults.stringArray(forKey: "excludedApps") ?? (Edition.isAppStore ? ["com.apple.Passwords"] : [])
        self.hasCompletedWelcome = Self.guideFinished(defaults, installDate: installDate)
        self.showCat = defaults.object(forKey: "showCat") as? Bool ?? true
        self.catCoat = CatCoatChoice(rawValue: defaults.string(forKey: "catCoat") ?? "") ?? .auto
        self.catMode = CatMode(rawValue: defaults.string(forKey: "catMode") ?? "") ?? .random
        var rng = SystemRandomNumberGenerator()
        self.catRandomPose = CatMoods.next(after: [], using: &rng)
        self.catFixedPose = CatPose(rawValue: defaults.string(forKey: "catFixedPose") ?? "") ?? .sleep
        let slots = defaults.data(forKey: "catSlots").flatMap { try? JSONDecoder().decode([CatSlot].self, from: $0) } ?? []
        self.catSlots = slots.isEmpty ? CatClock.defaultSlots : slots
    }

    /// Called once at app start: adopts the launch-at-login default (ON) for
    /// first-run users by registering with SMAppService and persisting the
    /// adopted preference. Users with an existing preference are untouched —
    /// their registration is already whatever they chose.
    func applyInitialLaunchAtLogin() {
        guard !Edition.isAppStore, !hadStoredLaunchPreference else { return }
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
