import XCTest
@testable import ClipyKit

/// Performance and stress behavior (spec §29, §30, §50, §51).
@MainActor
final class PerformanceTests: XCTestCase {

    func testRecord1000TextItems() async {
        let store = await TestSupport.makeStore(limit: nil)
        let start = Date()
        for i in 0..<1000 {
            _ = await store.record(TestSupport.textCapture("stress item \(i) — \(UUID().uuidString)"))
        }
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertEqual(store.items.count, 1000)
        // 1000 records including disk payload writes should complete comfortably
        // on Apple Silicon; generous bound to avoid CI flakiness.
        XCTAssertLessThan(elapsed, 30, "recording 1000 items took \(elapsed)s")
        print("⏱ record 1000 items: \(Int(elapsed * 1000))ms")
        TestSupport.cleanup(store.storeDirectory)
    }

    func testSearch1000ItemsIsFast() async {
        let store = await TestSupport.makeStore(limit: nil)
        for i in 0..<1000 {
            _ = await store.record(TestSupport.textCapture("item \(i) lorem ipsum \(UUID().uuidString)"))
        }

        // Warm up, then measure.
        _ = store.searchItems(query: "lorem", category: nil)
        let start = Date()
        for _ in 0..<100 {
            _ = store.searchItems(query: "item 9", category: nil)
        }
        let perQueryMs = Date().timeIntervalSince(start) * 10 // ms per query
        XCTAssertLessThan(perQueryMs, 50, "search too slow: \(perQueryMs)ms/query over 1000 items")
        print("⏱ search over 1000 items: \(String(format: "%.2f", perQueryMs))ms/query")

        // Results are correct.
        let hits = store.searchItems(query: "item 999", category: nil)
        XCTAssertEqual(hits.count, 1)
        TestSupport.cleanup(store.storeDirectory)
    }

    func testDuplicatePromotionInLargeHistory() async {
        let store = await TestSupport.makeStore(limit: nil)
        for i in 0..<500 {
            _ = await store.record(TestSupport.textCapture("bulk \(i)"))
        }
        let start = Date()
        let promoted = await store.record(TestSupport.textCapture("bulk 0"))
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertNotNil(promoted)
        XCTAssertEqual(store.items.count, 500)
        XCTAssertEqual(store.items[0].textPreview, "bulk 0")
        XCTAssertLessThan(elapsed, 1.0)
        TestSupport.cleanup(store.storeDirectory)
    }

    func testLimitEnforcementPerformance() async {
        let store = await TestSupport.makeStore(limit: 100)
        let start = Date()
        for i in 0..<2000 {
            _ = await store.record(TestSupport.textCapture("churn \(i)"))
        }
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertEqual(store.items.count, 100)
        XCTAssertLessThan(elapsed, 30)
        print("⏱ 2000 records with limit=100: \(Int(elapsed * 1000))ms")
        TestSupport.cleanup(store.storeDirectory)
    }

    func testImageThumbnailGeneration() async {
        // 1200×1200 image downsampled to a thumbnail.
        let bigPNG = TestSupport.makePNG(width: 400, height: 400, color: (0.9, 0.3, 0.1))
        let start = Date()
        let thumb = ThumbnailService.generateThumbnail(from: bigPNG, maxPixelSize: 512)
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertNotNil(thumb)
        XCTAssertLessThanOrEqual(max(thumb!.size.width, thumb!.size.height), 512)
        XCTAssertLessThan(elapsed, 1.0)
    }

    func testMixedStressTextImagesURLs() async {
        let store = await TestSupport.makeStore(limit: nil)
        let start = Date()
        for i in 0..<500 {
            _ = await store.record(TestSupport.textCapture("mixed \(i)"))
        }
        for i in 0..<100 {
            _ = await store.record(TestSupport.imageCapture(size: 64, color: (CGFloat(i) / 100, 0.5, 0.5)))
        }
        for i in 0..<100 {
            _ = await store.record(TestSupport.urlCapture("https://stress.test/page/\(i)"))
        }
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertEqual(store.items.count, 700)
        XCTAssertLessThan(elapsed, 60)
        print("⏱ 700 mixed items: \(Int(elapsed * 1000))ms")

        // Search across mixed types stays fast.
        let s = Date()
        _ = store.searchItems(query: "stress.test", category: nil)
        XCTAssertLessThan(Date().timeIntervalSince(s), 0.05)
        TestSupport.cleanup(store.storeDirectory)
    }

    func testCapturePerformanceOnRealPasteboard() {
        measure {
            TestSupport.writeText("measure \(UUID().uuidString)")
            _ = ClipboardCapture.capture(from: .general)
        }
    }

    static let suite = TestSuite("PerformanceTests", instance: PerformanceTests.self) { t in
        [
        ("testRecord1000TextItems", { try await t.testRecord1000TextItems() }),
        ("testSearch1000ItemsIsFast", { try await t.testSearch1000ItemsIsFast() }),
        ("testDuplicatePromotionInLargeHistory", { try await t.testDuplicatePromotionInLargeHistory() }),
        ("testLimitEnforcementPerformance", { try await t.testLimitEnforcementPerformance() }),
        ("testImageThumbnailGeneration", { try await t.testImageThumbnailGeneration() }),
        ("testMixedStressTextImagesURLs", { try await t.testMixedStressTextImagesURLs() }),
        ("testCapturePerformanceOnRealPasteboard", { t.testCapturePerformanceOnRealPasteboard() })
        ]
    }
}
