import XCTest
import Carbon.HIToolbox
@testable import ClipyKit

/// The first-launch guide: page order, permission and the shortcut try-out.
@MainActor
final class SetupGuideTests: XCTestCase {
    private var trusted = false
    private func makeGuide() -> SetupGuide { SetupGuide(isTrusted: { [unowned self] in trusted }, tickMilliseconds: 20) }

    func testPagesRunInOrderAndEnd() {
        let guide = makeGuide()
        var seen: [SetupGuide.Step] = [], finished = 0
        guide.onStep = { seen.append($0) }
        guide.onFinish = { finished += 1 }
        guide.back()
        XCTAssertEqual(guide.step, .welcome)
        for _ in 0..<4 { guide.next() }
        XCTAssertEqual(seen, [.privacy, .permission, .shortcut, .done])
        XCTAssertEqual(finished, 0)
        guide.next()
        XCTAssertEqual(finished, 1)
        guide.back()
        XCTAssertEqual(guide.step, .shortcut)
    }

    func testGrantingShowsTickThenMovesOn() async {
        let guide = makeGuide()
        guide.go(to: .permission)
        guide.refresh()
        XCTAssertFalse(guide.granted)
        trusted = true
        guide.refresh()
        XCTAssertTrue(guide.granted)
        XCTAssertEqual(guide.step, .permission)
        try? await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(guide.step, .shortcut)
    }

    func testGrantingElsewhereNeverMovesThePage() async {
        let guide = makeGuide()
        guide.go(to: .privacy)
        trusted = true
        guide.refresh()
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(guide.step, .privacy)
        XCTAssertTrue(guide.granted)
    }

    func testLeavingWhileTheTickShowsWins() async {
        let guide = makeGuide()
        guide.go(to: .permission)
        trusted = true
        guide.refresh()
        guide.back()
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(guide.step, .privacy)
    }

    func testMacOSIsAskedOnlyTheFirstTime() {
        let guide = makeGuide()
        var firsts: [Bool] = []
        guide.onOpenSettings = { firsts.append($0) }
        guide.openSettings()
        guide.openSettings()
        XCTAssertEqual(firsts, [true, false])
        XCTAssertTrue(guide.asked)
    }

    func testShortcutIsUsedOnlyOnItsPage() async {
        let guide = makeGuide()
        XCTAssertFalse(guide.shortcutPressed())
        XCTAssertFalse(guide.triedShortcut)
        guide.go(to: .shortcut)
        XCTAssertTrue(guide.shortcutPressed())
        XCTAssertTrue(guide.triedShortcut)
        XCTAssertTrue(guide.keysDown)
        try? await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertFalse(guide.keysDown)
        guide.next()
        XCTAssertFalse(guide.shortcutPressed())
    }

    func testKeycapsFollowTheChosenShortcut() {
        XCTAssertEqual(GlobalHotkeyManager.keycaps(for: .default), ["⌘", "⇧", "V"])
        let other = GlobalHotkeyManager.Shortcut(keyCode: UInt32(kVK_Space), modifiers: UInt32(controlKey | optionKey))
        XCTAssertEqual(GlobalHotkeyManager.keycaps(for: other), ["⌃", "⌥", "Space"])
    }

    func testGuideReturnsAfterEachNewInstall() {
        let name = "clipy-guide-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let first = Date(timeIntervalSince1970: 1_800_000_000), second = first.addingTimeInterval(60)
        func finished(_ date: Date?) -> Bool { SettingsStore(defaults: defaults, installDate: date).hasCompletedWelcome }

        XCTAssertFalse(finished(first))
        SettingsStore(defaults: defaults, installDate: first).hasCompletedWelcome = true
        XCTAssertTrue(finished(first))
        XCTAssertFalse(finished(second))
        XCTAssertFalse(finished(second)) // still owed until it is finished
        SettingsStore(defaults: defaults, installDate: second).hasCompletedWelcome = true
        XCTAssertTrue(finished(second))
        XCTAssertTrue(finished(nil))

        // Finished in 2.0.0, which didn't record the install.
        defaults.removeObject(forKey: "welcomeInstallDate")
        XCTAssertFalse(finished(second))
    }

    static let suite = TestSuite("SetupGuideTests", instance: SetupGuideTests.self) { t in
        [
            ("testPagesRunInOrderAndEnd", { t.testPagesRunInOrderAndEnd() }),
            ("testGrantingShowsTickThenMovesOn", { await t.testGrantingShowsTickThenMovesOn() }),
            ("testGrantingElsewhereNeverMovesThePage", { await t.testGrantingElsewhereNeverMovesThePage() }),
            ("testLeavingWhileTheTickShowsWins", { await t.testLeavingWhileTheTickShowsWins() }),
            ("testMacOSIsAskedOnlyTheFirstTime", { t.testMacOSIsAskedOnlyTheFirstTime() }),
            ("testShortcutIsUsedOnlyOnItsPage", { await t.testShortcutIsUsedOnlyOnItsPage() }),
            ("testKeycapsFollowTheChosenShortcut", { t.testKeycapsFollowTheChosenShortcut() }),
            ("testGuideReturnsAfterEachNewInstall", { t.testGuideReturnsAfterEachNewInstall() })
        ]
    }
}
