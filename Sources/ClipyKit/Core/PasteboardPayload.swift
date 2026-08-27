import Foundation

/// The serialized representations of one clipboard item.
/// This is what gets written back to `NSPasteboard` when an item is pasted,
/// preserving original semantics (plain text, RTF, image data, file URLs, ...).
struct PasteboardPayload: Codable, Sendable {
    struct Entry: Codable, Sendable, Equatable {
        /// UTI / pasteboard type identifier, e.g. "public.utf8-plain-text".
        var type: String
        /// Raw representation data.
        var data: Data
    }

    /// File URLs for `.files` items (stored separately so multi-file copies round-trip).
    var fileUrls: [URL]

    /// Ordered list of pasteboard representations.
    var entries: [Entry]

    init(fileUrls: [URL] = [], entries: [Entry] = []) {
        self.fileUrls = fileUrls
        self.entries = entries
    }

    var isEmpty: Bool { fileUrls.isEmpty && entries.isEmpty }

    var approximateByteSize: Int {
        entries.reduce(0) { $0 + $1.data.count }
    }

    func data(forType type: String) -> Data? {
        entries.first { $0.type == type }?.data
    }

    var plainText: String? {
        for type in PasteboardConventions.plainTextTypes {
            if let data = data(forType: type), let s = String(data: data, encoding: .utf8) {
                return s
            }
        }
        return nil
    }
}

enum PasteboardConventions {
    static let utf8PlainText = "public.utf8-plain-text"
    static let utf16PlainText = "public.utf16-plain-text"
    static let rtf = "public.rtf"
    static let html = "public.html"
    static let url = "public.url"
    static let urlName = "public.url-name"
    static let fileURL = "public.file-url"
    static let image = "public.image"
    static let png = "public.png"
    static let jpeg = "public.jpeg"
    static let tiff = "public.tiff"
    static let pdf = "com.adobe.pdf"

    static let plainTextTypes = [utf8PlainText, utf16PlainText, "public.plain-text"]
    static let imageTypes = [png, jpeg, tiff]
    static let richTextTypes = [rtf, html]

    /// Hard cap on stored payload size (bytes). Larger items are skipped.
    static let maxPayloadSize = 20 * 1_024 * 1_024
    /// Hard cap on stored text size.
    static let maxTextSize = 5 * 1_024 * 1_024
}
