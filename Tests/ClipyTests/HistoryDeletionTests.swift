import XCTest
@testable import ClipyKit

/// Delete-key removal of the selected history entry: correct item removed,
/// sensible neighbor selection, persistence, and no side effects on the rest
/// of the history.
@MainActor
final class HistoryDeletionTests: XCTestCase {

    /// Records so that, newest-first, the history reads exactly `texts`.
    private func makeStoreWithItems(_ texts: [String], directory: URL? = nil) async -> ClipboardStore {
        let store = await TestSupport.makeStore(directory: directory)
        for text in texts.reversed() {
            _ = await store.record(TestSupport.textCapture(text))
        }
        return store
    }

    private func makeViewModel(store: ClipboardStore) -> ClipboardPanelViewModel {
        // PasteService is only touched by paste actions, which these tests
        // never trigger; a nil-store instance is not constructible, so build
        // a real one with throwaway dependencies.
        let monitor = ClipboardMonitor(frontmostProvider: { nil })
        let tracker = ActiveApplicationTracker()
        let pasteService = PasteService(store: store, monitor: monitor, appTracker: tracker)
        let viewModel = ClipboardPanelViewModel(store: store, pasteService: pasteService)
        viewModel.recompute()
        return viewModel
    }

    func testDeleteMiddleItemSelectsFollowingNeighbor() async {
        let store = await makeStoreWithItems(["A", "B", "C"]) // newest first: A,B,C
        defer { TestSupport.cleanup(store.storeDirectory) }
        let vm = makeViewModel(store: store)

        XCTAssertEqual(vm.visibleItems.map(\.textPreview), ["A", "B", "C"])
        vm.selectedIndex = 1 // B selected
        XCTAssertTrue(vm.deleteSelected())

        XCTAssertEqual(vm.visibleItems.map(\.textPreview), ["A", "C"], "B must be gone")
        XCTAssertEqual(vm.selectedItem?.textPreview, "C", "selection should fall to the following item")
    }

    func testDeleteFirstItemKeepsIndexOnNewHead() async {
        let store = await makeStoreWithItems(["A", "B", "C"])
        defer { TestSupport.cleanup(store.storeDirectory) }
        let vm = makeViewModel(store: store)

        vm.selectedIndex = 0
        XCTAssertTrue(vm.deleteSelected())
        XCTAssertEqual(vm.visibleItems.map(\.textPreview), ["B", "C"])
        XCTAssertEqual(vm.selectedItem?.textPreview, "B")
    }

    func testDeleteLastItemClampsSelectionToNewLast() async {
        let store = await makeStoreWithItems(["A", "B", "C"])
        defer { TestSupport.cleanup(store.storeDirectory) }
        let vm = makeViewModel(store: store)

        vm.selectedIndex = 2 // C — the last row
        XCTAssertTrue(vm.deleteSelected())
        XCTAssertEqual(vm.visibleItems.map(\.textPreview), ["A", "B"])
        XCTAssertEqual(vm.selectedItem?.textPreview, "B", "selection clamps to the new last item")
    }

    func testDeletingOnlyItemLeavesStableEmptyState() async {
        let store = await makeStoreWithItems(["only"])
        defer { TestSupport.cleanup(store.storeDirectory) }
        let vm = makeViewModel(store: store)

        vm.selectedIndex = 0
        XCTAssertTrue(vm.deleteSelected())
        XCTAssertTrue(vm.visibleItems.isEmpty)
        XCTAssertEqual(vm.selectedIndex, 0, "index stays at the safe empty default")
        XCTAssertNil(vm.selectedItem)
        // Deleting again with nothing selected is a harmless no-op.
        XCTAssertFalse(vm.deleteSelected())
    }

    func testDeletionPersistsAcrossRestart() async {
        let dir = TestSupport.makeTempDirectory()
        defer { TestSupport.cleanup(dir) }
        let store = await makeStoreWithItems(["keep-1", "doomed", "keep-2"], directory: dir)
        let vm = makeViewModel(store: store)
        vm.selectedIndex = 1
        vm.deleteSelected()
        await store.flushAsync()

        let reloaded = await TestSupport.makeStore(directory: dir)
        XCTAssertEqual(reloaded.items.compactMap(\.textPreview).sorted(), ["keep-1", "keep-2"],
                       "deleted entry must be gone from persisted history")
    }

    func testDeleteDoesNotTouchOtherEntriesOrOrdering() async {
        let store = await makeStoreWithItems(["A", "B", "C", "D"])
        defer { TestSupport.cleanup(store.storeDirectory) }
        let vm = makeViewModel(store: store)

        vm.selectedIndex = 1
        vm.deleteSelected()
        XCTAssertEqual(vm.visibleItems.map(\.textPreview), ["A", "C", "D"],
                       "relative order of survivors must be preserved")
    }

    static let suite = TestSuite("HistoryDeletionTests", instance: HistoryDeletionTests.self) { t in
        [
        ("testDeleteMiddleItemSelectsFollowingNeighbor", { try await t.testDeleteMiddleItemSelectsFollowingNeighbor() }),
        ("testDeleteFirstItemKeepsIndexOnNewHead", { try await t.testDeleteFirstItemKeepsIndexOnNewHead() }),
        ("testDeleteLastItemClampsSelectionToNewLast", { try await t.testDeleteLastItemClampsSelectionToNewLast() }),
        ("testDeletingOnlyItemLeavesStableEmptyState", { try await t.testDeletingOnlyItemLeavesStableEmptyState() }),
        ("testDeletionPersistsAcrossRestart", { try await t.testDeletionPersistsAcrossRestart() }),
        ("testDeleteDoesNotTouchOtherEntriesOrOrdering", { try await t.testDeleteDoesNotTouchOtherEntriesOrOrdering() })
        ]
    }
}
