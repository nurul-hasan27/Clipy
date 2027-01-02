#if APPSTORE
import AppKit
import SwiftUI

/// What the App Store version's first-launch guide shows, and when it moves on.
@MainActor
final class StoreGuide: ObservableObject {
    enum Step: CaseIterable {
        case hello, privacy, clipboard, paste, screenshots, tryIt, check, trial, end

        var pose: CatPose {
            switch self {
            case .hello, .tryIt: return .stretch
            case .privacy, .clipboard, .paste, .end: return .loaf
            case .screenshots: return .wash
            case .check: return .play
            case .trial: return .sleep
            }
        }

        /// These two pages have a cat of their own.
        var hidesCat: Bool { self == .hello || self == .trial }
    }

    enum Move: Int { case copy, open, pick, press, landed }

    /// What the guide asks the Mac. Replaced in tests.
    struct Mac {
        var savesClips: @MainActor () -> Bool = { ClipboardAccess.state == .allowed }
        var mayPaste: @MainActor () -> Bool = { Edition.canPaste }
        var hasFolder: @MainActor () -> Bool = { ScreenshotFolder.shared.url != nil }
        var isOpen: @MainActor () -> Bool = { Shop.shared.access.isOpen }
        var needsTrial: @MainActor () -> Bool = { Shop.shared.access == .new || Shop.shared.access == .checking }
        var offersPasting = true
        var tick = 1.3
        var patience: TimeInterval = 8
    }

    let steps: [Step]
    @Published private(set) var step: Step
    @Published private(set) var savesClips: Bool
    @Published private(set) var mayPaste: Bool
    @Published private(set) var hasFolder: Bool
    /// "Paste it for me" (true), "I'll press ⌘V" (false), or not chosen yet.
    @Published private(set) var wantsPasting: Bool?
    /// System Settings was opened for pasting, so the page shows what to do there.
    @Published private(set) var isWaiting = false
    /// Nothing has changed for a while. macOS sometimes tells a running app late.
    @Published private(set) var isTakingLong = false
    private var waitingSince: Date?
    @Published private(set) var move = Move.copy

    var onStep: ((Step) -> Void)?
    var onOpenClipboard: (() -> Void)?
    var onOpenPasting: (() -> Void)?
    var onGranted: (() -> Void)?
    var onRestart: (() -> Void)?
    var onStartTrial: (() -> Void)?
    var onFinish: (() -> Void)?

    private let mac: Mac
    private var movingOn: Task<Void, Never>?

    init(mac: Mac = Mac(), wantsPasting: Bool? = nil) {
        self.mac = mac
        savesClips = mac.savesClips()
        mayPaste = mac.mayPaste()
        hasFolder = mac.hasFolder()
        self.wantsPasting = wantsPasting
        let asks = !mac.savesClips(), needsTrial = mac.needsTrial()
        steps = Step.allCases.filter {
            switch $0 {
            case .clipboard: return asks
            case .paste: return mac.offersPasting
            case .trial: return needsTrial
            default: return true
            }
        }
        step = .hello
    }

    var index: Int { steps.firstIndex(of: step) ?? 0 }

    func go(to next: Step) {
        // The last page is only for people whose trial runs, or who bought it.
        guard steps.contains(next), next != .end || !steps.contains(.trial) || mac.isOpen() else { return }
        movingOn?.cancel()
        if next == .paste { isWaiting = false; isTakingLong = false; waitingSince = nil }
        step = next
        onStep?(next)
    }

    func next() {
        if step == .trial, !mac.isOpen() { onStartTrial?(); return }
        guard index + 1 < steps.count else { onFinish?(); return }
        go(to: steps[index + 1])
    }

    func back() { if index > 0 { go(to: steps[index - 1]) } }

    /// The page asks for something that isn't done, and doesn't have to be.
    var isSkippable: Bool {
        switch step {
        case .clipboard: return !savesClips
        case .paste: return wantsPasting == nil || (wantsPasting == true && !mayPaste)
        case .screenshots: return !hasFolder
        case .tryIt: return move != .landed
        default: return false
        }
    }

    func choosePasting(_ automatic: Bool) {
        wantsPasting = automatic
        if !automatic { isWaiting = false }
        Edition.wantsPasting = automatic
    }

    func openPasting() {
        onOpenPasting?()
        isWaiting = true
        if waitingSince == nil { waitingSince = Date() }
    }

    /// Looks at the permissions again. When the one this page asks for has just
    /// been given, shows the tick for a moment, then moves on by itself.
    func refresh() {
        let before = isGranted
        if savesClips != mac.savesClips() { savesClips.toggle() }
        if mayPaste != mac.mayPaste() { mayPaste.toggle() }
        if hasFolder != mac.hasFolder() { hasFolder.toggle() }
        let isLate = isWaiting && !mayPaste && waitingSince.map { Date().timeIntervalSince($0) >= mac.patience } ?? false
        if isLate != isTakingLong { isTakingLong = isLate }
        guard !before, isGranted else { return }
        onGranted?()
        let page = step
        movingOn?.cancel()
        movingOn = Task { [weak self, mac] in
            try? await Task.sleep(nanoseconds: UInt64(mac.tick * 1_000_000_000))
            guard !Task.isCancelled, let self, self.step == page else { return }
            self.next()
        }
    }

    private var isGranted: Bool {
        switch step {
        case .clipboard: return savesClips
        case .paste: return wantsPasting == true && mayPaste
        case .screenshots: return hasFolder
        default: return false
        }
    }

    // MARK: Try it once

    static let sample = "Hello from Clipurr"
    var pastesItself: Bool { wantsPasting == true && mayPaste }

    func advance(from expected: Move) {
        guard step == .tryIt, move == expected else { return }
        switch expected {
        case .copy: move = .open
        case .open: move = .pick
        case .pick: move = pastesItself ? .landed : .press
        case .press: move = .landed
        case .landed: break
        }
    }

