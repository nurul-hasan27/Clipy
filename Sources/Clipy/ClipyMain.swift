import ClipyKit
import AppKit

@main
final class ClipyMain {
    static func main() {
        PermissionManager.answerStatusQuestion()
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}