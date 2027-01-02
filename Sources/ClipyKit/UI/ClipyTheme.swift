import AppKit
import SwiftUI

/// Clipy's glass palette, one set per appearance.
struct Palette {
    var ink: Color
    var secondary: Color
    /// Glass slab, top to bottom.
    var glass: [Color]
    /// Edge light: the lit corners of a surface, and its sides.
    var rimLit: Color
    var rim: Color
    /// Cards and tiles, top to bottom.
    var card: [Color]
    /// Raised controls, top to bottom.
    var control: [Color]
    var selected: Color
    /// Flat fills: resting segment, pressed key, groove, divider.
    var tile: Color
    var button: Color
    var track: Color
    var hairline: Color
    /// The Paste pill: at rest, under the pointer, and its outline.
    var pill: Color
    var pillHover: Color
    var pillLine: Color
    /// Contact and cast shadows.
    var edge: Color
    var shadow: Color
    var accent: Color

    static let light = Palette(
        ink: .hex(0x1D1D1F), secondary: .hex(0x4A4B52),
        glass: [.hex(0xFAFBFF, 0.62), .hex(0xF4F7FF, 0.46), .hex(0xF0F5FF, 0.52)],
        rimLit: .white.opacity(0.95), rim: .white.opacity(0.38),
        card: [.white.opacity(0.8), .white.opacity(0.66)], control: [.white.opacity(0.88), .white.opacity(0.66)],
        selected: .white.opacity(0.92), tile: .white.opacity(0.5),
        button: .hex(0x1E2846, 0.09), track: .hex(0x1E2846, 0.085), hairline: .hex(0x1E2846, 0.1),
        pill: .hex(0x1E2846, 0.075), pillHover: .hex(0x1E2846, 0.13), pillLine: .hex(0x1E2846, 0.08),
        edge: .hex(0x14224A, 0.07), shadow: .hex(0x14224A, 0.13), accent: .hex(0x0062D6))

    static let dark = Palette(
        ink: .hex(0xF5F5F7), secondary: .hex(0xB4B5BE),
        glass: [.hex(0x2C2D34, 0.74), .hex(0x1C1D23, 0.74), .hex(0x18191F, 0.76)],
        rimLit: .white.opacity(0.3), rim: .white.opacity(0.07),
        card: [.white.opacity(0.1), .white.opacity(0.065)], control: [.white.opacity(0.17), .white.opacity(0.11)],
        selected: .white.opacity(0.15), tile: .white.opacity(0.1),
        button: .white.opacity(0.12), track: .white.opacity(0.075), hairline: .white.opacity(0.09),
        pill: .white.opacity(0.14), pillHover: .white.opacity(0.22), pillLine: .white.opacity(0.1),
        edge: .black.opacity(0.18), shadow: .black.opacity(0.22), accent: .hex(0x0A6FE8))

    /// Primary buttons and the current sidebar row.
    static let primary = [Color.hex(0x1F7EF0), Color.hex(0x0066DB)]
    static let danger = [Color.hex(0xE0524C), Color.hex(0xC42B27)]
    static let success = Color.hex(0x1F9D4D)
    static let warning = Color.hex(0xB45A00)
}

extension ColorScheme {
    var palette: Palette { self == .dark ? .dark : .light }
}

extension Color {
    static func hex(_ value: UInt32, _ opacity: Double = 1) -> Color {
        Color(cgColor: .hex(value, alpha: opacity))
    }
}

/// What lies behind the window, frosted. macOS 26's glass keeps the colours
/// behind it and bends them at the rim; a thin layer of classic blur on top
/// evens out text and other fine detail. Older versions get the blur alone.
private struct Backdrop: NSViewRepresentable {
    let radius: CGFloat

    func makeNSView(context: Context) -> NSView {
        let blur = NSVisualEffectView()
        blur.blendingMode = .behindWindow
        blur.state = .active // the panel never makes the app active
        blur.maskImage = Self.mask(radius: radius)
        guard #available(macOS 26.0, *) else {
            blur.material = .fullScreenUI
            return blur
        }
        blur.material = .hudWindow
        blur.alphaValue = 0.35
        let glass = NSGlassEffectView()
        glass.style = .regular
        glass.cornerRadius = radius
        glass.contentView = NSView()
        // Glass casts a small shadow of its own, cut off square at the window's
        // corners. Clipping to the slab's shape removes it.
        let container = NSView()
        container.wantsLayer = true
        container.layer?.cornerRadius = radius
        container.layer?.masksToBounds = true
        for view in [glass, blur] {
            view.autoresizingMask = [.width, .height]
            container.addSubview(view)
        }
        return container
    }

    func updateNSView(_ view: NSView, context: Context) {}

    private static func mask(radius: CGFloat) -> NSImage {
        let side = radius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}

