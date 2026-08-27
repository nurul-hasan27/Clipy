import XCTest
@testable import ClipyKit

/// History limit enforcement incl. pinned survival (spec §11, §43).
@MainActor
final class HistoryLimitTests: XCTestCase {

    private func populate(_ store: ClipboardStore, count: Int, prefix: String = "item") async {
        for i in 0..<count {
            _ = await store.record(TestSupport.textCapture("\(prefix)-\(String(format: "%04d", i))"),
                                   at: Date(timeIntervalSince1970: Double(i)))
        }
    }

    func testLimit10() async {
        let store = await TestSupport.makeStore(limit: 10)
        await populate(store, count: 25)
        XCTAssertEqual(store.items.count, 10)
        XCTAssertEqual(store.items.first?.textPreview, "item-0024")
        XCTAssertEqual(store.items.last?.textPreview, "item-0015")
        TestSupport.cleanup(store.storeDirectory)
    }

    func testLimit100() async {
        let store = await TestSupport.makeStore(limit: 100)
        await populate(store, count: 130)
        XCTAssertEqual(store.items.count, 100)
        XCTAssertEqual(store.items.first?.textPreview, "item-0129")
        TestSupport.cleanup(store.storeDirectory)
    }

    func testLimit1000() async {
        let store = await TestSupport.makeStore(limit: 1000)
        await populate(store, count: 1200)
        XCTAssertEqual(store.items.count, 1000)
        TestSupport.cleanup(store.storeDirectory)
    }

    func testUnlimited() async {
        let store = await TestSupport.makeStore(limit: nil)
        await populate(store, count: 300)
        XCTAssertEqual(store.items.count, 300)
        TestSupport.cleanup(store.storeDirectory)
    }

    func testPinnedItemsSurviveCleanup() async {
        let store = await TestSupport.makeStore(limit: 10)
        await populate(store, count: 20)

        // Pin the oldest surviving item (item-0010).
        let oldest = store.items.last!
        store.togglePin(oldest.id)

        // Add more items to force cleanup.
        await populate(store, count: 5, prefix: "new")

        // Pinned item must still exist even though it is oldest.
        XCTAssertTrue(store.items.contains { $0.id == oldest.id && $0.isPinned })
        TestSupport.cleanup(store.storeDirectory)
    }

    func testPinnedItemsDoNotCountTowardUnpinnedLimit() async {
        let store = await TestSupport.makeStore(limit: 5)
        await populate(store, count: 3)
        // Pin all three.
        for item in store.items { store.togglePin(item.id) }
        // Add 10 more unpinned.
        for i in 0..<10 {
            _ = await store.record(TestSupport.textCapture("extra-\(i)"), at: Date().addingTimeInterval(Double(i + 100)))
        }
        // 3 pinned + 5 unpinned = 8 total.
        XCTAssertEqual(store.items.count, 8)
        XCTAssertEqual(store.items.filter(\.isPinned).count, 3)
        TestSupport.cleanup(store.storeDirectory)
    }

    func testChangingLimitTriggersCleanup() async {
        let store = await TestSupport.makeStore(limit: nil)
        await populate(store, count: 50)
        XCTAssertEqual(store.items.count, 50)
        store.setLimit(10)
        XCTAssertEqual(store.items.count, 10)
        store.setLimit(nil)
        XCTAssertEqual(store.items.count, 10) // cleanup is not reversible
        TestSupport.cleanup(store.storeDirectory)
    }

    func testRetentionDeletesOldItemsButNotPinned() async {
        let store = await TestSupport.makeStore(retentionDays: 7)
        let old = Date().addingTimeInterval(-30 * 86_400)
        _ = await store.record(TestSupport.textCapture("ancient"), at: old)
        _ = await store.record(TestSupport.textCapture("recent"))

        // Pin the ancient one; retention must keep it.
        store.togglePin(store.items[1].id)
        _ = store.applyRetention()

        XCTAssertEqual(store.items.map(\.textPreview), ["recent", "ancient"])
        TestSupport.cleanup(store.storeDirectory)
    }

    func testRetentionRemovesUnpinnedOldItems() async {
        let store = await TestSupport.makeStore(retentionDays: 7)
        _ = await store.record(TestSupport.textCapture("ancient"), at: Date().addingTimeInterval(-30 * 86_400))
        _ = await store.record(TestSupport.textCapture("recent"))
        _ = store.applyRetention()
        XCTAssertEqual(store.items.map(\.textPreview), ["recent"])
        TestSupport.cleanup(store.storeDirectory)
    }

    static let suite = TestSuite("HistoryLimitTests", instance: HistoryLimitTests.self) { t in
        [
        ("testLimit10", { try await t.testLimit10() }),
        ("testLimit100", { try await t.testLimit100() }),
        ("testLimit1000", { try await t.testLimit1000() }),
        ("testUnlimited", { try await t.testUnlimited() }),
        ("testPinnedItemsSurviveCleanup", { try await t.testPinnedItemsSurviveCleanup() }),
        ("testPinnedItemsDoNotCountTowardUnpinnedLimit", { try await t.testPinnedItemsDoNotCountTowardUnpinnedLimit() }),
        ("testChangingLimitTriggersCleanup", { try await t.testChangingLimitTriggersCleanup() }),
        ("testRetentionDeletesOldItemsButNotPinned", { try await t.testRetentionDeletesOldItemsButNotPinned() }),
        ("testRetentionRemovesUnpinnedOldItems", { try await t.testRetentionRemovesUnpinnedOldItems() })
        ]
    }
}
