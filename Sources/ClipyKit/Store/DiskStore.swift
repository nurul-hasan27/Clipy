import Foundation
import AppKit

/// Actor owning all disk I/O for clipboard history.
/// Layout inside `directory`:
///   index.json                 – metadata for all items (small, atomic writes)
///   items/<uuid>/payload.json  – serialized pasteboard representations
///   thumbs/<uuid>.png          – generated thumbnails
actor DiskStore {

    // MARK: Codable models

    struct IndexFile: Codable {
        var version: Int
        var savedAt: Date
        var items: [ClipboardItem]
    }

    struct StoredPayloadFile: Codable {
        var version: Int
        var fileUrls: [URL]
        var entries: [StoredEntry]
        /// App Store version only: keeps each file readable after a restart.
        var bookmarks: [Data?]?
    }

    struct StoredEntry: Codable {
        var type: String
        var file: String?
        var inline: Data?
    }

    // MARK: State

    private let directory: URL
    private let itemsDir: URL
    private let thumbsDir: URL
    private let fileManager = FileManager.default
    private let currentIndexVersion = 1

    // MARK: Init

    init(directory: URL) {
        self.directory = directory
        self.itemsDir = directory.appendingPathComponent("items", isDirectory: true)
        self.thumbsDir = directory.appendingPathComponent("thumbs", isDirectory: true)
    }

    private func ensureDirectories() throws {
        for dir in [directory, itemsDir, thumbsDir] {
            if !fileManager.fileExists(atPath: dir.path) {
                try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
            }
        }
    }

    // MARK: Index

    /// Loads the index, skipping malformed entries. Returns (items, didMigrate).
    func loadIndex() -> (items: [ClipboardItem], migrated: Bool) {
        let url = directory.appendingPathComponent("index.json")
        guard let data = try? Data(contentsOf: url), !data.isEmpty else {
            return ([], false)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970

        // Version 1 format
        if let index = try? decoder.decode(IndexFile.self, from: data) {
            let valid = index.items.filter { item in
                fileExists(item.payloadPath)
            }
            let migrated = index.version != currentIndexVersion
            if valid.count != index.items.count {
                AppLogger.store.warning("Index contained \(index.items.count - valid.count, privacy: .public) items with missing payloads; dropping them")
            }
            return (valid, migrated)
        }
        // Legacy / unknown format: attempt to recover an items-only array.
        if let items = try? decoder.decode([ClipboardItem].self, from: data) {
            let valid = items.filter { fileExists($0.payloadPath) }
            AppLogger.store.notice("Recovered legacy index with \(valid.count, privacy: .public) items")
            return (valid, true)
        }
        AppLogger.store.error("Index file is malformed; starting with empty history (old file preserved)")
        return ([], true)
    }

    func saveIndex(_ items: [ClipboardItem]) throws {
        try ensureDirectories()
        let index = IndexFile(version: currentIndexVersion, savedAt: Date(), items: items)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(index)
        try atomicWrite(data, to: directory.appendingPathComponent("index.json"))
    }

    private func fileExists(_ relativePath: String) -> Bool {
        fileManager.fileExists(atPath: directory.appendingPathComponent(relativePath).path)
    }

    private func atomicWrite(_ data: Data, to url: URL) throws {
        let tmp = url.deletingLastPathComponent().appendingPathComponent("." + url.lastPathComponent + ".tmp-\(UUID().uuidString)")
        try data.write(to: tmp, options: .atomic)
        // rename(2) atomically replaces the destination on the same volume.
        if rename(tmp.path, url.path) != 0 {
            try? fileManager.removeItem(at: url)
            try fileManager.moveItem(at: tmp, to: url)
        }
    }

    // MARK: Payloads

    /// Persists a payload; returns the relative payload path.
    func savePayload(_ payload: PasteboardPayload, for id: UUID) throws -> String {
        try ensureDirectories()
        let itemDir = itemsDir.appendingPathComponent(id.uuidString, isDirectory: true)
        if !fileManager.fileExists(atPath: itemDir.path) {
            try fileManager.createDirectory(at: itemDir, withIntermediateDirectories: true)
        }

        var stored = StoredPayloadFile(version: 1, fileUrls: payload.fileUrls, entries: [])
#if APPSTORE
        if !payload.fileUrls.isEmpty { stored.bookmarks = payload.fileUrls.map { SandboxFiles.bookmark($0) } }
#endif
        for (i, entry) in payload.entries.enumerated() {
            if entry.data.count <= 64 * 1_024 {
                stored.entries.append(.init(type: entry.type, file: nil, inline: entry.data))
            } else {
                let fileName = "blob-\(i).bin"
                try entry.data.write(to: itemDir.appendingPathComponent(fileName), options: .atomic)
                stored.entries.append(.init(type: entry.type, file: fileName, inline: nil))
            }
        }
        let encoder = JSONEncoder()
        let data = try encoder.encode(stored)
        let relative = "items/\(id.uuidString)/payload.json"
        try atomicWrite(data, to: directory.appendingPathComponent(relative))
        return relative
    }

    func loadPayload(for item: ClipboardItem) -> PasteboardPayload? {
        let url = directory.appendingPathComponent(item.payloadPath)
        guard let data = try? Data(contentsOf: url) else { return nil }
        guard let stored = try? JSONDecoder().decode(StoredPayloadFile.self, from: data) else { return nil }
        let itemDir = url.deletingLastPathComponent()
        var entries: [PasteboardPayload.Entry] = []
        for e in stored.entries {
            if let inline = e.inline {
                entries.append(.init(type: e.type, data: inline))
            } else if let file = e.file {
                if let blob = try? Data(contentsOf: itemDir.appendingPathComponent(file)) {
                    entries.append(.init(type: e.type, data: blob))
                }
            }
        }
        var urls = stored.fileUrls
#if APPSTORE
        if let bookmarks = stored.bookmarks, bookmarks.count == urls.count {
            urls = zip(urls, bookmarks).map { url, bookmark in
                // Same place: keep the address as it was copied. Moved: follow it.
                guard let found = bookmark.flatMap(SandboxFiles.open), found.path != url.path else { return url }
                return found
            }
        }
#endif
        return PasteboardPayload(fileUrls: urls, entries: entries)
    }

    func deletePayload(for item: ClipboardItem) {
        let url = directory.appendingPathComponent(item.payloadPath)
        try? fileManager.removeItem(at: url.deletingLastPathComponent())
        try? fileManager.removeItem(at: thumbsDir.appendingPathComponent(item.id.uuidString + ".png"))
    }

    /// Removes orphaned item directories / temp files not referenced by the index.
    func cleanOrphans(referencedIDs: Set<UUID>) {
        if let dirs = try? fileManager.contentsOfDirectory(at: itemsDir, includingPropertiesForKeys: nil) {
            for d in dirs where !referencedIDs.contains(UUID(uuidString: d.lastPathComponent) ?? UUID()) {
                try? fileManager.removeItem(at: d)
            }
        }
        if let tmps = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            for t in tmps where t.lastPathComponent.hasPrefix(".index.json.tmp-") {
                try? fileManager.removeItem(at: t)
            }
        }
    }

    // MARK: Thumbnails

    func saveThumbnail(_ data: Data, for id: UUID) throws {
        try ensureDirectories()
        try data.write(to: thumbsDir.appendingPathComponent(id.uuidString + ".png"), options: .atomic)
    }

    /// Saves a thumbnail under an explicit cache name (used by file previews
    /// whose cache identity includes the source file's modification time).
    func saveThumbnail(_ data: Data, named name: String) throws {
        try ensureDirectories()
        try data.write(to: thumbsDir.appendingPathComponent(name + ".png"), options: .atomic)
    }

    func loadThumbnail(for id: UUID) -> NSImage? {
        let url = thumbsDir.appendingPathComponent(id.uuidString + ".png")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return NSImage(data: data)
    }

    func thumbnailData(for id: UUID) -> Data? {
        try? Data(contentsOf: thumbsDir.appendingPathComponent(id.uuidString + ".png"))
    }

    func thumbnailData(named name: String) -> Data? {
        try? Data(contentsOf: thumbsDir.appendingPathComponent(name + ".png"))
    }

    var storeDirectory: URL { directory }
}