/// Hairline of light around a surface, brightest at two opposite corners.
struct GlassRim: View {
    let radius: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = colorScheme.palette
        RoundedRectangle(cornerRadius: radius, style: .circular)
            .strokeBorder(LinearGradient(stops: [
                .init(color: palette.rimLit, location: 0), .init(color: palette.rim, location: 0.34),
                .init(color: palette.rim, location: 0.62), .init(color: palette.rimLit, location: 1)
            ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
            .allowsHitTesting(false)
    }
}

/// A shadow that stays outside its surface, so it never darkens translucent glass.
struct CastShadow: View {
    let radius: CGFloat
    let color: Color
    let blur: CGFloat
    var spread: CGFloat = 0
    let y: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .circular)
        shape.inset(by: -spread).fill(color).blur(radius: blur).offset(y: y)
            .mask {
                Rectangle().padding(-(blur * 3 + y))
                    .overlay(shape.blendMode(.destinationOut))
                    .compositingGroup()
            }
            .allowsHitTesting(false)
    }
}

/// The soft shadow under a Clipy window. macOS's own window shadow comes with a
/// hard dark-and-light outline, so those windows turn it off and use this: a
/// click-through window tucked beneath, empty where the glass is.
@MainActor
final class SoftShadow {
    private static let margin: CGFloat = 150
    private let panel: NSPanel
    private unowned let host: NSWindow
    private var observers: [NSObjectProtocol] = []

    init(host: NSWindow, radius: CGFloat) {
        self.host = host
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        let hosting = NSHostingView(rootView: ZStack {
            CastShadow(radius: radius, color: .hex(0x080E22, 0.14), blur: 12, y: 10)
            CastShadow(radius: radius, color: .hex(0x080E22, 0.34), blur: 40, y: 36)
        }
        .padding(Self.margin)
        .ignoresSafeArea()
        .accessibilityHidden(true))
        hosting.sizingOptions = []
        panel.contentView = hosting
        host.hasShadow = false
        // A child window is moved by steps, which can drift from a host that is
        // being animated. Its place is set outright instead.
        for name in [NSWindow.didResizeNotification, NSWindow.didMoveNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: host, queue: nil) { [weak self] _ in
                MainActor.assumeIsolated { self?.fit() }
            })
        }
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    private var place: NSRect { host.frame.insetBy(dx: -Self.margin, dy: -Self.margin) }
    var isInPlace: Bool { panel.parent === host && panel.frame == place }

    func fit() {
        guard panel.frame != place else { return }
        panel.setFrame(place, display: panel.frame.size != place.size)
    }

    func show() {
        panel.level = host.level
        panel.collectionBehavior = host.collectionBehavior
        panel.alphaValue = host.alphaValue
        fit()
        if panel.parent == nil { host.addChildWindow(panel, ordered: .below) }
    }

    func fade(to alpha: CGFloat) { panel.animator().alphaValue = alpha }

    func hide() {
        host.removeChildWindow(panel)
        panel.orderOut(nil)
    }
}

/// The glass slab every Clipy window is made of.
struct GlassBackground: View {
    let radius: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = colorScheme.palette
        let shape = RoundedRectangle(cornerRadius: radius, style: .circular)
        ZStack {
            Backdrop(radius: radius)
            shape.fill(LinearGradient(stops: [
                .init(color: palette.glass[0], location: 0), .init(color: palette.glass[1], location: 0.4),
                .init(color: palette.glass[2], location: 1)
            ], startPoint: UnitPoint(x: 0.4, y: 0), endPoint: UnitPoint(x: 0.6, y: 1)))
            GlassRim(radius: radius)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// A translucent card, as used by Settings groups and banners.
struct TileBackground: View {
    let radius: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = colorScheme.palette
        RoundedRectangle(cornerRadius: radius, style: .circular)
            .fill(LinearGradient(colors: palette.card, startPoint: .top, endPoint: .bottom))
            .overlay(GlassRim(radius: radius))
            .background(CastShadow(radius: radius, color: palette.edge, blur: 0.5, y: 1))
    }
}

/// A clip's tile: a card washed with the colour of its kind.
struct ClipTileBackground: View {
    let radius: CGFloat
    let tint: Color
    let isSelected: Bool
    var ring = Ring.accent
    @Environment(\.colorScheme) private var colorScheme

