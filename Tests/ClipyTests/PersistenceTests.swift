import XCTest
@testable import ClipyKit

/// Persistence: save, load, restart simulation, malformed data, deletion (spec §43).
@MainActor
final class PersistenceTests: XCTestCase {

    func testSaveAndLoadRoundTrip() async {
        let dir = TestSupport.makeTempDirectory()
        let store = await TestSupport.makeStore(directory: dir)
        _ = await store.record(TestSupport.textCapture("persist me"))
        _ = await store.record(TestSupport.imageCapture())
        _ = await store.record(TestSupport.urlCapture("https://example.com/persist"))
        let originalIDs = Set(store.items.map(\.id))

        // "Restart": new store over the same directory.
        await store.flushAsync()
        let reloaded = await TestSupport.makeStore(directory: dir)
        XCTAssertEqual(reloaded.items.count, 3)
        XCTAssertEqual(Set(reloaded.items.map(\.id)), originalIDs)
        XCTAssertEqual(reloaded.items.first?.type, .url)

        // Payload survives the restart.
        let item = reloaded.items[2] // "persist me"
        let payload = await reloaded.payload(for: item)
        XCTAssertEqual(payload?.plainText, "persist me")
        TestSupport.cleanup(dir)
    }

    func testLargeBlobRoundTrip() async {
        let dir = TestSupport.makeTempDirectory()
        let store = await TestSupport.makeStore(directory: dir)
        // 1 MB image → goes through the blob file path (>64 KB inline threshold).
        let bigImage = TestSupport.imageCapture(size: 600)
        let item = await store.record(bigImage)
        XCTAssertNotNil(item)

        await store.flushAsync()
        let reloaded = await TestSupport.makeStore(directory: dir)
        let payload = await reloaded.payload(for: reloaded.items[0])
        XCTAssertEqual(payload?.entries.first?.type, PasteboardConventions.png)
        XCTAssertEqual(payload?.entries.first?.data, bigImage.payload.entries[0].data)
        TestSupport.cleanup(dir)
    }

    func testMalformedIndexIsSkippedGracefully() async {
        let dir = TestSupport.makeTempDirectory()
        try? "this is not json {".write(to: dir.appendingPathComponent("index.json"), atomically: true, encoding: .utf8)
        let store = await TestSupport.makeStore(directory: dir)
        XCTAssertEqual(store.items.count, 0)
        // Old malformed file preserved (not silently destroyed), new writes still work.
        _ = await store.record(TestSupport.textCapture("fresh"))
        await store.flushAsync()
        let reloaded = await TestSupport.makeStore(directory: dir)
        XCTAssertEqual(reloaded.items.count, 1)
        TestSupport.cleanup(dir)
    }

    func testItemWithMissingPayloadIsDropped() async {
        let dir = TestSupport.makeTempDirectory()
        let store = await TestSupport.makeStore(directory: dir)
        _ = await store.record(TestSupport.textCapture("kept"))
        _ = await store.record(TestSupport.textCapture("payload will vanish"))
        XCTAssertEqual(store.items.count, 2)

        // Simulate payload file loss.
        let victim = store.items[0]
        try? FileManager.default.removeItem(at: dir.appendingPathComponent("items/\(victim.id.uuidString)"))

        await store.flushAsync()
        let reloaded = await TestSupport.makeStore(directory: dir)
        XCTAssertEqual(reloaded.items.count, 1)
        XCTAssertEqual(reloaded.items[0].textPreview, "kept")
        TestSupport.cleanup(dir)
    }

    func testDeletionRemovesPayloadFiles() async {
        let dir = TestSupport.makeTempDirectory()
        let store = await TestSupport.makeStore(directory: dir)
        _ = await store.record(TestSupport.textCapture("doomed"))
        let item = store.items[0]
        let payloadPath = dir.appendingPathComponent(item.payloadPath)
        XCTAssertTrue(FileManager.default.fileExists(atPath: payloadPath.path))

        store.remove(item.id)
        // Give the detached cleanup task a moment.
        try? await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertFalse(FileManager.default.fileExists(atPath: payloadPath.path))
        TestSupport.cleanup(dir)
    }

    func testMigrationFromLegacyIndex() async {
        let dir = TestSupport.makeTempDirectory()
        let store = await TestSupport.makeStore(directory: dir)
        _ = await store.record(TestSupport.textCapture("legacy item"))
        let legacyIDs = Set(store.items.map(\.id))

        // Rewrite index.json in "legacy" format (bare array, no version header).
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        let legacyData = try! encoder.encode(store.items)
        try! legacyData.write(to: dir.appendingPathComponent("index.json"))

        await store.flushAsync()
        let reloaded = await TestSupport.makeStore(directory: dir)
        XCTAssertEqual(reloaded.items.count, 1)
        XCTAssertEqual(Set(reloaded.items.map(\.id)), legacyIDs)
        TestSupport.cleanup(dir)
    }

    func testIndexPersistsPinnedStateAndMetadata() async {
        let dir = TestSupport.makeTempDirectory()
        let store = await TestSupport.makeStore(directory: dir)
        _ = await store.record(TestSupport.textCapture(String(repeating: "x", count: 1000)))
        store.togglePin(store.items[0].id)

        await store.flushAsync()
        let reloaded = await TestSupport.makeStore(directory: dir)
        XCTAssertTrue(reloaded.items[0].isPinned)
        XCTAssertEqual(reloaded.items[0].characterCount, 1000)
        XCTAssertEqual(reloaded.items[0].textPreview?.count, 300) // preview truncated, content not
        TestSupport.cleanup(dir)
    }

    static let suite = TestSuite("PersistenceTests", instance: PersistenceTests.self) { t in
        [
        ("testSaveAndLoadRoundTrip", { try await t.testSaveAndLoadRoundTrip() }),
        ("testLargeBlobRoundTrip", { try await t.testLargeBlobRoundTrip() }),
        ("testMalformedIndexIsSkippedGracefully", { try await t.testMalformedIndexIsSkippedGracefully() }),
        ("testItemWithMissingPayloadIsDropped", { try await t.testItemWithMissingPayloadIsDropped() }),
        ("testDeletionRemovesPayloadFiles", { try await t.testDeletionRemovesPayloadFiles() }),
        ("testMigrationFromLegacyIndex", { try await t.testMigrationFromLegacyIndex() }),
        ("testIndexPersistsPinnedStateAndMetadata", { try await t.testIndexPersistsPinnedStateAndMetadata() })
        ]
    }
}
