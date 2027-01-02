#if APPSTORE
import AppKit
import UniformTypeIdentifiers

extension UTType {
    static let clipurrBackup = UTType(exportedAs: "com.nurulhasan.clipurr.backup")
}

/// One file with the whole history in it: a short header, then every clip as
/// its length and a property list. It holds no paths to unpack, so a damaged or
/// hostile file can't put anything anywhere else.
enum BackupFile {
    private static let header = Data("CLIPURR-BACKUP-1\n".utf8)
    private static let largestClip: UInt64 = 1 << 30

    struct Clip: Codable {
        struct Entry: Codable { var type: String; var data: Data }
        var item: ClipboardItem
        var files: [URL]
        var entries: [Entry]
    }

    enum Problem: Error { case notABackup }

    static func write(_ items: [ClipboardItem], from disk: DiskStore, to url: URL, progress: @MainActor (Double) -> Void = { _ in }) async throws {
        // Written aside first, so a failure never leaves half a backup behind.
        let draft = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: draft) }
        try header.write(to: draft)
        let file = try FileHandle(forWritingTo: draft)
        defer { try? file.close() }
        try file.seekToEnd()
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        for (index, item) in items.enumerated() {
            await progress(Double(index) / Double(items.count))
            guard let payload = await disk.loadPayload(for: item) else { continue }
            let clip = Clip(item: item, files: payload.fileUrls, entries: payload.entries.map { .init(type: $0.type, data: $0.data) })
            let data = try encoder.encode(clip)
            try file.write(contentsOf: withUnsafeBytes(of: UInt64(data.count).bigEndian) { Data($0) })
            try file.write(contentsOf: data)
        }
        try file.synchronize()
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        try FileManager.default.copyItem(at: draft, to: url)
    }

    /// Hands over the clips one by one, so a long history never sits in memory.
    static func read(_ url: URL, _ use: (Clip) async throws -> Void) async throws {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let size = try file.seekToEnd()
        try file.seek(toOffset: 0)
        guard try file.read(upToCount: header.count) == header else { throw Problem.notABackup }
        while let prefix = try file.read(upToCount: 8), !prefix.isEmpty {
            guard prefix.count == 8 else { throw Problem.notABackup }
            let length = prefix.reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            guard length <= largestClip, try file.offset() + length <= size,
                  let data = try file.read(upToCount: Int(length)), data.count == Int(length),
                  let clip = try? PropertyListDecoder().decode(Clip.self, from: data) else { throw Problem.notABackup }
            try await use(clip)
        }
    }
}

/// Runs Settings → Backup.
@MainActor
final class BackupCenter: ObservableObject {
    static var shared: BackupCenter!
    enum State { case idle, saving, done, cannotOpen, cannotSave }
    @Published private(set) var state = State.idle
    /// How far the save is, from 0 to 1. Nil while restoring.
    @Published private(set) var progress: Double?

    private let store: ClipboardStore
    private let settings: SettingsStore

    init(store: ClipboardStore, settings: SettingsStore) {
        self.store = store
        self.settings = settings
#if DEBUG
        switch ProcessInfo.processInfo.environment["CLIPS_BACKUP"] {
        case "saving": (state, progress) = (.saving, 0.62)
        case "done": state = .done
        case "cant": state = .cannotOpen
        default: break
        }
#endif
    }

    func save() {
        Task {
            if ClipLock.shared.isLocked {
                let lock = ClipLock.shared
                guard await lock.unlock() else { return }
                lock.lockNow() // this was for the backup, not the panel
            }
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.clipurrBackup]
            panel.nameFieldStringValue = "Clipurr \(Date().formatted(.iso8601.year().month().day()))"
            panel.message = "Your backup holds everything in your history. Keep it somewhere safe."
            panel.prompt = "Save"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            await save(to: url)
        }
    }

    func restore() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.clipurrBackup]
        panel.message = "Choose a Clipurr backup. Its clips are added to the ones you have."
        panel.prompt = "Restore"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await restore(from: url) }
    }

    func save(to url: URL) async {
        (state, progress) = (.saving, 0)
        do {
            try await store.writeBackup(to: url) { self.progress = $0 }
            state = .done
        } catch {
            AppLogger.store.error("Backup failed: \(error.localizedDescription, privacy: .public)")
            state = .cannotSave
        }
    }

    func restore(from url: URL) async {
        (state, progress) = (.saving, nil)
        do {
            // Read it once first: a damaged file must not be half restored.
            var count = 0
            try await BackupFile.read(url) { _ in count += 1 }
            // A longer history than this Mac keeps would lose its oldest clips.
            let needed = store.items.count + count
            if settings.historyLimit != 0, settings.historyLimit < needed {
                settings.historyLimit = SettingsStore.historyLimitOptions.first { $0 >= needed } ?? 0
            }
            try await store.addBackup(from: url)
            state = .done
        } catch {
            AppLogger.store.error("Restore failed: \(error.localizedDescription, privacy: .public)")
            state = .cannotOpen
        }
    }
}
#endif