    enum Ring {
        case accent
        /// The logo's gold, set just off the glass.
        case gold
    }

    var body: some View {
        let palette = colorScheme.palette
        let shape = RoundedRectangle(cornerRadius: radius, style: .circular)
        shape.fill(LinearGradient(colors: isSelected ? [palette.selected, palette.selected] : palette.card,
                                  startPoint: .top, endPoint: .bottom))
            .overlay(shape.fill(LinearGradient(colors: [tint.opacity(0.15), tint.opacity(0.09)], startPoint: .top, endPoint: .bottom)))
            .overlay(GlassRim(radius: radius))
            .background(CastShadow(radius: radius, color: palette.shadow, blur: isSelected ? 8 : 5,
                                   spread: isSelected ? -4 : -3, y: isSelected ? 9 : 5))
            .background {
                if isSelected && ring == .gold {
                    CastShadow(radius: radius, color: .hex(0xEC6E10, 0.42), blur: 9, spread: -6, y: 10)
                }
            }
            .overlay {
                if isSelected {
                    switch ring {
                    case .accent:
                        RoundedRectangle(cornerRadius: radius + 2, style: .circular)
                            .strokeBorder(palette.accent, lineWidth: 2)
                            .padding(-2)
                    case .gold:
                        RoundedRectangle(cornerRadius: radius + 3.5, style: .circular)
                            .strokeBorder(LinearGradient(stops: [
                                .init(color: .hex(0xFFC93A), location: 0), .init(color: .hex(0xFB8A1C), location: 0.55),
                                .init(color: .hex(0xF0640C), location: 1)
                            ], startPoint: UnitPoint(x: 0.2, y: 0), endPoint: UnitPoint(x: 0.8, y: 1)), lineWidth: 1.75)
                            .padding(-3.5)
                    }
                }
            }
    }
}

/// A small raised piece of glass: buttons, menus, the tab bubble.
struct ControlBackground: View {
    var radius: CGFloat
    var fill: [Color]?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = colorScheme.palette
        RoundedRectangle(cornerRadius: radius, style: .circular)
            .fill(LinearGradient(colors: fill ?? palette.control, startPoint: .top, endPoint: .bottom))
            .overlay(GlassRim(radius: radius).opacity(fill == nil ? 1 : 0.4))
            .background(CastShadow(radius: radius, color: fill.map { $0[1].opacity(0.4) } ?? palette.shadow, blur: 2.5, spread: -0.5, y: 2))
    }
}

/// Pill-shaped text button used across Settings.
struct PillButtonStyle: ButtonStyle {
    var fill: [Color]?
    var height: CGFloat = 28
    var textSize: CGFloat = 13
    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: textSize, weight: .medium))
            .foregroundStyle(fill == nil ? colorScheme.palette.ink : .white)
            .lineLimit(1)
            .padding(.horizontal, height / 2)
            .frame(height: height)
            .background(ControlBackground(radius: height / 2, fill: fill))
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// Round icon button.
struct RoundButtonStyle: ButtonStyle {
    var size: CGFloat = 28
    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(colorScheme.palette.ink)
            .frame(width: size, height: size)
            .background(ControlBackground(radius: size / 2))
            .contentShape(Circle())
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// The wide switch from the design.
struct GlassToggleStyle: ToggleStyle {
    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) { configuration.isOn.toggle() }
        } label: {
            ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                Capsule().fill(configuration.isOn ? colorScheme.palette.accent : .hex(0x8D94A6))
                Capsule().fill(.white)
                    .shadow(color: .hex(0x141E3C, 0.3), radius: 2, y: 1)
                    .frame(width: 26, height: 20)
                    .padding(2)
            }
            .frame(width: 44, height: 24)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

/// Line icons drawn for the design. Coordinates are in `box` units.
struct Glyph: View {
    let art: Art
    var size: CGFloat?

    struct Art {
        var box: CGSize
        var lineWidth: CGFloat
        var strokes: Path
        var fills: Path

        init(_ width: CGFloat, _ height: CGFloat, lineWidth: CGFloat, stroke: String = "",
             circles: [(x: CGFloat, y: CGFloat, r: CGFloat)] = [], fill: String = "") {
            box = CGSize(width: width, height: height)
            self.lineWidth = lineWidth
            strokes = Path(SVGPath.parse(stroke))
            for c in circles {
                strokes.addEllipse(in: CGRect(x: c.x - c.r, y: c.y - c.r, width: c.r * 2, height: c.r * 2))
            }
            fills = Path(SVGPath.parse(fill))
        }
    }

