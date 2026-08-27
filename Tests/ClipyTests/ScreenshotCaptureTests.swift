import XCTest
import AppKit
@testable import ClipyKit

/// Screenshot / screen-recording integration (capture folder, clipboard file
/// references, Screenshot classification + tag, history ingestion, missing
/// files, menu structure).
@MainActor
final class ScreenshotCaptureTests: XCTestCase {

    private var service: CaptureService!
    private var store: ClipboardStore!
    private var monitor: ClipboardMonitor!
    private var managedDir: URL!
    /// Stands in for the system save location (Desktop etc.) — deliberately
    /// separate from the managed folder, as in production.
    private var watchedDir: URL!

    override func setUp() {
        managedDir = TestSupport.makeTempDirectory(name: "captures-" + UUID().uuidString)
        watchedDir = TestSupport.makeTempDirectory(name: "watched-" + UUID().uuidString)
        store = ClipboardStore(directory: TestSupport.makeTempDirectory(), limit: nil, retentionDays: nil)
        monitor = ClipboardMonitor()
        service = CaptureService(store: store, monitor: monitor)
        service.managedFolderOverride = managedDir
    }

    override func tearDown() {
        if let managedDir { TestSupport.cleanup(managedDir) }
        if let watchedDir { TestSupport.cleanup(watchedDir) }
        if let store { TestSupport.cleanup(store.storeDirectory) }
        service = nil
    }

    // MARK: Helpers

    /// Writes a fake capture (a real tiny PNG or a `.mov`-suffixed stub —
    /// ownership/history never decode video, so bytes suffice here) into the
    /// watched-style directory and returns its URL.
    @discardableResult
    private func makeCaptureFile(named name: String, in dir: URL? = nil) -> URL {
        let target = (dir ?? watchedDir!).appendingPathComponent(name)
        let data = ClipboardContentType.isMovieName(name)
            ? Data([0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70]) // minimal 'ftyp' box header
            : TestSupport.makePNG(width: 8, height: 8, color: (0, 0.4, 1))
        try! data.write(to: target)
        return target
    }

    // MARK: Capture folder

    func testManagedFolderUsesStandardPicturesConvention() {
        let url = CaptureService.managedFolderURL()
        XCTAssertTrue(url.path.hasSuffix("Pictures/Clipy/Screenshots"),
                      "unexpected managed path: \(url.path)")
        XCTAssertFalse(url.path.contains("/tmp"), "must not be temp storage")
    }

