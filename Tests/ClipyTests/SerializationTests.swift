import XCTest
@testable import ClipyKit

/// Clipboard serialization round-trips through the REAL NSPasteboard (spec §43).
@MainActor
final class SerializationTests: XCTestCase {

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

    func testPlainTextRoundTrip() {
        TestSupport.writeText("round trip text", to: pb)
        let captured = ClipboardCapture.capture(from: pb)
        XCTAssertNotNil(captured)
        XCTAssertEqual(captured?.type, .text)
        XCTAssertEqual(captured?.fullPlainText, "round trip text")

        ClipboardWriter.write(captured!.payload)
        XCTAssertEqual(pb.string(forType: .init(PasteboardConventions.utf8PlainText)), "round trip text")
    }

    func testMultilineTextPreserved() {
        let text = "line1\nline2\n\tindented"
        TestSupport.writeText(text, to: pb)
        let captured = ClipboardCapture.capture(from: pb)
        ClipboardWriter.write(captured!.payload)
        XCTAssertEqual(pb.string(forType: .init(PasteboardConventions.utf8PlainText)), text)
    }

    func testURLRoundTrip() {
        pb.clearContents()
        pb.writeObjects([NSURL(string: "https://example.com/clipy?x=1")!])
        let captured = ClipboardCapture.capture(from: pb)
        XCTAssertEqual(captured?.type, .url)
        XCTAssertEqual(captured?.url?.absoluteString, "https://example.com/clipy?x=1")

        ClipboardWriter.write(captured!.payload)
        let urls = pb.readObjects(forClasses: [NSURL.self]) as? [URL]
        XCTAssertEqual(urls?.first?.absoluteString, "https://example.com/clipy?x=1")
    }

    func testImageRoundTrip() {
        let png = TestSupport.makePNG(width: 24, height: 24, color: (0.2, 0.8, 0.4))
        pb.clearContents()
        pb.setData(png, forType: .init(PasteboardConventions.png))
        let captured = ClipboardCapture.capture(from: pb)
        XCTAssertEqual(captured?.type, .image)
        XCTAssertEqual(captured?.imagePixelWidth, 24)
        XCTAssertEqual(captured?.payload.entries.first?.data, png)

        ClipboardWriter.write(captured!.payload)
        XCTAssertEqual(pb.data(forType: .init(PasteboardConventions.png)), png)
    }

    func testFileURLRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("clipy-file-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("report.pdf")
        try Data([0x25, 0x50, 0x44, 0x46]).write(to: file) // "%PDF"

        pb.clearContents()
        pb.writeObjects([file as NSURL])
        let captured = ClipboardCapture.capture(from: pb)
        XCTAssertEqual(captured?.type, .files)
        XCTAssertEqual(captured?.fileUrls.first?.lastPathComponent, "report.pdf")
        XCTAssertEqual(captured?.fileNames, ["report.pdf"])
        XCTAssertFalse(captured!.filesMissing)

        ClipboardWriter.write(captured!.payload)
        let restored = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        XCTAssertEqual(restored?.first, file)

        try? FileManager.default.removeItem(at: dir)
    }

    func testMissingFileMarkedAsMissing() {
        let ghost = URL(fileURLWithPath: "/nonexistent/clipy-ghost-\(UUID().uuidString).txt")
        pb.clearContents()
        pb.writeObjects([ghost as NSURL])
        let captured = ClipboardCapture.capture(from: pb)
        XCTAssertEqual(captured?.type, .files)
        XCTAssertTrue(captured!.filesMissing)
    }

    func testRichTextRoundTrip() {
        let rtf = "{\\rtf1\\ansi\\b Bold text\\b0 and regular}"
        pb.clearContents()
        pb.setData(Data(rtf.utf8), forType: .init(PasteboardConventions.rtf))
        pb.setString("Bold text and regular", forType: .init(PasteboardConventions.utf8PlainText))

        let captured = ClipboardCapture.capture(from: pb)
        XCTAssertEqual(captured?.type, .richText)
        XCTAssertEqual(captured?.fullPlainText, "Bold text and regular")

        ClipboardWriter.write(captured!.payload)
        XCTAssertEqual(pb.data(forType: .init(PasteboardConventions.rtf)), Data(rtf.utf8))
    }

