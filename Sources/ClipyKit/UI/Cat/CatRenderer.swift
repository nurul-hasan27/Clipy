import CoreGraphics
import Foundation

/// The cat's two coats: black (shown on light) and cream (shown on dark).
enum CatCoat: Sendable {
    case black, cream
}

/// Draws one frame of the cat. Everything moves on a single clock built from
/// sine curves, so nothing stops or snaps.
enum CatRenderer {

    static let viewBox = CGSize(width: 1435, height: 1015)

    /// Draws `pose` at time `t` (seconds) into a y-down context whose units
    /// are the artwork's view box.
    static func draw(_ pose: CatPose, coat: CatCoat, time t: Double, in ctx: CGContext) {
        guard let scene = scenes[pose] else { return }
        let frame = Frame(pose: pose, time: t)
        draw(scene, frame: frame, palette: coat == .black ? .black : .cream, in: ctx)
    }

    private static func draw(_ node: Node, frame: Frame, palette: Palette, in ctx: CGContext) {
        ctx.saveGState()
        defer { ctx.restoreGState() }

        let motion = frame.motion(for: node)
        ctx.concatenate(motion?.transform ?? node.transform)
        let opacity = motion?.opacity ?? node.opacity
        if opacity < 1 { ctx.setAlpha(opacity) }

        if let path = node.name == "tail" ? frame.tail : node.path {
            if let fill = node.fill { paint(path, with: fill, alpha: 1, palette: palette, in: ctx) }
            if let stroke = node.stroke {
                ctx.setLineWidth(node.strokeWidth)
                ctx.setLineCap(node.roundCap ? .round : .butt)
                ctx.setLineJoin(.round)
                ctx.saveGState()
                ctx.addPath(path)
                ctx.replacePathWithStrokedPath()
                paint(nil, with: stroke, alpha: node.strokeOpacity, palette: palette, in: ctx)
                ctx.restoreGState()
            }
        }
        for child in node.children { draw(child, frame: frame, palette: palette, in: ctx) }
    }

    /// Fills `path`, or the context's current path when nil.
    private static func paint(_ path: CGPath?, with paint: Paint, alpha: CGFloat, palette: Palette, in ctx: CGContext) {
        if let path { ctx.beginPath(); ctx.addPath(path) }
        switch paint {
        case .color(let name):
            let color = palette.color(name)
            ctx.setFillColor(alpha < 1 ? color.copy(alpha: alpha)! : color)
            ctx.fillPath()
        case .gradient(let id):
            ctx.saveGState()
            let box = ctx.boundingBoxOfPath
            ctx.clip()
            let options: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            switch id {
            case "fur":
                ctx.drawLinearGradient(palette.fur, start: CGPoint(x: 0, y: 290), end: CGPoint(x: 0, y: 750), options: options)
            case "tail":
                ctx.drawLinearGradient(palette.tail, start: CGPoint(x: 0, y: 600), end: CGPoint(x: 0, y: 940), options: options)
            case "set":
                ctx.drawLinearGradient(Palette.sunset, start: CGPoint(x: 0, y: box.minY), end: CGPoint(x: 0, y: box.maxY), options: options)
            default: // "shade": the soft shadow the cat sits on
                ctx.translateBy(x: box.midX, y: box.midY)
                ctx.scaleBy(x: box.width / 2, y: box.height / 2)
                ctx.drawRadialGradient(Palette.shade, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
            }
            ctx.restoreGState()
        }
    }

    // MARK: Scene

    private enum Paint {
        case color(String)
        case gradient(String)

        init?(_ value: String?) {
            guard let value, value != "none" else { return nil }
            if value.hasPrefix("url(#") {
                self = .gradient(String(value.dropFirst(5).dropLast()))
            } else if value.hasPrefix("var(--c-") {
                self = .color(String(value.dropFirst(8).dropLast()))
            } else {
                self = .color(value)
            }
        }
    }

    private final class Node {
        var name: String?
        /// Position among same-named nodes of the pose.
        var index = 0
        var anchor = CGPoint.zero
        var count: CGFloat = 1
        var path: CGPath?
        var fill: Paint?
        var stroke: Paint?
        var strokeWidth: CGFloat = 1
        var strokeOpacity: CGFloat = 1
        var roundCap = false
        var opacity: CGFloat = 1
        var transform = CGAffineTransform.identity
        var children: [Node] = []
    }

    private static let scenes: [CatPose: Node] = CatArtwork.markup.compactMapValues { SceneParser.parse($0) }

    private final class SceneParser: NSObject, XMLParserDelegate {
        private let root = Node()
        private var stack: [(node: Node, style: [String: String])] = []
        private var seen: [String: Int] = [:]

        static func parse(_ markup: String) -> Node? {
            let delegate = SceneParser()
            delegate.stack = [(delegate.root, [:])]
            let parser = XMLParser(data: Data(markup.utf8))
            parser.delegate = delegate
            return parser.parse() ? delegate.root : nil
        }

        func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?,
                    qualifiedName: String?, attributes a: [String: String]) {
            func value(_ key: String) -> CGFloat { CGFloat(Double(a[key] ?? "") ?? 0) }
            // Paint attributes inherit from enclosing groups; the rest do not.
            let inherited = ["fill", "stroke", "stroke-width", "stroke-linecap"]
            let style = stack.last!.style.merging(a.filter { inherited.contains($0.key) }) { $1 }

            let node = Node()
            node.name = a["data-n"]
            if let name = node.name {
                node.index = seen[name, default: 0]
                seen[name] = node.index + 1
            }
            node.anchor = CGPoint(x: value("data-x"), y: value("data-y"))
            node.count = max(1, value("data-of"))
            if let t = a["transform"] { node.transform = SVGPath.transform(t) }
            if a["opacity"] != nil { node.opacity = value("opacity") }

            switch element {
            case "path":
                node.path = SVGPath.parse(a["d"] ?? "")
            case "ellipse", "circle":
                let rx = element == "circle" ? value("r") : value("rx")
                let ry = element == "circle" ? value("r") : value("ry")
                node.path = CGPath(ellipseIn: CGRect(x: value("cx") - rx, y: value("cy") - ry, width: rx * 2, height: ry * 2), transform: nil)
            default: break
            }
            if node.path != nil {
                node.fill = Paint(style["fill"])
                node.stroke = Paint(style["stroke"])
                node.strokeWidth = CGFloat(Double(style["stroke-width"] ?? "") ?? 1)
                node.roundCap = style["stroke-linecap"] == "round"
                if a["stroke-opacity"] != nil { node.strokeOpacity = value("stroke-opacity") }
            }
            stack.last!.node.children.append(node)
            stack.append((node, style))
        }

        func parser(_ parser: XMLParser, didEndElement: String, namespaceURI: String?, qualifiedName: String?) {
            stack.removeLast()
        }
    }