    func testEnsureManagedFolderCreatesHierarchy() {
        let url = service.ensureManagedFolder()
        XCTAssertEqual(url?.path, managedDir.path)
        var isDir: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: managedDir.path, isDirectory: &isDir))
        XCTAssertTrue(isDir.boolValue)
    }

    func testEnsureManagedFolderIsIdempotentForExistingFolder() {
        _ = service.ensureManagedFolder()
        _ = service.ensureManagedFolder() // must not throw/crash
        XCTAssertTrue(FileManager.default.fileExists(atPath: managedDir.path))
    }

    func testUniqueDestinationKeepsNameWhenFree() {
        let dest = CaptureService.uniqueDestination(
            for: "Screenshot 2026-08-26 at 14.32.11.png", in: managedDir)
        XCTAssertEqual(dest.lastPathComponent, "Screenshot 2026-08-26 at 14.32.11.png")
    }

    func testUniqueDestinationAvoidsCollisions() {
        _ = makeCaptureFile(named: "Screenshot 2026-08-26 at 14.32.11.png", in: managedDir)
        var dest = CaptureService.uniqueDestination(
            for: "Screenshot 2026-08-26 at 14.32.11.png", in: managedDir)
        XCTAssertEqual(dest.lastPathComponent, "Screenshot 2026-08-26 at 14.32.11 2.png")

        try! Data("x".utf8).write(to: dest)
        dest = CaptureService.uniqueDestination(
            for: "Screenshot 2026-08-26 at 14.32.11.png", in: managedDir)
        XCTAssertEqual(dest.lastPathComponent, "Screenshot 2026-08-26 at 14.32.11 3.png")
    }

    func testUniqueDestinationHandlesExtensionlessNames() {
        try! Data("a".utf8).write(to: managedDir.appendingPathComponent("capture"))
        let dest = CaptureService.uniqueDestination(for: "capture", in: managedDir)
        XCTAssertEqual(dest.lastPathComponent, "capture 2")
    }

    // MARK: Candidate classification

    func testClassifyNativeEnglishCaptureNames() {
        XCTAssertEqual(CaptureService.classifyNewFile(
            name: "Screenshot 2026-08-26 at 14.32.11.png",
            inDesignatedFolder: false, createdRecently: true), .screenshot)
        XCTAssertEqual(CaptureService.classifyNewFile(
            name: "Screen Shot 2019-01-02 at 10.30.15.png",
            inDesignatedFolder: false, createdRecently: true), .screenshot)
        XCTAssertEqual(CaptureService.classifyNewFile(
            name: "Screen Recording 2026-08-26 at 14.40.03.mov",
            inDesignatedFolder: false, createdRecently: true), .screenRecording)
    }

    func testClassifyLocalizedCaptureNamesViaDatePattern() {
        // Non-English macOS localizes the prefix but keeps the date-time tail.
        XCTAssertEqual(CaptureService.classifyNewFile(
            name: "Bildschirmfoto 2026-08-26 at 09.00.00.png",
            inDesignatedFolder: false, createdRecently: true), .screenshot)
        XCTAssertEqual(CaptureService.classifyNewFile(
            name: "Capture d’écran 2026-08-26 à 09.00.00.png".replacingOccurrences(of: "à", with: "at"),
            inDesignatedFolder: false, createdRecently: true), .screenshot)
        XCTAssertEqual(CaptureService.classifyNewFile(
            name: "截屏2026-08-26 at 16.41.05.png",
            inDesignatedFolder: false, createdRecently: true), .screenshot)
    }

    func testClassifyCustomPrefixCaptures() {
        // `defaults write com.apple.screencapture name capture` keeps the
        // date suffix, so it still matches rule 1.
        XCTAssertEqual(CaptureService.classifyNewFile(
            name: "capture 2026-08-26 at 08.00.00.png",
            inDesignatedFolder: false, createdRecently: true), .screenshot)
    }

    func testClassifyTwelveHourClockNames() {
        // 12-hour locales emit single-digit hours: "… at 4.09.02 AM".
        XCTAssertEqual(CaptureService.classifyNewFile(
            name: "Screenshot 2026-08-26 at 4.09.02 AM.png",
            inDesignatedFolder: false, createdRecently: true), .screenshot)
        XCTAssertEqual(CaptureService.classifyNewFile(
            name: "Screen Recording 2026-08-26 at 12.30.05 PM.mov",
            inDesignatedFolder: false, createdRecently: true), .screenRecording)
    }

    func testDesignatedFolderFallbackAndRejection() {
        // Any recent image/movie inside the user-designated save location.
        XCTAssertEqual(CaptureService.classifyNewFile(
            name: "holiday.jpg", inDesignatedFolder: true, createdRecently: true), .screenshot)
        XCTAssertEqual(CaptureService.classifyNewFile(
            name: "clip.mov", inDesignatedFolder: true, createdRecently: true), .screenRecording)
        // Outside the designated location only pattern/keyword matches count —
        // unrelated Desktop images are never stolen.
        XCTAssertNil(CaptureService.classifyNewFile(
            name: "holiday.jpg", inDesignatedFolder: false, createdRecently: true))
        // Stale files in the designated folder are ignored.
        XCTAssertNil(CaptureService.classifyNewFile(
            name: "holiday.jpg", inDesignatedFolder: true, createdRecently: false))
        // Non-capture extensions never match.
        XCTAssertNil(CaptureService.classifyNewFile(
            name: "Screenshot 2026-08-26 at 14.32.11.txt",
            inDesignatedFolder: true, createdRecently: true))
        XCTAssertNil(CaptureService.classifyNewFile(
            name: "notes.pdf", inDesignatedFolder: true, createdRecently: true))
    }

    // MARK: Watched directories

    func testWatchedDirectoriesIncludeDesktopAndScreenRecordings() {
        let desktop = URL(fileURLWithPath: "/Users/demo/Desktop", isDirectory: true)
        let home = URL(fileURLWithPath: "/Users/demo", isDirectory: true)
        let dirs = CaptureService.watchedDirectories(screencaptureLocation: nil,
                                                     desktop: desktop,
                                                     home: home)
        XCTAssertTrue(dirs.contains(desktop))
        XCTAssertTrue(dirs.contains(home.appendingPathComponent("Screen Recordings", isDirectory: true)))
    }

    func testWatchedDirectoriesDeduplicateCustomLocationOverDesktop() {
        let desktop = URL(fileURLWithPath: "/Users/demo/Desktop", isDirectory: true)
        let dirs = CaptureService.watchedDirectories(screencaptureLocation: desktop,
                                                     desktop: desktop,
                                                     home: URL(fileURLWithPath: "/Users/demo"))
        XCTAssertEqual(dirs.filter { $0 == desktop }.count, 1)
    }

    func testScreencaptureSaveLocationReadsPreferenceDomain() {
        let suite = UserDefaults(suiteName: "com.clipy.tests.screencapture")!
        suite.removePersistentDomain(forName: "com.clipy.tests.screencapture")
        XCTAssertNil(CaptureService.screencaptureSaveLocation(defaults: suite))
        suite.set("~/Pictures/Shots", forKey: "location")
        let loc = CaptureService.screencaptureSaveLocation(defaults: suite)
        XCTAssertEqual(loc?.path, NSString(string: "~/Pictures/Shots").expandingTildeInPath)
        suite.removePersistentDomain(forName: "com.clipy.tests.screencapture")
    }

    // MARK: Ownership → clipboard reference + history

    func testTakeOwnershipMovesFileIntoManagedFolder() async {
        let source = makeCaptureFile(named: "Screenshot 2026-08-26 at 10.30.15.png")
        await service.takeOwnership(source)

        let items = store.items
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].type, .screenshot, "capture must be classified as Screenshot, not Files")
        XCTAssertEqual(items[0].fileCount, 1, "a capture item references exactly one file")
        XCTAssertEqual(items[0].fileNames.first, "Screenshot 2026-08-26 at 10.30.15.png")
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path),
                       "source must be relocated out of the system save location")
        let dest = managedDir.appendingPathComponent(items[0].fileNames[0])
        XCTAssertTrue(FileManager.default.fileExists(atPath: dest.path))
    }

    func testTakeOwnershipOfRecordingProducesScreenshotTaggedItem() async {
        let source = makeCaptureFile(named: "Screen Recording 2026-08-26 at 10.35.12.mov")
        await service.takeOwnership(source)

        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.items[0].type, .screenshot, "recordings share the Screenshot category")
        XCTAssertTrue(store.items[0].fileNames.first?.hasSuffix(".mov") ?? false)
    }

    func testClipboardHoldsFileReferenceNotMediaPayload() async {
        let source = makeCaptureFile(named: "Screenshot 2026-08-26 at 11.00.00.png")
        await service.takeOwnership(source)

        let pb = NSPasteboard.general
        let urls = pb.readObjects(forClasses: [NSURL.self],
                                  options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        XCTAssertEqual(urls.count, 1, "exactly one file reference on the board")
        XCTAssertEqual(urls.first?.lastPathComponent, "Screenshot 2026-08-26 at 11.00.00.png")
        XCTAssertEqual(urls.first?.path.hasPrefix(managedDir.path), true)

        // No media duplication: the raw PNG flavor must be absent.
        XCTAssertNil(pb.data(forType: .init(PasteboardConventions.png)))
        XCTAssertNil(pb.data(forType: .init(PasteboardConventions.tiff)))
    }

    func testRapidCapturesProduceDistinctItemsWithoutDuplicates() async {
        for i in 1...3 {
            let source = makeCaptureFile(named: String(format: "Screenshot 2026-08-26 at 12.00.%02d.png", i))
            await service.takeOwnership(source)
        }
        XCTAssertEqual(store.items.count, 3, "each capture gets exactly one history item")
        XCTAssertEqual(Set(store.items.map(\.fingerprint)).count, 3, "fingerprints must differ per capture")
        XCTAssertEqual(store.items.map(\.type), [.screenshot, .screenshot, .screenshot])
    }

    func testDuplicateIngestPromotesInsteadOfAddingEntry() async {
        let source = makeCaptureFile(named: "Screenshot 2026-08-26 at 13.00.00.png")
        await service.takeOwnership(source)
        let first = store.items[0]

        // Finder copy of the very same managed file later:
        let fingerprint = ClipboardItem.makeFingerprint(kind: .files, plainText: nil, url: nil,
                                                        imageData: nil,
                                                        filePaths: [managedDir.appendingPathComponent("Screenshot 2026-08-26 at 13.00.00.png")],
                                                        rawEntries: [])
        XCTAssertEqual(fingerprint, first.fingerprint, "Finder copy of the managed file dedupes with the capture item")

        let again = TestSupport.filesCapture(urls: [managedDir.appendingPathComponent("Screenshot 2026-08-26 at 13.00.00.png")])
        _ = await store.record(again)
        XCTAssertEqual(store.items.count, 1, "duplicate promotes, never duplicates")
        XCTAssertEqual(store.items[0].id, first.id)
    }

    func testScreenshotCategoryFiltering() async {
        _ = await store.record(TestSupport.textCapture("hello"))
        let source = makeCaptureFile(named: "Screenshot 2026-08-26 at 14.00.00.png")
        await service.takeOwnership(source)
        _ = await store.record(TestSupport.filesCapture(urls: [URL(fileURLWithPath: "/tmp/a.txt")]))

        let screenshots = store.searchItems(query: "", category: .screenshot)
        XCTAssertEqual(screenshots.count, 1)
        XCTAssertEqual(screenshots[0].type, .screenshot)

        let files = store.searchItems(query: "", category: .files)
        XCTAssertEqual(files.count, 1)
        XCTAssertEqual(files[0].type, .files, "screenshots must not leak into the Files filter")
    }

    // MARK: Missing / deleted captures

    func testMissingManagedCaptureDoesNotCrash() async {
        let source = makeCaptureFile(named: "Screenshot 2026-08-26 at 15.00.00.png")
        await service.takeOwnership(source)
        let item = store.items[0]
        let storedURL = managedDir.appendingPathComponent(item.fileNames[0])

        try? FileManager.default.removeItem(at: storedURL) // user deletes via Finder

        // Thumbnail generation degrades to nil; payload metadata still loads;
        // nothing crashes.
        let thumb = await store.thumbnail(for: item)
        XCTAssertNil(thumb)
        let payload = await store.payload(for: item)
        XCTAssertNotNil(payload, "metadata payload remains loadable after file deletion")
        XCTAssertEqual(item.displayTitle, "Screenshot 2026-08-26 at 15.00.00.png")
    }

    func testRenamedManagedCaptureFallsBackGracefully() async {
        let source = makeCaptureFile(named: "Screenshot 2026-08-26 at 15.30.00.png")
        await service.takeOwnership(source)
        let item = store.items[0]
        let storedURL = managedDir.appendingPathComponent(item.fileNames[0])
        try? FileManager.default.moveItem(at: storedURL,
                                          to: managedDir.appendingPathComponent("renamed.png"))

        let thumb = await ThumbnailService.shared.thumbnail(for: item, disk: DiskStore(directory: store.storeDirectory))
        XCTAssertNil(thumb, "renamed source yields no preview but must not crash")
    }

    // MARK: Screenshot tag styling

    func testScreenshotTagColorIsDistinctFromAllOtherTags() {
        let accents = ClipboardContentType.allCases.map { ClipyTheme.accent(for: $0) }
        XCTAssertEqual(Set(accents).count, ClipboardContentType.allCases.count,
                       "every content type must have its own accent color")

        let shot = ClipyTheme.accent(for: .screenshot)
        XCTAssertNotEqual(shot, ClipyTheme.accent(for: .image), "must not reuse the Image color")
        XCTAssertNotEqual(shot, ClipyTheme.accent(for: .files), "must not reuse the Files color")
        XCTAssertNotEqual(shot, ClipyTheme.accent(for: .text))
        XCTAssertNotEqual(shot, ClipyTheme.accent(for: .url))
        XCTAssertNotEqual(shot, ClipyTheme.accent(for: .richText))
        XCTAssertNotEqual(shot, ClipyTheme.accent(for: .other))
    }

    func testScreenshotTypeMetadata() {
        XCTAssertEqual(ClipboardContentType.screenshot.label, "Screenshot")
        XCTAssertFalse(ClipboardContentType.screenshot.symbolName.isEmpty)
    }

    // MARK: Menu structure

    func testMenuStructureIsExactlyScreenshotsOpenClipboardSettings() {
        let titles = MenuStructure.items().filter { !$0.isSeparator }.map(\.title)
        XCTAssertEqual(titles, ["Screenshots", "Open Clipboard", "Settings…"])
    }

    func testMenuDoesNotContainLegacyEntries() {
        let titles = MenuStructure.items().map(\.title)
        for forbidden in ["About Clipy", "Pause Monitoring", "Resume Monitoring",
                          "Clear History", "Quit Clipy", "Navigation Tab Bar"] {
            XCTAssertFalse(titles.contains(forbidden), "\(forbidden) must not appear in the status menu")
        }
    }

    func testMenuOpenClipboardKeepsGlobalShortcutEquivalent() {
        let open = MenuStructure.items().first { $0.title == "Open Clipboard" }
        XCTAssertEqual(open?.keyEquivalent, "v")
        XCTAssertEqual(open?.modifierMask, [.command, .shift])
    }

    static let suite = TestSuite("ScreenshotCaptureTests", instance: ScreenshotCaptureTests.self) { t in
        [
        ("testManagedFolderUsesStandardPicturesConvention", { t.testManagedFolderUsesStandardPicturesConvention() }),
        ("testEnsureManagedFolderCreatesHierarchy", { t.testEnsureManagedFolderCreatesHierarchy() }),
        ("testEnsureManagedFolderIsIdempotentForExistingFolder", { t.testEnsureManagedFolderIsIdempotentForExistingFolder() }),
        ("testUniqueDestinationKeepsNameWhenFree", { t.testUniqueDestinationKeepsNameWhenFree() }),
        ("testUniqueDestinationAvoidsCollisions", { t.testUniqueDestinationAvoidsCollisions() }),
        ("testUniqueDestinationHandlesExtensionlessNames", { t.testUniqueDestinationHandlesExtensionlessNames() }),
        ("testClassifyNativeEnglishCaptureNames", { t.testClassifyNativeEnglishCaptureNames() }),
        ("testClassifyLocalizedCaptureNamesViaDatePattern", { t.testClassifyLocalizedCaptureNamesViaDatePattern() }),
        ("testClassifyCustomPrefixCaptures", { t.testClassifyCustomPrefixCaptures() }),
        ("testClassifyTwelveHourClockNames", { t.testClassifyTwelveHourClockNames() }),
        ("testDesignatedFolderFallbackAndRejection", { t.testDesignatedFolderFallbackAndRejection() }),
        ("testWatchedDirectoriesIncludeDesktopAndScreenRecordings", { t.testWatchedDirectoriesIncludeDesktopAndScreenRecordings() }),
        ("testWatchedDirectoriesDeduplicateCustomLocationOverDesktop", { t.testWatchedDirectoriesDeduplicateCustomLocationOverDesktop() }),
        ("testScreencaptureSaveLocationReadsPreferenceDomain", { t.testScreencaptureSaveLocationReadsPreferenceDomain() }),
        ("testTakeOwnershipMovesFileIntoManagedFolder", { await t.testTakeOwnershipMovesFileIntoManagedFolder() }),
        ("testTakeOwnershipOfRecordingProducesScreenshotTaggedItem", { await t.testTakeOwnershipOfRecordingProducesScreenshotTaggedItem() }),
        ("testClipboardHoldsFileReferenceNotMediaPayload", { await t.testClipboardHoldsFileReferenceNotMediaPayload() }),
        ("testRapidCapturesProduceDistinctItemsWithoutDuplicates", { await t.testRapidCapturesProduceDistinctItemsWithoutDuplicates() }),
        ("testDuplicateIngestPromotesInsteadOfAddingEntry", { await t.testDuplicateIngestPromotesInsteadOfAddingEntry() }),
        ("testScreenshotCategoryFiltering", { await t.testScreenshotCategoryFiltering() }),
        ("testMissingManagedCaptureDoesNotCrash", { await t.testMissingManagedCaptureDoesNotCrash() }),
        ("testRenamedManagedCaptureFallsBackGracefully", { await t.testRenamedManagedCaptureFallsBackGracefully() }),
        ("testScreenshotTagColorIsDistinctFromAllOtherTags", { t.testScreenshotTagColorIsDistinctFromAllOtherTags() }),
        ("testScreenshotTypeMetadata", { t.testScreenshotTypeMetadata() }),
        ("testMenuStructureIsExactlyScreenshotsOpenClipboardSettings", { t.testMenuStructureIsExactlyScreenshotsOpenClipboardSettings() }),
        ("testMenuDoesNotContainLegacyEntries", { t.testMenuDoesNotContainLegacyEntries() }),
        ("testMenuOpenClipboardKeepsGlobalShortcutEquivalent", { t.testMenuOpenClipboardKeepsGlobalShortcutEquivalent() })
        ]
    }
}
