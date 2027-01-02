#if APPSTORE
import AppKit
import LocalAuthentication

/// Keeps the clips behind Touch ID or the Mac's password, if the user wants that.
@MainActor
final class ClipLock: ObservableObject {
    static let shared = ClipLock()
    static let waits: [(Int, String)] = [(0, "Every time"), (5, "After 5 minutes"), (60, "After 1 hour")]

    @Published private(set) var isOn = UserDefaults.standard.bool(forKey: "lockClips")
    /// How long the clips stay open after the panel was last used, in minutes.
    @Published var wait = UserDefaults.standard.object(forKey: "lockAfter") as? Int ?? 5 {
        didSet { UserDefaults.standard.set(wait, forKey: "lockAfter") }
    }
    /// A system dialog is up, and the panel has to wait for it.
    @Published private(set) var isAsking = false
    private var openUntil = Date.distantPast
    private var observers: [NSObjectProtocol] = []

    private init() {
        let lock: @Sendable (Notification) -> Void = { [weak self] _ in MainActor.assumeIsolated { self?.lockNow() } }
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main, using: lock))
        }
        observers.append(DistributedNotificationCenter.default().addObserver(
            forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main, using: lock))
    }

    var isLocked: Bool { isOn && Date() >= openUntil }

    /// Starts counting down once the panel closes.
    func panelClosed() {
        guard isOn, !isLocked else { return }
        openUntil = Date().addingTimeInterval(Double(wait) * 60)
    }

    func lockNow() { openUntil = .distantPast }

    var hasTouchID: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) }

    /// Asks for a fingerprint or, without Touch ID, for the Mac's password.
    func unlock() async -> Bool {
        guard isOn else { return true }
        guard await ask("open your clips") else { return false }
        openUntil = .distantFuture
        return true
    }

    /// Turning the lock off needs the same proof as opening it; turning it on
    /// makes sure the user can open it again.
    func set(_ on: Bool) async {
        guard on != isOn, await ask(on ? "lock your clips" : "stop locking your clips") else { return }
        isOn = on
        UserDefaults.standard.set(on, forKey: "lockClips")
        lockNow()
    }

    private func ask(_ reason: String) async -> Bool {
#if DEBUG
        if let answer = ProcessInfo.processInfo.environment["CLIPS_AUTH"] { return answer == "yes" }
#endif
        guard !isAsking else { return false }
        isAsking = true
        defer { isAsking = false }
        // macOS shows Touch ID if the Mac has it now, and the password if not.
        return (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
}
#endif
