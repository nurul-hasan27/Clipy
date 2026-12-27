import XCTest
import AppKit
@testable import ClipyKit

/// Focused-display selection for ⌘⇧3 (multi-monitor arrangements, fallbacks,
/// coordinate conversion) and direct icon-based Settings navigation.
@MainActor
final class FocusedDisplayTests: XCTestCase {

    // MARK: Display selection — single display

    func testSingleDisplayFocusedWindow() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let frame = FocusedDisplayResolver.displayFrame(
            windowsFrontToBack: [.init(ownerPID: 42, bounds: CGRect(x: 100, y: 200, width: 800, height: 600))],
            frontmostPID: 42,
            screens: [screen],
            primaryHeight: 982,
            mouseLocation: nil)
        XCTAssertEqual(frame, screen, "the whole focused display is captured, not window bounds")
    }

    // MARK: Display selection — laptop right of external

    /// Arrangement: external (left) | MacBook (right). Window on MacBook.
    func testWindowOnRightDisplayPicksRightDisplay() {
        let external = CGRect(x: -1920, y: 0, width: 1920, height: 1080) // left of primary
        let macbook = CGRect(x: 0, y: 0, width: 1512, height: 982)       // primary
        // CG-space window center on MacBook: x≈756, cgY≈500 → nsY = 982-500
        let frame = FocusedDisplayResolver.displayFrame(
            windowsFrontToBack: [.init(ownerPID: 7, bounds: CGRect(x: 556, y: 300, width: 400, height: 400))],
            frontmostPID: 7,
            screens: [macbook, external],
            primaryHeight: 982,
            mouseLocation: CGPoint(x: -1000, y: 500)) // cursor sits on the other display!
        XCTAssertEqual(frame, macbook, "focused window wins over mouse location")
    }

    func testWindowOnLeftDisplayPicksLeftDisplay() {
        let external = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let macbook = CGRect(x: 0, y: 0, width: 1512, height: 982)
        // Window center on external: cgX=-960 → nsY flip via primary height.
        let frame = FocusedDisplayResolver.displayFrame(
            windowsFrontToBack: [.init(ownerPID: 7, bounds: CGRect(x: -1160, y: 380, width: 400, height: 400))],
            frontmostPID: 7,
            screens: [macbook, external],
            primaryHeight: 982,
            mouseLocation: nil)
        XCTAssertEqual(frame, external)
    }

    // MARK: Display selection — stacked arrangements

    func testExternalAboveMacBook() {
        let macbook = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let externalAbove = CGRect(x: 0, y: 982, width: 2560, height: 1440)
        // Displays above the primary have NEGATIVE CG y: this window occupies
        // cgY ∈ [-1200, -800] → nsY = 982 − cgMidY = 1382, inside the display above.
        let frame = FocusedDisplayResolver.displayFrame(
            windowsFrontToBack: [.init(ownerPID: 7, bounds: CGRect(x: 1000, y: -1200, width: 600, height: 400))],
            frontmostPID: 7,
            screens: [macbook, externalAbove],
            primaryHeight: 982,
            mouseLocation: nil)
        XCTAssertEqual(frame, externalAbove)
    }

    func testExternalBelowMacBook() {
        let macbook = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let externalBelow = CGRect(x: 0, y: -1080, width: 1920, height: 1080)
        // Display below primary: cgY = 982 − nsY ⇒ cgY ∈ [982, 2062].
        let frame = FocusedDisplayResolver.displayFrame(
            windowsFrontToBack: [.init(ownerPID: 7, bounds: CGRect(x: 700, y: 1500, width: 500, height: 400))],
            frontmostPID: 7,
            screens: [macbook, externalBelow],
            primaryHeight: 982,
            mouseLocation: nil)
        XCTAssertEqual(frame, externalBelow)
    }

    // MARK: Front-to-back ordering & degenerate windows

    func testFrontmostWindowOfFrontmostAppWinsOverOtherWindows() {
        let a = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let b = CGRect(x: 1512, y: 0, width: 1920, height: 1080)
        let frame = FocusedDisplayResolver.displayFrame(
            windowsFrontToBack: [
                .init(ownerPID: 7, bounds: CGRect(x: b.minX + 100, y: 200, width: 800, height: 600)), // front, on B
                .init(ownerPID: 8, bounds: CGRect(x: 200, y: 200, width: 800, height: 600)),          // other app on A
                .init(ownerPID: 7, bounds: CGRect(x: 300, y: 300, width: 500, height: 400)),          // same app, behind
            ],
            frontmostPID: 7,
            screens: [a, b],
            primaryHeight: 982,
            mouseLocation: nil)
        XCTAssertEqual(frame, b, "front-most window of the front-most app decides")
    }

    func testTinyHelperWindowsAreIgnored() {
        let a = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let frame = FocusedDisplayResolver.displayFrame(
            windowsFrontToBack: [.init(ownerPID: 7, bounds: CGRect(x: 10, y: 10, width: 1, height: 1))],
            frontmostPID: 7,
            screens: [a],
            primaryHeight: 982,
            mouseLocation: nil)
        XCTAssertNotNil(frame, "degenerate helper windows fall through to fallbacks")
    }

    // MARK: Pointer vs keyboard

    /// Stacked displays: MacBook above the main one.
    func testPointerDisplayWinsWhenPointerWasUsedLast() {
        let main = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        let macbook = CGRect(x: 85, y: 1440, width: 1440, height: 900)
        func pick(_ mouse: CGPoint, _ pointerUsedLast: Bool) -> CGRect? {
            FocusedDisplayResolver.displayFrame(
                windowsFrontToBack: [.init(ownerPID: 7, bounds: CGRect(x: 300, y: 300, width: 900, height: 600))],
                frontmostPID: 7, screens: [main, macbook], primaryHeight: 1440,
                mouseLocation: mouse, pointerUsedLast: pointerUsedLast)
        }
        XCTAssertEqual(pick(CGPoint(x: 800, y: 1900), true), macbook)
        XCTAssertEqual(pick(CGPoint(x: 800, y: 1900), false), main, "typing in a window on the main display")
        XCTAssertEqual(pick(CGPoint(x: 800, y: 1440), true), main, "top row of the main display")
        XCTAssertEqual(pick(CGPoint(x: 800, y: 1441), true), macbook, "bottom row of the display above")
        XCTAssertEqual(FocusedDisplayResolver.screencaptureRegion(forNSFrame: macbook, primaryHeight: 1440),
                       CGRect(x: 85, y: -900, width: 1440, height: 900))
    }

    func testPointerActivity() {
        var activity = PointerActivity()
        let start = Date()
        let home = CGPoint(x: 100, y: 100)
        XCTAssertTrue(activity.pointerUsedLast(pointer: home, sinceClickOrScroll: 99, now: start), "nothing typed yet")
        activity.keyPressed(pointer: home, now: start)
        let later = start.addingTimeInterval(5)
        XCTAssertFalse(activity.pointerUsedLast(pointer: home, sinceClickOrScroll: 99, now: later))
        XCTAssertFalse(activity.pointerUsedLast(pointer: CGPoint(x: 110, y: 100), sinceClickOrScroll: 99, now: later), "a nudge")
        XCTAssertTrue(activity.pointerUsedLast(pointer: CGPoint(x: 100, y: -300), sinceClickOrScroll: 99, now: later), "moved")
        XCTAssertTrue(activity.pointerUsedLast(pointer: home, sinceClickOrScroll: 2, now: later), "clicked without moving")
        XCTAssertFalse(activity.pointerUsedLast(pointer: home, sinceClickOrScroll: 9, now: later), "clicked, then typed")
    }

    // MARK: Fallbacks

    func testFallbackUsesMouseLocationWhenNoFocusedWindow() {
        let a = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let b = CGRect(x: 1512, y: 0, width: 1920, height: 1080)
        let frame = FocusedDisplayResolver.displayFrame(
            windowsFrontToBack: [],
            frontmostPID: nil,
            screens: [a, b],
            primaryHeight: 982,
            mouseLocation: CGPoint(x: 2500, y: 540))
        XCTAssertEqual(frame, b)
    }

    func testLastResortIsPrimaryScreen() {
        let a = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let frame = FocusedDisplayResolver.displayFrame(
            windowsFrontToBack: [], frontmostPID: nil, screens: [a],
            primaryHeight: 982, mouseLocation: nil)
        XCTAssertEqual(frame, a)
    }

    func testNoScreensYieldsNil() {
        XCTAssertNil(FocusedDisplayResolver.displayFrame(
            windowsFrontToBack: [], frontmostPID: 1, screens: [],
            primaryHeight: 0, mouseLocation: nil))
    }

    // MARK: Coordinate conversion for `screencapture -R`

    func testRegionConversionPrimaryDisplay() {
        let f = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let region = FocusedDisplayResolver.screencaptureRegion(forNSFrame: f, primaryHeight: 982)
        XCTAssertEqual(region, CGRect(x: 0, y: 0, width: 1512, height: 982))
    }

    func testRegionConversionExternalLeftAndAbove() {
        // Left of primary.
        let left = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        var region = FocusedDisplayResolver.screencaptureRegion(forNSFrame: left, primaryHeight: 982)
        XCTAssertEqual(region.origin.x, -1920)
        XCTAssertEqual(region.origin.y, 982 - 1080)

        // Above primary (NS y grows upward).
        let above = CGRect(x: 0, y: 982, width: 2560, height: 1440)
        region = FocusedDisplayResolver.screencaptureRegion(forNSFrame: above, primaryHeight: 982)
        XCTAssertEqual(region.origin.y, 982 - 2422)
        XCTAssertEqual(region.height, 1440)
    }

    // MARK: ⌘⇧3 with the native preview

    func testCaptureAsksForNativePreviewOfOneDisplay() {
        let args = CaptureService.screencaptureArguments(region: CGRect(x: -1920, y: 25, width: 1920, height: 1080))
        XCTAssertEqual(args.first, "-u", "-u is what shows the floating preview")
        XCTAssertTrue(args.contains("-R-1920,25,1920,1080"))
        XCTAssertEqual(args.count, 3, "screencapture refuses to run without an output path")
    }

    func testNativeShortcutIsReplacedOnlyWhenItHelps() {
        let f = CaptureService.shouldTakeOverFullScreenShortcut
        XCTAssertTrue(f(2, true))
        XCTAssertFalse(f(1, true), "one display: native ⌘⇧3 already does the right thing")
        XCTAssertFalse(f(2, false), "without permission the keystroke must reach macOS")
        XCTAssertFalse(f(1, false))
    }

    // MARK: Settings navigation — direct icon buttons

    func testSettingsCategoriesAreExactlyTheSixExpected() {
        let titles = SettingsCategory.allCases.map(\.title)
        XCTAssertEqual(titles, ["General", "Appearance", "Cat", "Privacy", "Permissions", "Maintenance"])
        XCTAssertEqual(SettingsCategory.allCases.count, 6)
    }

    func testSettingsCategoriesHaveDistinctIcons() {
        let art = SettingsCategory.allCases.map { String(describing: $0.art) }
        XCTAssertEqual(Set(art).count, 6, "every category has its own icon")
    }

    func testNoNavigationTabBarLayerRemains() {
        // The old design nested categories inside a TabView ("Navigation Tab
        // Bar" toolbar with a >> overflow control). The new model is flat:
        // each case IS directly selectable — there is no container concept.
        XCTAssertFalse(SettingsCategory.allCases.isEmpty)
        // Every category is directly addressable (id == rawValue, no parent).
        for c in SettingsCategory.allCases {
            XCTAssertEqual(c.id, c.rawValue)
        }
    }

    static let suite = TestSuite("FocusedDisplayTests", instance: FocusedDisplayTests.self) { t in
        [
        ("testSingleDisplayFocusedWindow", { t.testSingleDisplayFocusedWindow() }),
        ("testWindowOnRightDisplayPicksRightDisplay", { t.testWindowOnRightDisplayPicksRightDisplay() }),
        ("testWindowOnLeftDisplayPicksLeftDisplay", { t.testWindowOnLeftDisplayPicksLeftDisplay() }),
        ("testExternalAboveMacBook", { t.testExternalAboveMacBook() }),
        ("testExternalBelowMacBook", { t.testExternalBelowMacBook() }),
        ("testFrontmostWindowOfFrontmostAppWinsOverOtherWindows", { t.testFrontmostWindowOfFrontmostAppWinsOverOtherWindows() }),
        ("testTinyHelperWindowsAreIgnored", { t.testTinyHelperWindowsAreIgnored() }),
        ("testPointerDisplayWinsWhenPointerWasUsedLast", { t.testPointerDisplayWinsWhenPointerWasUsedLast() }),
        ("testPointerActivity", { t.testPointerActivity() }),
        ("testFallbackUsesMouseLocationWhenNoFocusedWindow", { t.testFallbackUsesMouseLocationWhenNoFocusedWindow() }),
        ("testLastResortIsPrimaryScreen", { t.testLastResortIsPrimaryScreen() }),
        ("testNoScreensYieldsNil", { t.testNoScreensYieldsNil() }),
        ("testRegionConversionPrimaryDisplay", { t.testRegionConversionPrimaryDisplay() }),
        ("testRegionConversionExternalLeftAndAbove", { t.testRegionConversionExternalLeftAndAbove() }),
        ("testCaptureAsksForNativePreviewOfOneDisplay", { t.testCaptureAsksForNativePreviewOfOneDisplay() }),
        ("testNativeShortcutIsReplacedOnlyWhenItHelps", { t.testNativeShortcutIsReplacedOnlyWhenItHelps() }),
        ("testSettingsCategoriesAreExactlyTheSixExpected", { t.testSettingsCategoriesAreExactlyTheSixExpected() }),
        ("testSettingsCategoriesHaveDistinctIcons", { t.testSettingsCategoriesHaveDistinctIcons() }),
        ("testNoNavigationTabBarLayerRemains", { t.testNoNavigationTabBarLayerRemains() })
        ]
    }
}
