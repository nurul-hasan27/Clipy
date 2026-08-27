import AppKit

/// Writes a stored payload back onto the pasteboard, preserving original
/// representation semantics.
enum ClipboardWriter {

    /// Legacy Finder pasteboard type (array of POSIX paths).
    static let legacyFilenamesType = "NSFilenamesPboardType"
    /// Legacy single-URL flavor AppKit synthesizes for NSURL writes. A board
    /// carrying this flavor is treated as holding EXACTLY ONE URL by
    /// first-responder-style readers, so it must never be present for
    /// multi-file restores.
    static let legacyURLType = "Apple URL pasteboard type"

    @discardableResult
    static func write(_ payload: PasteboardPayload, to pasteboard: NSPasteboard = .general) -> Bool {
        pasteboard.clearContents()
        return writeWithoutClearing(payload, to: pasteboard)
    }

    /// Writes without clearing first — used when the caller already started a session.
    @discardableResult
    static func writeWithoutClearing(_ payload: PasteboardPayload, to pasteboard: NSPasteboard = .general) -> Bool {
        var wroteAny = false

        if !payload.fileUrls.isEmpty {
            // Finder parity for multi-file copies:
            //
            // 1. One plain NSPasteboardItem per file, each carrying only its
            //    public.file-url, in captured order — so ONE ⌘V delivers the
            //    whole selection. Raw items (not NSURL objects) are written
            //    deliberately: writing NSURLs makes AppKit synthesize the
            //    legacy "Apple URL pasteboard type" flavor containing only the
            //    FIRST url, and targets that consult that flavor then paste
            //    exactly one file even though every other representation
            //    carries all of them.
            var items: [NSPasteboardItem] = []
            for url in payload.fileUrls {
                let item = NSPasteboardItem()
                if let data = url.absoluteString.data(using: .utf8),
                   item.setData(data, forType: .init(PasteboardConventions.fileURL)) {
                    items.append(item)
                }
            }
            if !items.isEmpty, items.count == payload.fileUrls.count,
               pasteboard.writeObjects(items) {
                wroteAny = true
            }

            // 2. Legacy NSFilenamesPboardType aggregate with ALL paths in
            //    order. Only the pasteboard-level API accepts this legacy
            //    non-UTI name (item-level setData rejects it).
            let posixPaths = payload.fileUrls.map(\.path)
            if let plist = try? PropertyListSerialization.data(fromPropertyList: posixPaths, format: .xml, options: 0),
               pasteboard.setData(plist, forType: .init(Self.legacyFilenamesType)) {
                wroteAny = true
            }

            // 3. Plain-text POSIX path list on the first item (Finder parity).
            if let firstItem = pasteboard.pasteboardItems?.first,
               let text = posixPaths.joined(separator: "\n").data(using: .utf8) {
                if firstItem.setData(text, forType: .string) {
                    wroteAny = true
                }
            }

            // Verification immediately before ⌘V would be sent: what lands on
            // the board must equal what was captured. Counts only — no paths.
            let fileUrlCount = pasteboard.readObjects(
                forClasses: [NSURL.self],
                options: [.urlReadingFileURLsOnly: true])?.count ?? -1
            let hasSingleURLFlavor = pasteboard.data(forType: .init(Self.legacyURLType)) != nil
            AppLogger.clipboard.info("File restore: requested=\(payload.fileUrls.count, privacy: .public) itemsOnPasteboard=\(pasteboard.pasteboardItems?.count ?? -1, privacy: .public) fileUrlCountOnBoard=\(fileUrlCount, privacy: .public) singleURLFlavorPresent=\(hasSingleURLFlavor, privacy: .public) legacyFilenamesPresent=\(pasteboard.data(forType: .init(Self.legacyFilenamesType)) != nil, privacy: .public)")
            return wroteAny && fileUrlCount == payload.fileUrls.count
        }

        for entry in payload.entries {
            guard let type = pasteboardType(for: entry.type) else { continue }
            if pasteboard.setData(entry.data, forType: type) {
                wroteAny = true
            }
        }
        return wroteAny
    }

    private static func pasteboardType(for identifier: String) -> NSPasteboard.PasteboardType? {
        .init(identifier)
    }
}
