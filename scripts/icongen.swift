// Prepares the logo artwork for the icon tools (run by make-icons.sh).
// Usage: swift icongen.swift crop <in.png> <out.png>          logo tile → full-bleed square
//        swift icongen.swift resize <in.png> <out.png> <side>
import AppKit

let args = CommandLine.arguments
guard args.count >= 4, let source = NSImage(contentsOfFile: args[2])?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fatalError("usage: icongen.swift crop|resize in.png out.png [side]")
}

func context(_ side: Int) -> CGContext {
    let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    return ctx
}

let output: CGContext
if args[1] == "crop" {
    // The logo is drawn on the standard macOS grid: an 824 pt tile centred in
    // 1024, with a drop shadow. macOS adds its own mask and shadow, so keep
    // only the tile (fully opaque pixels) and let it fill the canvas.
    let tile = context(1024)
    tile.draw(source, in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
    let pixels = tile.data!.bindMemory(to: UInt8.self, capacity: 1024 * 1024 * 4)
    for i in stride(from: 0, to: 1024 * 1024 * 4, by: 4) where pixels[i + 3] < 250 {
        for c in 0..<4 { pixels[i + c] = 0 }
    }
    output = context(1024)
    let scale = 1024.0 / 824.0
    output.draw(tile.makeImage()!, in: CGRect(x: -100 * scale, y: -100 * scale, width: 1024 * scale, height: 1024 * scale))
} else {
    let side = Int(args[4])!
    output = context(side)
    output.draw(source, in: CGRect(x: 0, y: 0, width: side, height: side))
}
try! NSBitmapImageRep(cgImage: output.makeImage()!).representation(using: .png, properties: [:])!
    .write(to: URL(fileURLWithPath: args[3]))
