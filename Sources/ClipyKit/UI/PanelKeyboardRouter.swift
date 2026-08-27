import AppKit

/// Standard Edit-menu commands the panel routes to the focused search field.
enum SearchEditCommand: Equatable {
    case paste
    case copy
    case cut
    case selectAll

    /// NativeNSText selectors. Dispatched through the responder chain with
    /// `NSApp.sendAction(_, to: nil, _)`, so the field editor performs the
    /// standard, full-fidelity edit action itself.
    var selector: Selector {
        switch self {
        case .paste: return #selector(NSText.paste(_:))
        case .copy: return #selector(NSText.copy(_:))
        case .cut: return #selector(NSText.cut(_:))
        case .selectAll: return #selector(NSText.selectAll(_:))
        }
    }
}

/// What the clipboard panel should do with a keyDown event.
enum PanelKeyAction: Equatable {
    case moveGrid(GridNavigator.Direction)
    case pasteSelection
    case clearQuery
    case dismiss
    case selectIndex(Int)
    case page(Int)
    /// Jump to the nth visible item (1-based, as in ⌘1…⌘9).
    case jumpToItem(number: Int)
    /// Forward a standard Edit command (⌘C/⌘V/⌘X/⌘A) to the focused search field.
    case routeEditCommand(SearchEditCommand)
    /// Remove the currently selected history entry (Delete/⌫ with no text
    /// editing to perform). Must never paste or touch the system clipboard.
    case deleteSelected
    /// Deliver the event untouched so the focused text input edits natively.
    case passThrough
}

/// Pure keyboard-routing decisions for the clipboard panel.
///
/// Background: the app is an LSUIElement accessory and the history panel is a
/// `.nonactivatingPanel`. While the panel is key the application stays
/// *inactive*, and AppKit only dispatches menu key equivalents when the app is
/// active — so an Edit menu alone cannot give the search field ⌘C/⌘V/⌘X/⌘A.
/// Routing those commands explicitly through the responder chain (native
/// `paste:`/`copy:`… selectors on the field editor) restores standard text-field
/// behavior without reimplementing any text editing. The global ⌘⇧V hotkey is
/// unaffected: it is registered via Carbon and requires Shift.
enum PanelKeyboardRouter {

    static func action(forKeyCode keyCode: Int,
                       charactersIgnoringModifiers: String?,
                       modifiers: NSEvent.ModifierFlags,
                       searchFocused: Bool,
                       queryIsEmpty: Bool,
                       itemCount: Int) -> PanelKeyAction {
        let flags = modifiers
            .intersection(.deviceIndependentFlagsMask)
            .subtracting([.capsLock, .function])

        // Bare-Cmd edit commands reach the focused search field explicitly.
        // (Cmd+Shift+V intentionally does not match — the global hotkey owns it.)
        if flags == [.command], searchFocused,
           let character = charactersIgnoringModifiers?.lowercased() {
            switch character {
            case "v": return .routeEditCommand(.paste)
            case "c": return .routeEditCommand(.copy)
            case "x": return .routeEditCommand(.cut)
            case "a": return .routeEditCommand(.selectAll)
            default: break
            }
        }

        switch keyCode {
        case 126: return .moveGrid(.up)      // up
        case 125: return .moveGrid(.down)    // down
        case 123:                            // left
            // While filtering, ← moves the text caret like a normal text field;
            // with an empty query it navigates the grid.
            if searchFocused && !queryIsEmpty { return .passThrough }
            return .moveGrid(.left)
        case 124:                            // right
            if searchFocused && !queryIsEmpty { return .passThrough }
            return .moveGrid(.right)
        case 36, 76: return .pasteSelection  // return / enter
        case 53:                             // escape
            if !queryIsEmpty && searchFocused { return .clearQuery }
            return .dismiss
        case 115:                            // home
            if searchFocused && !queryIsEmpty { return .passThrough }
            return .selectIndex(0)
        case 119:                            // end
            if searchFocused && !queryIsEmpty { return .passThrough }
            return .selectIndex(max(itemCount - 1, 0))
        case 116: return .page(-1)           // page up
        case 121: return .page(1)            // page down
        case 51, 117:                        // delete (⌫) / forward delete (⌦)
            // While a query is being typed these edit the text like in any
            // text field; otherwise they remove the selected history entry.
            if searchFocused && !queryIsEmpty { return .passThrough }
            return .deleteSelected
        default: break
        }

        // ⌘1–9 always jumps; bare digits jump only while the search field is
        // not focused (otherwise they must type into the query).
        if flags == [.command] || (flags.isEmpty && !searchFocused),
           let number = charactersIgnoringModifiers?.first?.wholeNumberValue,
           number >= 1, number <= 9 {
            return .jumpToItem(number: number)
        }

        return .passThrough
    }
}
