import AppKit
import SwiftUI

#if !APPSTORE // The App Store version has its own, in StoreGuide.swift.
/// What the first-launch guide shows and when it moves on.
@MainActor
final class SetupGuide: ObservableObject {
    enum Step: Int, CaseIterable {
        case welcome, privacy, permission, shortcut, done

        var pose: CatPose {
            switch self {
            case .welcome: return .stretch
            case .privacy, .permission: return .loaf
            case .shortcut: return .wash
            case .done: return .sleep
            }
        }
    }

    @Published private(set) var step = Step.welcome
    /// Clipy may paste for the user (Accessibility).
    @Published private(set) var granted: Bool
    /// System Settings was opened from here.
    @Published private(set) var asked = false
    @Published var showsHelp = false
    @Published private(set) var triedShortcut = false
    @Published private(set) var keysDown = false

    var onStep: ((Step) -> Void)?
    /// Opens the Accessibility list; `true` the first time.
    var onOpenSettings: ((Bool) -> Void)?
    var onGranted: (() -> Void)?
    var onFinish: (() -> Void)?

    private let isTrusted: () -> Bool
    private let tickMilliseconds: Int
    private var movingOn: Task<Void, Never>?
    private var release: Task<Void, Never>?

    /// - Parameter tickMilliseconds: how long the tick stays up before the guide moves on.
    init(isTrusted: @escaping () -> Bool, tickMilliseconds: Int = 1300) {
        self.isTrusted = isTrusted
        self.tickMilliseconds = tickMilliseconds
        granted = isTrusted()
    }

    func go(to next: Step) {
        movingOn?.cancel()
        showsHelp = false
        step = next
        onStep?(next)
    }

    func next() {
        guard let next = Step(rawValue: step.rawValue + 1) else { onFinish?(); return }
        go(to: next)
    }

    func back() {
        guard let previous = Step(rawValue: step.rawValue - 1) else { return }
        go(to: previous)
    }

    func openSettings() {
        onOpenSettings?(!asked)
        asked = true
    }

    /// Looks at the permission again. When it has just been switched on, shows
    /// the tick for a moment, then moves on by itself.
    func refresh() {
        let trusted = isTrusted()
        guard trusted != granted else { return }
        granted = trusted
        movingOn?.cancel()
        guard trusted, step == .permission else { return }
        onGranted?()
        movingOn = Task { [weak self, tickMilliseconds] in
            try? await Task.sleep(nanoseconds: UInt64(tickMilliseconds) * 1_000_000)
            guard !Task.isCancelled, let self, self.step == .permission else { return }
            self.go(to: .shortcut)
        }
    }

    /// The global shortcut was pressed. Returns whether the guide used it.
    func shortcutPressed() -> Bool {
        guard step == .shortcut else { return false }
        triedShortcut = true
        keysDown = true
        release?.cancel()
        release = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 220_000_000)
            guard !Task.isCancelled else { return }
            self?.keysDown = false
        }
        return true
    }
}

/// The guide's five pages, sliding sideways inside one glass window.
struct SetupGuideView: View {
    static let size = CGSize(width: 640, height: 484)
    static let corner: CGFloat = 30
    private static let sourceCode = URL(string: "https://github.com/nurul-hasan27/Clipy")!
    private static let action = URL(string: "clipy-guide:action")!

