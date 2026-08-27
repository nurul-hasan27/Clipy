import XCTest
import AppKit
@testable import ClipyKit

/// Keyboard routing for the clipboard panel (Bug 3): standard Edit commands
/// must reach the focused search field, grid navigation must keep working, and
/// the global ⌘⇧V hotkey must never be shadowed by panel handling.
final class PanelKeyboardRouterTests: XCTestCase {

    // MARK: Standard Edit commands

    func testCmdVWhileSearchFocusedRoutesPaste() {
        let action = PanelKeyboardRouter.action(
            forKeyCode: 9, charactersIgnoringModifiers: "v",
            modifiers: [.command], searchFocused: true,
            queryIsEmpty: true, itemCount: 5)
        XCTAssertEqual(action, .routeEditCommand(.paste))
    }

    func testCmdCWhileSearchFocusedRoutesCopy() {
        let action = PanelKeyboardRouter.action(
            forKeyCode: 8, charactersIgnoringModifiers: "c",
            modifiers: [.command], searchFocused: true,
            queryIsEmpty: false, itemCount: 5)
        XCTAssertEqual(action, .routeEditCommand(.copy))
    }

    func testCmdXAndCmdAWhileSearchFocusedRouteCutAndSelectAll() {
        let cut = PanelKeyboardRouter.action(
            forKeyCode: 7, charactersIgnoringModifiers: "x",
            modifiers: [.command], searchFocused: true,
            queryIsEmpty: false, itemCount: 5)
        let selectAll = PanelKeyboardRouter.action(
            forKeyCode: 0, charactersIgnoringModifiers: "a",
            modifiers: [.command], searchFocused: true,
            queryIsEmpty: false, itemCount: 5)
        XCTAssertEqual(cut, .routeEditCommand(.cut))
        XCTAssertEqual(selectAll, .routeEditCommand(.selectAll))
    }

    func testCmdVWithoutSearchFocusPassesThrough() {
        // Nothing editable is focused — the event must not be swallowed.
        let action = PanelKeyboardRouter.action(
            forKeyCode: 9, charactersIgnoringModifiers: "v",
            modifiers: [.command], searchFocused: false,
            queryIsEmpty: true, itemCount: 5)
        XCTAssertEqual(action, .passThrough)
    }

    /// The global shortcut is ⌘⇧V; the panel must leave it alone so the
    /// Carbon-registered hotkey keeps toggling the popup.
    func testGlobalShortcutComboIsNeverIntercepted() {
        let action = PanelKeyboardRouter.action(
            forKeyCode: 9, charactersIgnoringModifiers: "V",
            modifiers: [.command, .shift], searchFocused: true,
            queryIsEmpty: false, itemCount: 5)
        XCTAssertEqual(action, .passThrough)
    }

    func testEditCommandsRequireBareCommandModifier() {
        // ⌃⌘V / ⌥⌘V are not standard Edit commands.
        let extras: [NSEvent.ModifierFlags] = [.control, .option]
        for extra in extras {
            var flags: NSEvent.ModifierFlags = [.command]
            flags.insert(extra)
            let action = PanelKeyboardRouter.action(
                forKeyCode: 9, charactersIgnoringModifiers: "v",
                modifiers: flags, searchFocused: true,
                queryIsEmpty: true, itemCount: 5)
            XCTAssertEqual(action, .passThrough)
        }
    }

    func testEditCommandSelectorsAreNativeNSTextActions() {
        XCTAssertEqual(SearchEditCommand.paste.selector, NSSelectorFromString("paste:"))
        XCTAssertEqual(SearchEditCommand.copy.selector, NSSelectorFromString("copy:"))
        XCTAssertEqual(SearchEditCommand.cut.selector, NSSelectorFromString("cut:"))
        XCTAssertEqual(SearchEditCommand.selectAll.selector, NSSelectorFromString("selectAll:"))
    }

    // MARK: Plain typing

    func testPlainCharactersAlwaysReachTheTextField() {
        for char in ["a", "z", "5"] {
            let whileFocused = PanelKeyboardRouter.action(
                forKeyCode: 0, charactersIgnoringModifiers: char,
                modifiers: [], searchFocused: true,
                queryIsEmpty: false, itemCount: 5)
            XCTAssertEqual(whileFocused, .passThrough, "'\(char)' must type into the search field")
        }
    }

    // MARK: Digits — jump vs type

    func testBareDigitJumpsOnlyWhenSearchNotFocused() {
        let unfocused = PanelKeyboardRouter.action(
            forKeyCode: 18, charactersIgnoringModifiers: "1",
            modifiers: [], searchFocused: false,
            queryIsEmpty: true, itemCount: 9)
        XCTAssertEqual(unfocused, .jumpToItem(number: 1))

        let focused = PanelKeyboardRouter.action(
            forKeyCode: 18, charactersIgnoringModifiers: "1",
            modifiers: [], searchFocused: true,
            queryIsEmpty: true, itemCount: 9)
        XCTAssertEqual(focused, .passThrough, "typing '1' must not be stolen by the item jumper")
    }

