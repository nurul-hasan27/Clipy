import XCTest
@testable import ClipyKit

/// Shared helpers for clipboard tests.
enum TestSupport {

    static func makeTempDirectory(name: String = UUID().uuidString) -> URL {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("clipy-tests", isDirectory: true)
        let dir = base.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func cleanup(_ dir: URL) {
        try? FileManager.default.removeItem(at: dir)
    }

    static func makeStore(limit: Int? = nil, retentionDays: Int? = nil, directory: URL? = nil) async -> ClipboardStore {
        let dir = directory ?? makeTempDirectory()
        let store = await MainActor.run {
            ClipboardStore(directory: dir,
                           limit: limit,
                           retentionDays: retentionDays)
        }
        await store.load()
        return store
    }

    // MARK: Synthetic captures

    static func textCapture(_ text: String, at date: Date = Date()) -> ClipboardCapture.Result {
        let data = Data(text.utf8)
        return ClipboardCapture.Result(
            payload: PasteboardPayload(fileUrls: [], entries: [.init(type: PasteboardConventions.utf8PlainText, data: data)]),
            type: .text,
            textPreview: String(text.prefix(300)),
            fullPlainText: text,
            characterCount: text.count,
            url: nil,
            fileUrls: [], fileNames: [], filesMissing: false,
            imagePixelWidth: nil, imagePixelHeight: nil, imageByteSize: nil, imageFormat: nil,
            fingerprint: ClipboardItem.makeFingerprint(kind: .text, plainText: text, url: nil, imageData: nil, filePaths: [], rawEntries: []),
            pasteboardTypeCount: 1
        )
    }

    static func urlCapture(_ string: String) -> ClipboardCapture.Result {
        let url = URL(string: string)!
        var entries: [PasteboardPayload.Entry] = [.init(type: PasteboardConventions.url, data: Data(url.absoluteString.utf8))]
        entries.append(.init(type: PasteboardConventions.utf8PlainText, data: Data(url.absoluteString.utf8)))
        return ClipboardCapture.Result(
            payload: PasteboardPayload(fileUrls: [], entries: entries),
            type: .url,
            textPreview: url.absoluteString,
            fullPlainText: url.absoluteString,
            characterCount: url.absoluteString.count,
            url: url,
            fileUrls: [], fileNames: [], filesMissing: false,
            imagePixelWidth: nil, imagePixelHeight: nil, imageByteSize: nil, imageFormat: nil,
            fingerprint: ClipboardItem.makeFingerprint(kind: .url, plainText: nil, url: url, imageData: nil, filePaths: [], rawEntries: []),
            pasteboardTypeCount: 2
        )
    }

    static func imageCapture(size: Int = 32, color: (CGFloat, CGFloat, CGFloat) = (1, 0, 0)) -> ClipboardCapture.Result {
        let data = makePNG(width: size, height: size, color: color)
        return ClipboardCapture.Result(
            payload: PasteboardPayload(fileUrls: [], entries: [.init(type: PasteboardConventions.png, data: data)]),
            type: .image,
            textPreview: nil,
            fullPlainText: nil,
            characterCount: nil,
            url: nil,
            fileUrls: [], fileNames: [], filesMissing: false,
            imagePixelWidth: size, imagePixelHeight: size,
            imageByteSize: data.count, imageFormat: PasteboardConventions.png,
            fingerprint: ClipboardItem.makeFingerprint(kind: .image, plainText: nil, url: nil, imageData: data, filePaths: [], rawEntries: []),
            pasteboardTypeCount: 1
        )
    }

    static func filesCapture(urls: [URL]) -> ClipboardCapture.Result {
        var entries = urls.map { PasteboardPayload.Entry(type: PasteboardConventions.fileURL, data: Data($0.absoluteString.utf8)) }
        entries.append(.init(type: "NSFilenamesPboardType", data: Data("[]".utf8)))
        return ClipboardCapture.Result(
            payload: PasteboardPayload(fileUrls: urls, entries: entries),
            type: .files,
            textPreview: urls.map(\.lastPathComponent).joined(separator: ", "),
            fullPlainText: nil,
            characterCount: nil,
            url: nil,
            fileUrls: urls,
            fileNames: urls.map(\.lastPathComponent),
            filesMissing: false,
            imagePixelWidth: nil, imagePixelHeight: nil, imageByteSize: nil, imageFormat: nil,
            fingerprint: ClipboardItem.makeFingerprint(kind: .files, plainText: nil, url: nil, imageData: nil, filePaths: urls, rawEntries: []),
            pasteboardTypeCount: 2
        )
    }

    static func richTextCapture(plain: String) -> ClipboardCapture.Result {
        let rtf = "{\\rtf1\\ansi \(plain)}"
        let entries = [
            PasteboardPayload.Entry(type: PasteboardConventions.rtf, data: Data(rtf.utf8)),
            PasteboardPayload.Entry(type: PasteboardConventions.utf8PlainText, data: Data(plain.utf8))
        ]
        return ClipboardCapture.Result(
            payload: PasteboardPayload(fileUrls: [], entries: entries),
            type: .richText,
            textPreview: plain,
            fullPlainText: plain,
            characterCount: plain.count,
            url: nil,
            fileUrls: [], fileNames: [], filesMissing: false,
            imagePixelWidth: nil, imagePixelHeight: nil, imageByteSize: nil, imageFormat: nil,
            fingerprint: ClipboardItem.makeFingerprint(kind: .richText, plainText: plain, url: nil, imageData: nil, filePaths: [], rawEntries: []),
            pasteboardTypeCount: 2
        )
    }

    static func makePNG(width: Int, height: Int, color: (CGFloat, CGFloat, CGFloat)) -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            fatalError("Could not create CGContext")
        }
        ctx.setFillColor(CGColor(srgbRed: color.0, green: color.1, blue: color.2, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = ctx.makeImage()!
        let rep = NSBitmapImageRep(cgImage: image)
        return rep.representation(using: .png, properties: [:])!
    }

    @MainActor
    static func writeText(_ text: String, to pasteboard: NSPasteboard = .general) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .init(PasteboardConventions.utf8PlainText))
    }
}
