import Foundation
import SwiftUI
import Combine

/// Pure grid-selection math — kept separate so it is unit-testable.
enum GridNavigator {
    enum Direction {
        case up, down, left, right
    }

    static func move(from index: Int, count: Int, columns: Int, direction: Direction) -> Int {
        guard count > 0, columns > 0 else { return 0 }
        let clamped = min(max(index, 0), count - 1)
        switch direction {
        case .left:
            return max(clamped - 1, 0)
        case .right:
            return min(clamped + 1, count - 1)
        case .up:
            return max(clamped - columns, 0)
        case .down:
            return min(clamped + columns, count - 1)
        }
    }

    static func firstInRow(from index: Int, columns: Int) -> Int {
        guard columns > 0 else { return index }
        return (index / columns) * columns
    }

    static func lastInRow(from index: Int, count: Int, columns: Int) -> Int {
        guard columns > 0, count > 0 else { return index }
        let rowStart = (index / columns) * columns
        return min(rowStart + columns - 1, count - 1)
    }
}

/// What a tab in the panel shows.
enum ClipFilter: Equatable {
    case all
    case type(ClipboardContentType)
    case pinned
}

/// Drives the clipboard panel: filtering, selection, keyboard actions.
@MainActor
final class ClipboardPanelViewModel: ObservableObject {

    @Published var query = "" {
        didSet { if query != oldValue { recompute() } }
    }
    @Published var filter: ClipFilter = .all {
        didSet { if filter != oldValue { recompute() } }
    }
    @Published private(set) var visibleItems: [ClipboardItem] = []
    @Published var selectedIndex: Int = 0
    @Published var columns: Int = 4

    let store: ClipboardStore
    let pasteService: PasteService
    var onPaste: (() -> Void)?
    var onDismiss: (() -> Void)?
    var onOpenSettings: (() -> Void)?

    private var cancellables = Set<AnyCancellable>()

    init(store: ClipboardStore, pasteService: PasteService) {
        self.store = store
        self.pasteService = pasteService
        store.$items
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.recompute() }
            .store(in: &cancellables)
        recompute()
    }

    func recompute() {
        // Newest first in every tab; pinning never moves a clip.
        let filtered: [ClipboardItem]
        switch filter {
        case .all: filtered = store.searchItems(query: query, category: nil)
        case .type(let type): filtered = store.searchItems(query: query, category: type)
        case .pinned: filtered = store.searchItems(query: query, category: nil).filter(\.isPinned)
        }
        visibleItems = filtered
        if selectedIndex >= filtered.count {
            selectedIndex = max(filtered.count - 1, 0)
        }
    }

    func prepareForShowing() {
        query = ""
        filter = .all
        selectedIndex = 0
        recompute()
    }

    var selectedItem: ClipboardItem? {
        guard selectedIndex >= 0, selectedIndex < visibleItems.count else { return nil }
        return visibleItems[selectedIndex]
    }

    // MARK: Keyboard navigation

    func move(_ direction: GridNavigator.Direction) {
        let newIndex = GridNavigator.move(from: selectedIndex, count: visibleItems.count, columns: columns, direction: direction)
        if newIndex != selectedIndex {
            selectedIndex = newIndex
        }
    }

    func jumpToEdge(edge: Bool) {
        guard !visibleItems.isEmpty else { return }
        selectedIndex = edge ? GridNavigator.firstInRow(from: selectedIndex, columns: columns)
                             : GridNavigator.lastInRow(from: selectedIndex, count: visibleItems.count, columns: columns)
    }

    func page(_ delta: Int) {
        guard !visibleItems.isEmpty else { return }
        let rows = max(columns, 1)
        let newIndex = selectedIndex + delta * rows * 3
        selectedIndex = min(max(newIndex, 0), visibleItems.count - 1)
    }

    func selectVisibleItem(at number: Int) {
        let index = number - 1
        guard index < visibleItems.count else { return }
        selectedIndex = index
    }

    // MARK: Actions

    func pasteSelection() {
        guard let item = selectedItem else { return }
        onPaste?()
        pasteService.paste(item: item)
    }

    func paste(item: ClipboardItem) {
        onPaste?()
        pasteService.paste(item: item)
    }

    func copy(item: ClipboardItem) {
        Task { await pasteService.copyToClipboard(item: item) }
    }

    /// Copies the words in a picture. They become a clip of their own.
    func copyText(of item: ClipboardItem) {
        guard let text = item.pictureText, !text.isEmpty else { return }
        NSPasteboard.clips.clearContents()
        NSPasteboard.clips.setString(text, forType: .string)
    }

    func togglePin(item: ClipboardItem) {
        let selected = selectedItem?.id
        store.togglePin(item.id)
        recompute()
        // Unpinning removes the clip from the Pinned tab; keep the same clip selected.
        if let index = visibleItems.firstIndex(where: { $0.id == selected }) { selectedIndex = index }
    }

    func delete(item: ClipboardItem) {
        store.remove(item.id)
    }

    /// Deletes the currently selected history entry (Delete key).
    /// Only the history entry is removed — the system clipboard is untouched.
    /// Selection moves to the item that now occupies the same position
    /// (the following entry), clamped when the last row was removed.
    @discardableResult
    func deleteSelected() -> Bool {
        guard let item = selectedItem else { return false }
        store.remove(item.id)
        // store.$items updates visibleItems asynchronously (Combine hops via
        // the main queue), so recompute synchronously to keep the grid and
        // selection coherent within this event.
        recompute()
        if selectedIndex >= visibleItems.count {
            selectedIndex = max(visibleItems.count - 1, 0)
        }
        return true
    }
}