    func testCmdDigitJumpsEvenWhileSearching() {
        let action = PanelKeyboardRouter.action(
            forKeyCode: 19, charactersIgnoringModifiers: "2",
            modifiers: [.command], searchFocused: true,
            queryIsEmpty: false, itemCount: 9)
        XCTAssertEqual(action, .jumpToItem(number: 2))
    }

    // MARK: Arrows & navigation keys

    func testArrowsMoveGridWhenQueryEmpty() {
        for (keyCode, direction) in [(126, GridNavigator.Direction.up), (125, .down), (123, .left), (124, .right)] {
            let action = PanelKeyboardRouter.action(
                forKeyCode: keyCode, charactersIgnoringModifiers: nil,
                modifiers: [], searchFocused: true,
                queryIsEmpty: true, itemCount: 5)
            XCTAssertEqual(action, .moveGrid(direction))
        }
    }

    func testHorizontalArrowsBecomeCaretMovementWhileFiltering() {
        // With a non-empty query the search field behaves like a normal text
        // input horizontally; vertical arrows still navigate results.
        let left = PanelKeyboardRouter.action(
            forKeyCode: 123, charactersIgnoringModifiers: nil,
            modifiers: [], searchFocused: true,
            queryIsEmpty: false, itemCount: 5)
        let right = PanelKeyboardRouter.action(
            forKeyCode: 124, charactersIgnoringModifiers: nil,
            modifiers: [], searchFocused: true,
            queryIsEmpty: false, itemCount: 5)
        let up = PanelKeyboardRouter.action(
            forKeyCode: 126, charactersIgnoringModifiers: nil,
            modifiers: [], searchFocused: true,
            queryIsEmpty: false, itemCount: 5)
        let down = PanelKeyboardRouter.action(
            forKeyCode: 125, charactersIgnoringModifiers: nil,
            modifiers: [], searchFocused: true,
            queryIsEmpty: false, itemCount: 5)
        XCTAssertEqual(left, .passThrough)
        XCTAssertEqual(right, .passThrough)
        XCTAssertEqual(up, .moveGrid(.up))
        XCTAssertEqual(down, .moveGrid(.down))
    }

    func testHomeEndGoToTextCaretWhileFiltering() {
        let home = PanelKeyboardRouter.action(
            forKeyCode: 115, charactersIgnoringModifiers: nil,
            modifiers: [], searchFocused: true,
            queryIsEmpty: false, itemCount: 7)
        let end = PanelKeyboardRouter.action(
            forKeyCode: 119, charactersIgnoringModifiers: nil,
            modifiers: [], searchFocused: true,
            queryIsEmpty: false, itemCount: 7)
        XCTAssertEqual(home, .passThrough)
        XCTAssertEqual(end, .passThrough)

        let homeNoQuery = PanelKeyboardRouter.action(
            forKeyCode: 115, charactersIgnoringModifiers: nil,
            modifiers: [], searchFocused: true,
            queryIsEmpty: true, itemCount: 7)
        let endNoQuery = PanelKeyboardRouter.action(
            forKeyCode: 119, charactersIgnoringModifiers: nil,
            modifiers: [], searchFocused: true,
            queryIsEmpty: true, itemCount: 7)
        XCTAssertEqual(homeNoQuery, .selectIndex(0))
        XCTAssertEqual(endNoQuery, .selectIndex(6))
    }

    func testPageUpDownPaging() {
        let up = PanelKeyboardRouter.action(
            forKeyCode: 116, charactersIgnoringModifiers: nil,
            modifiers: [], searchFocused: true, queryIsEmpty: true, itemCount: 30)
        let down = PanelKeyboardRouter.action(
            forKeyCode: 121, charactersIgnoringModifiers: nil,
            modifiers: [], searchFocused: true, queryIsEmpty: false, itemCount: 30)
        XCTAssertEqual(up, .page(-1))
        XCTAssertEqual(down, .page(1))
    }

    // MARK: Delete key removes the selected entry

    func testDeleteRemovesSelectionWhenNotFiltering() {
        for keyCode in [51, 117] { // ⌫ and ⌦
            let unfocused = PanelKeyboardRouter.action(
                forKeyCode: keyCode, charactersIgnoringModifiers: nil,
                modifiers: [], searchFocused: false,
                queryIsEmpty: true, itemCount: 3)
            XCTAssertEqual(unfocused, .deleteSelected, "keyCode \(keyCode)")

            let focusedEmptyQuery = PanelKeyboardRouter.action(
                forKeyCode: keyCode, charactersIgnoringModifiers: nil,
                modifiers: [], searchFocused: true,
                queryIsEmpty: true, itemCount: 3)
            XCTAssertEqual(focusedEmptyQuery, .deleteSelected, "keyCode \(keyCode)")
        }
    }