    /// The global shortcut was pressed. Returns whether the guide used it.
    func shortcutPressed() -> Bool {
        guard step == .tryIt, move == .open || move == .copy else { return true }
        advance(from: .open)
        return true
    }
}

/// The guide's pages, sliding sideways inside one glass window.
struct StoreGuideView: View {
    static let size = CGSize(width: 640, height: 484)
    static let corner: CGFloat = 30

    @ObservedObject var guide: StoreGuide
    @ObservedObject var settings: SettingsStore
    @ObservedObject var shop: Shop
    @ObservedObject private var folder = ScreenshotFolder.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var palette: Palette { colorScheme.palette }
    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        GeometryReader { window in
            // The window shrinks into the menu bar at the end; its content scales along.
            content
                .frame(width: Self.size.width, height: Self.size.height)
                .scaleEffect(window.size.width / Self.size.width, anchor: .topLeading)
        }
        .background(GlassBackground(radius: Self.corner))
        .foregroundStyle(palette.ink)
        .ignoresSafeArea()
    }

    private var content: some View {
        ZStack(alignment: .bottom) {
            HStack(alignment: .top, spacing: 0) {
                ForEach(guide.steps, id: \.self) { step in page(step) }
            }
            .frame(width: Self.size.width, height: Self.size.height - 64, alignment: .topLeading)
            .offset(x: -Self.size.width * CGFloat(guide.index))
            .animation(reduceMotion ? nil : .timingCurve(0.3, 1.08, 0.4, 1, duration: 0.6), value: guide.step)
            .frame(maxHeight: .infinity, alignment: .top)
            .clipped()
            footer.padding(.horizontal, 20).padding(.bottom, 18)
        }
    }

    private func page(_ step: StoreGuide.Step) -> some View {
        let isCurrent = guide.step == step
        return VStack(spacing: 0) {
            switch step {
            case .hello: hello
            case .privacy: privacy
            case .clipboard: clipboard
            case .paste: paste
            case .screenshots: screenshots
            case .tryIt: tryIt
            case .check: check
            case .trial: trial
            case .end: end
            }
        }
        .multilineTextAlignment(.center)
        .padding(.top, Self.top(step))
        .padding(.horizontal, 60)
        .frame(width: Self.size.width, height: Self.size.height - 64, alignment: .top)
        .opacity(isCurrent ? 1 : 0)
        .animation(.easeInOut(duration: 0.4), value: isCurrent)
        .disabled(!isCurrent)
        .accessibilityHidden(!isCurrent)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Step \((guide.steps.firstIndex(of: step) ?? 0) + 1) of \(guide.steps.count)")
    }

    private static func top(_ step: StoreGuide.Step) -> CGFloat {
        switch step {
        case .hello: return 30
        case .privacy: return 66
        case .tryIt: return 46
        case .check: return 48
        case .trial: return 74
        case .end: return 58
        default: return 56
        }
    }

    // MARK: Pages

    @ViewBuilder private var hello: some View {
        AppMark(size: 76, radius: 18)
        VStack(spacing: 0) {
            Text("Welcome to").font(.system(size: 22, weight: .semibold)).kerning(0.4)
            GuideArt.wordmark.resizable().interpolation(.high).frame(width: 460, height: 177)
        }
        .overlay(alignment: .bottomLeading) {
            if guide.step == .hello {
                // Asleep on the last letter.
                CatView(pose: .sleep, coat: .cream, scale: 0.5245).offset(x: 344.5, y: -96.6)
            }
        }
        .padding(.top, 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Welcome to \(Edition.name)")
        .accessibilityAddTraits(.isHeader)
        lead("Everything you copy, kept in one place and easy to find again. Setting up takes about two minutes.")
    }

    @ViewBuilder private var privacy: some View {
        title("What you copy stays on your Mac")
        VStack(spacing: 0) {
            fact(.guideOffline, GuideTint.green, "Nothing is sent anywhere", "\(Edition.name) has no server and never goes online.")
            hairline
            fact(.guidePerson, GuideTint.blue, "No account, no subscription", "Free for 7 days, then you pay once. Nothing to sign up for.")
            hairline
            fact(.guidePause, GuideTint.orange, "You stay in control", "Pause it, leave out private apps, or clear it all any time.")
        }
        .background(TileBackground(radius: 16))
        .padding(.top, 28)
    }

    @ViewBuilder private var clipboard: some View {
        title("Let \(Edition.name) save what you copy")
        lead("Your Mac checks with you before any app can do this. Choose Allow once, and you’re set.")
        appRow { AskAllow(isAllowed: guide.savesClips, hints: guide.step == .clipboard) }
        action {
            if guide.savesClips {
                tick("Done. \(Edition.name) saves what you copy now.")
            } else {
                primary("Open System Settings", on: .clipboard) { guide.onOpenClipboard?() }
            }
        }
        if !guide.savesClips {
            note("If your Mac asks, click **Allow Paste**. Then find \(Edition.name) in the list and change **Ask** to **Allow**.").padding(.top, 16)
        }
    }

    @ViewBuilder private var paste: some View {
        if guide.isWaiting && !(guide.wantsPasting == false) { pasteSteps } else { pasteChoice }
    }

    @ViewBuilder private var pasteChoice: some View {
        title("How do you want to paste?")
        lead("Pick a clip, and then?")
        HStack(spacing: 12) {
            choice(true, "Paste it for me", "It lands where you were typing.",
                   MacVersion.hasLongApproval ? "About a minute to set up" : "One switch to set up")
            choice(false, "I’ll press ⌘V", "One more key, and it lands.", "Nothing to set up")
        }
        .padding(.top, 24)
        action {
            if guide.wantsPasting == false {
                Text("All set. You can change this later in Settings.").font(.system(size: 14)).foregroundStyle(palette.secondary)
            } else if guide.pastesItself {
                tick("Done. \(Edition.name) can paste for you.")
            } else if guide.wantsPasting == true {
                primary("Open System Settings", on: .paste) { guide.openPasting() }
            }
        }
        if guide.wantsPasting == true, !guide.mayPaste {
            note("Only used to press ⌘V for you. \(Edition.name) can’t see what you type.").padding(.top, 14)
        }
    }

    @ViewBuilder private var pasteSteps: some View {
        let isLong = MacVersion.hasLongApproval
        title(isLong ? "Four steps, one time" : "One switch")
        lead(isLong ? "macOS shows these warnings for every app that presses keys. \(Edition.name) only presses ⌘V."
             : "In the list that opened, switch on \(Edition.name). Your Mac may ask for your password.")
        if isLong {
            VStack(alignment: .leading, spacing: 0) {
                instruction(1, "Click **+** and pick **\(Edition.name)**")
                instruction(2, "Click **Override System Protections**")
                instruction(3, "Click **OK** on all five warnings")
                instruction(4, "Click **Allow**, then enter your Mac’s password")
            }
            .padding(.vertical, 8)
            .frame(width: 440, alignment: .leading)
            .background(TileBackground(radius: 18))
            .padding(.top, 22)
        } else {
            appRow { PermissionSwitch(isOn: guide.mayPaste, hints: guide.step == .paste) }
        }
        action {
            if guide.mayPaste {
                tick("Done. \(Edition.name) can paste for you.")
            } else {
                HStack(spacing: 5) {
                    Text("Waiting for you…").foregroundStyle(palette.secondary)
                    Button("Open Settings again") { guide.onOpenPasting?() }.buttonStyle(LinkStyle(size: 14))
                    Text("or").foregroundStyle(palette.secondary)
                    Button("I’ll press ⌘V instead") { guide.choosePasting(false) }.buttonStyle(LinkStyle(size: 14))
                }
                .font(.system(size: 14))
            }
        }
        if guide.isTakingLong, !guide.mayPaste {
            HStack(spacing: 5) {
                Text("Already allowed it?").foregroundStyle(palette.secondary)
                Button("Restart \(Edition.name)") { guide.onRestart?() }.buttonStyle(LinkStyle(size: 14))
                Text("and it will notice.").foregroundStyle(palette.secondary)
            }
            .font(.system(size: 14))
            .padding(.top, 8)
            .transition(.opacity)
        }
    }

    @ViewBuilder private var screenshots: some View {
        title("Keep your screenshots too")
        lead("Show \(Edition.name) where your Mac puts them. For most people that’s the Desktop.")
        HStack(spacing: 20) {
            ScreenshotPicture()
            SwirlArrow().frame(width: 84, height: 32)
            AppMark(size: 78, radius: 18)
        }
        .frame(height: 116)
        .padding(.top, 24)
        .accessibilityHidden(true)
        action {
            if guide.hasFolder {
                tick("Done. New screenshots will show up in \(Edition.name).")
            } else {
                primary("Choose Folder…", on: .screenshots) { folder.choose(); guide.refresh() }
            }
        }
        note("Click **Allow** in the window that opens. New screenshots move to **Pictures › \(Edition.name)**, so your Desktop stays tidy.")
            .padding(.top, 18)
    }

    @ViewBuilder private var tryIt: some View {
        let keys = GlobalHotkeyManager.keycaps(for: settings.hotkey)
        title("Try it once")
        lead("Three quick moves, and you know all of \(Edition.name).", top: 9)
        HStack(spacing: 10) {
            tryCard(1, "Copy", from: .copy, to: .open) {
                Text(StoreGuide.sample).font(.system(size: 14)).padding(.horizontal, 8).frame(height: 25.5)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color.hex(0x2882FF, 0.22)))
                Spacer(minLength: 0)
                keycaps(["⌘", "C"], "Copy") { copySample() }
            }
            tryCard(2, "Open", from: .open, to: .pick) {
                say("From any app")
                Spacer(minLength: 0)
                keycaps(keys, "Open") { guide.advance(from: .open) }
            }
            tryCard(3, "Pick", from: .pick, to: .landed) {
                switch guide.move {
                case .copy, .open:
                    say("Your clips show up\nhere")
                    RoundedRectangle(cornerRadius: 12).strokeBorder(palette.hairline, lineWidth: 1.5)
                case .press:
                    sampleTile(isPicked: true).allowsHitTesting(false).padding(.bottom, -2)
                    keycaps(["⌘", "V"], "Paste") { guide.advance(from: .press) }.scaleEffect(0.8).padding(.vertical, -4)
                case .pick, .landed:
                    Button { guide.advance(from: .pick) } label: { sampleTile(isPicked: guide.move == .landed) }.buttonStyle(.plain)
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.top, 20)
        HStack(spacing: 2) {
            if guide.move == .landed { Text(StoreGuide.sample).font(.system(size: 15)) }
            Caret()
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
        .background(RoundedRectangle(cornerRadius: 14).fill(isDark ? Color.hex(0x34353B) : .white)
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(palette.hairline)))
        .padding(.top, 12)
        .accessibilityElement(children: .combine)
        Group {
            if guide.move == .landed {
                tick("You’ve got it. That’s all there is to it.")
            } else {
                Text(tryHint(keys)).font(.system(size: 14)).foregroundStyle(palette.secondary)
            }
        }
        .frame(height: 24)
        .padding(.top, 14)
        .background {
            // ⌘C and ⌘V for real, while this page is up.
            if guide.step == .tryIt {
                Button("") { copySample() }.keyboardShortcut("c").opacity(0).accessibilityHidden(true)
                Button("") { guide.advance(from: .press) }.keyboardShortcut("v").opacity(0).accessibilityHidden(true)
                if guide.move == .pick {
                    Button("") { guide.advance(from: .pick) }.keyboardShortcut(.return, modifiers: []).opacity(0).accessibilityHidden(true)
                }
            }
        }
    }

    private func tryHint(_ keys: [String]) -> String {
        switch guide.move {
        case .copy: return "Press ⌘C to copy the words."
        case .open: return "Now press \(keys.joined()), all together."
        case .pick: return "Click your clip, or press Return."
        default: return "Press ⌘V, and it lands below."
        }
    }

    private func copySample() {
        guard guide.move == .copy else { return }
        NSPasteboard.clips.clearContents()
        NSPasteboard.clips.setString(StoreGuide.sample, forType: .string)
        guide.advance(from: .copy)
    }

    @ViewBuilder private var check: some View {
        let pasteDone = guide.wantsPasting == false || guide.pastesItself || !guide.steps.contains(.paste)
        let allGood = guide.savesClips && pasteDone && guide.hasFolder
        title(allGood ? "\(Edition.name) is ready" : "Almost ready")
        lead(allGood ? "Everything works. Nothing else to set up." : "You can finish these now, or later in Settings.", top: 9)
        VStack(spacing: 0) {
            checkRow(.clipboardCard, GuideTint.green, "Saving what you copy",
                     guide.savesClips ? "On" : "Off. \(Edition.name) can’t work without this",
                     isDone: guide.savesClips, fix: .clipboard)
            hairline
            checkRow(.trayDown, GuideTint.blue, "Pasting",
                     guide.pastesItself ? "\(Edition.name) pastes for you" : pasteDone ? "You press ⌘V" : "For now, you press ⌘V",
                     isDone: pasteDone, fix: .paste)
            hairline
            checkRow(.viewfinder, GuideTint.purple, "Screenshots",
                     folder.url.map { "From \(FileManager.default.displayName(atPath: $0.path))" } ?? "Not added yet",
                     isDone: guide.hasFolder, fix: .screenshots)
            hairline
            row(.power, GuideTint.orange, "Open when I log in", "So it’s always there") {
                Toggle("Open when I log in", isOn: $settings.launchAtLogin).toggleStyle(GlassToggleStyle())
            }
        }
        .padding(.vertical, 4)
        .background(TileBackground(radius: 16))
        .padding(.top, 20)
    }

    @ViewBuilder private var trial: some View {
        HStack(spacing: 28) {
            GuideArt.seven.resizable().interpolation(.high).frame(width: 115, height: 140)
                .overlay(alignment: .topLeading) {
                    if guide.step == .trial {
                        CatView(pose: .sleep, coat: settings.catCoat.resolved(dark: isDark), scale: 0.62).offset(x: -20, y: -57)
                    }
                }
                .accessibilityLabel("7")
            VStack(alignment: .leading, spacing: 10) {
                Text("days free").font(.system(size: 50, weight: .semibold)).kerning(0.1).frame(height: 51)
                Text("Everything unlocked.").font(.system(size: 20, weight: .medium)).frame(height: 26).foregroundStyle(palette.secondary)
            }
            .accessibilityElement(children: .combine)
        }
        .padding(.leading, -8)
        VStack(spacing: 0) {
            day("Today", "Everything works. Nothing to pay.")
            day("Day 6", "A small reminder, inside the app.")
            day("After day 7", "Your clips lock until you pay once\(shop.price.map { ", \($0)" } ?? "").", isLast: true)
        }
        .padding(.vertical, 7)
        .background(TileBackground(radius: 16))
        .padding(.top, 20)
        HStack(spacing: 5) {
            if case .message(let text) = shop.activity {
                Text(text)
            } else {
                Text("Bought it before?")
            }
            Button("Restore Purchase") { Task { if await shop.restore() { guide.next() } } }
                .buttonStyle(LinkStyle(size: 13)).disabled(shop.activity == .working)
        }
        .font(.system(size: 13))
        .foregroundStyle(palette.secondary)
        .padding(.top, 13)
    }

    @ViewBuilder private var end: some View {
        AppMark(size: 76, radius: 18)
        Text("Let your mind make things. \(Edition.name) will remember them.")
            .font(.system(size: 31, weight: .semibold)).kerning(0.6)
            .lineSpacing(1.5)
            .frame(maxWidth: 470)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, 30)
        Group {
            switch shop.access {
            case .owned: tick("Purchase restored. Everything is unlocked.")
            case .trial: tick("Your 7 days are unlocked.")
            default: EmptyView()
            }
        }
        .padding(.top, 24)
        lead(shop.access == .ended ? "Your free trial has ended. Open \(Edition.name) to keep it."
             : "\(Edition.name) is waiting in your menu bar.", top: 11)
    }

    // MARK: Footer

    private var footer: some View {
        ZStack {
            HStack(spacing: 0) {
                ForEach(guide.steps, id: \.self) { step in
                    let isCurrent = guide.step == step
                    Button { guide.go(to: step) } label: {
                        Capsule()
                            .fill(isCurrent
                                  ? AnyShapeStyle(LinearGradient(colors: [.hex(0xFFC22E), .hex(0xF5750F)], startPoint: .leading, endPoint: .trailing))
                                  : AnyShapeStyle(palette.ink.opacity(0.24)))
                            .frame(width: isCurrent ? 22 : 7, height: 7)
                            .frame(width: isCurrent ? 30 : 18, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Step \((guide.steps.firstIndex(of: step) ?? 0) + 1) of \(guide.steps.count)")
                    .accessibilityAddTraits(isCurrent ? .isSelected : [])
                }
            }
            .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.7), value: guide.step)
            HStack {
                if guide.step != .hello {
                    Button("Back") { guide.back() }
                        .buttonStyle(GuideButtonStyle(isPrimary: false))
                        .keyboardShortcut(.leftArrow, modifiers: [])
                }
                Spacer()
                Button { guide.next() } label: {
                    if guide.step == .trial, shop.activity == .working {
                        HStack(spacing: 8) { Spinner(); Text("Waiting for the App Store…") }
                    } else {
                        Text(nextLabel)
                    }
                }
                .buttonStyle(GuideButtonStyle(isPrimary: !guide.isSkippable))
                .keyboardShortcut(guide.isSkippable ? nil : .defaultAction)
                .disabled(shop.activity == .working)
            }
        }
        .frame(height: 34)
        .background {
            // Never for the trial: that takes a click on its own button.
            if guide.step != .end, guide.step != .trial {
                Button("") { guide.next() }.keyboardShortcut(.rightArrow, modifiers: []).opacity(0).accessibilityHidden(true)
            }
        }
    }

    private var nextLabel: String {
        switch guide.step {
        case .hello: return "Get started"
        case .tryIt where guide.isSkippable: return "Skip"
        case .trial: return shop.access.isOpen ? "Next" : "Start Free Trial"
        case .end: return "Start using \(Edition.name)"
        default: return guide.isSkippable ? "Not now" : "Next"
        }
    }

    // MARK: Pieces

    private var hairline: some View { Rectangle().fill(palette.hairline).frame(height: 1) }

    private func title(_ text: String) -> some View {
        Text(text).font(.system(size: 27, weight: .semibold)).kerning(0.6).frame(height: 32.4).accessibilityAddTraits(.isHeader)
    }

    private func lead(_ text: String, top: CGFloat = 10) -> some View {
        Text(text).font(.system(size: 15)).kerning(0.2).lineSpacing(3.5)
            .foregroundStyle(palette.secondary)
            .frame(maxWidth: 420)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, top + 2)
            .padding(.bottom, 2)
    }

    /// `**bold**` parts stand out in the ink colour.
    private func marked(_ text: String) -> Text {
        text.components(separatedBy: "**").enumerated().reduce(Text("")) { result, part in
            result + (part.offset % 2 == 1 ? Text(part.element).fontWeight(.semibold).foregroundColor(palette.ink) : Text(part.element))
        }
    }

    private func note(_ text: String) -> some View {
        marked(text).font(.system(size: 13)).lineSpacing(3.5)
            .foregroundStyle(palette.secondary)
            .frame(maxWidth: 440)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func action<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ZStack { content() }.frame(height: 38).padding(.top, 22)
    }

    private func primary(_ label: String, on step: StoreGuide.Step, action: @escaping () -> Void) -> some View {
        Button(label, action: action)
            .buttonStyle(GuideButtonStyle(isPrimary: true, isLarge: true))
            .keyboardShortcut(guide.step == step ? .defaultAction : nil)
    }

    private func appRow<Control: View>(@ViewBuilder _ control: () -> Control) -> some View {
        HStack(spacing: 13) {
            AppMark(size: 34, radius: 8)
            Text(Edition.name).font(.system(size: 15, weight: .semibold))
            Spacer()
            control()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(width: 420)
        .background(TileBackground(radius: 16))
        .padding(.top, 26)
    }

    private func fact(_ art: Glyph.Art, _ fill: [Color], _ heading: String, _ detail: String) -> some View {
        HStack(spacing: 13) {
            BadgeIcon(art: art, fill: fill, size: 34, radius: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(heading).font(.system(size: 14, weight: .semibold))
                Text(detail).font(.system(size: 13)).foregroundStyle(palette.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .frame(height: 71.8)
        .accessibilityElement(children: .combine)
    }

    private func choice(_ automatic: Bool, _ heading: String, _ detail: String, _ setup: String) -> some View {
        let isOn = guide.wantsPasting == automatic
        return Button { guide.choosePasting(automatic) } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(heading).font(.system(size: 16, weight: .semibold)).frame(height: 22.4)
                    Spacer()
                    Circle().strokeBorder(isOn ? palette.accent : palette.secondary.opacity(0.5), lineWidth: isOn ? 6 : 1.5)
                        .background(Circle().fill(isOn ? Color.white : .clear)).frame(width: 20, height: 20)
                }
                Text(detail).font(.system(size: 13.5)).foregroundStyle(palette.secondary).frame(height: 18.9)
                Spacer(minLength: 8)
                Text(setup).font(.system(size: 12.5, weight: .medium)).foregroundStyle(palette.secondary)
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 18).padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 128)
            .background { if isOn { TileBackground(radius: 20) } else { GlassRim(radius: 20) } }
            .overlay { if isOn { RoundedRectangle(cornerRadius: 22.5, style: .circular).strokeBorder(palette.accent, lineWidth: 2.5).padding(-2.5) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func number(_ value: Int, isNow: Bool, isDone: Bool = false) -> some View {
        Text("\(value)").font(.system(size: 13, weight: .semibold))
            .foregroundStyle(isDone ? .white : isNow ? .hex(0x3A1B00) : palette.ink)
            .frame(width: 24, height: 24)
            .background(Circle().fill(isDone ? AnyShapeStyle(Color.hex(0x1F9A48))
                                      : isNow ? AnyShapeStyle(LinearGradient(colors: [.hex(0xFFC22E), .hex(0xF5750F)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                      : AnyShapeStyle(palette.track)))
    }

    private func instruction(_ value: Int, _ text: String) -> some View {
        HStack(spacing: 13) {
            number(value, isNow: !guide.mayPaste, isDone: guide.mayPaste)
            marked(text).font(.system(size: 14.5))
        }
        .padding(.horizontal, 18)
        .frame(height: 42)
        .accessibilityElement(children: .combine)
    }

    private func tryCard<Content: View>(_ value: Int, _ heading: String, from start: StoreGuide.Move, to finish: StoreGuide.Move,
                                        @ViewBuilder _ content: () -> Content) -> some View {
        let isNow = guide.move.rawValue >= start.rawValue && guide.move.rawValue < finish.rawValue
        let isDone = guide.move.rawValue >= finish.rawValue
        return VStack(spacing: 9) {
            HStack(spacing: 8) {
                number(value, isNow: isNow, isDone: isDone)
                Text(heading).font(.system(size: 15, weight: .semibold))
                Spacer(minLength: 0)
            }
            content()
        }
        .padding(.horizontal, 12).padding(.vertical, 13)
        .frame(maxWidth: .infinity)
        .frame(height: 150)
        .background(TileBackground(radius: 18))
        .overlay { if isNow { RoundedRectangle(cornerRadius: 20, style: .circular).strokeBorder(Color.hex(0xF79A1E), lineWidth: 2).padding(-2) } }
        .opacity(isNow || isDone ? 1 : 0.5)
        .disabled(!isNow)
        .animation(.easeOut(duration: 0.25), value: guide.move)
    }

    private func say(_ text: String) -> some View {
        Text(text).font(.system(size: 13)).foregroundStyle(palette.secondary)
            .fixedSize(horizontal: false, vertical: true).frame(minHeight: 25)
    }

    private func keycaps(_ keys: [String], _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) { ForEach(keys, id: \.self) { SmallKey(label: $0) } }
        }
        .buttonStyle(KeysStyle())
        .accessibilityLabel(label)
    }

    private func sampleTile(isPicked: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Glyph(art: .lines, size: 12).foregroundStyle(.white).frame(width: 20, height: 20)
                    .background(Circle().fill(LinearGradient(colors: [.hex(0xFFCC33), .hex(0xF5A600)], startPoint: .top, endPoint: .bottom)))
                Text("Text").fontWeight(.semibold)
                Spacer(minLength: 0)
                Text("now").foregroundStyle(palette.secondary)
            }
            .font(.system(size: 12))
            Text(StoreGuide.sample).font(.system(size: 13)).lineLimit(1)
        }
        .padding(.horizontal, 10).padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ClipTileBackground(radius: 13, tint: .hex(0xF5A600), isSelected: false))
        .overlay { if isPicked { RoundedRectangle(cornerRadius: 15, style: .circular).strokeBorder(Color.hex(0xF79A1E), lineWidth: 2).padding(-2) } }
        .contentShape(Rectangle())
    }

    private func checkRow(_ art: Glyph.Art, _ fill: [Color], _ heading: String, _ detail: String, isDone: Bool, fix: StoreGuide.Step) -> some View {
        row(art, fill, heading, detail) {
            if isDone {
                TickMark(size: 20).accessibilityLabel("Done")
            } else if guide.steps.contains(fix) {
                Button("Set up") { guide.go(to: fix) }.buttonStyle(PillButtonStyle()).accessibilityLabel("Set up \(heading)")
            }
        }
    }

    private func row<Control: View>(_ art: Glyph.Art, _ fill: [Color], _ heading: String, _ detail: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 13) {
            BadgeIcon(art: art, fill: fill, size: 30, radius: 9)
            VStack(alignment: .leading, spacing: 1) {
                Text(heading).font(.system(size: 14.5, weight: .semibold))
                Text(detail).font(.system(size: 13)).foregroundStyle(palette.secondary)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            control()
        }
        .padding(.horizontal, 16)
        .frame(height: 53.25)
    }

    private func day(_ when: String, _ what: String, isLast: Bool = false) -> some View {
        HStack(spacing: 0) {
            Text(when).font(.system(size: 14, weight: .semibold)).frame(width: 104, alignment: .leading)
            Text(what).font(.system(size: 13.5)).foregroundStyle(palette.secondary)
            Spacer(minLength: 0)
        }
        .padding(.leading, 42).padding(.trailing, 16)
        .frame(height: 36)
        .background(alignment: .topLeading) {
            if !isLast {
                Rectangle().fill(LinearGradient(colors: [.hex(0xF9A32A), .hex(0xF5750F)], startPoint: .top, endPoint: .bottom))
                    .opacity(0.45).frame(width: 2, height: 36).offset(x: 22, y: 18)
            }
        }
        .overlay(alignment: .leading) {
            Circle().fill(LinearGradient(colors: [.hex(0xFFC22E), .hex(0xF5750F)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 10, height: 10).offset(x: 18)
        }
        .accessibilityElement(children: .combine)
    }

    private func tick(_ text: String) -> some View {
        HStack(spacing: 7) {
            TickMark(size: 16)
            Text(text).font(.system(size: 14, weight: .semibold)).foregroundStyle(TickMark.color(dark: isDark))
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Shared pieces of the App Store version's screens

/// macOS 27.3 replaced the single switch with a longer approval.
enum MacVersion {
    static var hasLongApproval: Bool {
#if DEBUG
        if ProcessInfo.processInfo.environment["CLIPS_LONG"] != nil { return true }
#endif
        if #available(macOS 27.3, *) { return true }
        return false
    }
}

enum GuideTint {
    static let green = [Color.hex(0x5FD17C), .hex(0x1FA24C)]
    static let blue = [Color.hex(0x4FA6FF), .hex(0x0A6CF0)]
    static let orange = [Color.hex(0xFFAE45), .hex(0xF27A12)]
    static let purple = [Color.hex(0x9C8CF8), .hex(0x6A50E0)]
    static let gold = [Color.hex(0xFFCB3D), .hex(0xF09A00)]
}

enum GuideArt {
    static let wordmark = image("Wordmark"), seven = image("Seven")
    private static func image(_ name: String) -> Image { Image(nsImage: Bundle.main.image(forResource: name) ?? NSImage()) }
}

struct BadgeIcon: View {
    let art: Glyph.Art
    let fill: [Color]
    let size: CGFloat
    let radius: CGFloat
    var glyph: CGFloat = 17

    var body: some View {
        Glyph(art: art, size: glyph).foregroundStyle(.white).frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: radius, style: .circular)
                .fill(LinearGradient(colors: fill, startPoint: .top, endPoint: .bottom)))
    }
}

struct TickMark: View {
    let size: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    static func color(dark: Bool) -> Color { dark ? .hex(0x6FDC93) : .hex(0x12743A) }

    var body: some View {
        ZStack {
            Circle().fill(Self.color(dark: colorScheme == .dark))
            Path(SVGPath.parse("M4.8 8.3 L7 10.5 L11.3 5.9")).applying(.init(scaleX: size / 16, y: size / 16))
                .stroke(.white,
                        style: StrokeStyle(lineWidth: 1.7 * size / 16, lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
    }
}

/// Text that acts as a link.
struct LinkStyle: ButtonStyle {
    var size: CGFloat = 14
    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: size))
            .foregroundStyle(colorScheme == .dark ? Color.hex(0x7DB7FF) : .hex(0x0059C4))
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
    }
}

struct Spinner: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            Circle().trim(from: 0, to: 0.75)
                .stroke(.white, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .background(Circle().stroke(.white.opacity(0.35), lineWidth: 2))
                .rotationEffect(.degrees(timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.8) * 450))
        }
        .frame(width: 14, height: 14)
        .accessibilityHidden(true)
    }
}

/// The hand-drawn arrow with a loop, from the design.
struct SwirlArrow: View {
    var body: some View {
        GeometryReader { space in
            let scale = space.size.width / 160
            Path(SVGPath.parse("M4 36 H66 C90 36 92 10 76 10 C60 10 62 36 86 36 H152 M134 18 L153 36 L134 54"))
                .applying(.init(scaleX: scale, y: scale))
                .stroke(LinearGradient(colors: [.hex(0xFFC22E), .hex(0xF0640C)], startPoint: .leading, endPoint: .trailing),
                        style: StrokeStyle(lineWidth: 7 * scale, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}

private struct ScreenshotPicture: View {
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.hex(0xBFD0F0)))
            let scale = max(size.width / 160, size.height / 108)
            context.translateBy(x: (size.width - 160 * scale) / 2, y: 0)
            context.scaleBy(x: scale, y: scale)
            context.fill(Path(roundedRect: CGRect(x: 34, y: 28, width: 92, height: 90), cornerRadius: 8), with: .color(.white))
            context.stroke(Path(SVGPath.parse("M45 44 H80 M45 58 H113 M45 71 H104 M45 84 H110")), with: .color(.hex(0x8294BD)),
                           style: StrokeStyle(lineWidth: 5, lineCap: .round))
        }
        .frame(width: 112, height: 84)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(.white, lineWidth: 3).padding(-3))
        .shadow(color: .hex(0x0A143C, 0.3), radius: 9, y: 9)
        .rotationEffect(.degrees(-5))
    }
}

