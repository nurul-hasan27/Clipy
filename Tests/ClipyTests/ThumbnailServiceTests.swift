import XCTest
import AppKit
import AVFoundation
import CoreVideo
import ImageIO
import UniformTypeIdentifiers
@testable import ClipyKit

/// File-item preview generation (Bug 1): native Quick Look pipeline with
/// deterministic fallbacks, exercised against real generated media fixtures.
///
/// Tests are self-contained (own temp dir per test) because the lightweight
/// harness does not share instance state between setUp and captured closures.
@MainActor
final class ThumbnailServiceTests: XCTestCase {

    // MARK: Fixture helpers

    private func makeTempDir() -> (dir: URL, cleanup: () -> Void) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("clipy-thumbs-\(UUID().uuidString)", isDirectory: true)
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return (dir, { try? FileManager.default.removeItem(at: dir) })
    }

    private func makeCGImage(size: Int, red: CGFloat) -> CGImage {
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                            bytesPerRow: size * 4, space: cs,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: red, green: 0.5, blue: 0.2, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
        return ctx.makeImage()!
    }

    private func writePNG(in dir: URL, _ name: String = "img.png") throws -> URL {
        let url = dir.appendingPathComponent(name)
        let rep = NSBitmapImageRep(cgImage: makeCGImage(size: 64, red: 0.9))
        let data = rep.representation(using: .png, properties: [:])!
        try data.write(to: url)
        return url
    }

    private func writeHEIC(in dir: URL) throws -> URL {
        let url = dir.appendingPathComponent("img.heic")
        let dest = CGImageDestinationCreateWithURL(url as CFURL,
                                                   UTType.heic.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, makeCGImage(size: 128, red: 0.3), nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest), "HEIC fixture must encode")
        return url
    }

    private func writePDF(in dir: URL) throws -> URL {
        let url = dir.appendingPathComponent("doc.pdf")
        let consumer = CGDataConsumer(url: url as CFURL)!
        var box = CGRect(x: 0, y: 0, width: 200, height: 120)
        let ctx = CGContext(consumer: consumer, mediaBox: &box, nil)!
        ctx.beginPDFPage(nil)
        ctx.setFillColor(CGColor(red: 0.1, green: 0.4, blue: 0.9, alpha: 1))
        ctx.fill(CGRect(x: 10, y: 10, width: 180, height: 100))
        ctx.endPDFPage()
        ctx.closePDF()
        return url
    }

    /// Minimal single-track H.264 movie so Quick Look's video poster-frame
    /// path is exercised for real.
    private func writeMOV(in dir: URL) throws -> URL {
        let url = dir.appendingPathComponent("clip.mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: 64,
            AVVideoHeightKey: 64
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
            kCVPixelBufferWidthKey as String: 64,
            kCVPixelBufferHeightKey as String: 64
        ])
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        let sem = DispatchSemaphore(value: 0)
        var frame = 0
        let queue = DispatchQueue(label: "clipy-test-mov")
        input.requestMediaDataWhenReady(on: queue) {
            while input.isReadyForMoreMediaData && frame < 3 {
                var buffer: CVPixelBuffer?
                CVPixelBufferCreate(kCFAllocatorDefault, 64, 64,
                                    kCVPixelFormatType_32ARGB, nil, &buffer)
                if let buffer {
                    CVPixelBufferLockBaseAddress(buffer, [])
                    if let base = CVPixelBufferGetBaseAddress(buffer) {
                        memset(base, Int32(40 + frame * 60), CVPixelBufferGetDataSize(buffer))
                    }
                    CVPixelBufferUnlockBaseAddress(buffer, [])
                    adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 10))
                }
                frame += 1
            }
            if frame >= 3 {
                input.markAsFinished()
                writer.finishWriting { sem.signal() }
            }
        }
        sem.wait()
        XCTAssertEqual(writer.status, .completed, "MOV fixture must finish writing")
        return url
    }

    // MARK: Previewable types produce thumbnails

    func testPNGFilePreviewGenerated() async throws {
        let tmp = makeTempDir()
        defer { tmp.cleanup() }
        let url = try writePNG(in: tmp.dir)
        let image = await ThumbnailService.filePreview(for: url)
        XCTAssertNotNil(image, "PNG file item must get an image thumbnail")
    }

    func testJPEGFilePreviewGenerated() async throws {
        let tmp = makeTempDir()
        defer { tmp.cleanup() }
        let url = tmp.dir.appendingPathComponent("img.jpeg")
        let rep = NSBitmapImageRep(cgImage: makeCGImage(size: 48, red: 0.7))
        let data = rep.representation(using: .jpeg, properties: [:])!
        try data.write(to: url)
        let image = await ThumbnailService.filePreview(for: url)
        XCTAssertNotNil(image, "JPEG file item must get an image thumbnail")
    }

    func testHEICFilePreviewGenerated() async throws {
        let tmp = makeTempDir()
        defer { tmp.cleanup() }
        let url = try writeHEIC(in: tmp.dir)
        let image = await ThumbnailService.filePreview(for: url)
        XCTAssertNotNil(image, "HEIC file item must get an image thumbnail")
    }

    func testPDFFilePreviewGenerated() async throws {
        let tmp = makeTempDir()
        defer { tmp.cleanup() }
        let url = try writePDF(in: tmp.dir)
        let image = await ThumbnailService.filePreview(for: url)
        XCTAssertNotNil(image, "PDF file item must get a document thumbnail")
    }

    func testVideoFilePreviewGenerated() async throws {
        let tmp = makeTempDir()
        defer { tmp.cleanup() }
        let url = try writeMOV(in: tmp.dir)
        let image = await ThumbnailService.filePreview(for: url)
        XCTAssertNotNil(image, "video file item must get a representative poster frame")
    }

    // MARK: Fallbacks

    func testMissingFileYieldsNoPreview() async throws {
        let tmp = makeTempDir()
        defer { tmp.cleanup() }
        let url = try writePNG(in: tmp.dir)
        try FileManager.default.removeItem(at: url)
        let image = await ThumbnailService.filePreview(for: url)
        XCTAssertNil(image, "a deleted file must fall back to the icon path")
    }

    func testUnsupportedFileTypeYieldsNoPreview() async throws {
        let tmp = makeTempDir()
        defer { tmp.cleanup() }
        let url = tmp.dir.appendingPathComponent("blob.clipyunknown")
        try Data("not a real media payload".utf8).write(to: url)
        let image = await ThumbnailService.filePreview(for: url)
        XCTAssertNil(image, "unsupported types must fall back to the file icon")
    }

    // MARK: Item-level integration through the store

    func testFileItemThumbnailGeneratedAndDiskCached() async throws {
        let tmp = makeTempDir()
        defer { tmp.cleanup() }
        let png = try writePNG(in: tmp.dir, "cached.png")
        let store = await TestSupport.makeStore()
        defer { TestSupport.cleanup(store.storeDirectory) }
        _ = await store.record(TestSupport.filesCapture(urls: [png]))
        guard let item = store.items.first else {
            XCTFail("item not recorded"); return
        }

        let first = await store.thumbnail(for: item)
        XCTAssertNotNil(first, "file item must expose a thumbnail")

        // Second call is served from cache but still valid.
        let second = await store.thumbnail(for: item)
        XCTAssertNotNil(second)

        // The disk cache holds the encoded preview keyed by item + mtime.
        let thumbsDir = store.storeDirectory.appendingPathComponent("thumbs", isDirectory: true)
        let cached = (try? FileManager.default.contentsOfDirectory(atPath: thumbsDir.path))?
            .filter { $0.hasPrefix(item.id.uuidString + "-") && $0.hasSuffix(".png") } ?? []
        XCTAssertFalse(cached.isEmpty, "thumbnail must be persisted under the item+mtime cache key")
    }

    func testFileItemWithAllFilesDeletedFallsBackToNil() async throws {
        let tmp = makeTempDir()
        defer { tmp.cleanup() }
        let png = try writePNG(in: tmp.dir, "vanishing.png")
        let store = await TestSupport.makeStore()
        defer { TestSupport.cleanup(store.storeDirectory) }
        _ = await store.record(TestSupport.filesCapture(urls: [png]))
        guard let item = store.items.first else {
            XCTFail("item not recorded"); return
        }

        try FileManager.default.removeItem(at: png)
        let image = await store.thumbnail(for: item)
        XCTAssertNil(image, "unavailable files must gracefully fall back to the icon list")
    }

    static let suite = TestSuite("ThumbnailServiceTests", instance: ThumbnailServiceTests.self) { t in
        [
        ("testPNGFilePreviewGenerated", { try await t.testPNGFilePreviewGenerated() }),
        ("testJPEGFilePreviewGenerated", { try await t.testJPEGFilePreviewGenerated() }),
        ("testHEICFilePreviewGenerated", { try await t.testHEICFilePreviewGenerated() }),
        ("testPDFFilePreviewGenerated", { try await t.testPDFFilePreviewGenerated() }),
        ("testVideoFilePreviewGenerated", { try await t.testVideoFilePreviewGenerated() }),
        ("testMissingFileYieldsNoPreview", { try await t.testMissingFileYieldsNoPreview() }),
        ("testUnsupportedFileTypeYieldsNoPreview", { try await t.testUnsupportedFileTypeYieldsNoPreview() }),
        ("testFileItemThumbnailGeneratedAndDiskCached", { try await t.testFileItemThumbnailGeneratedAndDiskCached() }),
        ("testFileItemWithAllFilesDeletedFallsBackToNil", { try await t.testFileItemWithAllFilesDeletedFallsBackToNil() })
        ]
    }
}
