import AppKit

// Generates Resources/AppIcon.icns — a rounded-rect clipboard mark.
@main
struct IconGen {
    static func main() {
        let sizes = [16, 32, 64, 128, 256, 512, 1024]
        var pngs: [(Int, Data)] = []
        for s in sizes {
            let img = NSImage(size: NSSize(width: s, height: s))
            img.lockFocus()
            draw(s: CGFloat(s))
            img.unlockFocus()
            let tiff = img.tiffRepresentation!
            let rep = NSBitmapImageRep(data: tiff)!
            pngs.append((s, rep.representation(using: .png, properties: [:])!))
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("clipy.iconset", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let names: [(Int, String)] = [(16, "icon_16x16.png"), (32, "icon_16x16@2x.png"), (32, "icon_32x32.png"),
                                      (64, "icon_32x32@2x.png"), (128, "icon_128x128.png"), (256, "icon_128x128@2x.png"),
                                      (256, "icon_256x256.png"), (512, "icon_256x256@2x.png"), (512, "icon_512x512.png"),
                                      (1024, "icon_512x512@2x.png")]
        for (size, name) in names {
            let data = pngs.first { $0.0 == size }!.1
            try! data.write(to: dir.appendingPathComponent(name))
        }
        let out = "Resources/AppIcon.icns"
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
        task.arguments = ["-c", "icns", dir.path, "-o", out]
        try! task.run()
        task.waitUntilExit()
        print("icon written: \(out) status=\(task.terminationStatus)")
    }

    static func draw(s: CGFloat) {
        let rect = NSRect(x: s * 0.06, y: s * 0.06, width: s * 0.88, height: s * 0.88)
        let bg = NSBezierPath(roundedRect: rect, xRadius: s * 0.2, yRadius: s * 0.2)
        let gradient = NSGradient(starting: NSColor(srgbRed: 0.99, green: 0.72, blue: 0.32, alpha: 1),
                                  ending: NSColor(srgbRed: 0.95, green: 0.45, blue: 0.35, alpha: 1))!
        gradient.draw(in: bg, angle: -70)

        // clipboard body
        let bodyW = s * 0.52, bodyH = s * 0.62
        let body = NSBezierPath(roundedRect: NSRect(x: (s - bodyW) / 2, y: s * 0.16, width: bodyW, height: bodyH),
                                xRadius: s * 0.07, yRadius: s * 0.07)
        NSColor.white.withAlphaComponent(0.96).setFill()
        body.fill()

        // clip
        let clipW = s * 0.2, clipH = s * 0.09
        let clip = NSBezierPath(roundedRect: NSRect(x: (s - clipW) / 2, y: s * 0.72, width: clipW, height: clipH),
                                xRadius: s * 0.035, yRadius: s * 0.035)
        NSColor(srgbRed: 0.35, green: 0.38, blue: 0.45, alpha: 1).setFill()
        clip.fill()

        // lines
        let lineColor = NSColor(srgbRed: 0.95, green: 0.55, blue: 0.38, alpha: 0.9)
        for (i, w) in [0.26, 0.2, 0.14].enumerated() {
            let line = NSBezierPath(roundedRect: NSRect(x: s * 0.31, y: s * 0.56 - CGFloat(i) * s * 0.09,
                                                        width: s * w, height: s * 0.035),
                                    xRadius: s * 0.017, yRadius: s * 0.017)
            lineColor.setFill()
            line.fill()
        }
    }
}