    func testDeleteEditsTextWhileFiltering() {
        for keyCode in [51, 117] {
            let action = PanelKeyboardRouter.action(
                forKeyCode: keyCode, charactersIgnoringModifiers: nil,
                modifiers: [], searchFocused: true,
                queryIsEmpty: false, itemCount: 3)
            XCTAssertEqual(action, .passThrough, "typing must not be hijacked by item deletion")
        }
    }

    // MARK: Return & Escape

    func testReturnAlwaysPastesSelection() {
        let focused = PanelKeyboardRouter.action(
            forKeyCode: 36, charactersIgnoringModifiers: "\r",
            modifiers: [], searchFocused: true,
            queryIsEmpty: false, itemCount: 3)
        let keypad = PanelKeyboardRouter.action(
            forKeyCode: 76, charactersIgnoringModifiers: "\r",
            modifiers: [], searchFocused: false,
            queryIsEmpty: true, itemCount: 3)
        XCTAssertEqual(focused, .pasteSelection)
        XCTAssertEqual(keypad, .pasteSelection)
    }

    func testEscapeClearsQueryFirstThenDismisses() {
        let withQuery = PanelKeyboardRouter.action(
            forKeyCode: 53, charactersIgnoringModifiers: nil,
            modifiers: [], searchFocused: true,
            queryIsEmpty: false, itemCount: 3)
        let emptyQuery = PanelKeyboardRouter.action(
            forKeyCode: 53, charactersIgnoringModifiers: nil,
            modifiers: [], searchFocused: true,
            queryIsEmpty: true, itemCount: 3)
        XCTAssertEqual(withQuery, .clearQuery)
        XCTAssertEqual(emptyQuery, .dismiss)
    }

    static let suite = TestSuite("PanelKeyboardRouterTests", instance: PanelKeyboardRouterTests.self) { t in
        [
        ("testCmdVWhileSearchFocusedRoutesPaste", { try await t.testCmdVWhileSearchFocusedRoutesPaste() }),
        ("testCmdCWhileSearchFocusedRoutesCopy", { try await t.testCmdCWhileSearchFocusedRoutesCopy() }),
        ("testCmdXAndCmdAWhileSearchFocusedRouteCutAndSelectAll", { try await t.testCmdXAndCmdAWhileSearchFocusedRouteCutAndSelectAll() }),
        ("testCmdVWithoutSearchFocusPassesThrough", { try await t.testCmdVWithoutSearchFocusPassesThrough() }),
        ("testGlobalShortcutComboIsNeverIntercepted", { try await t.testGlobalShortcutComboIsNeverIntercepted() }),
        ("testEditCommandsRequireBareCommandModifier", { try await t.testEditCommandsRequireBareCommandModifier() }),
        ("testEditCommandSelectorsAreNativeNSTextActions", { try await t.testEditCommandSelectorsAreNativeNSTextActions() }),
        ("testPlainCharactersAlwaysReachTheTextField", { try await t.testPlainCharactersAlwaysReachTheTextField() }),
        ("testBareDigitJumpsOnlyWhenSearchNotFocused", { try await t.testBareDigitJumpsOnlyWhenSearchNotFocused() }),
        ("testCmdDigitJumpsEvenWhileSearching", { try await t.testCmdDigitJumpsEvenWhileSearching() }),
        ("testArrowsMoveGridWhenQueryEmpty", { try await t.testArrowsMoveGridWhenQueryEmpty() }),
        ("testHorizontalArrowsBecomeCaretMovementWhileFiltering", { try await t.testHorizontalArrowsBecomeCaretMovementWhileFiltering() }),
        ("testHomeEndGoToTextCaretWhileFiltering", { try await t.testHomeEndGoToTextCaretWhileFiltering() }),
        ("testPageUpDownPaging", { try await t.testPageUpDownPaging() }),
        ("testDeleteRemovesSelectionWhenNotFiltering", { try await t.testDeleteRemovesSelectionWhenNotFiltering() }),
        ("testDeleteEditsTextWhileFiltering", { try await t.testDeleteEditsTextWhileFiltering() }),
        ("testReturnAlwaysPastesSelection", { try await t.testReturnAlwaysPastesSelection() }),
        ("testEscapeClearsQueryFirstThenDismisses", { try await t.testEscapeClearsQueryFirstThenDismisses() })
        ]
    }
}
