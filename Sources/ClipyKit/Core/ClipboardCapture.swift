import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Reads the pasteboard and produces a classified, serializable capture.
/// All pasteboard reads happen here so callers can run this off the main thread.
enum ClipboardCapture {

    struct Result: Sendable {
        var payload: PasteboardPayload
        var type: ClipboardContentType
        var textPreview: String?
        var fullPlainText: String?
        var characterCount: Int?
        var url: URL?
        var fileUrls: [URL]
        var fileNames: [String]
        var filesMissing: Bool
        var imagePixelWidth: Int?
        var imagePixelHeight: Int?
        var imageByteSize: Int?
        var imageFormat: String?
        var fingerprint: String
        var pasteboardTypeCount: Int
    }

    /// Captures the current contents of the pasteboard. Returns nil for an
    /// empty pasteboard or content we cannot represent.
    static func capture(from pasteboard: NSPasteboard) -> Result? {
        let types = pasteboard.types ?? []
        guard !types.isEmpty else { return nil }

        // 1. Files (copied in Finder etc.)
        if let files = captureFiles(from: pasteboard, types: types) {
            return files
        }
        // 2. Images
        if let image = captureImage(from: pasteboard, types: types) {
            return image
        }
        // 3. URLs
        if let url = captureURL(from: pasteboard, types: types) {
            return url
        }
        // 4. Rich text (RTF / HTML)
        if let rich = captureRichText(from: pasteboard, types: types) {
            return rich
        }
        // 5. Plain text
        if let text = capturePlainText(from: pasteboard, types: types) {
            return text
        }
        // 6. Anything else we can still round-trip
        return captureGeneric(from: pasteboard, types: types)
    }

    // MARK: - Files

    private static func captureFiles(from pasteboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Result? {
        guard types.contains(.init(PasteboardConventions.fileURL)) else { return nil }
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL],
              !urls.isEmpty else { return nil }

        let existing = urls.filter { (try? $0.checkResourceIsReachable()) == true }
        let names = urls.map { $0.lastPathComponent }
        var entries: [PasteboardPayload.Entry] = []
        for url in urls {
            if let data = url.absoluteString.data(using: .utf8) {
                entries.append(.init(type: PasteboardConventions.fileURL, data: data))
            }
        }
        // Keep the legacy filenames list too; Finder understands both.
        // NSFilenamesPboardType requires full POSIX paths, not basenames.
        let posixPaths = urls.map(\.path)
        if let plist = try? PropertyListSerialization.data(fromPropertyList: posixPaths, format: .xml, options: 0) {
            entries.append(.init(type: ClipboardWriter.legacyFilenamesType, data: plist))
        }
        let payload = PasteboardPayload(fileUrls: urls, entries: entries)
        AppLogger.clipboard.debug("File capture: count=\(urls.count, privacy: .public) pasteboardTypes=\(types.count, privacy: .public) missing=\(existing.count != urls.count, privacy: .public)")
        return Result(
            payload: payload,
            type: .files,
            textPreview: names.joined(separator: ", "),
            fullPlainText: nil,
            characterCount: nil,
            url: nil,
            fileUrls: urls,
            fileNames: names,
            filesMissing: existing.count != urls.count,
            imagePixelWidth: nil, imagePixelHeight: nil, imageByteSize: nil, imageFormat: nil,
            fingerprint: ClipboardItem.makeFingerprint(kind: .files, plainText: nil, url: nil, imageData: nil, filePaths: urls, rawEntries: []),
            pasteboardTypeCount: types.count
        )
    }

    // MARK: - Images