    // MARK: Colours

    private struct Palette {
        let colors: [String: CGColor]
        let fur: CGGradient
        let tail: CGGradient

        init(_ hex: [String: UInt32]) {
            colors = hex.mapValues { CGColor.hex($0) }
            fur = Self.gradient([(hex["top"]!, 0), (hex["mid"]!, 0.55), (hex["low"]!, 1)])
            tail = Self.gradient([(hex["t1"]!, 0), (hex["t2"]!, 1)])
        }

        func color(_ name: String) -> CGColor {
            if let c = colors[name] { return c }
            if name == "#fff" { return CGColor.hex(0xFFFFFF) }
            return CGColor.hex(UInt32(name.dropFirst(), radix: 16) ?? 0)
        }

        static func gradient(_ stops: [(UInt32, CGFloat)]) -> CGGradient {
            CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                       colors: stops.map { CGColor.hex($0.0) } as CFArray, locations: stops.map(\.1))!
        }

        static let sunset = gradient([(0xF9C35B, 0), (0xEE7E5E, 1)])
        static let shade = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      colors: [CGColor.hex(0x26315E, alpha: 0.42), CGColor.hex(0x26315E, alpha: 0)] as CFArray,
                                      locations: [0, 1])!

        static let black = Palette([
            "line": 0x1C1B21, "top": 0x67615D, "mid": 0x57524F, "low": 0x47434A, "t1": 0x4C484A, "t2": 0x625C58,
            "hi": 0x8A837D, "ear": 0xEE9296, "nose": 0xF5A48F, "eye": 0xF4C65E, "pupil": 0x1C1B21,
            "mouth": 0x8C3A45, "tongue": 0xF0898F, "gold": 0xF2B23C, "dusk": 0xE9836B
        ])
        static let cream = Palette([
            "line": 0x5B3A33, "top": 0xFFFAF2, "mid": 0xFDF2E5, "low": 0xEFD9C8, "t1": 0xF3E0D0, "t2": 0xFFF7EC,
            "hi": 0xFFFFFF, "ear": 0xF3A49C, "nose": 0xEF8E86, "eye": 0x6B4334, "pupil": 0x341C18,
            "mouth": 0x8C3F42, "tongue": 0xF29AA0, "gold": 0xF6CF78, "dusk": 0xE08C86
        ])
    }

    // MARK: Motion

    private struct Motion {
        var transform: CGAffineTransform
        var opacity: CGFloat?
    }

    /// Where every moving part is at one instant.
    private struct Frame {
        let tail: CGPath
        private let t: Double
        private var parts: [String: CGAffineTransform] = [:]
        private var lid: CGFloat = 1

        init(pose: CatPose, time t: Double) {
            self.t = t
            tail = Tail.path(for: pose, time: t)

            let id = CGAffineTransform.identity
            let breath = sin(t * 1.5), after = sin(t * 1.5 - 0.55)
            func grow(_ x: Double, _ sx: Double, _ sy: Double) -> CGAffineTransform {
                id.scaled(x: 1 + sx, y: 1 + sy, about: CGPoint(x: x, y: 732))
            }
            var head = (x: 0.0, y: -8 * after, turn: -0.9 * after)
            var body = grow(950, 0.010 * breath, 0.042 * breath)

            switch pose {
            case .sleep: break
            case .loaf:
                head = (3 * sin(t * 0.7), -7 * after, 2.2 * sin(t * 0.7))
                lid = 0.82 + 0.20 * sin(t * 0.9)
            case .drowsy:
                let n = 0.5 + 0.5 * sin(t * 1.05 + 0.55 * sin(t * 1.05))
                head = (-6 * (1 - n), -52 * n + 2, -1 + 4.5 * n)
                lid = 0.14 + 0.52 * n
                let y = 0.30 + 0.70 * smooth(0.5 + 0.5 * sin(t * 0.7 - 0.8))
                parts["yawn"] = id.scaled(x: 0.62 + 0.38 * y, y: y, about: CGPoint(x: 671, y: 598))
            case .play:
                head = (5 * sin(t * 1.8), -6 * after, 4.5 * sin(t * 1.8 - 0.4))
                body = grow(890, 0.008 * breath, 0.018 * breath)
                parts["wave"] = id.rotated(degrees: -10 + (6 + 2 * sin(t * 0.8)) * sin(t * 5.2), about: CGPoint(x: 756, y: 486))
                let u = (t + 1).truncatingRemainder(dividingBy: 3.9) / 0.30
                lid = 1 - 0.94 * (u < 1 ? pow(sin(u * .pi), 2) : 0)
            case .wash:
                let w = sin(t * 3.4), l = sin(t * 3.4 - 1.1)
                head = (3 * l, 7 * l, 2.6 * l - 1)
                body = grow(890, 0.008 * breath, 0.018 * breath)
                parts["wash"] = id.translatedBy(x: 4 * w, y: -13 * w).rotated(degrees: 3 * w, about: CGPoint(x: 760, y: 500))
                parts["tongue"] = id.scaled(x: 1, y: 0.80 + 0.28 * l, about: CGPoint(x: 674, y: 606))
            case .stretch:
                let s = sin(t * 1.35), a = sin(t * 1.35 - 0.6)
                head = (-10 * a, 9 * a, -3.4 * a)
                let skew = CGAffineTransform(a: 1, b: 0, c: tan(1.6 * s * .pi / 180), d: 1, tx: 0, ty: 0)
                body = CGAffineTransform(translationX: -1150, y: -732)
                    .concatenating(CGAffineTransform(scaleX: 1 + 0.012 * s, y: 1 + 0.045 * s))
                    .concatenating(skew)
                    .concatenating(CGAffineTransform(translationX: 1150, y: 732))
                parts["far"] = id.translatedBy(x: -13 * sin(t * 1.35 - 0.35), y: 0)
                parts["yawn"] = id.scaled(x: 0.94 + 0.08 * a, y: 0.86 + 0.20 * a, about: CGPoint(x: 671, y: 596))
            }
            parts["body"] = body
            parts["chest"] = grow(700, 0.004 * breath, 0.02 * breath)
            parts["head"] = id.translatedBy(x: head.x, y: head.y).rotated(degrees: head.turn, about: CGPoint(x: 690, y: 640))
            let pulse = 1 + 0.05 * sin(t * 2)
            parts["rays"] = id.rotated(degrees: (t * 9).truncatingRemainder(dividingBy: 360)).scaledBy(x: pulse, y: pulse)
        }

        func motion(for node: Node) -> Motion? {
            guard let name = node.name else { return nil }
            let id = CGAffineTransform.identity
            switch name {
            case "lid", "blink":
                return Motion(transform: id.scaled(x: 1, y: lid, about: CGPoint(x: 0, y: node.anchor.y)))
            case "float":
                return Motion(transform: id.translatedBy(x: node.anchor.x, y: node.anchor.y + 7 * sin(t * 0.9))
                    .rotated(degrees: 3 * sin(t * 0.6)))
            case "star":
                let i = Double(node.index)
                let q = 0.5 + 0.5 * sin(t * (1.7 + 0.35 * i) + i * 2.1), s = 0.68 + 0.36 * q
                return Motion(transform: id.scaledBy(x: s, y: s).rotated(degrees: 10 * sin(t * 0.8 + i)), opacity: 0.35 + 0.65 * q)
            case "z": // each z rises, sways and fades on the same loop, evenly spaced
                let u = (t / 5.4 + Double(node.index) / node.count + 0.12).truncatingRemainder(dividingBy: 1)
                let z = 0.45 + 0.80 * sin(u * .pi / 2)
                return Motion(transform: id
                    .translatedBy(x: 338 - 96 * u + 24 * sin(u * 6.6 + 0.6), y: 440 - 400 * u)
                    .rotated(degrees: -6 + 10 * sin(u * 6.6 + 1.8))
                    .scaledBy(x: z, y: z),
                              opacity: min(1, u / 0.18) * min(1, (1 - u) / 0.38))
            default:
                return parts[name].map { Motion(transform: $0) }
            }
        }
    }

    private static func smooth(_ x: Double) -> Double { x * x * (3 - 2 * x) }

    /// The tail is a chain of short segments whose angles follow a base curve
    /// plus a travelling wave.
    private struct Tail {
        var from: CGPoint
        var turn: [(at: Double, angle: Double)]
        var count = 16
        var amplitude = 34.0
        var speed = 2.3

        private static let hang = Tail(from: CGPoint(x: 1112, y: 612),
                                       turn: [(0, 18), (0.2, 58), (0.36, 98), (0.6, 142), (0.8, 118), (1, 86)])

        private static func shape(for pose: CatPose) -> Tail {
            switch pose {
            case .sleep, .drowsy:
                return hang
            case .loaf:
                var tail = hang
                tail.amplitude = 38
                tail.speed = 2.1
                return tail
            case .wash:
                return Tail(from: CGPoint(x: 1020, y: 634),
                            turn: [(0, 14), (0.2, 48), (0.4, 92), (0.6, 128), (0.8, 112), (1, 84)])
            case .play:
                return Tail(from: CGPoint(x: 1030, y: 660),
                            turn: [(0, 8), (0.2, -30), (0.42, -82), (0.68, -96), (1, -52)],
                            count: 17, amplitude: 30, speed: 3.6)
            case .stretch:
                return Tail(from: CGPoint(x: 1128, y: 392),
                            turn: [(0, -58), (0.3, -74), (0.6, -98), (1, -140)],
                            count: 14, amplitude: 26, speed: 2.6)
            }
        }

        static func path(for pose: CatPose, time t: Double) -> CGPath {
            let c = shape(for: pose), n = c.count
            let swell = 0.88 + 0.12 * sin(t * 0.61)
            var points = [c.from]
            for i in 1...n {
                let s = Double(i) / Double(n)
                var j = 0
                while j < c.turn.count - 2 && s > c.turn[j + 1].at { j += 1 }
                let a = c.turn[j], b = c.turn[j + 1]
                let base = a.angle + (b.angle - a.angle) * smooth((s - a.at) / (b.at - a.at))
                let wave = (3 + c.amplitude * pow(s, 1.25)) * swell * sin(t * c.speed - s * 1.7)
                let angle = (base + wave) * .pi / 180
                let p = points[i - 1]
                points.append(CGPoint(x: p.x + 25 * cos(angle), y: p.y + 25 * sin(angle)))
            }
            // Catmull-Rom through the points, as cubic Béziers.
            let path = CGMutablePath()
            path.move(to: points[0])
            for i in 0..<n {
                let a = points[max(0, i - 1)], b = points[i], e = points[i + 1], f = points[min(n, i + 2)]
                path.addCurve(to: e,
                              control1: CGPoint(x: b.x + (e.x - a.x) / 6, y: b.y + (e.y - a.y) / 6),
                              control2: CGPoint(x: e.x - (f.x - b.x) / 6, y: e.y - (f.y - b.y) / 6))
            }
            return path
        }
    }
}

extension CGColor {
    static func hex(_ value: UInt32, alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255, alpha: alpha)
    }
}
