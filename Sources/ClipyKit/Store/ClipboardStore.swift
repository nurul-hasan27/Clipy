import Foundation
import Combine
import AppKit

/// In-memory clipboard history with disk-backed persistence.
/// Owns ordering, duplicate promotion, pinning, history limits and retention.
@MainActor
final class ClipboardStore: ObservableObject {

    @Published private(set) var items: [ClipboardItem] = [] // newest first
    @Published private(set) var isLoading = true

    private let disk: DiskStore
    private var directory: URL
    private var limit: Int? // nil = unlimited
    private var retentionDays: Int? // nil = keep forever
    private var persistTask: Task<Void, Never>?
    private let persistenceQueue = DispatchQueue(label: "com.clipy.persistence")

    /// Exposed for tests.
    var storeDirectory: URL { directory }

    init(directory: URL, limit: Int? = 250, retentionDays: Int? = nil) {
        self.directory = directory
        self.limit = limit
        self.retentionDays = retentionDays
        self.disk = DiskStore(directory: directory)
    }

    /// Loads history from disk. Call once at startup.
    func load() async {
        let (loaded, migrated) = await disk.loadIndex()
        items = loaded.sorted { $0.capturedAt > $1.capturedAt }
        isLoading = false
        if migrated {
            schedulePersist(immediate: true)
        }
        await disk.cleanOrphans(referencedIDs: Set(items.map(\.id)))
        applyRetention()
        enforceLimit()
        AppLogger.store.info("Loaded \(self.items.count, privacy: .public) clipboard items")
    }

    // MARK: Recording

    /// Records a capture. Returns the resulting item (existing, promoted duplicate, or new).
    @discardableResult
    func record(_ capture: ClipboardCapture.Result,
                sourceApp: (bundleID: String, name: String)? = nil,
                at date: Date = Date()) async -> ClipboardItem? {
        // Duplicate detection: promote existing item to top.
        if let existingIndex = items.firstIndex(where: { $0.fingerprint == capture.fingerprint }) {
            var existing = items.remove(at: existingIndex)
            existing.capturedAt = date
            existing.lastUsedAt = date
            if existing.filesMissing {
                existing.filesMissing = capture.filesMissing
            }
            items.insert(existing, at: 0)
            schedulePersist()
            AppLogger.clipboard.info("Duplicate promoted: type=\(capture.type.rawValue, privacy: .public)")
            return existing
        }

        let id = UUID()
        var item = ClipboardItem(
            id: id,
            capturedAt: date,
            lastUsedAt: date,
            type: capture.type,
            isPinned: false,
            textPreview: capture.textPreview,
            searchText: makeSearchText(capture: capture, sourceAppName: sourceApp?.name),
            characterCount: capture.characterCount,
            urlAbsoluteString: capture.url?.absoluteString,
            fileNames: capture.fileNames,
            fileCount: capture.fileUrls.count,
            filesMissing: capture.filesMissing,
            imagePixelWidth: capture.imagePixelWidth,
            imagePixelHeight: capture.imagePixelHeight,
            imageByteSize: capture.imageByteSize,
            imageFormat: capture.imageFormat,
            sourceAppBundleID: sourceApp?.bundleID,
            sourceAppName: sourceApp?.name,
            payloadPath: "items/\(id.uuidString)/payload.json",
            fingerprint: capture.fingerprint,
            pasteboardTypeCount: capture.pasteboardTypeCount
        )

        do {
            item.payloadPath = try await disk.savePayload(capture.payload, for: id)
        } catch {
            AppLogger.store.error("Failed to persist payload: \(error.localizedDescription, privacy: .public)")
            return nil
        }

        items.insert(item, at: 0)
        enforceLimit()
        schedulePersist()
        AppLogger.clipboard.info("Clipboard item captured: \(AppLogger.describe(capture))")
        return item
    }

    private func makeSearchText(capture: ClipboardCapture.Result, sourceAppName: String?) -> String {
        var parts: [String] = []
        if let p = capture.textPreview { parts.append(p) }
        if let u = capture.url?.absoluteString { parts.append(u) }
        parts.append(contentsOf: capture.fileNames)
        if let s = sourceAppName { parts.append(s) }
        return parts.joined(separator: " ").lowercased()
    }

    // MARK: Mutations

    func togglePin(_ id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].isPinned.toggle()
        schedulePersist()
    }

    func remove(_ id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        let item = items.remove(at: idx)
        Task.detached { [disk] in
            await disk.deletePayload(for: item)
        }
        schedulePersist()
    }

    func clearAll(keepingPinned: Bool) {
        let removed = items.filter { !(keepingPinned && $0.isPinned) }
        items.removeAll { !(keepingPinned && $0.isPinned) }
        Task.detached { [disk] in
            for item in removed {
                await disk.deletePayload(for: item)
            }
        }
        schedulePersist()
    }

    func setPictureText(_ text: String, for id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].pictureText = text
        schedulePersist()
    }

    func touch(_ id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].lastUsedAt = Date()
        schedulePersist()
    }

    // MARK: Payload access

    func payload(for item: ClipboardItem) async -> PasteboardPayload? {
        await disk.loadPayload(for: item)
    }

    func thumbnail(for item: ClipboardItem) async -> NSImage? {
        await ThumbnailService.shared.thumbnail(for: item, disk: disk)
    }

    func thumbnailData(for id: UUID) async -> Data? {
        await disk.thumbnailData(for: id)
    }

