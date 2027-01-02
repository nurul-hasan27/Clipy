#if APPSTORE
import AppKit

/// The Mac's own folder picture with the app's paperclip pressed into it, like
/// the symbols on Pictures or Downloads.
enum FolderIcon {
    private static let clip = SVGPath.parse("M9.4 8.2 V15.6 A2.6 2.6 0 0 0 14.6 15.6 V7 A4.6 4.6 0 0 0 5.4 7 V16.2 A6.8 6.8 0 0 0 19 16.2 V8.6")

    static var image: NSImage? {
        guard let folder = NSImage(named: NSImage.folderName) else { return nil }
        let icon = NSImage(size: NSSize(width: 512, height: 512))
        for side in [16, 32, 64, 128, 256, 512, 1024] {
            guard let picture = draw(folder, side: side) else { return nil }
            icon.addRepresentation(picture)
        }
        return icon
    }

    private static func draw(_ folder: NSImage, side: Int) -> NSBitmapImageRep? {
        guard let picture = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
                                             hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: picture) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        let size = CGFloat(side)
        folder.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
        // The clip, 24 units high, on the folder's front.
        let unit = size * 0.40 / 24
        func stroke(_ color: NSColor, lower: CGFloat) {
            let cg = context.cgContext
            cg.saveGState()
            cg.translateBy(x: size / 2 - 12.2 * unit, y: size * 0.445 + 12.6 * unit - lower)
            cg.scaleBy(x: unit, y: -unit)
            cg.addPath(clip)
            cg.setLineWidth(2.5)
            cg.setLineCap(.round)
            cg.setLineJoin(.round)
            cg.setStrokeColor(color.cgColor)
            cg.strokePath()
            cg.restoreGState()
        }
        stroke(NSColor(srgbRed: 0.75, green: 0.93, blue: 1, alpha: 0.55), lower: size * 0.005)
        stroke(NSColor(srgbRed: 0.13, green: 0.50, blue: 0.70, alpha: 1), lower: 0)
        return picture
    }
}
#endif
