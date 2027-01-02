#if APPSTORE
import AppKit
import SwiftUI

/// What stands between the user and their clips in the App Store version: the
/// lock, or paying once after the free week.
@MainActor
final class PanelGate: ObservableObject {
    enum Card: Equatable {
        case locked
        /// The trial is over, or (early) the user asked to pay before that.
        case pay(early: Bool)
        case thanks
    }

    static let height: CGFloat = 540
    static let bannerHeight: CGFloat = 54
    static let bannerGap: CGFloat = 12

    @Published private(set) var card: Card?
    /// A system dialog is up; the panel has to stay until it's answered.
    var isWaitingForMac: Bool { ClipLock.shared.isAsking || Shop.shared.activity == .working }
    /// Gives the panel the keyboard back after a system dialog.
    var onReturn: (() -> Void)?
    var window: () -> NSWindow? = { nil }
    /// Opens the panel on the payment card, from Settings.
    static var showOffer: () -> Void = {}
    var offersNext = false

    /// Works out what the panel opens with.
    func panelOpens() {
#if DEBUG
        switch ProcessInfo.processInfo.environment["CLIPS_CARD"] {
        case "thanks": card = .thanks
        case "early": card = .pay(early: true)
        default: break
        }
#endif
        Shop.shared.clearMessage()
        if offersNext { offer() }
        offersNext = false
        update()
    }

    /// The trial may end, or a purchase arrive from elsewhere, while the panel is open.
    func update() {
        if card == .thanks { return }
        switch Shop.shared.access {
        case .ended: card = .pay(early: false)
        case _ where ClipLock.shared.isLocked: card = .locked
        case .trial where card == .pay(early: true): break
        default: card = nil
        }
    }

    /// A locked or unpaid panel keeps its card while hidden, so the clips
    /// behind it aren't there for a moment when it opens again.
    func panelClosed() {
        ClipLock.shared.panelClosed()
        card = nil
        update()
    }

    func offer() { card = .pay(early: true) }
    func decline() { card = nil; update() }

    /// Asks as soon as a locked panel is open. After Cancel, the card's button asks again.
    func askToUnlock() { if card == .locked { unlock() } }

    func unlock() {
        guard !ClipLock.shared.isAsking else { return }
        Task {
            if await ClipLock.shared.unlock() { card = nil }
            update()
            onReturn?()
        }
    }

    func pay() {
        Task {
            if await Shop.shared.payOnce(in: window()) { card = .thanks }
            onReturn?()
        }
    }

    func restore() {
        Task {
            if await Shop.shared.restore() { card = .thanks }
            onReturn?()
        }
    }

    func openClips() { card = nil; update() }

    /// Return presses the card's blue button, except for paying.
    func pressReturn() {
        switch card {
        case .locked: unlock()
        case .thanks: openClips()
        default: break
        }
    }

    var pose: CatPose? {
        switch card {
        case .locked: return .sleep
        case .pay: return .loaf
        case .thanks: return .play
        case nil: return SettingsStore.shared.isPrivate ? .wash : nil
        }
    }
}

/// Blank tiles with a card in front.
struct PanelGateView: View {
    @ObservedObject var gate: PanelGate
    @ObservedObject private var shop = Shop.shared
    @Environment(\.colorScheme) private var colorScheme
    private var palette: Palette { colorScheme.palette }

