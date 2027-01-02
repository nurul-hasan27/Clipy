#if APPSTORE
import AppKit
import StoreKit

/// The free trial and the one-time purchase. Both are App Store purchases, so
/// the App Store remembers them and the app needs no account or server. The
/// trial is the free one Apple asks for in guideline 3.1.1.
@MainActor
final class Shop: ObservableObject {
    static let shared = Shop()

    static let trialID = "com.nurulhasan.clipurr.trial"
    static let unlockID = "com.nurulhasan.clipurr.unlock"
    nonisolated static let trialDays = 7
    nonisolated private static let day: TimeInterval = 86_400

    enum Access: Equatable {
        /// The App Store hasn't answered yet.
        case checking
        /// Neither tried nor bought.
        case new
        case trial(until: Date)
        case ended
        case owned

        /// Whether clips are saved and can be opened.
        var isOpen: Bool {
            switch self {
            case .trial, .owned: return true
            case .checking, .new, .ended: return false
            }
        }
    }

    enum Activity: Equatable {
        case idle, working
        case message(String)
    }

    @Published private(set) var access = Access.checking
    @Published private(set) var activity = Activity.idle
    /// The price in the buyer's currency, from the App Store.
    @Published private(set) var price: String?

    private var products: [String: Product] = [:]
    private var updates: Task<Void, Never>?
    private var expiry: Timer?
    /// Purchase dates the App Store has signed for, by product.
    private var purchased: [String: Date] = [:]

    /// Starts listening to the App Store. Call once, at launch.
    func start() async {
#if DEBUG
        if pretend() { return }
#endif
        updates?.cancel()
        updates = Task { [weak self] in
            for await update in Transaction.updates {
                if case .verified(let transaction) = update {
                    self?.note(transaction)
                    await transaction.finish()
                }
                await self?.refresh()
            }
        }
        await refresh()
        Task { await loadProducts() }
    }

    /// Reads what this Apple Account owns. Works offline: macOS keeps a copy.
    func refresh() async {
#if DEBUG
        if pretend() { return }
#endif
        // Asked per product: `currentEntitlements` can stay empty after a
        // purchase (seen on macOS 27.2), while `latest` has it at once.
        for id in [Self.trialID, Self.unlockID] {
            switch await Transaction.latest(for: id) {
            case .verified(let transaction): note(transaction)
            case .unverified(_, let error):
                AppLogger.store.error("Purchase not verified: \(id, privacy: .public) \(error.localizedDescription, privacy: .public)")
            case nil: break
            }
        }
        let trialStart = purchased[Self.trialID], owned = purchased[Self.unlockID] != nil
        set(Self.access(trialStart: trialStart, owned: owned, now: Date()))
    }

    private func note(_ transaction: Transaction) {
        // A refund or a shared purchase that was taken back ends it.
        purchased[transaction.productID] = transaction.revocationDate == nil ? transaction.originalPurchaseDate : nil
    }

    nonisolated static func access(trialStart: Date?, owned: Bool, now: Date) -> Access {
        if owned { return .owned }
        guard let trialStart else { return .new }
        let end = trialStart.addingTimeInterval(Double(trialDays) * day)
        return now < end ? .trial(until: end) : .ended
    }

    /// Whole days left. From day 6 the panel shows a reminder; nil before that.
    nonisolated static func reminder(until end: Date, now: Date) -> String? {
        let left = end.timeIntervalSince(now) / day
        guard left > 0, left <= 2 else { return nil }
        return left > 1 ? "1 day left" : "Last day"
    }

    private func set(_ next: Access) {
        if next != access { access = next }
        expiry?.invalidate()
        guard case .trial(let end) = next else { return }
        expiry = Timer.scheduledTimer(withTimeInterval: max(1, end.timeIntervalSinceNow + 1), repeats: false) { [weak self] _ in
            Task { await self?.refresh() }
        }
    }

    func clearMessage() {
#if DEBUG
        if !isPractice, pretend() { return }
#endif
        if activity != .working { activity = .idle }
    }

    // MARK: Buying

    /// Starts the 7 days. True once they run (or the app turns out to be bought).
    func startTrial(in window: NSWindow?) async -> Bool {
        await buy(Self.trialID, in: window, failure: "The App Store didn’t answer. Check your connection and try again.")
        return access.isOpen
    }

    func payOnce(in window: NSWindow?) async -> Bool {
        await buy(Self.unlockID, in: window, failure: "The purchase didn’t go through. Try again.")
        return access == .owned
    }

