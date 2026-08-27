import XCTest
@testable import ClipyKit

/// Clipboard item equality / duplicate fingerprint tests (spec §43).
@MainActor
final class ClipboardEqualityTests: XCTestCase {

    func testIdenticalTextHasSameFingerprint() {
        let a = TestSupport.textCapture("Hello")
        let b = TestSupport.textCapture("Hello")
        XCTAssertEqual(a.fingerprint, b.fingerprint)
        XCTAssertEqual(a.type, b.type)
    }

    func testDifferentTextHasDifferentFingerprint() {
        let a = TestSupport.textCapture("Hello")
        let b = TestSupport.textCapture("World")
        XCTAssertNotEqual(a.fingerprint, b.fingerprint)
    }

    func testCaseSensitiveTextFingerprints() {
        // "Hello" vs "hello" are different clipboard contents.
        let a = TestSupport.textCapture("Hello")
        let b = TestSupport.textCapture("hello")
        XCTAssertNotEqual(a.fingerprint, b.fingerprint)
    }

    func testIdenticalImageDataHasSameFingerprint() {
        let data = TestSupport.makePNG(width: 8, height: 8, color: (0, 0.5, 1))
        let a = TestSupport.imageCapture()
        let b = TestSupport.imageCapture()
        XCTAssertEqual(a.fingerprint, b.fingerprint)
        _ = data
    }

    func testDifferentImageDataHasDifferentFingerprint() {
        let a = TestSupport.imageCapture(color: (1, 0, 0))
        let b = TestSupport.imageCapture(color: (0, 1, 0))
        XCTAssertNotEqual(a.fingerprint, b.fingerprint)
    }

    func testIdenticalURLsHaveSameFingerprint() {
        let a = TestSupport.urlCapture("https://example.com/page")
        let b = TestSupport.urlCapture("https://example.com/page")
        XCTAssertEqual(a.fingerprint, b.fingerprint)
    }

    func testDifferentURLsHaveDifferentFingerprints() {
        let a = TestSupport.urlCapture("https://example.com/a")
        let b = TestSupport.urlCapture("https://example.com/b")
        XCTAssertNotEqual(a.fingerprint, b.fingerprint)
    }

    func testFileFingerprintsAreOrderInsensitive() {
        let u1 = URL(fileURLWithPath: "/tmp/a.txt")
        let u2 = URL(fileURLWithPath: "/tmp/b.txt")
        let a = TestSupport.filesCapture(urls: [u1, u2])
        let b = TestSupport.filesCapture(urls: [u2, u1])
        XCTAssertEqual(a.fingerprint, b.fingerprint)
    }

    func testDifferentFileSetsHaveDifferentFingerprints() {
        let u1 = URL(fileURLWithPath: "/tmp/a.txt")
        let u2 = URL(fileURLWithPath: "/tmp/b.txt")
        let a = TestSupport.filesCapture(urls: [u1])
        let b = TestSupport.filesCapture(urls: [u2])
        XCTAssertNotEqual(a.fingerprint, b.fingerprint)
    }

    func testTextAndURLWithSameStringAreDifferentTypes() {
        // A URL item and a plain text item with identical strings are different kinds.
        let text = TestSupport.textCapture("https://example.com")
        let url = TestSupport.urlCapture("https://example.com")
        XCTAssertNotEqual(text.fingerprint, url.fingerprint)
        XCTAssertEqual(text.type, .text)
        XCTAssertEqual(url.type, .url)
    }

    func testRichTextAndPlainTextWithSameContentShareCanonicalText() {
        // Rich text canonicalizes to its plain text; a plain-text copy of the
        // same string is treated as the same meaningful content.
        let rich = TestSupport.richTextCapture(plain: "Same words")
        let plain = TestSupport.textCapture("Same words")
        XCTAssertEqual(rich.fingerprint, plain.fingerprint)
    }

    func testFingerprintIgnoresTrailingWhitespaceOnlyInRichCanonical() {
        // Exact text equality: trailing whitespace matters.
        let a = TestSupport.textCapture("Hello")
        let b = TestSupport.textCapture("Hello ")
        XCTAssertNotEqual(a.fingerprint, b.fingerprint)
    }

    static let suite = TestSuite("ClipboardEqualityTests", instance: ClipboardEqualityTests.self) { t in
        [
        ("testIdenticalTextHasSameFingerprint", { try await t.testIdenticalTextHasSameFingerprint() }),
        ("testDifferentTextHasDifferentFingerprint", { try await t.testDifferentTextHasDifferentFingerprint() }),
        ("testCaseSensitiveTextFingerprints", { try await t.testCaseSensitiveTextFingerprints() }),
        ("testIdenticalImageDataHasSameFingerprint", { try await t.testIdenticalImageDataHasSameFingerprint() }),
        ("testDifferentImageDataHasDifferentFingerprint", { try await t.testDifferentImageDataHasDifferentFingerprint() }),
        ("testIdenticalURLsHaveSameFingerprint", { try await t.testIdenticalURLsHaveSameFingerprint() }),
        ("testDifferentURLsHaveDifferentFingerprints", { try await t.testDifferentURLsHaveDifferentFingerprints() }),
        ("testFileFingerprintsAreOrderInsensitive", { try await t.testFileFingerprintsAreOrderInsensitive() }),
        ("testDifferentFileSetsHaveDifferentFingerprints", { try await t.testDifferentFileSetsHaveDifferentFingerprints() }),
        ("testTextAndURLWithSameStringAreDifferentTypes", { try await t.testTextAndURLWithSameStringAreDifferentTypes() }),
        ("testRichTextAndPlainTextWithSameContentShareCanonicalText", { try await t.testRichTextAndPlainTextWithSameContentShareCanonicalText() }),
        ("testFingerprintIgnoresTrailingWhitespaceOnlyInRichCanonical", { try await t.testFingerprintIgnoresTrailingWhitespaceOnlyInRichCanonical() })
        ]
    }
}