    var body: some View {
        let scale = (size ?? art.box.width) / art.box.width
        let transform = CGAffineTransform(scaleX: scale, y: scale)
        ZStack {
            art.strokes.applying(transform)
                .stroke(style: StrokeStyle(lineWidth: art.lineWidth * scale, lineCap: .round, lineJoin: .round))
            art.fills.applying(transform).fill(style: FillStyle(eoFill: true))
        }
        .frame(width: art.box.width * scale, height: art.box.height * scale)
        .accessibilityHidden(true)
    }
}

extension Glyph.Art {
    static let search = Self(16, 16, lineWidth: 1.7, stroke: "M10.5 10.5 L14 14", circles: [(6.8, 6.8, 4.9)])
    /// A T between viewfinder corners: the words in a picture.
    static let words = Self(16, 16, lineWidth: 1.3, stroke: "M2 5 V3.4 A1.4 1.4 0 0 1 3.4 2 H5 M11 2 H12.6 A1.4 1.4 0 0 1 14 3.4 V5 M14 11 V12.6 A1.4 1.4 0 0 1 12.6 14 H11 M5 14 H3.4 A1.4 1.4 0 0 1 2 12.6 V11 M5.2 5.4 H10.8 M8 5.4 V10.9")
    static let pin = Self(16, 16, lineWidth: 1.2,
                          stroke: "M5.3 1.9 H10.7 M6.2 1.9 L5.8 6.9 C4.5 7.4 3.6 8.5 3.6 9.7 H12.4 C12.4 8.5 11.5 7.4 10.2 6.9 L9.8 1.9 M8 9.7 V14.4")
    static let pinned = Self(16, 16, lineWidth: 0,
                             fill: "M5.2 1.2 H10.8 A.8 .8 0 0 1 10.8 2.8 H10.3 L10.7 6.6 C12.1 7.3 13 8.5 13 9.7 A.6 .6 0 0 1 12.4 10.3 H8.7 V14 L8 15.4 L7.3 14 V10.3 H3.6 A.6 .6 0 0 1 3 9.7 C3 8.5 3.9 7.3 5.3 6.6 L5.7 2.8 H5.2 A.8 .8 0 0 1 5.2 1.2 Z")
    static let returnKey = Self(12, 12, lineWidth: 1.3, stroke: "M10.5 2.5 V5.2 A1.8 1.8 0 0 1 8.7 7 H1.8 M4.2 4.4 L1.6 7 L4.2 9.6")
    static let trash = Self(16, 16, lineWidth: 1.35,
                            stroke: "M2.4 4 H13.6 M5.8 4 V2.9 A1.1 1.1 0 0 1 6.9 1.8 H9.1 A1.1 1.1 0 0 1 10.2 2.9 V4 M3.7 4 L4.3 12.8 A1.5 1.5 0 0 0 5.8 14.2 H10.2 A1.5 1.5 0 0 0 11.7 12.8 L12.3 4 M6.5 6.8 L6.7 11.4 M9.5 6.8 L9.3 11.4")
    static let clear = Self(12, 12, lineWidth: 1.8, stroke: "M3 3 L9 9 M9 3 L3 9")
    static let minus = Self(12, 12, lineWidth: 1.8, stroke: "M2.5 6 H9.5")
    static let chevron = Self(10, 10, lineWidth: 1.8, stroke: "M2 3.5 L5 6.5 L8 3.5")
    static let check = Self(18, 18, lineWidth: 2.4, stroke: "M4 9.5 L7.5 13 L14 5.5")
    static let bang = Self(18, 18, lineWidth: 2.4, stroke: "M9 4 V10 M9 13.8 V14")
    static let clipboard = Self(16, 18, lineWidth: 1.6,
                                stroke: "M5 3 H3.2 C2.3 3 1.6 3.7 1.6 4.6 V15 C1.6 15.9 2.3 16.6 3.2 16.6 H12.8 C13.7 16.6 14.4 15.9 14.4 15 V4.6 C14.4 3.7 13.7 3 12.8 3 H11 M5 1.4 H11 V4.6 H5 Z M4.8 8.5 H11.2 M4.8 12 H9")