    @ObservedObject var guide: SetupGuide
    @ObservedObject var settings: SettingsStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var palette: Palette { colorScheme.palette }
    private var link: Color { colorScheme == .dark ? .hex(0x7DB7FF) : .hex(0x0059C4) }
    private var good: Color { colorScheme == .dark ? .hex(0x6FDC93) : .hex(0x12743A) }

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
                page(.welcome, top: 66) { welcome }
                page(.privacy) { privacy }
                page(.permission) { permission }
                page(.shortcut) { shortcut }
                page(.done, top: 72) { done }
            }
            .frame(width: Self.size.width, height: Self.size.height - 64, alignment: .topLeading)
            .offset(x: -Self.size.width * CGFloat(guide.step.rawValue))
            .animation(reduceMotion ? nil : .timingCurve(0.3, 1.08, 0.4, 1, duration: 0.6), value: guide.step)
            .frame(maxHeight: .infinity, alignment: .top)
            .clipped()
            footer.padding(.horizontal, 20).padding(.bottom, 18)
        }
    }

    private func page<Content: View>(_ step: SetupGuide.Step, top: CGFloat = 56,
                                     @ViewBuilder _ content: () -> Content) -> some View {
        let isCurrent = guide.step == step
        return VStack(spacing: 0, content: content)
            .multilineTextAlignment(.center)
            .padding(.top, top)
            .padding(.horizontal, 60)
            .frame(width: Self.size.width, height: Self.size.height - 64, alignment: .top)
            .opacity(isCurrent ? 1 : 0)
            .animation(.easeInOut(duration: 0.4), value: isCurrent)
            .disabled(!isCurrent)
            .accessibilityHidden(!isCurrent)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Step \(step.rawValue + 1) of \(SetupGuide.Step.allCases.count)")
    }

    // MARK: Pages

    @ViewBuilder private var welcome: some View {
        AppMark(size: 124, radius: 28)
        title("Welcome to Clipy", size: 32).padding(.top, 26)
        lead("Everything you copy, kept in one place and easy to find again. Setting up takes about a minute.")
    }

    @ViewBuilder private var privacy: some View {
        title("What you copy stays on your Mac")
        VStack(spacing: 0) {
            fact(.guideOffline, [.hex(0x5FD17C), .hex(0x1FA24C)],
                 "Nothing is sent anywhere", "Clipy has no server and never goes online.")
            hairline
            fact(.guidePerson, [.hex(0x4FA6FF), .hex(0x0A6CF0)],
                 "No account, no tracking", "We collect no data about you. None at all.")
            hairline
            fact(.guidePause, [.hex(0xFFAE45), .hex(0xF27A12)],
                 "You stay in control", "Pause it, leave out private apps, or clear it all any time.")
        }
        .background(TileBackground(radius: 16))
        .padding(.top, 22)
        note("Clipy isn’t on the App Store, so Apple hasn’t reviewed it. The code is public instead, so anyone can check these promises. ",
             link: "See the code") { NSWorkspace.shared.open(Self.sourceCode) }
            .padding(.top, 18)
    }

    @ViewBuilder private var permission: some View {
        title("Let Clipy paste for you")
        lead("When you pick something, Clipy presses ⌘V for you. Your Mac calls this permission Accessibility.")
        HStack(spacing: 13) {
            AppMark(size: 32, radius: 8)
            Text("Clipy").font(.system(size: 15, weight: .semibold))
            Spacer()
            PermissionSwitch(isOn: guide.granted, hints: guide.step == .permission && !guide.asked)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .frame(width: 400)
        .background(TileBackground(radius: 16))
        .padding(.top, 22)

        Group {
            if guide.granted {
                tick("Done. Clipy can paste for you now.")
            } else if guide.asked {
                linked("Waiting for you to switch it on. ", link: "Open Settings again", size: 14) { guide.openSettings() }
            } else {
                Button("Open System Settings") { guide.openSettings() }
                    .buttonStyle(GuideButtonStyle(isPrimary: true))
                    .keyboardShortcut(guide.step == .permission ? .defaultAction : nil)
            }
        }
        .frame(height: 34)
        .padding(.top, 20)

        if guide.showsHelp {
            VStack(spacing: 7) {
                help("Clipy isn’t in the list?", "Click + and pick it from Applications.")
                help("It’s on, but nothing pastes?", "Switch it off and on again. This can happen after an update.")
                linked("", link: "Got it", size: 13) { guide.showsHelp = false }
            }
            .padding(.top, 14)
        } else {
            note("Switch on Clipy in the list. Your Mac may ask for your password. This guide moves on by itself. ",
                 link: "Not working?") { guide.showsHelp = true }
                .padding(.top, 14)
            hairline.frame(width: 440).padding(.top, 14)
            note("Used only to paste, and to notice ⌘⇧3 for screenshots. Clipy never saves what you type.")
                .padding(.top, 13)
        }
    }

    @ViewBuilder private var shortcut: some View {
        let keys = GlobalHotkeyManager.keycaps(for: settings.hotkey)
        title("Open it from anywhere")
        lead("Press these \(["", "", "two", "three", "four", "five"][min(keys.count, 5)]) keys together, in any app.")
        Button { _ = guide.shortcutPressed() } label: {
            HStack(spacing: 12) {
                ForEach(keys, id: \.self) { Keycap(label: $0, isDown: guide.keysDown) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Try \(keys.joined(separator: " "))")
        .padding(.top, 30)
        Group {
            if guide.triedShortcut {
                tick("That’s it. Clipy opens just like that.")
            } else {
                Text("Go on, try it now.").font(.system(size: 14)).foregroundStyle(palette.secondary)
            }
        }
        .frame(height: 24)
        .padding(.top, 24)
        Toggle(isOn: $settings.launchAtLogin) { Text("Open Clipy when I log in") }
            .toggleStyle(RowToggleStyle())
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .frame(width: 400)
            .background(TileBackground(radius: 16))
            .padding(.top, 26)
    }

    @ViewBuilder private var done: some View {
        AppMark(size: 76, radius: 18)
        Text("Let your mind make things. Clipy will remember them.")
            .font(.system(size: 31, weight: .semibold))
            .kerning(0.2)
            .lineSpacing(1.5)
            .frame(maxWidth: 420)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, 30)
        lead(guide.granted
             ? "You’re all set. Clipy is waiting in your menu bar."
             : "You’re all set. Until you allow pasting, Clipy copies your pick and you press ⌘V.", top: 16)
    }

    // MARK: Footer

    private var footer: some View {
        ZStack {
            HStack(spacing: 0) {
                ForEach(SetupGuide.Step.allCases, id: \.self) { step in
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
                    .accessibilityLabel("Step \(step.rawValue + 1) of \(SetupGuide.Step.allCases.count)")
                    .accessibilityAddTraits(isCurrent ? .isSelected : [])
                }
            }
            .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.7), value: guide.step)
            HStack {
                if guide.step != .welcome {
                    Button("Back") { guide.back() }
                        .buttonStyle(GuideButtonStyle(isPrimary: false))
                        .keyboardShortcut(.leftArrow, modifiers: [])
                }
                Spacer()
                let mayWait = guide.step == .permission && !guide.granted
                Button(nextLabel) { guide.next() }
                    .buttonStyle(GuideButtonStyle(isPrimary: !mayWait))
                    .keyboardShortcut(mayWait ? nil : .defaultAction)
            }
        }
        .frame(height: 34)
        .background {
            if guide.step != .done {
                Button("") { guide.next() }.keyboardShortcut(.rightArrow, modifiers: []).opacity(0).accessibilityHidden(true)
            }
        }
    }

    private var nextLabel: String {
        switch guide.step {
        case .welcome: return "Get started"
        case .permission where !guide.granted: return "Not now"
        case .done: return "Start using Clipy"
        default: return "Next"
        }
    }

    // MARK: Pieces

    private var hairline: some View { Rectangle().fill(palette.hairline).frame(height: 1) }

    private func title(_ text: String, size: CGFloat = 27) -> some View {
        Text(text).font(.system(size: size, weight: .semibold)).kerning(0.5)
            .accessibilityAddTraits(.isHeader)
    }

    private func lead(_ text: String, top: CGFloat = 10) -> some View {
        Text(text).font(.system(size: 15)).lineSpacing(4.5)
            .foregroundStyle(palette.secondary)
            .frame(maxWidth: 420)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, top + 2)
    }

    private func fact(_ art: Glyph.Art, _ fill: [Color], _ heading: String, _ detail: String) -> some View {
        HStack(spacing: 13) {
            Glyph(art: art, size: 17)
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 8, style: .circular)
                    .fill(LinearGradient(colors: fill, startPoint: .top, endPoint: .bottom)))
            VStack(alignment: .leading, spacing: 2) {
                Text(heading).font(.system(size: 14, weight: .semibold))
                Text(detail).font(.system(size: 13)).foregroundStyle(palette.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 15)
        .frame(height: 60)
        .accessibilityElement(children: .combine)
    }

    private func tick(_ text: String) -> some View {
        HStack(spacing: 7) {
            ZStack {
                Circle().fill(good)
                Path(SVGPath.parse("M4.8 8.3 L7 10.5 L11.3 5.9"))
                    .stroke(colorScheme == .dark ? Color.hex(0x17241B) : .white,
                            style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
            }
            .frame(width: 16, height: 16)
            Text(text).font(.system(size: 14, weight: .semibold)).foregroundStyle(good)
        }
        .accessibilityElement(children: .combine)
    }

    private func help(_ question: String, _ answer: String) -> some View {
        (Text(question).fontWeight(.semibold).foregroundColor(palette.ink) + Text(" " + answer))
            .font(.system(size: 13))
            .foregroundStyle(palette.secondary)
    }

    private func note(_ text: String, link label: String? = nil, action: @escaping () -> Void = {}) -> some View {
        linked(text, link: label, size: 13, action: action)
            .lineSpacing(3.5)
            .frame(maxWidth: 440)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Text that ends in a link.
    private func linked(_ text: String, link label: String?, size: CGFloat, action: @escaping () -> Void) -> some View {
        var string = AttributedString(text)
        if let label {
            var part = AttributedString(label)
            part.link = Self.action
            part.foregroundColor = link
            string += part
        }
        return Text(string)
            .font(.system(size: size))
            .foregroundStyle(palette.secondary)
            .tint(link)
            .environment(\.openURL, OpenURLAction { _ in action(); return .handled })
    }
}

#endif

/// The app icon without the empty margin around it.
struct AppMark: View {
    let size: CGFloat
    let radius: CGFloat

    var body: some View {
        LogoView(size: size * 1.243)
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

struct GuideButtonStyle: ButtonStyle {
    let isPrimary: Bool
    var isLarge = false
    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: isLarge ? 15 : 14, weight: .medium))
            .foregroundStyle(isPrimary ? .white : isHovered ? colorScheme.palette.ink : colorScheme.palette.secondary)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, isLarge ? 22 : 18)
            .frame(height: isLarge ? 38 : 34)
            .background {
                if isPrimary {
                    ControlBackground(radius: isLarge ? 19 : 17, fill: Palette.primary)
                } else if isHovered {
                    Capsule().fill(colorScheme.palette.track)
                }
            }
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed && isPrimary ? 0.95 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
            .onHover { isHovered = $0 }
    }
}