    func testMultipleRepresentationsPreserved() {
        let rtf = "{\\rtf1\\ansi hello}"
        pb.clearContents()
        pb.setData(Data(rtf.utf8), forType: .init(PasteboardConventions.rtf))
        pb.setString("hello", forType: .init(PasteboardConventions.utf8PlainText))
        pb.setData(Data("<b>hello</b>".utf8), forType: .init(PasteboardConventions.html))

        let captured = ClipboardCapture.capture(from: pb)
        XCTAssertEqual(captured?.payload.entries.count, 3)

        ClipboardWriter.write(captured!.payload)
        XCTAssertNotNil(pb.data(forType: .init(PasteboardConventions.rtf)))
        XCTAssertNotNil(pb.data(forType: .init(PasteboardConventions.utf8PlainText)))
        XCTAssertNotNil(pb.data(forType: .init(PasteboardConventions.html)))
    }

    func testEmptyPasteboardReturnsNil() {
        pb.clearContents()
        XCTAssertNil(ClipboardCapture.capture(from: pb))
        XCTAssertNil(ClipboardCapture.snapshot(from: pb))
    }

    func testUnsupportedTypeCapturedAsGeneric() {
        pb.clearContents()
        pb.setData(Data("opaque".utf8), forType: .init("com.clipy.test.custom-type"))
        let captured = ClipboardCapture.capture(from: pb)
        XCTAssertNotNil(captured)
        XCTAssertEqual(captured?.type, .other)

        // Generic payloads still round-trip.
        ClipboardWriter.write(captured!.payload)
        XCTAssertEqual(pb.data(forType: .init("com.clipy.test.custom-type")), Data("opaque".utf8))
    }

    func testTypedURLTextClassifiedAsLink() {
        TestSupport.writeText("https://apple.com", to: pb)
        let captured = ClipboardCapture.capture(from: pb)
        XCTAssertEqual(captured?.type, .url)
        XCTAssertEqual(captured?.url?.host, "apple.com")
        // But pasting restores the original plain text semantics.
        XCTAssertEqual(captured?.payload.data(forType: PasteboardConventions.utf8PlainText), Data("https://apple.com".utf8))
    }

    func testNonURLTextStaysText() {
        TestSupport.writeText("just some words, not a link", to: pb)
        let captured = ClipboardCapture.capture(from: pb)
        XCTAssertEqual(captured?.type, .text)
    }

    func testSnapshotCapturesAllTypes() {
        let rtf = "{\\rtf1\\ansi snapshot}"
        pb.clearContents()
        pb.setData(Data(rtf.utf8), forType: .init(PasteboardConventions.rtf))
        pb.setString("snapshot", forType: .init(PasteboardConventions.utf8PlainText))

        let snapshot = ClipboardCapture.snapshot(from: pb)
        XCTAssertNotNil(snapshot)
        XCTAssertGreaterThanOrEqual(snapshot!.entries.count, 2)

        // Overwrite with something else, then restore.
        TestSupport.writeText("other", to: pb)
        ClipboardWriter.write(snapshot!)
        XCTAssertEqual(pb.data(forType: .init(PasteboardConventions.rtf)), Data(rtf.utf8))
        XCTAssertEqual(pb.string(forType: .init(PasteboardConventions.utf8PlainText)), "snapshot")
    }

    static let suite = TestSuite("SerializationTests", instance: SerializationTests.self) { t in
        [
        ("testPlainTextRoundTrip", { try await t.testPlainTextRoundTrip() }),
        ("testMultilineTextPreserved", { try await t.testMultilineTextPreserved() }),
        ("testURLRoundTrip", { try await t.testURLRoundTrip() }),
        ("testImageRoundTrip", { try await t.testImageRoundTrip() }),
        ("testFileURLRoundTrip", { try await t.testFileURLRoundTrip() }),
        ("testMissingFileMarkedAsMissing", { try await t.testMissingFileMarkedAsMissing() }),
        ("testRichTextRoundTrip", { try await t.testRichTextRoundTrip() }),
        ("testMultipleRepresentationsPreserved", { try await t.testMultipleRepresentationsPreserved() }),
        ("testEmptyPasteboardReturnsNil", { try await t.testEmptyPasteboardReturnsNil() }),
        ("testUnsupportedTypeCapturedAsGeneric", { try await t.testUnsupportedTypeCapturedAsGeneric() }),
        ("testTypedURLTextClassifiedAsLink", { try await t.testTypedURLTextClassifiedAsLink() }),
        ("testNonURLTextStaysText", { try await t.testNonURLTextStaysText() }),
        ("testSnapshotCapturesAllTypes", { try await t.testSnapshotCapturesAllTypes() })
        ]
    }
}