/// A picture of the Ask / Allow menu in System Settings.
private struct AskAllow: View {
    let isAllowed: Bool
    let hints: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.7)) { timeline in
            let on = isAllowed || (hints && !reduceMotion && Int(timeline.date.timeIntervalSinceReferenceDate / 1.7) % 2 == 1)
            Text(on ? "Allow" : "Ask")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(on ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .frame(width: 78, height: 28)
                .background(ControlBackground(radius: 14, fill: on ? Palette.primary : nil))
                .animation(.easeInOut(duration: 0.3), value: on)
        }
        .accessibilityElement()
        .accessibilityLabel(isAllowed ? "Allowed" : "Not allowed yet")
    }
}

private struct SmallKey: View {
    let label: String
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = colorScheme.palette
        Text(label).font(.system(size: label.count > 2 ? 11 : 17, weight: .medium)).frame(width: 40, height: 40)
            .background {
                RoundedRectangle(cornerRadius: 11)
                    .fill(LinearGradient(colors: palette.control, startPoint: .top, endPoint: .bottom))
                    .overlay(GlassRim(radius: 11))
                    .background(CastShadow(radius: 11, color: colorScheme == .dark ? .black.opacity(0.42) : .hex(0x1E2C5A, 0.16), blur: 0, y: 2))
                    .background(CastShadow(radius: 11, color: palette.shadow, blur: 5, spread: -3, y: 6))
            }
    }
}

