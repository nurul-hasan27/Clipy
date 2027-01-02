import Foundation
import CryptoKit

/// A single entry in clipboard history. Contains lightweight metadata only;
/// the heavy pasteboard payload lives on disk and is loaded lazily.
struct ClipboardItem: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var capturedAt: Date
    var lastUsedAt: Date
    var type: ClipboardContentType
    var isPinned: Bool

    /// Short plain-text preview used for display and search.
    var textPreview: String?
    /// Lowercased aggregate of preview + filename + URL + source app for fast search.
    var searchText: String
    var characterCount: Int?

    var urlAbsoluteString: String?
    var fileNames: [String]
    var fileCount: Int
    /// true when every file referenced still exists on disk.
    var filesMissing: Bool

    var imagePixelWidth: Int?
    var imagePixelHeight: Int?
    var imageByteSize: Int?
    var imageFormat: String?

    var sourceAppBundleID: String?
    var sourceAppName: String?

    /// Relative path (inside the store directory) of the serialized payload.
    var payloadPath: String

    var fingerprint: String

    var pasteboardTypeCount: Int

    /// The words found in a picture (App Store version). Nil until it's been read, "" if it has none.
    var pictureText: String?

    var age: TimeInterval { Date().timeIntervalSince(capturedAt) }
}

extension ClipboardItem {
    /// Canonical fingerprint used for duplicate detection.
    static func makeFingerprint(kind: ClipboardContentType,
                                plainText: String?,
                                url: URL?,
                                imageData: Data?,
                                filePaths: [URL],
                                rawEntries: [PasteboardPayload.Entry]) -> String {
        let canonical: String
        switch kind {
        case .text, .richText:
            canonical = "t:" + (plainText ?? "")
        case .url:
            canonical = "u:" + (url?.absoluteString ?? "")
        case .image:
            if let imageData {
                let digest = SHA256.hash(data: imageData)
                canonical = "i:" + digest.map { String(format: "%02x", $0) }.joined()
            } else {
                canonical = "i:unknown"
            }
        case .files, .screenshot:
            canonical = "f:" + filePaths.map(\.absoluteString).sorted().joined(separator: "\n")
        case .other:
            let digest = SHA256.hash(data: Data(rawEntries.flatMap { $0.type.utf8 + $0.data }.prefix(1_000_000)))
            canonical = "o:" + digest.map { String(format: "%02x", $0) }.joined()
        }
        return canonical
    }

    var displayTitle: String {
        switch type {
        case .url:
            if let s = urlAbsoluteString, let u = URL(string: s), let host = u.host {
                return host
            }
            return textPreview ?? "Link"
        case .files:
            if fileCount == 1, let first = fileNames.first { return first }
            return "\(fileCount) files"
        case .screenshot:
            // A capture item always references exactly one file — show its
            // name, never a count.
            return fileNames.first ?? type.label
        case .image:
            return "Image"
        default:
            return textPreview ?? type.label
        }
    }
}
