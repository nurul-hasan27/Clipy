import XCTest
@testable import ClipyKit

/// History ordering, duplicate promotion, pinning (spec §43).
@MainActor
final class HistoryOrderingTests: XCTestCase {

    func testNewestFirstOrdering() async {
        let store = await TestSupport.makeStore()
        _ = await store.record(TestSupport.textCapture("A"), at: Date(timeIntervalSince1970: 1000))
        _ = await store.record(TestSupport.textCapture("B"), at: Date(timeIntervalSince1970: 2000))
        _ = await store.record(TestSupport.textCapture("C"), at: Date(timeIntervalSince1970: 3000))

        XCTAssertEqual(store.items.map(\.textPreview), ["C", "B", "A"])
        TestSupport.cleanup(store.storeDirectory)
    }

    func testDuplicatePromotion() async {
        let store = await TestSupport.makeStore()
        _ = await store.record(TestSupport.textCapture("Hello"))
        _ = await store.record(TestSupport.textCapture("World"))
        XCTAssertEqual(store.items.count, 2)

        // Copy "Hello" again — no duplicate, promoted to top.
        let promoted = await store.record(TestSupport.textCapture("Hello"))
        XCTAssertEqual(store.items.count, 2)
        XCTAssertEqual(store.items.first?.textPreview, "Hello")
        XCTAssertEqual(promoted?.id, store.items.first?.id)
        TestSupport.cleanup(store.storeDirectory)
    }

    func testDeletion() async {
        let store = await TestSupport.makeStore()
        _ = await store.record(TestSupport.textCapture("A"))
        let b = await store.record(TestSupport.textCapture("B"))
        _ = await store.record(TestSupport.textCapture("C"))

        store.remove(b!.id)
        XCTAssertEqual(store.items.map(\.textPreview), ["C", "A"])
        TestSupport.cleanup(store.storeDirectory)
    }

    func testPinToggle() async {
        let store = await TestSupport.makeStore()
        _ = await store.record(TestSupport.textCapture("A"))
        let item = store.items[0]
        store.togglePin(item.id)
        XCTAssertTrue(store.items[0].isPinned)
        store.togglePin(item.id)
        XCTAssertFalse(store.items[0].isPinned)
        TestSupport.cleanup(store.storeDirectory)
    }

    func testTouchUpdatesLastUsed() async {
        let store = await TestSupport.makeStore()
        let old = Date(timeIntervalSince1970: 1000)
        _ = await store.record(TestSupport.textCapture("A"), at: old)
        let id = store.items[0].id
        store.touch(id)
        XCTAssertGreaterThan(store.items[0].lastUsedAt, old)
        TestSupport.cleanup(store.storeDirectory)
    }

    func testClearAllKeepsPinned() async {
        let store = await TestSupport.makeStore()
        _ = await store.record(TestSupport.textCapture("A"))
        _ = await store.record(TestSupport.textCapture("B"))
        store.togglePin(store.items[1].id) // pin "A"

        store.clearAll(keepingPinned: true)
        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.items[0].textPreview, "A")
        XCTAssertTrue(store.items[0].isPinned)
        TestSupport.cleanup(store.storeDirectory)
    }

    static let suite = TestSuite("HistoryOrderingTests", instance: HistoryOrderingTests.self) { t in
        [
        ("testNewestFirstOrdering", { try await t.testNewestFirstOrdering() }),
        ("testDuplicatePromotion", { try await t.testDuplicatePromotion() }),
        ("testDeletion", { try await t.testDeletion() }),
        ("testPinToggle", { try await t.testPinToggle() }),
        ("testTouchUpdatesLastUsed", { try await t.testTouchUpdatesLastUsed() }),
        ("testClearAllKeepsPinned", { try await t.testClearAllKeepsPinned() })
        ]
    }
}