private struct KeysStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.offset(y: configuration.isPressed ? 2 : 0).contentShape(Rectangle())
    }
}

private struct Caret: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.55)) { timeline in
            RoundedRectangle(cornerRadius: 1).fill(colorScheme.palette.accent).frame(width: 2, height: 20)
                .opacity(Int(timeline.date.timeIntervalSinceReferenceDate / 0.55) % 2 == 0 ? 1 : 0)
        }
        .accessibilityHidden(true)
    }
}

/// Runs the guide in its own window, with the cat acting along.
@MainActor
final class SetupGuideController {
    private let settings: SettingsStore
    private let guide: StoreGuide
    private let window: GlassWindow
    private let cat: CatCompanion
    private var watch: Timer?
    private var isLeaving = false
    private let onClosed: () -> Void
    /// Where the app sits in the menu bar.
    private let home: () -> NSRect?

    init(settings: SettingsStore, home: @escaping () -> NSRect?, onClosed: @escaping () -> Void) {
        self.settings = settings
        self.home = home
        self.onClosed = onClosed
        var mac = StoreGuide.Mac()
#if !PASTE_FOR_YOU
        mac.offersPasting = false
#endif
        guide = StoreGuide(mac: mac, wantsPasting: UserDefaults.standard.object(forKey: "pasteForMe") as? Bool)
        window = GlassWindow(size: StoreGuideView.size, radius: StoreGuideView.corner)
        window.title = "Set up \(Edition.name)"
        cat = CatCompanion(host: window, settings: settings)
        let hosting = NSHostingView(rootView: StoreGuideView(guide: guide, settings: settings, shop: .shared))
        hosting.sizingOptions = []
        window.contentView = hosting
        // Closed early: it comes back the next time the app is opened.
        window.onClose = { [weak self] in self?.close() }
        guide.onStep = { [weak self] in self?.act($0) }
        guide.onOpenClipboard = { [weak self] in
            ClipboardAccess.ask()
            self?.guide.refresh()
            guard ClipboardAccess.state != .allowed else { return }
            self?.stepAside()
            ClipboardAccess.openSettings()
        }
        guide.onOpenPasting = { [weak self] in
#if PASTE_FOR_YOU
            PermissionManager.promptForAccessibility()
            PermissionManager.openAccessibilitySettings()
            self?.stepAside()
#endif
        }
        guide.onGranted = { [weak self] in self?.bringBack() }
        guide.onRestart = { Relaunch.now(backTo: "paste") }
        if Relaunch.takeReturnPage() == "paste" { guide.go(to: .paste) }
        guide.onStartTrial = { [weak self] in
            guard let self else { return }
            Task { if await Shop.shared.startTrial(in: self.window) { self.guide.go(to: .end) } }
        }
        guide.onFinish = { [weak self] in self?.finish() }
#if DEBUG
        let test = ProcessInfo.processInfo.environment
        if let choice = test["CLIPS_CHOICE"] { guide.choosePasting(choice == "auto") }
        if let name = test["CLIPS_GUIDE"], let step = StoreGuide.Step.allCases.first(where: { "\($0)" == name }) { guide.go(to: step) }
        if test["CLIPS_WAIT"] != nil { guide.openPastingForPicture() }
        if test["CLIPS_RESTART"] != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.guide.onRestart?() } }
        for move in [StoreGuide.Move.copy, .open, .pick, .press].prefix(Int(test["CLIPS_MOVES"] ?? "") ?? 0) { guide.advance(from: move) }
