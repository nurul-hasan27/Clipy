import Foundation
import AppKit
import ImageIO
import QuickLookThumbnailing
import UniformTypeIdentifiers

/// Generates and caches thumbnails for clipboard images (and file previews).
/// All heavy work runs inside this actor, never on the main thread.
///
/// File previews use `QLThumbnailGenerator` (the native Quick Look pipeline —
/// images, HEIC, video poster frames, PDFs, office documents) with
/// type-specific fallbacks. The cache identity for a file preview is the
/// clipboard item id plus the source file's modification time, so a re-copied,
/// changed file regenerates instead of showing a stale frame.
actor ThumbnailService {

    static let shared = ThumbnailService()

    private let memoryCache = NSCache<NSString, NSImage>()
    private let maxThumbnailPixelSize: CGFloat = 512

    private init() {
        memoryCache.countLimit = 300
        memoryCache.totalCostLimit = 64 * 1_024 * 1_024
    }

    /// Returns a cached or newly generated thumbnail for an image or file item.
    func thumbnail(for item: ClipboardItem, disk: DiskStore) async -> NSImage? {
        switch item.type {
        case .image:
            return await imageItemThumbnail(item, disk: disk)
        case .files, .screenshot:
            // Screenshot items are single-file references — the same native
            // Quick Look pipeline produces their preview (poster frame for
            // recordings). No second preview system.
            return await fileItemThumbnail(item, disk: disk)
        default:
            return nil
        }
    }

    // MARK: Image clipboard items (unchanged behavior)

    private func imageItemThumbnail(_ item: ClipboardItem, disk: DiskStore) async -> NSImage? {
        let key = item.id.uuidString as NSString
        if let cached = memoryCache.object(forKey: key) {
            return cached
        }
        if let data = await disk.thumbnailData(for: item.id), let img = NSImage(data: data) {
            memoryCache.setObject(img, forKey: key, cost: data.count)
            return img
        }
        // Generate from payload.
        let payload = await disk.loadPayload(for: item)
        guard let payload, let entry = payload.entries.first else { return nil }
        guard let thumb = Self.generateThumbnail(from: entry.data) else { return nil }
        if let png = thumb.tiffRepresentation,
           let rep = NSBitmapImageRep(data: png),
           let encoded = rep.representation(using: .png, properties: [:]) {
            try? await disk.saveThumbnail(encoded, for: item.id)
            memoryCache.setObject(thumb, forKey: key, cost: encoded.count)
        }
        return thumb
    }

    // MARK: File clipboard items

    /// Previews the first still-existing file of a multi-file item; missing
    /// files fall back to the card's icon list in the UI.
    private func fileItemThumbnail(_ item: ClipboardItem, disk: DiskStore) async -> NSImage? {
        guard let url = await Self.firstExistingFileURL(of: item, disk: disk) else {
            AppLogger.store.debug("File thumbnail fallback=true reason=fileUnavailable")
            return nil
        }

        let mtime = (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date)?
            .map { Int($0.timeIntervalSince1970) } ?? 0
        let cacheKey = "\(item.id.uuidString)-\(mtime)" as NSString
        if let cached = memoryCache.object(forKey: cacheKey) {
            AppLogger.store.debug("File thumbnail cacheHit=true")
            return cached
        }
        if let data = await disk.thumbnailData(named: cacheKey as String), let img = NSImage(data: data) {
            memoryCache.setObject(img, forKey: cacheKey, cost: data.count)
            AppLogger.store.debug("File thumbnail cacheHit=true source=disk")
            return img
        }

        let uti = UTType(filenameExtension: url.pathExtension)?.identifier ?? "public.data"
        AppLogger.store.debug("File thumbnail requested uti=\(uti, privacy: .public)")
        guard let thumb = await Self.filePreview(for: url) else {
            AppLogger.store.debug("File thumbnail generated=false uti=\(uti, privacy: .public)")
            return nil
        }

        if let png = thumb.tiffRepresentation,
           let rep = NSBitmapImageRep(data: png),
           let encoded = rep.representation(using: .png, properties: [:]) {
            try? await disk.saveThumbnail(encoded, named: cacheKey as String)
            memoryCache.setObject(thumb, forKey: cacheKey, cost: encoded.count)
        }
        AppLogger.store.debug("File thumbnail generated=true uti=\(uti, privacy: .public)")
        return thumb
    }

    /// The first file of the item that still exists on disk.
    nonisolated private static func firstExistingFileURL(of item: ClipboardItem, disk: DiskStore) async -> URL? {
        let payload = await disk.loadPayload(for: item)
        for url in payload?.fileUrls ?? [] where (try? url.checkResourceIsReachable()) == true {
            return url
        }
        // Payload-less index entries still know their names via the item metadata;
        // without URLs there is nothing safe to preview.
        return nil
    }

    /// Native preview generation with a deterministic fallback chain:
    /// Quick Look → ImageIO downsample (images) → PDF renderer → nil.
    nonisolated static func filePreview(for url: URL, maxPixelSize: CGFloat = 512) async -> NSImage? {
        if let ql = await quickLookThumbnail(for: url, maxPixelSize: maxPixelSize) {
            return ql
        }
        let type = UTType(filenameExtension: url.pathExtension)
        if type?.conforms(to: .image) == true,
           let data = try? Data(contentsOf: url),
           let img = generateThumbnail(from: data, maxPixelSize: maxPixelSize) {
            return img
        }
        if type?.conforms(to: .pdf) == true,
           let data = try? Data(contentsOf: url),
           let img = pdfThumbnail(from: data, maxPixelSize: maxPixelSize) {
            return img
        }
        return nil
    }

    /// Quick Look's native best representation (poster frame for video,
    /// first page for documents, downsampled bitmap for images).
    nonisolated static func quickLookThumbnail(for url: URL, maxPixelSize: CGFloat) async -> NSImage? {
        await withCheckedContinuation { continuation in
            let scale: CGFloat = 2
            let request = QLThumbnailGenerator.Request(
                fileAt: url,
                size: CGSize(width: maxPixelSize, height: maxPixelSize),
                scale: scale,
                representationTypes: [.thumbnail, .lowQualityThumbnail]
            )
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { representation, _ in
                continuation.resume(returning: representation?.nsImage)
            }
        }
    }

    /// File icon thumbnail for file items.
    nonisolated static func fileIcon(for url: URL) -> NSImage {
        NSWorkspace.shared.icon(forFile: url.path)
    }

    /// Downsamples image data to a thumbnail without decoding the full image.
    nonisolated static func generateThumbnail(from data: Data, maxPixelSize: CGFloat = 512) -> NSImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary) else {
            return nil
        }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    /// Renders the first page of PDF data to an image (for PDFs copied to clipboard).
    nonisolated static func pdfThumbnail(from data: Data, maxPixelSize: CGFloat = 512) -> NSImage? {
        guard let provider = CGDataProvider(data: data as CFData),
              let document = CGPDFDocument(provider),
              let page = document.page(at: 1) else { return nil }
        let box = page.getBoxRect(.mediaBox)
        let scale = maxPixelSize / max(box.width, box.height)
        let size = CGSize(width: box.width * scale, height: box.height * scale)
        guard let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height),
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fill(CGRect(origin: .zero, size: size))
        ctx.scaleBy(x: scale, y: scale)
        ctx.drawPDFPage(page)
        guard let cg = ctx.makeImage() else { return nil }
        return NSImage(cgImage: cg, size: size)
    }
}