#if !APPSTORE
/// A toggle that fills its row: label left, switch right.
private struct RowToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label.font(.system(size: 14))
            Spacer()
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(GlassToggleStyle())
        }
    }
}

#endif

/// A picture of the switch in System Settings. It keeps showing what to do
/// until System Settings has been opened.
struct PermissionSwitch: View {
    let isOn: Bool
    let hints: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: isOn || !hints || reduceMotion)) { timeline in
            let on = isOn ? 1 : hints && !reduceMotion ? Self.hint(at: timeline.date.timeIntervalSinceReferenceDate) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(colorScheme == .dark ? Color.white.opacity(0.22) : .hex(0x3C4664, 0.28))
                Capsule().fill(colorScheme.palette.accent).opacity(on)
                Capsule().fill(.white)
                    .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
                    .frame(width: 26, height: 20)
                    .offset(x: 2 + 14 * on)
            }
        }
        .frame(width: 44, height: 24)
        .accessibilityElement()
        .accessibilityLabel("Clipy in the Accessibility list")
        .accessibilityValue(isOn ? "On" : "Off")
    }

    private static func hint(at time: Double) -> Double {
        let u = time.truncatingRemainder(dividingBy: 3.4) / 3.4
        func ease(_ x: Double) -> Double { x * x * (3 - 2 * x) }
        switch u {
        case ..<0.30: return 0
        case ..<0.44: return ease((u - 0.30) / 0.14)
        case ..<0.86: return 1
        default: return 1 - ease((u - 0.86) / 0.14)
        }
    }
}

