import XCTest
@testable import ClipyKit

/// Search behavior (spec §25, §43).
@MainActor
final class SearchTests: XCTestCase {

    private func makePopulatedStore() async -> ClipboardStore {
        let store = await TestSupport.makeStore()
        _ = await store.record(TestSupport.textCapture("The quick brown fox"))
        _ = await store.record(TestSupport.textCapture("Swift concurrency is great"))
        _ = await store.record(TestSupport.urlCapture("https://developer.apple.com/documentation/swift"))
        _ = await store.record(TestSupport.textCapture("meeting notes for Thursday"))
        _ = await store.record(TestSupport.filesCapture(urls: [URL(fileURLWithPath: "/Users/demo/Quarterly Report.pdf")]))
        _ = await store.record(TestSupport.textCapture("HELLO WORLD"))
        return store
    }

    func testExactMatch() async {
        let store = await makePopulatedStore()
        let results = store.searchItems(query: "The quick brown fox", category: nil)
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].textPreview, "The quick brown fox")
        TestSupport.cleanup(store.storeDirectory)
    }

    func testPartialMatch() async {
        let store = await makePopulatedStore()
        let results = store.searchItems(query: "quick bro", category: nil)
        XCTAssertEqual(results.count, 1)
        TestSupport.cleanup(store.storeDirectory)
    }

    func testCaseInsensitiveSearch() async {
        let store = await makePopulatedStore()
        XCTAssertEqual(store.searchItems(query: "hello world", category: nil).count, 1)
        XCTAssertEqual(store.searchItems(query: "HELLO", category: nil).count, 1)
        XCTAssertEqual(store.searchItems(query: "SWIFT", category: nil).count, 2) // text + url search text
        TestSupport.cleanup(store.storeDirectory)
    }

    func testURLSearch() async {
        let store = await makePopulatedStore()
        let results = store.searchItems(query: "developer.apple.com", category: nil)
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].type, .url)
        TestSupport.cleanup(store.storeDirectory)
    }

    func testFilenameSearch() async {
        let store = await makePopulatedStore()
        let results = store.searchItems(query: "quarterly", category: nil)
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].type, .files)
        TestSupport.cleanup(store.storeDirectory)
    }

    func testEmptySearchReturnsAll() async {
        let store = await makePopulatedStore()
        XCTAssertEqual(store.searchItems(query: "", category: nil).count, 6)
        XCTAssertEqual(store.searchItems(query: "   ", category: nil).count, 6)
        TestSupport.cleanup(store.storeDirectory)
    }

    func testNoResults() async {
        let store = await makePopulatedStore()
        XCTAssertTrue(store.searchItems(query: "zzz-not-found", category: nil).isEmpty)
        TestSupport.cleanup(store.storeDirectory)
    }

    func testCategoryFiltering() async {
        let store = await makePopulatedStore()
        XCTAssertEqual(store.searchItems(query: "", category: .text).count, 4) // text + richText bucket
        XCTAssertEqual(store.searchItems(query: "", category: .url).count, 1)
        XCTAssertEqual(store.searchItems(query: "", category: .files).count, 1)
        XCTAssertEqual(store.searchItems(query: "", category: .image).count, 0)
        TestSupport.cleanup(store.storeDirectory)
    }

    func testSearchWithCategoryAndQuery() async {
        let store = await makePopulatedStore()
        let results = store.searchItems(query: "swift", category: .text)
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].textPreview, "Swift concurrency is great")
        TestSupport.cleanup(store.storeDirectory)
    }

    func testGridNavigatorMovement() {
        // 3-column grid with 10 items.
        XCTAssertEqual(GridNavigator.move(from: 0, count: 10, columns: 3, direction: .down), 3)
        XCTAssertEqual(GridNavigator.move(from: 3, count: 10, columns: 3, direction: .up), 0)
        XCTAssertEqual(GridNavigator.move(from: 0, count: 10, columns: 3, direction: .left), 0)
        XCTAssertEqual(GridNavigator.move(from: 4, count: 10, columns: 3, direction: .left), 3)
        XCTAssertEqual(GridNavigator.move(from: 4, count: 10, columns: 3, direction: .right), 5)
        XCTAssertEqual(GridNavigator.move(from: 9, count: 10, columns: 3, direction: .right), 9)
        // Down from row 3 clamps to last item.
        XCTAssertEqual(GridNavigator.move(from: 9, count: 10, columns: 3, direction: .down), 9)
        // Out-of-range input clamps.
        XCTAssertEqual(GridNavigator.move(from: 99, count: 10, columns: 3, direction: .left), 8)
        XCTAssertEqual(GridNavigator.move(from: -5, count: 10, columns: 3, direction: .right), 1)
    }

    static let suite = TestSuite("SearchTests", instance: SearchTests.self) { t in
        [
        ("testExactMatch", { try await t.testExactMatch() }),
        ("testPartialMatch", { try await t.testPartialMatch() }),
        ("testCaseInsensitiveSearch", { try await t.testCaseInsensitiveSearch() }),
        ("testURLSearch", { try await t.testURLSearch() }),
        ("testFilenameSearch", { try await t.testFilenameSearch() }),
        ("testEmptySearchReturnsAll", { try await t.testEmptySearchReturnsAll() }),
        ("testNoResults", { try await t.testNoResults() }),
        ("testCategoryFiltering", { try await t.testCategoryFiltering() }),
        ("testSearchWithCategoryAndQuery", { try await t.testSearchWithCategoryAndQuery() }),
        ("testGridNavigatorMovement", { t.testGridNavigatorMovement() })
        ]
    }
}
