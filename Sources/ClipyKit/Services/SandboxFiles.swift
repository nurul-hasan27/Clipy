#if APPSTORE
import AppKit

/// In the sandbox, a copied file can only be read until the app quits. A
/// bookmark saved with the clip keeps it readable after that.
enum SandboxFiles {
    private static let lock = NSLock()
    private static var opened: [String: URL] = [:]

    static func bookmark(_ url: URL, writable: Bool = false) -> Data? {
        do {
            return try url.bookmarkData(options: writable ? .withSecurityScope : [.withSecurityScope, .securityScopeAllowOnlyReadAccess])
        } catch {
            AppLogger.store.error("File bookmark failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// The bookmarked file, readable until the app quits. Opened once per file.
    static func open(_ bookmark: Data) -> URL? {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI, .withoutMounting],
                                 relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
        lock.lock()
        defer { lock.unlock() }
        if let known = opened[url.path] { return known }
        if url.startAccessingSecurityScopedResource() { opened[url.path] = url }
        return url
    }
}

/// Where new screenshots come from and, if the user wants them tidied away,
/// the folder they are moved to.
@MainActor
final class ScreenshotFolder: ObservableObject {
    static let shared = ScreenshotFolder()
    private static let sourceKey = "screenshotFolder"
    private static let keepKey = "screenshotKeepFolder"
    private static let stayKey = "screenshotsStay"
    private static let iconKey = "folderIconSet"
    /// The user said their Mac really saves screenshots straight to the app's folder.
    private static let sameKey = "screenshotsSavedToOwnFolder"
    /// The user's real home; the sandbox has its own.
    private static let home = (getpwuid(getuid())?.pointee.pw_dir).map { URL(fileURLWithPath: String(cString: $0)) }
    /// Pictures › Clipurr, where new screenshots go unless the user says otherwise.
    static let pictures = home?.appendingPathComponent("Pictures/\(Edition.name)", isDirectory: true)

    /// Makes the default folder, which needs no permission.
    static func makePicturesFolder() {
        guard let pictures else { return }
        let isNew = !FileManager.default.fileExists(atPath: pictures.path)
        do {
            try FileManager.default.createDirectory(at: pictures, withIntermediateDirectories: true)
            // Once per folder, so an icon the user removes stays removed.
            if isNew || !UserDefaults.standard.bool(forKey: iconKey) {
                UserDefaults.standard.set(true, forKey: iconKey)
                addIcon(to: pictures)
            }
        } catch {
            AppLogger.capture.error("Screenshots folder unavailable: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Gives a folder the app's paperclip, unless it already has one of its own.
    @discardableResult
    static func addIcon(to folder: URL) -> Bool {
        guard !FileManager.default.fileExists(atPath: folder.appendingPathComponent("Icon\r").path),
              let icon = FolderIcon.image else { return false }
        let done = NSWorkspace.shared.setIcon(icon, forFile: folder.path)
        if !done { AppLogger.capture.error("Folder icon not set") }
        return done
    }

    /// A folder made just for screenshots, not one like Documents that's in use.
    static func isEmpty(_ folder: URL) -> Bool {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles))?.isEmpty ?? false
    }

    /// Where new screenshots are looked for: always the default folder, and
    /// the one the user chose.
    var watched: [URL] {
        Self.makePicturesFolder()
        var seen = Set<String>()
        return [Self.pictures, url].compactMap { $0 }.filter { seen.insert($0.standardizedFileURL.path).inserted }
    }

    /// The folder macOS saves screenshots in.
    @Published var url: URL?
    /// The folder they are moved to. Nil leaves them where they are.
    @Published private(set) var keep: URL?
    var onChange: (() -> Void)?

    private init() {
        url = Self.saved(Self.sourceKey)
        // Chosen by mistake in an earlier version, so no screenshot ever came.
        if let url, Self.isOwn(url), !UserDefaults.standard.bool(forKey: Self.sameKey) {
            UserDefaults.standard.removeObject(forKey: Self.sourceKey)
            self.url = nil
        }
        keep = Self.saved(Self.keepKey) ?? (UserDefaults.standard.bool(forKey: Self.stayKey) ? nil : Self.pictures)
#if DEBUG
        // Testing: takes the folders on the test clipboard as if they had been chosen.
        if ProcessInfo.processInfo.environment["CLIPS_FOLDER"] != nil,
           let folders = NSPasteboard.clips.readObjects(forClasses: [NSURL.self]) as? [URL], let first = folders.first {
            if Self.save(first, Self.sourceKey) { url = first }
            if folders.count > 1, Self.save(folders[1], Self.keepKey) { keep = folders[1] }
        }
#endif
    }

    private static func saved(_ key: String) -> URL? {
        UserDefaults.standard.data(forKey: key).flatMap(SandboxFiles.open)
    }

    private static func save(_ folder: URL, _ key: String) -> Bool {
        guard let bookmark = SandboxFiles.bookmark(folder, writable: true) else { return false }
        UserDefaults.standard.set(bookmark, forKey: key)
        return true
    }

    func choose() {
        var chosen: URL?
        repeat {
            chosen = pick("Choose the folder where your Mac saves screenshots. Usually that's Desktop.", from: "Desktop")
        } while chosen.map { Self.isOwn($0) && !reallySavesThere() } ?? false
        guard let chosen, Self.save(chosen, Self.sourceKey) else { return }
        UserDefaults.standard.set(Self.isOwn(chosen), forKey: Self.sameKey)
        url = chosen
        onChange?()
    }

    static func isOwn(_ folder: URL) -> Bool {
        folder.standardizedFileURL.path == pictures?.standardizedFileURL.path
    }

    /// Easy to mix up: this folder is where screenshots end up, not where they start.
    private func reallySavesThere() -> Bool {
        let alert = NSAlert()
        alert.messageText = "That's where \(Edition.name) keeps them"
        alert.informativeText = "Choose the folder your Mac saves screenshots in first, usually Desktop. \(Edition.name) then moves each new one to Pictures › \(Edition.name)."
        alert.addButton(withTitle: "Choose Another Folder…")
        alert.addButton(withTitle: "My Mac Saves There")
        alert.window.level = .modalPanel
        return alert.runModal() == .alertSecondButtonReturn
    }

    func forget() {
        UserDefaults.standard.removeObject(forKey: Self.sourceKey)
        url = nil
        onChange?()
    }

    func chooseKeep() {
        guard let chosen = pick("Choose the folder to move new screenshots to, or make one with New Folder.", from: "Pictures"),
              Self.save(chosen, Self.keepKey) else { return }
        UserDefaults.standard.removeObject(forKey: Self.stayKey)
        keep = chosen
        if Self.isEmpty(chosen) { Self.addIcon(to: chosen) }
    }

    func leaveInPlace() {
        UserDefaults.standard.set(true, forKey: Self.stayKey)
        UserDefaults.standard.removeObject(forKey: Self.keepKey)
        keep = nil
    }

    private func pick(_ message: String, from start: String) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.message = message
        panel.prompt = "Allow"
        panel.directoryURL = Self.home?.appendingPathComponent(start)
        NSApp.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK ? panel.url : nil
    }
}
#endif
