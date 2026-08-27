import XCTest
@testable import ClipyKit

/// Multi-file clipboard round-trips against the REAL NSPasteboard (Bug 2):
/// a Finder-style multi-selection must survive capture → persistence →
/// restoration as ONE pasteboard representation holding every file, in order.
///
/// Note: each test is fully self-contained (snapshot/restore of the user's
/// clipboard, its own temp directory) because the lightweight harness does not
/// share instance state between setUp and the captured test closures.
@MainActor
final class MultiFilePasteTests: XCTestCase {

    private var pb: NSPasteboard { .general }

    /// Snapshots the current clipboard; returns a closure that restores it.
    @discardableResult
    private func preserveClipboard() -> () -> Void {
        let snapshot = ClipboardCapture.snapshot(from: pb)
        return { [weak self] in
            if let snapshot { ClipboardWriter.write(snapshot) }
            _ = self // MainActor retention only
        }
    }

    /// Creates real files on disk (Finder cannot copy nonexistent files).
    private func makeFiles(_ names: [String]) throws -> (urls: [URL], cleanup: () -> Void) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("clipy-multifile-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var urls: [URL] = []
        for (i, name) in names.enumerated() {
            let url = dir.appendingPathComponent(name)
            try Data("contents-\(i)".utf8).write(to: url)
            urls.append(url)
        }
        return (urls, { try? FileManager.default.removeItem(at: dir) })
    }

    /// Simulates exactly what Finder puts on the pasteboard for a
    /// multi-selection copy: one pasteboard item per file carrying its
    /// public.file-url, in selection order.
    private func simulateFinderCopy(_ urls: [URL]) {
        pb.clearContents()
        pb.writeObjects(urls.map { $0 as NSURL })
    }

    private func readFileURLs() -> [URL]? {
        pb.readObjects(forClasses: [NSURL.self],
                       options: [.urlReadingFileURLsOnly: true]) as? [URL]
    }

    // MARK: Capture side

    func testThreeFileSelectionCapturesAllFilesInOrder() throws {
        let restore = preserveClipboard()
        defer { restore() }
        let files = try makeFiles(["report.pdf", "photo.png", "deck.pptx"])
        defer { files.cleanup() }
        simulateFinderCopy(files.urls)

        guard let captured = ClipboardCapture.capture(from: pb) else {
            XCTFail("capture failed"); return
        }
        XCTAssertEqual(captured.type, .files)
        XCTAssertEqual(captured.fileUrls.count, 3, "capture must keep every URL, not just the first")
        XCTAssertEqual(captured.fileNames, ["report.pdf", "photo.png", "deck.pptx"])
        XCTAssertFalse(captured.filesMissing)
        // The serialized payload itself carries all three URLs.
        XCTAssertEqual(captured.payload.fileUrls.count, 3)
    }

    func testCapturePreservesNonAlphabeticalOrder() throws {
        let restore = preserveClipboard()
        defer { restore() }
        let files = try makeFiles(["zeta.txt", "alpha.txt", "mid.txt"])
        defer { files.cleanup() }
        simulateFinderCopy(files.urls)

        guard let captured = ClipboardCapture.capture(from: pb) else {
            XCTFail("capture failed"); return
        }
        XCTAssertEqual(captured.fileUrls.map(\.lastPathComponent),
                       ["zeta.txt", "alpha.txt", "mid.txt"],
                       "selection order must never be sorted away")
    }

    // MARK: Persistence side

    func testPayloadPersistsAllFileUrlsAcrossRestart() async throws {
        let restore = preserveClipboard()
        defer { restore() }
        let names = ["one.txt", "two.txt", "three.txt"]
        let files = try makeFiles(names)
        defer { files.cleanup() }
        simulateFinderCopy(files.urls)
        guard let captured = ClipboardCapture.capture(from: pb) else {
            XCTFail("capture failed"); return
        }

        let store = await TestSupport.makeStore()
        defer { TestSupport.cleanup(store.storeDirectory) }
        guard let item = await store.record(captured) else {
            XCTFail("record failed"); return
        }
        await store.flushAsync()

        let reloaded = await TestSupport.makeStore(directory: store.storeDirectory)
        let persistedItem = reloaded.items.first { $0.id == item.id }
        XCTAssertNotNil(persistedItem)
        if let persistedItem {
            XCTAssertEqual(persistedItem.fileCount, 3)
            guard let payload = await reloaded.payload(for: persistedItem) else {
                XCTFail("payload missing after reload"); return
            }
            XCTAssertEqual(payload.fileUrls.count, 3, "persisted payload flattened the file list")
            XCTAssertEqual(payload.fileUrls.map(\.lastPathComponent), names)
        }
    }

    // MARK: Restoration side