    private static func captureImage(from pasteboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Result? {
        let typeStrings = types.map(\.rawValue)
        guard typeStrings.contains(PasteboardConventions.image) ||
                !Set(typeStrings).isDisjoint(with: Set(PasteboardConventions.imageTypes)) else { return nil }

        var chosenType: String?
        var data: Data?
        for candidate in PasteboardConventions.imageTypes {
            if let d = pasteboard.data(forType: .init(candidate)), !d.isEmpty {
                chosenType = candidate
                data = d
                break
            }
        }
        // Some apps only offer the abstract public.image with their own subtype.
        if data == nil, typeStrings.contains(PasteboardConventions.image) {
            for t in types where t.rawValue.hasPrefix("public.image") || t.rawValue.contains("image") {
                if let d = pasteboard.data(forType: t), !d.isEmpty {
                    chosenType = t.rawValue
                    data = d
                    break
                }
            }
        }
        guard let data, let chosenType else { return nil }
        guard data.count <= PasteboardConventions.maxPayloadSize else {
            AppLogger.clipboard.warning("Image capture skipped: payload too large (\(data.count, privacy: .public) bytes)")
            return nil
        }

        var width: Int?
        var height: Int?
        if let src = CGImageSourceCreateWithData(data as CFData, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
            width = props[kCGImagePropertyPixelWidth] as? Int
            height = props[kCGImagePropertyPixelHeight] as? Int
        }

        let payload = PasteboardPayload(fileUrls: [], entries: [.init(type: chosenType, data: data)])
        let fingerprint = ClipboardItem.makeFingerprint(kind: .image, plainText: nil, url: nil, imageData: data, filePaths: [], rawEntries: [])
        return Result(
            payload: payload,
            type: .image,
            textPreview: nil,
            fullPlainText: nil,
            characterCount: nil,
            url: nil,
            fileUrls: [], fileNames: [], filesMissing: false,
            imagePixelWidth: width, imagePixelHeight: height,
            imageByteSize: data.count,
            imageFormat: chosenType,
            fingerprint: fingerprint,
            pasteboardTypeCount: types.count
        )
    }

    // MARK: - URLs

    private static func captureURL(from pasteboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Result? {
        let typeStrings = Set(types.map(\.rawValue))
        var urlString: String?
        var title: String?

        if typeStrings.contains(PasteboardConventions.url) {
            if let objects = pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL], let first = objects.first {
                urlString = first.absoluteString
            } else if let s = pasteboard.string(forType: .init(PasteboardConventions.url)) {
                urlString = s
            }
            title = pasteboard.string(forType: .init(PasteboardConventions.urlName))
        } else if typeStrings.contains(PasteboardConventions.utf8PlainText),
                  let s = pasteboard.string(forType: .init(PasteboardConventions.utf8PlainText)) {
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            // A single, bare URL typed/copied as text is still a link to the user.
            if looksLikeSingleURL(trimmed) { urlString = trimmed }
        }
        guard var urlString, let url = URL(string: urlString) else { return nil }
        if url.scheme == nil { urlString = "https://" + urlString }

        var entries: [PasteboardPayload.Entry] = []
        if let d = urlString.data(using: .utf8) {
            entries.append(.init(type: PasteboardConventions.url, data: d))
        }
        if let t = title, let d = t.data(using: .utf8) {
            entries.append(.init(type: PasteboardConventions.urlName, data: d))
        }
        if let plain = pasteboard.string(forType: .init(PasteboardConventions.utf8PlainText)),
           let d = plain.data(using: .utf8) {
            entries.append(.init(type: PasteboardConventions.utf8PlainText, data: d))
        }

        let payload = PasteboardPayload(fileUrls: [], entries: entries)
        let preview = title ?? urlString
        let fingerprint = ClipboardItem.makeFingerprint(kind: .url, plainText: nil, url: URL(string: urlString), imageData: nil, filePaths: [], rawEntries: [])
        return Result(
            payload: payload,
            type: .url,
            textPreview: preview,
            fullPlainText: urlString,
            characterCount: urlString.count,
            url: URL(string: urlString),
            fileUrls: [], fileNames: [], filesMissing: false,
            imagePixelWidth: nil, imagePixelHeight: nil, imageByteSize: nil, imageFormat: nil,
            fingerprint: fingerprint,
            pasteboardTypeCount: types.count
        )
    }

    static func looksLikeSingleURL(_ s: String) -> Bool {
        guard !s.isEmpty, !s.contains(where: { $0.isNewline || $0 == " " }) else { return false }
        guard let url = URL(string: s), let scheme = url.scheme?.lowercased() else { return false }
        return ["http", "https", "ftp", "file"].contains(scheme) && url.host != nil
    }

    // MARK: - Rich text

    private static func captureRichText(from pasteboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Result? {
        let typeStrings = Set(types.map(\.rawValue))
        guard !typeStrings.isDisjoint(with: Set(PasteboardConventions.richTextTypes)) else { return nil }

        var entries: [PasteboardPayload.Entry] = []
        if typeStrings.contains(PasteboardConventions.rtf),
           let d = pasteboard.data(forType: .init(PasteboardConventions.rtf)) {
            entries.append(.init(type: PasteboardConventions.rtf, data: d))
        }
        if typeStrings.contains(PasteboardConventions.html),
           let d = pasteboard.data(forType: .init(PasteboardConventions.html)) {
            entries.append(.init(type: PasteboardConventions.html, data: d))
        }
        var plain: String?
        if let s = pasteboard.string(forType: .init(PasteboardConventions.utf8PlainText)) {
            plain = s
            if let d = s.data(using: .utf8) {
                entries.append(.init(type: PasteboardConventions.utf8PlainText, data: d))
            }
        }
        guard !entries.isEmpty else { return nil }
        let total = entries.reduce(0) { $0 + $1.data.count }
        guard total <= PasteboardConventions.maxPayloadSize else {
            AppLogger.clipboard.warning("Rich text capture skipped: payload too large")
            return nil
        }

        let payload = PasteboardPayload(fileUrls: [], entries: entries)
        let fingerprint = ClipboardItem.makeFingerprint(kind: .richText, plainText: plain ?? entries.first?.type, url: nil, imageData: nil, filePaths: [], rawEntries: [])
        let truncated = plain.map { String($0.prefix(300)) }
        return Result(
            payload: payload,
            type: .richText,
            textPreview: truncated,
            fullPlainText: plain,
            characterCount: plain.map(\.count),
            url: nil,
            fileUrls: [], fileNames: [], filesMissing: false,
            imagePixelWidth: nil, imagePixelHeight: nil, imageByteSize: nil, imageFormat: nil,
            fingerprint: fingerprint,
            pasteboardTypeCount: types.count
        )
    }

    // MARK: - Plain text

    private static func capturePlainText(from pasteboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Result? {
        let typeStrings = Set(types.map(\.rawValue))
        guard !typeStrings.isDisjoint(with: Set(PasteboardConventions.plainTextTypes)) else { return nil }

        var text: String?
        if let s = pasteboard.string(forType: .init(PasteboardConventions.utf8PlainText)) {
            text = s
        } else if let d = pasteboard.data(forType: .init(PasteboardConventions.utf16PlainText)),
                  let s = NSString(data: d, encoding: String.Encoding.utf16.rawValue) as String? {
            text = s
        } else if let d = pasteboard.data(forType: .init(PasteboardConventions.utf8PlainText)),
                  let s = String(data: d, encoding: .utf8) {
            text = s
        }
        guard var text, !text.isEmpty else { return nil }
        guard text.utf8.count <= PasteboardConventions.maxTextSize else {
            AppLogger.clipboard.warning("Text capture skipped: content too large (\(text.utf8.count, privacy: .public) bytes)")
            return nil
        }
        // Normalize lone CR line endings that confuse some targets.
        if text.contains("\r") { text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n") }

        guard let d = text.data(using: .utf8) else { return nil }
        let payload = PasteboardPayload(fileUrls: [], entries: [.init(type: PasteboardConventions.utf8PlainText, data: d)])
        let fingerprint = ClipboardItem.makeFingerprint(kind: .text, plainText: text, url: nil, imageData: nil, filePaths: [], rawEntries: [])
        return Result(
            payload: payload,
            type: .text,
            textPreview: String(text.prefix(300)),
            fullPlainText: text,
            characterCount: text.count,
            url: nil,
            fileUrls: [], fileNames: [], filesMissing: false,
            imagePixelWidth: nil, imagePixelHeight: nil, imageByteSize: nil, imageFormat: nil,
            fingerprint: fingerprint,
            pasteboardTypeCount: types.count
        )
    }

    // MARK: - Generic fallback

    private static func captureGeneric(from pasteboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Result? {
        var entries: [PasteboardPayload.Entry] = []
        var total = 0
        for t in types {
            if t.rawValue.hasPrefix("dyn.") { continue } // dynamic UTIs cannot round-trip
            guard let d = pasteboard.data(forType: t), !d.isEmpty else { continue }
            total += d.count
            if total > PasteboardConventions.maxPayloadSize {
                AppLogger.clipboard.warning("Generic capture skipped: payload too large")
                return nil
            }
            entries.append(.init(type: t.rawValue, data: d))
        }
        guard !entries.isEmpty else { return nil }
        let payload = PasteboardPayload(fileUrls: [], entries: entries)
        let fingerprint = ClipboardItem.makeFingerprint(kind: .other, plainText: nil, url: nil, imageData: nil, filePaths: [], rawEntries: entries)
        return Result(
            payload: payload,
            type: .other,
            textPreview: nil,
            fullPlainText: nil,
            characterCount: nil,
            url: nil,
            fileUrls: [], fileNames: [], filesMissing: false,
            imagePixelWidth: nil, imagePixelHeight: nil, imageByteSize: nil, imageFormat: nil,
            fingerprint: fingerprint,
            pasteboardTypeCount: types.count
        )
    }

    /// Captures *everything* currently on the pasteboard, used to snapshot the
    /// user's clipboard before a paste so it can be restored afterwards.
    static func snapshot(from pasteboard: NSPasteboard) -> PasteboardPayload? {
        let types = pasteboard.types ?? []
        guard !types.isEmpty else { return nil }

        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        var fileUrls: [URL] = []
        if types.contains(.init(PasteboardConventions.fileURL)),
           let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] {
            fileUrls = urls
        }

        var entries: [PasteboardPayload.Entry] = []
        var total = 0
        for t in types {
            if t.rawValue.hasPrefix("dyn.") { continue }
            if t.rawValue == PasteboardConventions.fileURL { continue }
            guard let d = pasteboard.data(forType: t), !d.isEmpty else { continue }
            total += d.count
            if total > PasteboardConventions.maxPayloadSize { return nil }
            entries.append(.init(type: t.rawValue, data: d))
        }
        let payload = PasteboardPayload(fileUrls: fileUrls, entries: entries)
        return payload.isEmpty ? nil : payload
    }
}