    /// Looks for an earlier purchase with the App Store.
    func restore() async -> Bool {
        guard activity != .working else { return false }
        activity = .working
#if DEBUG
        if isPractice { activity = access == .owned ? .idle : .message("No earlier purchase found."); return access == .owned }
#endif
        do {
            try await AppStore.sync()
            await refresh()
            activity = access == .owned ? .idle : .message("No earlier purchase found.")
        } catch StoreKitError.userCancelled {
            activity = .idle
        } catch {
            AppLogger.store.error("Restore failed: \(error.localizedDescription, privacy: .public)")
            activity = .message("The App Store didn’t answer. Try again.")
        }
        return access == .owned
    }

    private func buy(_ id: String, in window: NSWindow?, failure: String) async {
        guard activity != .working else { return }
        activity = .working
#if DEBUG
        if isPractice { practiceBuy(id); return }
#endif
        if products[id] == nil { await loadProducts() }
        guard let product = products[id] else { activity = .message(failure); return }
        do {
            let result: Product.PurchaseResult
            if #available(macOS 15.2, *), let window {
                result = try await product.purchase(confirmIn: window)
            } else {
                result = try await product.purchase()
            }
            switch result {
            case .success(.verified(let transaction)):
                note(transaction)
                await transaction.finish()
                await refresh()
                activity = .idle
            case .success(.unverified): activity = .message(failure)
            case .pending: activity = .message("Waiting for approval. Clipurr opens once it’s approved.")
            case .userCancelled: activity = .idle
            @unknown default: activity = .idle
            }
        } catch StoreKitError.userCancelled {
            activity = .idle
        } catch {
            AppLogger.store.error("Purchase failed: \(error.localizedDescription, privacy: .public)")
            activity = .message(failure)
        }
    }

    func loadProducts() async {
#if DEBUG
        if isPractice || ProcessInfo.processInfo.environment["CLIPS_SHOP"] != nil { return } // keeps the made-up price
#endif
        guard products.count < 2, let found = try? await Product.products(for: [Self.trialID, Self.unlockID]) else { return }
        for product in found { products[product.id] = product }
        price = products[Self.unlockID]?.displayPrice
    }

#if DEBUG
    /// The copy for trying things out, before the App Store knows the app:
    /// every step works, and no money moves. Never in a Release build.
    var isPractice: Bool {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return false } // tests use Apple's test store
        if ProcessInfo.processInfo.environment["CLIPS_PRACTICE"] != nil { UserDefaults.standard.set(true, forKey: "practiceShop") }
        return UserDefaults.standard.bool(forKey: "practiceShop")
    }

    /// Moves the practice trial: nil starts over, otherwise it began that many days ago.
    func practice(daysAgo: Double?) {
        UserDefaults.standard.set(false, forKey: "practiceOwned")
        UserDefaults.standard.set(daysAgo.map { Date().addingTimeInterval(-$0 * Self.day) }, forKey: "practiceTrial")
        _ = pretend()
    }

    private func practiceBuy(_ id: String) {
        let alert = NSAlert(), trial = id == Self.trialID
        alert.messageText = trial ? "Practice: start the free trial?" : "Practice: pay $1.99 once?"
        alert.informativeText = "This stands in for Apple's payment window. No money is charged."
        alert.addButton(withTitle: trial ? "Start" : "Pay")
        alert.addButton(withTitle: "Cancel")
        alert.window.level = .popUpMenu // in front of the clips
        let agreed = ProcessInfo.processInfo.environment["CLIPS_ANSWER"].map { $0 == "yes" } ?? (alert.runModal() == .alertFirstButtonReturn)
        if agreed, trial { UserDefaults.standard.set(Date(), forKey: "practiceTrial") }
        if agreed, !trial { UserDefaults.standard.set(true, forKey: "practiceOwned") }
        activity = .idle
        _ = pretend()
    }

    /// Testing: CLIPS_SHOP shows a state without the App Store.
    private func pretend() -> Bool {
        if isPractice {
            price = "$1.99"
            let defaults = UserDefaults.standard
            set(Self.access(trialStart: defaults.object(forKey: "practiceTrial") as? Date, owned: defaults.bool(forKey: "practiceOwned"), now: Date()))
            return true
        }
        guard let wanted = ProcessInfo.processInfo.environment["CLIPS_SHOP"] else { return false }
        price = ProcessInfo.processInfo.environment["CLIPS_PRICE"] ?? "$1.99"
        switch wanted {
        case "new": set(.new)
        case "trial": set(.trial(until: Date().addingTimeInterval(5.5 * Self.day)))
        case "remind": set(.trial(until: Date().addingTimeInterval(1.5 * Self.day)))
        case "soon": set(.trial(until: Date().addingTimeInterval(6))); setenv("CLIPS_SHOP", "ended", 1)
        case "ended": set(.ended)
        case "buying": set(.ended); activity = .working
        case "failed": set(.ended); activity = .message("The purchase didn’t go through. Try again.")
        default: set(.owned)
        }
        return true
    }
#endif
}
#endif