    func testRestoreWritesOnePasteboardRepresentationWithAllFiles() async throws {
        let restore = preserveClipboard()
        defer { restore() }
        let names = ["a-first.pdf", "b-second.png", "c-third.txt"]
        let files = try makeFiles(names)
        defer { files.cleanup() }
        simulateFinderCopy(files.urls)
        guard let captured = ClipboardCapture.capture(from: pb) else {
            XCTFail("capture failed"); return
        }

        let store = await TestSupport.makeStore()
        defer { TestSupport.cleanup(store.storeDirectory) }
        _ = await store.record(captured)
        guard let item = store.items.first,
              let payload = await store.payload(for: item) else {
            XCTFail("payload missing"); return
        }

        // One normal restore — the exact write PasteService performs before ⌘V.
        XCTAssertTrue(ClipboardWriter.write(payload))

        // Every file is present as its own pasteboard item, in captured order.
        guard let restored = readFileURLs() else {
            XCTFail("no file URLs on pasteboard after restore"); return
        }
        XCTAssertEqual(restored.count, 3, "restore reduced a multi-file item to \(restored.count)")
        XCTAssertEqual(restored.map(\.lastPathComponent), names, "restored order differs from capture order")

        // The legacy NSFilenamesPboardType flavor lists ALL paths, in order.
        guard let filenamesData = pb.data(forType: .init(ClipboardWriter.legacyFilenamesType)),
              let paths = try? PropertyListSerialization.propertyList(
                from: filenamesData, format: nil) as? [String] else {
            XCTFail("NSFilenamesPboardType missing or malformed"); return
        }
        XCTAssertEqual(paths.count, 3)
        XCTAssertEqual(paths.map { ($0 as NSString).lastPathComponent }, names)

        // Note: AppKit always synthesizes the legacy single-URL 'url ' flavor
        // (first URL only) for ANY board containing file-url items — genuine
        // Finder copies carry it too. Multi-file correctness therefore rests
        // on the per-item URLs above plus the full NSFilenamesPboardType list.

        // Plain-text POSIX path list also carries every file.
        let text = pb.string(forType: .string)
        XCTAssertEqual(text?.components(separatedBy: "\n").count, 3)
    }

    func testSingleFileRestoreStillWorks() async throws {
        let restore = preserveClipboard()
        defer { restore() }
        let files = try makeFiles(["only.txt"])
        defer { files.cleanup() }
        simulateFinderCopy(files.urls)
        guard let captured = ClipboardCapture.capture(from: pb) else {
            XCTFail("capture failed"); return
        }

        let store = await TestSupport.makeStore()
        defer { TestSupport.cleanup(store.storeDirectory) }
        _ = await store.record(captured)
        guard let item = store.items.first,
              let payload = await store.payload(for: item) else {
            XCTFail("payload missing"); return
        }
        ClipboardWriter.write(payload)

        let restored = readFileURLs()
        XCTAssertEqual(restored?.count, 1)
        XCTAssertEqual(restored?.first?.lastPathComponent, "only.txt")
    }

    // MARK: Clipboard restoration (snapshot) for multi-file boards

    func testSnapshotOfMultiFileClipboardRestoresEverything() throws {
        let restore = preserveClipboard()
        defer { restore() }
        let names = ["snap-a.txt", "snap-b.txt", "snap-c.txt"]
        let files = try makeFiles(names)
        defer { files.cleanup() }
        simulateFinderCopy(files.urls)

        guard let snapshot = ClipboardCapture.snapshot(from: pb) else {
            XCTFail("snapshot failed"); return
        }
        XCTAssertEqual(snapshot.fileUrls.count, 3)

        // Something else lands on the clipboard mid-paste…
        TestSupport.writeText("interim", to: pb)
        // …then PasteService restores the snapshot.
        ClipboardWriter.write(snapshot)

        let restored = readFileURLs()
        XCTAssertEqual(restored?.count, 3)
        XCTAssertEqual(restored?.map(\.lastPathComponent), names)
    }

    static let suite = TestSuite("MultiFilePasteTests", instance: MultiFilePasteTests.self) { t in
        [
        ("testThreeFileSelectionCapturesAllFilesInOrder", { try await t.testThreeFileSelectionCapturesAllFilesInOrder() }),
        ("testCapturePreservesNonAlphabeticalOrder", { try await t.testCapturePreservesNonAlphabeticalOrder() }),
        ("testPayloadPersistsAllFileUrlsAcrossRestart", { try await t.testPayloadPersistsAllFileUrlsAcrossRestart() }),
        ("testRestoreWritesOnePasteboardRepresentationWithAllFiles", { try await t.testRestoreWritesOnePasteboardRepresentationWithAllFiles() }),
        ("testSingleFileRestoreStillWorks", { try await t.testSingleFileRestoreStillWorks() }),
        ("testSnapshotOfMultiFileClipboardRestoresEverything", { try await t.testSnapshotOfMultiFileClipboardRestoresEverything() })
        ]
    }
}