    // Settings sections
    static let general = Self(18, 18, lineWidth: 1.6,
                              stroke: "M7.26 3.36 L7.56 1.54 L10.44 1.54 L10.74 3.36 L11.75 3.78 L13.26 2.71 L15.29 4.74 L14.22 6.25 L14.64 7.26 L16.46 7.56 L16.46 10.44 L14.64 10.74 L14.22 11.75 L15.29 13.26 L13.26 15.29 L11.75 14.22 L10.74 14.64 L10.44 16.46 L7.56 16.46 L7.26 14.64 L6.25 14.22 L4.74 15.29 L2.71 13.26 L3.78 11.75 L3.36 10.74 L1.54 10.44 L1.54 7.56 L3.36 7.26 L3.78 6.25 L2.71 4.74 L4.74 2.71 L6.25 3.78 Z",
                              circles: [(9, 9, 2.5)])
    static let appearance = Self(20, 20, lineWidth: 1.6, circles: [(10, 10, 7.2)], fill: "M10 2.8 A7.2 7.2 0 0 1 10 17.2 Z")
    static let cat = Self(20, 20, lineWidth: 1.6,
                          stroke: "M3.5 10.5 C3 7 3.2 4 4 3.3 C4.8 2.8 6.6 4.2 7.9 5.5 C9.3 5.2 10.7 5.2 12.1 5.5 C13.4 4.2 15.2 2.8 16 3.3 C16.8 4 17 7 16.5 10.5 C17 14.3 14 16.8 10 16.8 C6 16.8 3 14.3 3.5 10.5 Z M7.3 10.5 V11.5 M12.7 10.5 V11.5")
    static let shield = Self(20, 20, lineWidth: 1.6,
                             stroke: "M10 2.5 L16.5 4.8 V9.5 C16.5 13.5 13.8 16.3 10 17.6 C6.2 16.3 3.5 13.5 3.5 9.5 V4.8 Z")
    static let permission = Self(20, 20, lineWidth: 1.6, stroke: "M6.8 10.2 L9 12.4 L13.3 7.9", circles: [(10, 10, 7.2)])
    static let wrench = Self(20, 20, lineWidth: 1.6,
                             stroke: "M12.5 3.2 A4.2 4.2 0 0 0 9.3 9 L3.3 15 A1.6 1.6 0 0 0 5.3 17 L11.3 11 A4.2 4.2 0 0 0 16.9 7.6 L14.3 9 L11.5 8.2 L11 5.5 Z")
    static let offline = Self(20, 20, lineWidth: 1.6,
                              stroke: "M3 3 L17 17 M2.5 8 C4 6.7 5.5 5.9 7 5.5 M17.5 8 C15.3 6 12.8 5 10.3 5 M5.5 11.2 C6.3 10.5 7.3 10 8.3 9.7 M8.5 14 C9.3 13.3 10.7 13.3 11.5 14")
    static let unseen = Self(20, 20, lineWidth: 1.6,
                             stroke: "M3 3 L17 17 M8 5.2 C8.6 5.1 9.3 5 10 5 C14 5 16.8 8 18 10 C17.5 10.9 16.7 12 15.5 13 M12.5 14.6 C11.7 14.9 10.9 15 10 15 C6 15 3.2 12 2 10 C2.7 8.8 3.9 7.4 5.5 6.4")
    static let drive = Self(20, 20, lineWidth: 1.6,
                            stroke: "M3 11 L5 4.5 H15 L17 11 V15.5 H3 Z M3 11 H17 M13.5 13.3 H14.5")
    static let trayDown = Self(18, 18, lineWidth: 1.6, stroke: "M9 3 V11 M5.8 8 L9 11.2 L12.2 8 M3.2 12.4 V14 A1.4 1.4 0 0 0 4.6 15.4 H13.4 A1.4 1.4 0 0 0 14.8 14 V12.4")
    static let laptop = Self(18, 18, lineWidth: 1.6, stroke: "M4 3.6 H14 A1 1 0 0 1 15 4.6 V11.4 H3 V4.6 A1 1 0 0 1 4 3.6 Z M1.4 14 H16.6")
}

// MARK: - Clip kinds

extension ClipKind {
    /// Badge gradient, bottom colour first; it also tints the tile.
    private var colors: (base: UInt32, top: UInt32) {
        switch self {
        case .text: return (0xF5A600, 0xFFCC33)
        case .rich: return (0xF56814, 0xFF9B42)
        case .link: return (0x0070F5, 0x46A5FF)
        case .image: return (0xEE2C60, 0xFF6E8E)
        case .screenshot: return (0x8848E8, 0xB880FF)
        case .file: return (0x0A96BE, 0x50CDE8)
        case .code: return (0x20A24E, 0x5CD67C)
        case .color: return (0xE28246, 0xFAB078)
        }
    }

