import AppKit
import XCTest
@testable import ClipyKit

/// How a clip is told apart: colour, code, rich text or plain text.
final class ClipKindTests: XCTestCase {

    private func kind(_ text: String, app: String? = nil, html: String? = nil,
                      type: ClipboardContentType = .richText) -> ClipKind {
        ClipKind.of(ClipboardItem(
            id: UUID(), capturedAt: Date(), lastUsedAt: Date(), type: type, isPinned: false, textPreview: text,
            searchText: "", fileNames: [], fileCount: 0, filesMissing: false, sourceAppBundleID: app,
            payloadPath: "", fingerprint: "", pasteboardTypeCount: 1), rich: html.map { RichText(html: $0) })
    }

    func testColours() {
        XCTAssertEqual(ClipColor(" #ff0000\n"), ClipColor(red: 1, green: 0, blue: 0))
        XCTAssertEqual(ClipColor("#fff"), ClipColor(red: 1, green: 1, blue: 1))
        XCTAssertEqual(ClipColor("#FF0000CC"), ClipColor(red: 1, green: 0, blue: 0))
        XCTAssertEqual(ClipColor("rgb(255, 0, 0)"), ClipColor(red: 1, green: 0, blue: 0))
        XCTAssertEqual(ClipColor("rgba(255 0 0 / 50%)"), ClipColor(red: 1, green: 0, blue: 0))
        XCTAssertEqual(ClipColor("hsl(0, 100%, 50%)"), ClipColor(red: 1, green: 0, blue: 0))
        XCTAssertNotNil(ClipColor("#333"))
        for text in ["ff0000", "#ff00", "#gggggg", "see #ff0000", "", "#123", "rgb(1,2)", "rgb(300,0,0)", "sum(1,2,3)"] {
            XCTAssertNil(ClipColor(text), text)
        }
        XCTAssertNil(ClipColor(nil))
    }

    func testCodeIsRecognisedFromAnyApp() {
        for text in [
            "git switch -c glass-panel", "npm install react", "$ brew install jq", "cd ~/Developer/Clipy",
            "ls -la", "let x = 5", "const total = items.length;", "def main():", "func show() {",
            "import React from 'react'", "SELECT id FROM users WHERE id = 1", "<div class=\"a\">Hi</div>",
            "{\"name\": \"Clipy\", \"version\": 2}", "items.map(x => x.id)", "#!/bin/bash\necho hi",
            "if (a == b) {\n  return a;\n}", "color: red;\nmargin: 0 auto;"
        ] {
            XCTAssertEqual(kind(text), .code, text)
        }
    }

    func testProseIsNotCode() {
        for text in [
            "Meet at the north gate at 6. I have both tickets, just bring a jacket.",
            "Oat milk, eggs, coriander, cat treats", "Let me know if that works for you.",
            "open the door and make some tea", "Find the best place (near the station) for lunch.",
            "Call me at 555-1234 (after 6pm)", "Select a gift from the list", "Import duties apply",
            "class starts at 9 tomorrow", "Total: 45", "hello", "Go to the shop - buy milk",
            "Fish & chips; peas", "The function returns early if nothing changed."
        ] {
            XCTAssertEqual(kind(text), .text, text)
        }
    }

    func testCodeAppsCountUnlessTheTextIsASentence() {
        XCTAssertEqual(kind("glass_panel", app: "com.apple.Terminal"), .code)
        XCTAssertEqual(kind("viewDidLoad", app: "com.microsoft.VSCode"), .code)
        XCTAssertEqual(kind("viewDidLoad", app: "com.google.Chrome"), .text)
        XCTAssertEqual(kind("This is an ordinary sentence I wrote.", app: "com.apple.Terminal"), .text)
    }

