#if APPSTORE
import AppKit
import Combine
import ImageIO
import UniformTypeIdentifiers
import Vision

/// Finds the words in copied pictures and screenshots, so they can be searched
/// and copied. Apple's recognition runs on this Mac; nothing is sent anywhere.
@MainActor
final class PictureText {
    private let store: ClipboardStore
    private let isAllowed: () -> Bool
    private var work: Task<Void, Never>?
    /// Pictures that couldn't be opened; tried again after the next launch.
    private var skipped = Set<UUID>()
    private var observer: AnyCancellable?

    init(store: ClipboardStore, isAllowed: @escaping () -> Bool) {
        self.store = store
        self.isAllowed = isAllowed
        observer = store.$items
            .debounce(for: 0.4, scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.readNext() }
    }

    /// One picture at a time, newest first.
    func readNext() {
        guard work == nil, isAllowed(),
              let item = store.items.first(where: { $0.pictureText == nil && Self.isPicture($0) && !skipped.contains($0.id) }) else { return }
        work = Task { [weak self, store] in
            let payload = await store.payload(for: item)
            let text = await Task.detached(priority: .utility) { payload.flatMap(Self.text(in:)) }.value
            guard let self else { return }
            if let text { store.setPictureText(text, for: item.id) } else { self.skipped.insert(item.id) }
            self.work = nil
            self.readNext()
        }
    }

    nonisolated static func isPicture(_ item: ClipboardItem) -> Bool {
        switch item.type {
        case .image: return true
        case .screenshot, .files:
            guard item.fileCount == 1, !item.filesMissing, let name = item.fileNames.first,
                  let type = UTType(filenameExtension: (name as NSString).pathExtension) else { return false }
            return type.conforms(to: .image) && !type.conforms(to: .svg)
        default: return false
        }
    }

    /// The words, top to bottom, or "" if there are none. Nil if the picture can't be read.
    nonisolated static func text(in payload: PasteboardPayload) -> String? {
        let source: CGImageSource?
        if let file = payload.fileUrls.first {
            source = CGImageSourceCreateWithURL(file as CFURL, nil)
        } else {
            source = payload.entries.lazy
                .filter { UTType($0.type)?.conforms(to: .image) ?? false }
                .compactMap { CGImageSourceCreateWithData($0.data as CFData, nil) }
                .first { CGImageSourceGetCount($0) > 0 }
        }
        // Enough for small lettering on a 5K screenshot, without filling the memory.
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceThumbnailMaxPixelSize: 5120] as CFDictionary
        guard let source, let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        // Too small for Vision, and for words.
        guard image.width > 15, image.height > 15 else { return "" }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        do {
            try VNImageRequestHandler(cgImage: image).perform([request])
        } catch {
            AppLogger.store.error("Reading a picture failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first }.filter { $0.confidence > 0.3 }.map(\.string)
        return String(lines.joined(separator: "\n").prefix(20_000))
    }
}
#endif