#endif
    }

    func show() {
        if !window.isVisible {
            window.center()
            let screen = (window.screen ?? NSScreen.main)?.visibleFrame ?? .zero
            window.setFrameTopLeftPoint(NSPoint(x: window.frame.minX,
                                                y: min(window.frame.maxY, screen.maxY - CatCompanion.rise)))
        }
        bringBack()
        act(guide.step)
        Task { await Shop.shared.loadProducts() } // for the price
        watch?.invalidate()
        watch = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.guide.refresh() }
        }
    }

    func shortcutPressed() -> Bool { !isLeaving && guide.shortcutPressed() }

    private func act(_ step: StoreGuide.Step) {
        settings.catPreview = step.pose
        if step.hidesCat { cat.hide() } else { cat.show() }
    }

    private func bringBack() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// Makes room for System Settings.
    private func stepAside() {
        guard let screen = window.screen?.visibleFrame else { return }
        var frame = window.frame
        frame.origin.x = min(frame.minX, screen.minX + max(24, (screen.width - frame.width) * 0.12))
        window.setFrame(frame, display: true, animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    /// The window shrinks into the app's place in the menu bar.
    private func finish() {
        guard !isLeaving else { return }
        isLeaving = true
        settings.hasCompletedWelcome = true
        cat.hide()
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = still ? 0.2 : 0.55
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.6, 0, 0.75, 0.3)
            if !still, let home = home() {
                let size = NSSize(width: window.frame.width * 0.06, height: window.frame.height * 0.06)
                window.animator().setFrame(NSRect(x: home.midX - size.width / 2, y: home.midY - size.height / 2,
                                                  width: size.width, height: size.height), display: true)
            }
            window.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated { self?.close() }
        })
    }

    private func close() {
        watch?.invalidate()
        settings.catPreview = nil
        cat.hide()
        window.orderOut(nil)
        window.dropContent()
        onClosed()
    }
}