#if APPSTORE
    // MARK: Backup

    func writeBackup(to url: URL, progress: @MainActor (Double) -> Void = { _ in }) async throws {
        try await BackupFile.write(items, from: disk, to: url, progress: progress)
    }

    /// Adds a backup's clips to the history. Clips that are here already stay as they are.
    func addBackup(from url: URL) async throws {
        var known = Set(items.map(\.fingerprint))
        var added: [ClipboardItem] = []
        try await BackupFile.read(url) { clip in
            guard known.insert(clip.item.fingerprint).inserted else { return }
            let old = clip.item, id = UUID()
            let payload = PasteboardPayload(fileUrls: clip.files, entries: clip.entries.map { .init(type: $0.type, data: $0.data) })
            let path = try await disk.savePayload(payload, for: id)
            added.append(ClipboardItem(
                id: id, capturedAt: old.capturedAt, lastUsedAt: old.lastUsedAt, type: old.type, isPinned: old.isPinned,
                textPreview: old.textPreview, searchText: old.searchText, characterCount: old.characterCount,
                urlAbsoluteString: old.urlAbsoluteString, fileNames: old.fileNames, fileCount: old.fileCount,
                filesMissing: clip.files.contains { !FileManager.default.fileExists(atPath: $0.path) },
                imagePixelWidth: old.imagePixelWidth, imagePixelHeight: old.imagePixelHeight, imageByteSize: old.imageByteSize,
                imageFormat: old.imageFormat, sourceAppBundleID: old.sourceAppBundleID, sourceAppName: old.sourceAppName,
                payloadPath: path, fingerprint: old.fingerprint, pasteboardTypeCount: old.pasteboardTypeCount,
                pictureText: old.pictureText))
        }
        items = (items + added).sorted { $0.capturedAt > $1.capturedAt }
        enforceLimit()
        schedulePersist()
        AppLogger.store.info("Backup restored: \(added.count, privacy: .public) clips added")
    }
#endif

    // MARK: Limits & retention

    func setLimit(_ newLimit: Int?) {
        limit = newLimit
        enforceLimit()
        schedulePersist()
    }

    func setRetention(days: Int?) {
        retentionDays = days
        applyRetention()
        schedulePersist()
    }

    /// Removes oldest unpinned items beyond the history limit.
    @discardableResult
    func enforceLimit() -> [ClipboardItem] {
        guard let limit, items.count > limit else { return [] }
        var kept: [ClipboardItem] = []
        var removed: [ClipboardItem] = []
        var unpinnedCount = 0
        // Count from newest; once we exceed limit, older unpinned items go.
        for (i, item) in items.enumerated() {
            if !item.isPinned && unpinnedCount >= limit {
                removed.append(item)
            } else {
                if !item.isPinned { unpinnedCount += 1 }
                kept.append(item)
            }
            _ = i
        }
        guard !removed.isEmpty else { return [] }
        items = kept
        Task.detached { [disk] in
            for item in removed {
                await disk.deletePayload(for: item)
            }
        }
        AppLogger.store.info("History limit enforced: removed \(removed.count, privacy: .public) items")
        return removed
    }

    /// Deletes items older than the retention window (pinned items are never removed).
    @discardableResult
    func applyRetention(now: Date = Date()) -> [ClipboardItem] {
        guard let retentionDays, retentionDays > 0 else { return [] }
        let cutoff = now.addingTimeInterval(-Double(retentionDays) * 86_400)
        let expired = items.filter { $0.capturedAt < cutoff && !$0.isPinned }
        guard !expired.isEmpty else { return [] }
        let expiredIDs = Set(expired.map(\.id))
        items.removeAll { expiredIDs.contains($0.id) }
        Task.detached { [disk] in
            for item in expired {
                await disk.deletePayload(for: item)
            }
        }
        AppLogger.store.info("Retention applied: removed \(expired.count, privacy: .public) items")
        return expired
    }

    // MARK: Persistence scheduling

    private func schedulePersist(immediate: Bool = false) {
        persistTask?.cancel()
        persistTask = Task { [weak self] in
            if !immediate {
                try? await Task.sleep(nanoseconds: 400_000_000) // debounce
            }
            guard !Task.isCancelled else { return }
            await self?.persistNow()
        }
    }

    /// Forces a synchronous index flush (used at quit).
    func flush() {
        let snapshot = items
        let semaphore = DispatchSemaphore(value: 0)
        persistenceQueue.async { [directory] in
            let disk = DiskStore(directory: directory)
            let semaphoreLocal = semaphore
            Task {
                do { try await disk.saveIndex(snapshot) }
                catch { AppLogger.store.error("Index flush failed: \(error.localizedDescription, privacy: .public)") }
                semaphoreLocal.signal()
            }
        }
        _ = semaphore.wait(timeout: .now() + 3)
    }

    /// Awaitable flush — used by tests to simulate a clean restart.
    func flushAsync() async {
        persistTask?.cancel()
        do {
            try await disk.saveIndex(items)
        } catch {
            AppLogger.store.error("Index flush failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func persistNow() async {
        do {
            try await disk.saveIndex(items)
        } catch {
            AppLogger.store.error("Index save failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: Search

    func searchItems(query: String, category: ClipboardContentType?) -> [ClipboardItem] {
        var result = items
        if let category { result = result.filter { category.includes($0.type) } }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let q = trimmed.lowercased()
            result = result.filter { $0.searchText.contains(q) || $0.pictureText?.range(of: q, options: .caseInsensitive) != nil }
        }
        return result
    }
}