    var tint: Color { .hex(colors.base) }
    var badgeFill: [Color] { [.hex(colors.top), .hex(colors.base)] }

    var art: Glyph.Art { Self.glyphs[self]! }

    private static let glyphs: [ClipKind: Glyph.Art] = [
        .text: .init(16, 16, lineWidth: 1.9, stroke: "M2.6 4 H13.4 M2.6 8 H13.4 M2.6 12 H9"),
        .rich: .init(16, 16, lineWidth: 1.9, stroke: "M3.4 13 L8 2.8 L12.6 13 M5.1 9.4 H10.9"),
        .link: .init(16, 16, lineWidth: 1.9, stroke: "M6.6 9.4 a2.9 2.9 0 0 0 4.1 0 l2.2 -2.2 a2.9 2.9 0 0 0 -4.1 -4.1 l-1 1 M9.4 6.6 a2.9 2.9 0 0 0 -4.1 0 l-2.2 2.2 a2.9 2.9 0 0 0 4.1 4.1 l1 -1"),
        .image: .init(16, 16, lineWidth: 0, fill: "M3.4 2.6 H12.6 A2 2 0 0 1 14.6 4.6 V11.4 A2 2 0 0 1 12.6 13.4 H3.4 A2 2 0 0 1 1.4 11.4 V4.6 A2 2 0 0 1 3.4 2.6 Z M3 11.2 A.6 .6 0 0 0 3.5 11.9 H12.5 A.6 .6 0 0 0 13 11.2 L10.7 8.6 L9 10.2 L6.2 7 Z M10.6 4.6 a1.25 1.25 0 1 0 .01 0 Z"),
        .screenshot: .init(16, 16, lineWidth: 1.9,
                           stroke: "M2 5.4 V3.8 A1.8 1.8 0 0 1 3.8 2 H5.4 M10.6 2 H12.2 A1.8 1.8 0 0 1 14 3.8 V5.4 M14 10.6 V12.2 A1.8 1.8 0 0 1 12.2 14 H10.6 M5.4 14 H3.8 A1.8 1.8 0 0 1 2 12.2 V10.6",
                           fill: "M8 5.3 a2.7 2.7 0 1 0 .01 0 Z"),
        .file: .init(16, 16, lineWidth: 0, fill: "M4.6 1.4 H8.2 V5.2 A1.4 1.4 0 0 0 9.6 6.6 H13.2 V12.8 A1.8 1.8 0 0 1 11.4 14.6 H4.6 A1.8 1.8 0 0 1 2.8 12.8 V3.2 A1.8 1.8 0 0 1 4.6 1.4 Z M9.4 1.6 L13 5.4 H9.8 A.4 .4 0 0 1 9.4 5 Z"),
        .code: .init(16, 16, lineWidth: 1.9, stroke: "M4.6 4.4 L1.6 8 L4.6 11.6 M11.4 4.4 L14.4 8 L11.4 11.6 M9.2 3.4 L6.8 12.6"),
        .color: .init(16, 16, lineWidth: 0, fill: "M8 1.8 C10.8 5 12.6 7.6 12.6 9.9 A4.6 4.6 0 0 1 3.4 9.9 C3.4 7.6 5.2 5 8 1.8 Z")
    ]
}

/// The round coloured badge naming a clip's kind.
struct KindBadge: View {
    let kind: ClipKind
    private static let wheel = [0xFF5A52, 0xFFB52E, 0x43C766, 0x2E9BFF, 0x9B5CF5, 0xFF5A9A, 0xFF5A52].map { Color.hex($0) }

    var body: some View {
        Glyph(art: kind.art, size: 13)
            .foregroundStyle(.white)
            .frame(width: 20, height: 20)
            .background {
                if kind == .color {
                    Circle().fill(AngularGradient(colors: Self.wheel, center: .center, angle: .degrees(-70)))
                } else {
                    Circle().fill(LinearGradient(colors: kind.badgeFill, startPoint: .top, endPoint: .bottom))
                }
            }
    }
}

/// The app's logo, light or dark, from the bundle's resources.
struct LogoView: View {
    let size: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    private static let light = Bundle.main.image(forResource: "LogoLight")
    private static let dark = Bundle.main.image(forResource: "LogoDark")

    var body: some View {
        if let image = (colorScheme == .dark ? Self.dark : Self.light) ?? NSApp.applicationIconImage {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        }
    }
}