#if DEBUG
extension StoreGuide {
    /// Shows the waiting page without opening System Settings.
    func openPastingForPicture() {
        let open = onOpenPasting
        onOpenPasting = nil
        openPasting()
        onOpenPasting = open
    }
}
#endif

extension Glyph.Art {
    static let noPerson = Self(18, 18, lineWidth: 1.6, stroke: "M3.2 15.4 C3.7 12.8 5.9 11.4 8.6 11.4 M2.8 2.8 L15.4 15.4", circles: [(9, 6, 3)])
    static let clipboardCard = Self(18, 18, lineWidth: 1.6, stroke: "M6.4 3.4 H5 A1.6 1.6 0 0 0 3.4 5 V14 A1.6 1.6 0 0 0 5 15.6 H13 A1.6 1.6 0 0 0 14.6 14 V5 A1.6 1.6 0 0 0 13 3.4 H11.6 M6.4 2.2 H11.6 V5 H6.4 Z M6.2 9 H11.8 M6.2 12 H9.6")
    static let viewfinder = Self(18, 18, lineWidth: 1.6, stroke: "M2.6 6 V4.4 A1.8 1.8 0 0 1 4.4 2.6 H6 M12 2.6 H13.6 A1.8 1.8 0 0 1 15.4 4.4 V6 M15.4 12 V13.6 A1.8 1.8 0 0 1 13.6 15.4 H12 M6 15.4 H4.4 A1.8 1.8 0 0 1 2.6 13.6 V12", circles: [(9, 9, 2.6)])
    static let power = Self(18, 18, lineWidth: 1.6, stroke: "M9 2.6 V8.4 M5.4 4.9 A5.6 5.6 0 1 0 12.6 4.9")
    static let lines = Self(16, 16, lineWidth: 1.9, stroke: "M2.6 4 H13.4 M2.6 8 H13.4 M2.6 12 H9")
    static let clock = Self(18, 18, lineWidth: 1.6, stroke: "M9 5.4 V9.2 L11.6 10.8", circles: [(9, 9, 6.8)])
    static let hidden = Self(18, 18, lineWidth: 1.6, stroke: "M1.8 9 C3.6 5.8 6.1 4.2 9 4.2 C11.9 4.2 14.4 5.8 16.2 9 C14.4 12.2 11.9 13.8 9 13.8 C6.1 13.8 3.6 12.2 1.8 9 Z M3 2.6 L15 15.4", circles: [(9, 9, 2.1)])
    static let paidOnce = Self(18, 18, lineWidth: 1.6, stroke: "M6 9.2 L8.2 11.4 L12.2 6.9", circles: [(9, 9, 6.8)])
    static let fingerprint = Self(24, 24, lineWidth: 1.7, stroke: "M12 10 A2 2 0 0 0 10 12 C10 13.02 9.9 14.51 9.74 16 M14 13.12 C14 15.5 14 19.5 13 22 M17.29 21.02 C17.41 20.42 17.72 18.72 17.79 18 M2 12 A10 10 0 0 1 20 6 M2 16 L2.01 16 M21.8 16 C22 14 21.931 10.646 21.8 10 M5 19.5 C5.5 18 6 15 6 12 A6 6 0 0 1 6.34 10 M8.65 22 C8.86 21.34 9.1 20.68 9.22 20 M9 6.8 A6 6 0 0 1 18 12 V14")
}
#endif