    func testOrderOfRules() {
        XCTAssertEqual(kind("#F4B06C", app: "com.apple.dt.Xcode", html: "<h2>a</h2>b"), .color)
        XCTAssertEqual(kind("let x = 5", html: "<h2>a</h2>b"), .code)
        XCTAssertEqual(kind("Glass panel is done", html: "<h2>a</h2>b"), .rich)
        XCTAssertEqual(kind("glass_panel", html: "<span><code>glass_panel</code></span>"), .code)
        XCTAssertEqual(kind("Use glass_panel", html: "Use <code>glass_panel</code>"), .rich)
        XCTAssertEqual(kind("https://a.b/#fff", type: .url), .link)
        XCTAssertEqual(kind("", type: .image), .image)
        XCTAssertEqual(kind("", type: .files), .file)
        XCTAssertEqual(kind("", type: .screenshot), .screenshot)
    }

    func testRichTextNeedsVisibleFormatting() {
        // What browsers attach to any copied sentence.
        XCTAssertFalse(RichText(html: "<meta charset='utf-8'><span style=\"font-weight: 400; background-color: rgb(255, 255, 255)\">Plain sentence</span>").isFormatted)
        XCTAssertFalse(RichText(html: "<b>All bold</b>").isFormatted)
        XCTAssertTrue(RichText(html: "<p>One <strong>bold</strong> word</p>").isFormatted)
        XCTAssertTrue(RichText(html: "<ul><li>one</li><li>two</li></ul>").isFormatted)
        XCTAssertTrue(RichText(html: "<h2>Title</h2><p>Body</p>").isFormatted)

        let rich = RichText(html: "<style>b{}</style><h1>Done</h1><p><i>Next&nbsp;up:</i> a &amp; b <mark>window</mark></p>")
        XCTAssertEqual(rich.runs.map(\.text).joined(), "Done\nNext up: a & b window")
        XCTAssertEqual(rich.runs.last?.style, .highlight)
        XCTAssertTrue(RichText(html: "<p <b> & &#x; &#99999999; <").runs.count >= 0, "malformed markup must not crash")
    }

    func testRichTextFromRTF() {
        let string = NSMutableAttributedString(string: "plain bold", attributes: [.font: NSFont.systemFont(ofSize: 12)])
        XCTAssertFalse(RichText(string).isFormatted)
        string.addAttribute(.font, value: NSFont.boldSystemFont(ofSize: 12), range: NSRange(location: 6, length: 4))
        let rich = RichText(string)
        XCTAssertTrue(rich.isFormatted)
        XCTAssertEqual(rich.runs.last, RichText.Run(text: "bold", style: .bold))
    }

    func testEveryKindHasATitleAndGlyph() {
        for kind in ClipKind.allCases {
            XCTAssertFalse(kind.title.isEmpty)
            XCTAssertFalse(kind.art.strokes.isEmpty && kind.art.fills.isEmpty, kind.title)
        }
    }

    func testRelativePathCommands() {
        let absolute = SVGPath.parse("M2 2 H6 V8 L3 9 Z").boundingBox
        XCTAssertEqual(SVGPath.parse("m2 2 h4 v6 l-3 1 z").boundingBox, absolute)
        let circle = SVGPath.parse("M8 5.3 a2.7 2.7 0 1 0 .01 0 Z").boundingBoxOfPath
        XCTAssertTrue(abs(circle.height - 5.4) < 0.05)
    }

    static let suite = TestSuite("ClipKindTests", instance: ClipKindTests.self) { t in
        [
        ("testColours", { t.testColours() }),
        ("testCodeIsRecognisedFromAnyApp", { t.testCodeIsRecognisedFromAnyApp() }),
        ("testProseIsNotCode", { t.testProseIsNotCode() }),
        ("testCodeAppsCountUnlessTheTextIsASentence", { t.testCodeAppsCountUnlessTheTextIsASentence() }),
        ("testOrderOfRules", { t.testOrderOfRules() }),
        ("testRichTextNeedsVisibleFormatting", { t.testRichTextNeedsVisibleFormatting() }),
        ("testRichTextFromRTF", { t.testRichTextFromRTF() }),
        ("testEveryKindHasATitleAndGlyph", { t.testEveryKindHasATitleAndGlyph() }),
        ("testRelativePathCommands", { t.testRelativePathCommands() })
        ]
    }
}