    var body: some View {
        ZStack {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                ForEach(0..<12, id: \.self) { _ in
                    ClipTileBackground(radius: 18, tint: .hex(0x8C96AF), isSelected: false).frame(height: 164)
                }
            }
            .opacity(0.5)
            .accessibilityHidden(true)
            Group {
                switch gate.card {
                case .locked: locked
                case .pay(let early): pay(early: early)
                case .thanks: thanks
                case nil: EmptyView()
                }
            }
            .transition(.opacity)
        }
        .animation(.timingCurve(0.25, 1, 0.4, 1, duration: 0.32), value: gate.card)
    }

    private var locked: some View {
        let touch = ClipLock.shared.hasTouchID
        return card(width: 372, top: 34, side: 30, bottom: 30) {
            Glyph(art: .fingerprint, size: 52).foregroundStyle(.white).frame(width: 84, height: 84)
                .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(LinearGradient(stops: [
                    .init(color: .hex(0xFFCB3D), location: 0), .init(color: .hex(0xFB8A1C), location: 0.6), .init(color: .hex(0xF0640C), location: 1)
                ], startPoint: .topLeading, endPoint: .bottomTrailing)))
            heading("Your clips are locked").padding(.top, 22)
            BigButton(touch ? "Unlock with Touch ID" : "Unlock with Password…") { gate.unlock() }.padding(.top, 22)
        }
    }

    private func pay(early: Bool) -> some View {
        card(width: 388, top: 24, side: 32, bottom: 12) {
            AppMark(size: 72, radius: 17)
            heading(early ? "Keep \(Edition.name)" : "Your free trial has ended").padding(.top, 18)
            detail(early ? "Everything you have copied stays with you." : "Your clips are still on this Mac.\nOpen them again, for good.")
            if let price = shop.price {
                Text(price).font(.system(size: 50, weight: .bold)).kerning(-1).frame(height: 50).padding(.top, 20)
            }
            Text("One payment. No subscription, no account.").font(.system(size: 14)).foregroundStyle(palette.secondary)
                .padding(.top, shop.price == nil ? 20 : 8)
            BigButton("Pay Once", isBusy: shop.activity == .working) { gate.pay() }.padding(.top, 22)
            if case .message(let text) = shop.activity {
                HStack(spacing: 8) {
                    Glyph(art: .bang, size: 15).foregroundStyle(.white).frame(width: 20, height: 20).background(Circle().fill(Color.hex(0xD9531E)))
                    Text(text).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 12)
                .accessibilityElement(children: .combine)
            }
            HStack(spacing: 24) {
                Button("Restore Purchase") { gate.restore() }.buttonStyle(LinkStyle())
                if early { Button("Not now") { gate.decline() }.buttonStyle(LinkStyle()) }
            }
            .frame(height: 36)
            .padding(.top, 8)
            .disabled(shop.activity == .working)
        }
        .task { await shop.loadProducts() }
    }

    private var thanks: some View {
        card(width: 388, top: 34, side: 32, bottom: 32) {
            AppMark(size: 72, radius: 17)
            heading("\(Edition.name) is yours").padding(.top, 18)
            detail("Everything is unlocked, for good. Thank you.")
            BigButton("Open My Clips") { gate.openClips() }.padding(.top, 24)
        }
    }

    private func card<Content: View>(width: CGFloat, top: CGFloat, side: CGFloat, bottom: CGFloat, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0, content: content)
            .multilineTextAlignment(.center)
            .padding(EdgeInsets(top: top, leading: side, bottom: bottom, trailing: side))
            .frame(width: width)
            .background {
                RoundedRectangle(cornerRadius: 30, style: .circular).fill(colorScheme == .dark ? Color.hex(0x262731, 0.95) : .white.opacity(0.9))
                    .overlay(GlassRim(radius: 30))
                    .background(CastShadow(radius: 30, color: .hex(0x080E22, 0.36), blur: 26, spread: -12, y: 24))
            }
            .accessibilityElement(children: .contain)
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.system(size: 26, weight: .semibold)).kerning(0.5).accessibilityAddTraits(.isHeader)
    }

    private func detail(_ text: String) -> some View {
        Text(text).font(.system(size: 15)).lineSpacing(3).foregroundStyle(palette.secondary)
            .fixedSize(horizontal: false, vertical: true).padding(.top, 10).padding(.bottom, 1)
    }
}

/// The card's wide blue button.
private struct BigButton: View {
    let label: String
    var isBusy = false
    let action: () -> Void

    init(_ label: String, isBusy: Bool = false, action: @escaping () -> Void) {
        self.label = label
        self.isBusy = isBusy
        self.action = action
    }

