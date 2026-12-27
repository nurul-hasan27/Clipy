import Foundation

/// The semantic kind of content stored in a clipboard history item.
enum ClipboardContentType: String, Codable, CaseIterable, Sendable {
    case text
    case richText
    case url
    case image
    case files
    /// A Clipy-managed capture (native macOS screenshot or screen recording)
    /// that was relocated into the Clipy captures folder.
    case screenshot
    case other

    var label: String {
        switch self {
        case .text: return "Text"
        case .richText: return "Rich Text"
        case .url: return "Link"
        case .image: return "Image"
        case .files: return "File"
        case .screenshot: return "Screenshot"
        case .other: return "Clipboard"
        }
    }

    var symbolName: String {
        switch self {
        case .text: return "textformat"
        case .richText: return "doc.richtext"
        case .url: return "link"
        case .image: return "photo"
        case .files: return "doc"
        case .screenshot: return "camera.viewfinder"
        case .other: return "clipboard"
        }
    }

    /// Whether a tab for this type lists items of `other`.
    func includes(_ other: ClipboardContentType) -> Bool {
        switch self {
        case .text: return other == .text || other == .richText
        case .image: return other == .image || other == .screenshot
        default: return other == self
        }
    }

    static func isImageName(_ name: String) -> Bool {
        ["png", "jpg", "jpeg", "tiff", "tif", "heic", "gif", "bmp"]
            .contains((name as NSString).pathExtension.lowercased())
    }

    static func isMovieName(_ name: String) -> Bool {
        ["mov", "mp4", "m4v"]
            .contains((name as NSString).pathExtension.lowercased())
    }
}
