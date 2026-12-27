import CoreGraphics
import Foundation

/// Minimal SVG helpers for the bundled artwork: path commands M L H V C A Z,
/// absolute or relative (lowercase), and transform lists. Not a general SVG implementation.
enum SVGPath {

    static func parse(_ d: String) -> CGPath {
        let path = CGMutablePath()
        let scanner = Scanner(string: d)
        scanner.charactersToBeSkipped = CharacterSet(charactersIn: " ,\n\t")
        let commands = CharacterSet(charactersIn: "MLHVCAZmlhvcaz")
        var command: Character = "M"
        var origin = CGPoint.zero // what relative coordinates count from
        var point = CGPoint.zero

        func number() -> CGFloat { CGFloat(scanner.scanDouble() ?? 0) }
        func pair() -> CGPoint { let x = number(); return CGPoint(x: origin.x + x, y: origin.y + number()) }

        while !scanner.isAtEnd {
            let before = scanner.currentIndex
            if let c = scanner.scanCharacters(from: commands)?.last { command = c }
            let relative = command.isLowercase
            origin = relative ? point : .zero
            switch Character(command.uppercased()) {
            case "M":
                point = pair()
                path.move(to: point)
                command = relative ? "l" : "L" // further pairs are implicit line-tos
            case "L":
                point = pair()
                path.addLine(to: point)
            case "H":
                point.x = origin.x + number()
                path.addLine(to: point)
            case "V":
                point.y = origin.y + number()
                path.addLine(to: point)
            case "C":
                let a = pair(), b = pair()
                point = pair()
                path.addCurve(to: point, control1: a, control2: b)
            case "A":
                let radius = number()
                _ = number(); _ = number() // ry (== rx here) and rotation
                let large = number() != 0, sweep = number() != 0
                let end = pair()
                addArc(to: path, from: point, to: end, radius: radius, large: large, sweep: sweep)
                point = end
            default: // Z
                path.closeSubpath()
                point = path.currentPoint
            }
            if scanner.currentIndex == before { break } // malformed input: never loop
        }
        return path
    }

    /// Circular arc in SVG's endpoint notation (y-down coordinates).
    private static func addArc(to path: CGMutablePath, from a: CGPoint, to b: CGPoint,
                               radius: CGFloat, large: Bool, sweep: Bool) {
        let dx = b.x - a.x, dy = b.y - a.y
        let distance = hypot(dx, dy)
        guard distance > 0 else { return }
        let r = max(radius, distance / 2)
        let h = sqrt(max(0, r * r - distance * distance / 4))
        let side: CGFloat = (large == sweep) ? -1 : 1
        let center = CGPoint(x: (a.x + b.x) / 2 - side * h * dy / distance,
                             y: (a.y + b.y) / 2 + side * h * dx / distance)
        path.addArc(center: center, radius: r,
                    startAngle: atan2(a.y - center.y, a.x - center.x),
                    endAngle: atan2(b.y - center.y, b.x - center.x),
                    clockwise: !sweep)
    }

    static func transform(_ list: String) -> CGAffineTransform {
        var result = CGAffineTransform.identity
        for call in list.split(separator: ")") {
            let parts = call.split(separator: "(")
            guard parts.count == 2 else { continue }
            let v = parts[1].split(whereSeparator: { " ,".contains($0) }).compactMap { Double($0) }.map { CGFloat($0) }
            guard let first = v.first else { continue }
            switch parts[0].trimmingCharacters(in: .whitespaces) {
            case "translate": result = result.translatedBy(x: first, y: v.count > 1 ? v[1] : 0)
            case "scale": result = result.scaledBy(x: first, y: v.count > 1 ? v[1] : first)
            case "rotate": result = result.rotated(degrees: first, about: v.count > 2 ? CGPoint(x: v[1], y: v[2]) : .zero)
            default: break
            }
        }
        return result
    }
}

extension CGAffineTransform {
    func rotated(degrees: CGFloat, about c: CGPoint = .zero) -> CGAffineTransform {
        translatedBy(x: c.x, y: c.y).rotated(by: degrees * .pi / 180).translatedBy(x: -c.x, y: -c.y)
    }

    func scaled(x: CGFloat, y: CGFloat, about c: CGPoint) -> CGAffineTransform {
        translatedBy(x: c.x, y: c.y).scaledBy(x: x, y: y).translatedBy(x: -c.x, y: -c.y)
    }
}
