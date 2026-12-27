import XCTest
import Foundation

@main
struct ClipyTestMain {
    @MainActor
    static func main() async {
        var filter: String? = nil
        for arg in CommandLine.arguments.dropFirst() {
            if arg.hasPrefix("--filter=") {
                filter = String(arg.dropFirst("--filter=".count))
            }
        }
        let suites: [TestSuite] = [
            ClipboardEqualityTests.suite,
            HistoryOrderingTests.suite,
            HistoryLimitTests.suite,
            SearchTests.suite,
            PositioningTests.suite,
            PersistenceTests.suite,
            SerializationTests.suite,
            MultiFilePasteTests.suite,
            HistoryDeletionTests.suite,
            PanelKeyboardRouterTests.suite,
            ThumbnailServiceTests.suite,
            ScreenshotCaptureTests.suite,
            FocusedDisplayTests.suite,
            RedesignTests.suite,
            ClipKindTests.suite,
            SetupGuideTests.suite,
            PasteboardIntegrationTests.suite,
            PerformanceTests.suite
        ]
        let code = await TestRunner.run(suites: suites, filter: filter)
        exit(code)
    }
}
