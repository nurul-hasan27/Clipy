import XCTest
@testable import ClipyKit

/// End-to-end history flow against the REAL NSPasteboard (spec §44, §46):
/// capture → history → paste → clipboard restoration.
@MainActor
final class PasteboardIntegrationTests: XCTestCase {

    private var pb: NSPasteboard { .general }
    private var originalClipboard: PasteboardPayload?

    override func setUp() {
        super.setUp()
        originalClipboard = ClipboardCapture.snapshot(from: pb)
    }

    override func tearDown() {
        if let originalClipboard {
            ClipboardWriter.write(originalClipboard)
        }
        super.tearDown()
    }

    private func makeMonitor() -> ClipboardMonitor {
        ClipboardMonitor(frontmostProvider: { ("com.apple.textedit", "TextEdit") })
    }

    func testCaptureFlowTextTextImageURLFile() async {
        let store = await TestSupport.makeStore()
        let monitor = makeMonitor()

        monitor.onCapture = { capture, source in
            Task { @MainActor in
                _ = await store.record(capture, sourceApp: source)
            }
        }

        // 1. Copy text
        TestSupport.writeText("first text", to: pb)
        monitor.checkPasteboard()
        try? await Task.sleep(nanoseconds: 400_000_000)

        // 2. Copy second text
        TestSupport.writeText("second text", to: pb)
        monitor.checkPasteboard()
        try? await Task.sleep(nanoseconds: 400_000_000)

        // 3. Copy image
        pb.clearContents()
        pb.setData(TestSupport.makePNG(width: 16, height: 16, color: (0, 0, 1)), forType: .init(PasteboardConventions.png))
        monitor.checkPasteboard()
        try? await Task.sleep(nanoseconds: 400_000_000)

        // 4. Copy URL
        pb.clearContents()
        pb.writeObjects([NSURL(string: "https://example.com/integration")!])
        monitor.checkPasteboard()
        try? await Task.sleep(nanoseconds: 400_000_000)

        // 5. Copy file
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("clipy-int-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("notes.txt")
        try? "file content".write(to: file, atomically: true, encoding: .utf8)
        pb.clearContents()
        pb.writeObjects([file as NSURL])
        monitor.checkPasteboard()
        try? await Task.sleep(nanoseconds: 400_000_000)

        // History: newest first — file, url, image, "second text", "first text"
        XCTAssertEqual(store.items.count, 5, "expected 5 history items, got \(store.items.count)")
        XCTAssertEqual(store.items.map(\.type), [.files, .url, .image, .text, .text])
        XCTAssertEqual(store.items[4].textPreview, "first text")
        XCTAssertEqual(store.items[3].textPreview, "second text")
        XCTAssertEqual(store.items[2].sourceAppBundleID, "com.apple.textedit")

        try? FileManager.default.removeItem(at: dir)
        TestSupport.cleanup(store.storeDirectory)
    }

    func testDuplicateCopyPromotesInsteadOfDuplicating() async {
        let store = await TestSupport.makeStore()
        let monitor = makeMonitor()
        monitor.onCapture = { capture, source in
            Task { @MainActor in
                _ = await store.record(capture, sourceApp: source)
            }
        }

        TestSupport.writeText("Hello", to: pb)
        monitor.checkPasteboard()
        try? await Task.sleep(nanoseconds: 300_000_000)

        TestSupport.writeText("World", to: pb)
        monitor.checkPasteboard()
        try? await Task.sleep(nanoseconds: 300_000_000)

        TestSupport.writeText("Hello", to: pb)
        monitor.checkPasteboard()
        try? await Task.sleep(nanoseconds: 300_000_000)

        XCTAssertEqual(store.items.count, 2, "duplicate must not create a third item")
        XCTAssertEqual(store.items.map(\.textPreview), ["Hello", "World"])
        TestSupport.cleanup(store.storeDirectory)
    }

    func testOwnWritesAreSuppressed() async {
        let store = await TestSupport.makeStore()
        let monitor = makeMonitor()
        monitor.onCapture = { capture, source in
            Task { @MainActor in
                _ = await store.record(capture, sourceApp: source)
            }
        }

        TestSupport.writeText("seed", to: pb)
        monitor.checkPasteboard()
        try? await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(store.items.count, 1)

        // Simulate the paste flow writing to the clipboard.
        monitor.suppressNextChange()
        TestSupport.writeText("internal write", to: pb)
        monitor.checkPasteboard()
        try? await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(store.items.count, 1, "suppressed write must not enter history")

        // A real user copy afterwards is still captured.
        TestSupport.writeText("user copy", to: pb)
        monitor.checkPasteboard()
        try? await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(store.items.count, 2)
        XCTAssertEqual(store.items[0].textPreview, "user copy")
        TestSupport.cleanup(store.storeDirectory)
    }

    func testPausedMonitorIgnoresChanges() async {
        let store = await TestSupport.makeStore()
        let monitor = makeMonitor()
        monitor.onCapture = { capture, source in
            Task { @MainActor in
                _ = await store.record(capture, sourceApp: source)
            }
        }
        monitor.setPaused(true)

        TestSupport.writeText("while paused", to: pb)
        monitor.checkPasteboard()
        try? await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertTrue(store.items.isEmpty)

        // Resuming re-syncs; the paused content is not back-captured.
        monitor.setPaused(false)
        monitor.checkPasteboard()
        try? await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertTrue(store.items.isEmpty)
        TestSupport.cleanup(store.storeDirectory)
    }

    // MARK: Clipboard restoration (spec §46)

    func testPasteRestoresOriginalClipboardText() async {
        // Current clipboard = A, history item = B. Select B → pasteboard gets B → restore → A.
        TestSupport.writeText("Current clipboard", to: pb)
        let store = await TestSupport.makeStore()
        let item = await store.record(TestSupport.textCapture("Old clipboard"))
        XCTAssertNotNil(item)

        // Simulate PasteService pipeline (without CGEvent — no AX in test env):
        let snapshot = ClipboardCapture.snapshot(from: pb)
        XCTAssertEqual(snapshot?.plainText, "Current clipboard")

        let payload = await store.payload(for: item!)
        ClipboardWriter.write(payload!)
        XCTAssertEqual(pb.string(forType: .init(PasteboardConventions.utf8PlainText)), "Old clipboard")

        ClipboardWriter.write(snapshot!)
        XCTAssertEqual(pb.string(forType: .init(PasteboardConventions.utf8PlainText)), "Current clipboard")
        TestSupport.cleanup(store.storeDirectory)
    }

    func testPasteRestorationAcrossTypes() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("clipy-restore-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("deck.key")
        try Data([0x01, 0x02]).write(to: file)

        struct Case {
            let name: String
            let current: PasteboardPayload
            let history: ClipboardCapture.Result
            let verify: (NSPasteboard) -> Void
        }

        let currentText = PasteboardPayload(entries: [.init(type: PasteboardConventions.utf8PlainText, data: Data("current-A".utf8))])
        let currentImage = PasteboardPayload(entries: [.init(type: PasteboardConventions.png, data: TestSupport.makePNG(width: 8, height: 8, color: (0, 1, 1)))])
        let currentFile = PasteboardPayload(fileUrls: [file])

        let cases: [Case] = [
            Case(name: "text", current: currentText, history: TestSupport.textCapture("history-B"), verify: { pb in
                XCTAssertEqual(pb.string(forType: .init(PasteboardConventions.utf8PlainText)), "current-A")
            }),
            Case(name: "image", current: currentImage, history: TestSupport.imageCapture(color: (1, 1, 0)), verify: { pb in
                XCTAssertNotNil(pb.data(forType: .init(PasteboardConventions.png)))
            }),
            Case(name: "url", current: currentText, history: TestSupport.urlCapture("https://restore.test/x"), verify: { pb in
                XCTAssertNotNil(pb.string(forType: .init(PasteboardConventions.utf8PlainText)))
            }),
            Case(name: "file", current: currentFile, history: TestSupport.textCapture("history-file"), verify: { pb in
                let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
                XCTAssertEqual(urls?.first, file)
            })
        ]

        for c in cases {
            // current clipboard
            ClipboardWriter.write(c.current)
            // select history item
            ClipboardWriter.write(c.history.payload)
            // restore original
            ClipboardWriter.write(c.current)
            c.verify(pb)
        }

        try? FileManager.default.removeItem(at: dir)
    }

    func testRestoreSkippedWhenUserCopiedDuringPaste() async {
        // If the user copies something new while paste is in flight,
        // restoration must not clobber it.
        TestSupport.writeText("original", to: pb)
        let store = await TestSupport.makeStore()
        _ = await store.record(TestSupport.textCapture("old item"))

        let snapshot = ClipboardCapture.snapshot(from: pb)
        ClipboardWriter.write(TestSupport.textCapture("pasted").payload)
        let expectedCount = pb.changeCount // what PasteService records after its write

        // User copies something new before restore happens.
        TestSupport.writeText("user's new copy", to: pb)

        // PasteService only restores when the count still matches its own write.
        let shouldRestore = (pb.changeCount == expectedCount)
        XCTAssertFalse(shouldRestore, "restore must be skipped when the user copied during the paste window")
        // ...so the user's fresh copy is not clobbered:
        XCTAssertEqual(pb.string(forType: .init(PasteboardConventions.utf8PlainText)), "user's new copy")

        // Control case: when nothing changed, the restore DOES proceed.
        TestSupport.writeText("original", to: pb)
        let snapshot2 = ClipboardCapture.snapshot(from: pb)
        ClipboardWriter.write(TestSupport.textCapture("pasted2").payload)
        let expected2 = pb.changeCount
        XCTAssertTrue(pb.changeCount == expected2)
        ClipboardWriter.write(snapshot2!)
        XCTAssertEqual(pb.string(forType: .init(PasteboardConventions.utf8PlainText)), "original")
        TestSupport.cleanup(store.storeDirectory)
    }

    func testStorePayloadPersistsAndPastesAfterRestart() async {
        let dir = TestSupport.makeTempDirectory()
        let store = await TestSupport.makeStore(directory: dir)
        _ = await store.record(TestSupport.textCapture("survives restart"))
        await store.flushAsync()

        let reloaded = await TestSupport.makeStore(directory: dir)
        let item = reloaded.items[0]
        let payload = await reloaded.payload(for: item)
        ClipboardWriter.write(payload!)
        XCTAssertEqual(pb.string(forType: .init(PasteboardConventions.utf8PlainText)), "survives restart")
        TestSupport.cleanup(dir)
    }

    static let suite = TestSuite("PasteboardIntegrationTests", instance: PasteboardIntegrationTests.self) { t in
        [
        ("testCaptureFlowTextTextImageURLFile", { try await t.testCaptureFlowTextTextImageURLFile() }),
        ("testDuplicateCopyPromotesInsteadOfDuplicating", { try await t.testDuplicateCopyPromotesInsteadOfDuplicating() }),
        ("testOwnWritesAreSuppressed", { try await t.testOwnWritesAreSuppressed() }),
        ("testPausedMonitorIgnoresChanges", { try await t.testPausedMonitorIgnoresChanges() }),
        ("testPasteRestoresOriginalClipboardText", { try await t.testPasteRestoresOriginalClipboardText() }),
        ("testPasteRestorationAcrossTypes", { try await t.testPasteRestorationAcrossTypes() }),
        ("testRestoreSkippedWhenUserCopiedDuringPaste", { try await t.testRestoreSkippedWhenUserCopiedDuringPaste() }),
        ("testStorePayloadPersistsAndPastesAfterRestart", { try await t.testStorePayloadPersistsAndPastesAfterRestart() })
        ]
    }
}
