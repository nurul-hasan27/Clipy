#if APPSTORE && DEBUG
import AppKit

/// Fills a debug build with made-up clips, for the App Store pictures.
@MainActor
enum StorePictures {
    static func addClips(to store: ClipboardStore) async {
        store.clearAll(keepingPinned: false)
        let minute = 60.0, hour = 3600.0
        func add(_ age: Double, _ bundle: String, _ app: String, pin: Bool = false, _ write: (NSPasteboard) -> Void) async {
            let board = NSPasteboard.withUniqueName()
            board.clearContents()
            write(board)
            guard let result = ClipboardCapture.capture(from: board),
                  let item = await store.record(result, sourceApp: (bundle, app), at: Date().addingTimeInterval(-age)) else { return }
            if pin { store.togglePin(item.id) }
        }
        func text(_ string: String) -> (NSPasteboard) -> Void { { $0.setString(string, forType: .string) } }
        func picture(_ draw: @escaping (NSRect) -> Void) -> (NSPasteboard) -> Void {
            { board in
                let size = NSSize(width: 640, height: 580)
                let image = NSImage(size: size, flipped: true) { draw($0); return true }
                guard let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
                board.setData(png, forType: .png)
            }
        }
        func file(_ name: String) -> (NSPasteboard) -> Void {
            { board in
                let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
                try? Data(name.utf8).write(to: url)
                board.writeObjects([url as NSURL])
            }
        }
        func fill(_ hex: UInt32, _ path: NSBezierPath) {
            NSColor(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1).setFill()
            path.fill()
        }

        await add(70 * hour, "com.apple.finder", "Finder", file("Panel icons.zip"))
        await add(50 * hour, "com.apple.Notes", "Notes", pin: true, text("Flat 4B, 12 Lake View Road\nRing the top bell"))
        await add(26 * hour, "com.apple.Safari", "Safari", pin: true, text("https://swift.org/documentation"))
        await add(5 * hour, "com.apple.Preview", "Preview", pin: true, picture { r in
            fill(0xCFE0D4, NSBezierPath(rect: r))
            fill(0xE3C9A6, NSBezierPath(rect: NSRect(x: 0, y: 460, width: 640, height: 120)))
            let leaf = NSBezierPath()
            leaf.move(to: NSPoint(x: 320, y: 340)); leaf.curve(to: NSPoint(x: 170, y: 150), controlPoint1: NSPoint(x: 200, y: 320), controlPoint2: NSPoint(x: 160, y: 250))
            leaf.curve(to: NSPoint(x: 320, y: 340), controlPoint1: NSPoint(x: 260, y: 170), controlPoint2: NSPoint(x: 320, y: 240))
            leaf.move(to: NSPoint(x: 320, y: 340)); leaf.curve(to: NSPoint(x: 490, y: 110), controlPoint1: NSPoint(x: 330, y: 200), controlPoint2: NSPoint(x: 400, y: 120))
            leaf.curve(to: NSPoint(x: 320, y: 340), controlPoint1: NSPoint(x: 500, y: 250), controlPoint2: NSPoint(x: 430, y: 330))
            fill(0x5C8A6B, leaf)
            let pot = NSBezierPath()
            pot.move(to: NSPoint(x: 225, y: 335)); pot.line(to: NSPoint(x: 415, y: 335)); pot.line(to: NSPoint(x: 390, y: 495)); pot.line(to: NSPoint(x: 250, y: 495))
            fill(0xF6F3EE, pot)
        })
        await add(3 * hour, "com.apple.Notes", "Notes", text("Oat milk, eggs, coriander, cat treats"))
        await add(2 * hour, "com.apple.mail", "Mail", text("Thanks! Tuesday at 3 works for me. I'll bring the prints and the sample boxes."))
        await add(hour, "com.apple.finder", "Finder", pin: true, file("Studio lease.pdf"))
        await add(48 * minute, "com.apple.Terminal", "Terminal", pin: true, text("git switch -c glass-panel"))
        await add(26 * minute, "com.apple.dt.Xcode", "Xcode", pin: true, text("#F4B06C"))
        await add(12 * minute, "com.apple.Preview", "Preview", picture { r in
            fill(0xF6D9B8, NSBezierPath(rect: r))
            fill(0xFFF3DC, NSBezierPath(ovalIn: NSRect(x: 415, y: 120, width: 150, height: 150)))
            for (y, hex) in [(270.0, UInt32(0x8294C4)), (415.0, 0x455D8C)] {
                let hill = NSBezierPath()
                hill.move(to: NSPoint(x: 0, y: y)); hill.curve(to: NSPoint(x: 640, y: y), controlPoint1: NSPoint(x: 220, y: y - 50), controlPoint2: NSPoint(x: 400, y: y + 60))
                hill.line(to: NSPoint(x: 640, y: 580)); hill.line(to: NSPoint(x: 0, y: 580))
                fill(hex, hill)
            }
        })
        await add(4 * minute, "com.apple.Safari", "Safari", pin: true, text("https://developer.apple.com/design"))
        await add(5, "com.apple.MobileSMS", "Messages", text("Meet at the north gate at 6. I have both tickets, just bring a jacket because it gets cold after sunset."))
    }
}
#endif