#if !APPSTORE
private struct Keycap: View {
    let label: String
    let isDown: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = colorScheme.palette
        let edge: Color = colorScheme == .dark ? .black.opacity(0.42) : .hex(0x1E2C5A, 0.16)
        Text(label)
            .font(.system(size: label.count > 2 ? 18 : 31, weight: .medium))
            .frame(width: 76, height: 76)
            .background {
                RoundedRectangle(cornerRadius: 20, style: .circular)
                    .fill(LinearGradient(colors: palette.control, startPoint: .top, endPoint: .bottom))
                    .overlay(GlassRim(radius: 20))
                    .background(CastShadow(radius: 20, color: edge, blur: 0, y: isDown ? 0 : 3))
                    .background(CastShadow(radius: 20, color: palette.shadow, blur: isDown ? 4 : 10, spread: -5, y: isDown ? 3 : 10))
            }
            .offset(y: isDown ? 3 : 0)
            .animation(.easeOut(duration: 0.14), value: isDown)
            .contentShape(Rectangle())
    }
}

/// Runs the guide in its own window, with the cat acting along.
@MainActor
final class SetupGuideController {
    private let settings: SettingsStore
    private let guide: SetupGuide
    private let window: GlassWindow
    private let cat: CatCompanion
    private var watch: Timer?
    private var isLeaving = false
    private let onClosed: () -> Void
    /// Where Clipy sits in the menu bar.
    private let home: () -> NSRect?