    private struct Style: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity).frame(height: 44)
                .background(ControlBackground(radius: 22, fill: Palette.primary))
                .contentShape(Capsule())
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
        }
    }

    var body: some View {
        Button(action: action) {
            if isBusy { HStack(spacing: 10) { Spinner(); Text("Waiting for the App Store…") } } else { Text(label) }
        }
        .buttonStyle(Style())
        .disabled(isBusy)
    }
}

/// The rows above the clips: no access, Private mode, and the trial's last days.
struct PanelBanners: View {
    @ObservedObject var settings: SettingsStore
    @ObservedObject var gate: PanelGate
    @ObservedObject private var shop = Shop.shared
    @Environment(\.colorScheme) private var colorScheme

    @MainActor static func count(_ settings: SettingsStore) -> Int {
        (ClipboardAccess.state == .blocked ? 1 : 0) + (settings.isPrivate ? 1 : 0) + (reminder == nil ? 0 : 1)
    }

    @MainActor private static var reminder: String? {
        if case .trial(let end) = Shop.shared.access { return Shop.reminder(until: end, now: Date()) }
        return nil
    }

    var body: some View {
        VStack(spacing: PanelGate.bannerGap) {
            if ClipboardAccess.state == .blocked {
                row(.clipboardCard, GuideTint.orange, "\(Edition.name) can’t save what you copy.", "Your Mac is set to ask or deny.") {
                    Button("Allow…") { ClipboardAccess.openSettings() }.buttonStyle(BannerButtonStyle())
                }
            }
            if settings.isPrivate {
                row(.hidden, GuideTint.purple, "Private mode.", "Nothing you copy is being saved.") {
                    TimelineView(.periodic(from: .now, by: 1)) { timeline in
                        if let left = PrivateMode.left(settings.privateUntil, at: timeline.date) {
                            Text("\(left) left").font(.system(size: 14).monospacedDigit()).foregroundStyle(colorScheme.palette.secondary)
                        }
                    }
                    Button("Turn off") { settings.privateUntil = nil }.buttonStyle(BannerButtonStyle())
                }
            }
            if let left = Self.reminder {
                row(.clock, GuideTint.gold, left, left == "Last day" ? "of your free trial." : "in your free trial.") {
                    Button("Pay Once") { gate.offer() }.buttonStyle(BannerButtonStyle())
                }
            }
        }
        .padding(.bottom, Self.count(settings) > 0 ? PanelGate.bannerGap : 0)
    }

    private func row<Control: View>(_ art: Glyph.Art, _ fill: [Color], _ bold: String, _ text: String, @ViewBuilder _ control: () -> Control) -> some View {
        HStack(spacing: 12) {
            BadgeIcon(art: art, fill: fill, size: 30, radius: 9, glyph: 18)
            (Text(bold).fontWeight(.semibold) + Text(" " + text)).font(.system(size: 15))
            Spacer(minLength: 8)
            control()
        }
        .padding(.leading, 14).padding(.trailing, 12)
        .frame(height: PanelGate.bannerHeight)
        .background(TileBackground(radius: 18))
        .accessibilityElement(children: .contain)
    }

    private struct BannerButtonStyle: ButtonStyle {
        @Environment(\.colorScheme) private var colorScheme
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.font(.system(size: 14, weight: .medium)).foregroundStyle(colorScheme.palette.ink)
                .padding(.horizontal, 16).frame(height: 32)
                .background(ControlBackground(radius: 16)).contentShape(Capsule())
                .scaleEffect(configuration.isPressed ? 0.95 : 1)
        }
    }
}

/// Private mode's choices and its countdown.
enum PrivateMode {
    static let choices: [(title: String, minutes: Double?)] = [("15 minutes", 15), ("1 hour", 60), ("Until I turn it back on", nil)]

    static func end(after minutes: Double?) -> Date { minutes.map { Date().addingTimeInterval($0 * 60) } ?? .distantFuture }

    /// "42:18", or nil if it has no end.
    static func left(_ until: Date?, at now: Date = Date()) -> String? {
        guard let until, until != .distantFuture else { return nil }
        let seconds = max(0, Int(until.timeIntervalSince(now).rounded(.up)))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}
#endif
