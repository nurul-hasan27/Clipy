import ClipyKit
import AppKit

@main
final class ClipyMain {
    static func main() {
#if !APPSTORE
        PermissionManager.answerStatusQuestion()
#endif
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}