    init(settings: SettingsStore, home: @escaping () -> NSRect?, onClosed: @escaping () -> Void) {
        self.settings = settings
        self.home = home
        self.onClosed = onClosed
        guide = SetupGuide(isTrusted: { PermissionManager.status() })
        window = GlassWindow(size: SetupGuideView.size, radius: SetupGuideView.corner)
        window.title = "Set up Clipy"
        cat = CatCompanion(host: window, settings: settings)
        let hosting = NSHostingView(rootView: SetupGuideView(guide: guide, settings: settings))
        hosting.sizingOptions = []
        window.contentView = hosting
        // Closed early: it comes back the next time Clipy opens.
        window.onClose = { [weak self] in self?.close() }
        guide.onStep = { [weak self] in self?.settings.catPreview = $0.pose }
        guide.onOpenSettings = { [weak self] first in self?.openAccessibility(first: first) }
        guide.onGranted = { [weak self] in self?.bringBack() }
        guide.onFinish = { [weak self] in self?.finish() }
    }

    func show() {
        settings.catPreview = guide.step.pose
        if !window.isVisible {
            window.center()
            let screen = (window.screen ?? NSScreen.main)?.visibleFrame ?? .zero
            window.setFrameTopLeftPoint(NSPoint(x: window.frame.minX,
                                                y: min(window.frame.maxY, screen.maxY - CatCompanion.rise)))
        }
        bringBack()
        cat.show()
        watch?.invalidate()
        watch = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.guide.refresh() }
        }
    }

    func shortcutPressed() -> Bool { !isLeaving && guide.shortcutPressed() }

    private func bringBack() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// Steps aside for System Settings. The first time, macOS is also asked to
    /// put Clipy in its list.
    private func openAccessibility(first: Bool) {
        if first { _ = PermissionManager.promptForAccessibility() }
        PermissionManager.openAccessibilitySettings()
        guard let screen = window.screen?.visibleFrame else { return }
        var frame = window.frame
        frame.origin.x = min(frame.minX, screen.minX + max(24, (screen.width - frame.width) * 0.12))
        window.setFrame(frame, display: true, animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    /// The window shrinks into Clipy's place in the menu bar.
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

#endif

extension Glyph.Art {
    static let guideOffline = Self(18, 18, lineWidth: 1.6,
                                   stroke: "M2 6.6 C6 3.2 12 3.2 16 6.6 M4.7 9.8 C7.2 7.8 10.8 7.8 13.3 9.8 M9 13.4 L9.01 13.4 M3 2.6 L15 15.4")
    static let guidePerson = Self(18, 18, lineWidth: 1.6,
                                  stroke: "M3.6 15.4 C4 12.8 6.2 11.4 9 11.4 C11.8 11.4 14 12.8 14.4 15.4", circles: [(9, 6, 3)])
    static let guidePause = Self(18, 18, lineWidth: 1.6, stroke: "M6.6 4 V14 M11.4 4 V14")
}
