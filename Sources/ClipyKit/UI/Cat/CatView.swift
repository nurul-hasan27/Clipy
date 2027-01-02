import AppKit
import SwiftUI

/// The animated cat. `size` is the artwork's nominal 201 × 142 pt times `scale`;
/// moving parts may spill slightly past it, as in the design.
struct CatView: View {
    let pose: CatPose
    let coat: CatCoat
    var scale: CGFloat = 1
    var paused = false

    static let size = CGSize(width: 201, height: 142)
    private static let bleed: CGFloat = 12

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: paused || reduceMotion)) { timeline in
            let time = reduceMotion ? 1.2 : timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, _ in
                context.withCGContext { cg in
                    let bleed = Self.bleed * scale
                    let unit = Self.size.width * scale / CatRenderer.viewBox.width
                    cg.translateBy(x: bleed, y: bleed)
                    cg.scaleBy(x: unit, y: unit)
                    CatRenderer.draw(pose, coat: coat, time: time, in: cg)
                }
            }
        }
        .padding(-Self.bleed * scale)
        .frame(width: Self.size.width * scale, height: Self.size.height * scale)
        .modifier(CatEntrance())
        .id(pose) // a new mood hops in
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A small squash-and-settle when the cat appears or changes mood.
private struct CatEntrance: ViewModifier {
    @State private var landed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(x: landed ? 1 : 1.05, y: landed ? 1 : 0.86, anchor: UnitPoint(x: 0.59, y: 0.72))
            .opacity(landed ? 1 : 0)
            .onAppear {
                withAnimation(reduceMotion ? nil : .timingCurve(0.25, 1.25, 0.4, 1, duration: 0.5)) { landed = true }
            }
    }
}

/// The click-through window that lets the cat sit on the top edge of a Clipy
/// window. It follows its host as a child window.
@MainActor
final class CatCompanion {

    /// How far the cat rises above its host's top edge.
    static let rise: CGFloat = 94
    private static let margin: CGFloat = 12

    private final class Visibility: ObservableObject {
        @Published var isVisible = false
    }

    private struct Perch: View {
        @ObservedObject var settings: SettingsStore
        @ObservedObject var visibility: Visibility
        @Environment(\.colorScheme) private var colorScheme

        var body: some View {
            ZStack {
                if settings.showCat && visibility.isVisible {
                    TimelineView(.periodic(from: .now, by: 10)) { timeline in
                        CatView(pose: settings.catPose(at: timeline.date),
                                coat: settings.catCoat.resolved(dark: colorScheme == .dark))
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private let panel: NSPanel
    private let visibility = Visibility()
    private unowned let host: NSWindow

    init(host: NSWindow, settings: SettingsStore) {
        self.host = host
        let size = NSSize(width: CatView.size.width + Self.margin * 2, height: CatView.size.height + Self.margin * 2)
        panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        let hosting = NSHostingView(rootView: Perch(settings: settings, visibility: visibility))
        hosting.sizingOptions = []
        panel.contentView = hosting
    }

    /// Places the cat on the host's top-right corner and shows it.
    func show() {
        visibility.isVisible = true
        panel.level = host.level
        panel.collectionBehavior = host.collectionBehavior
        panel.alphaValue = host.alphaValue
        fit()
        if panel.parent == nil { host.addChildWindow(panel, ordered: .above) }
    }

    private var place: NSPoint {
        NSPoint(x: host.frame.maxX - CatView.size.width - Self.margin,
                y: host.frame.maxY + Self.rise - CatView.size.height - Self.margin)
    }
    var isInPlace: Bool { panel.parent === host && panel.frame.origin == place }

    func fit() { if panel.frame.origin != place { panel.setFrameOrigin(place) } }

    func fade(to alpha: CGFloat) {
        panel.animator().alphaValue = alpha
    }

    func hide() {
        visibility.isVisible = false
        host.removeChildWindow(panel)
        panel.orderOut(nil)
    }
}
