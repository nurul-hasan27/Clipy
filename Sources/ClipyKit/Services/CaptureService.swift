import AppKit
import ImageIO
import UniformTypeIdentifiers

/// One completed native macOS capture that Clipy has taken ownership of.
struct CapturedMedia: Sendable {
    /// Final URL inside the Clipy-managed captures folder.
    var url: URL
    var kind: CaptureService.CaptureKind
    var pixelWidth: Int?
    var pixelHeight: Int?
    var byteSize: Int?
}

/// Integrates Clipy with the native macOS screenshot / screen-recording flow.
///
/// Supported mechanism (no hotkey interception, Apple's UI untouched):
/// macOS `screencapture` writes the finished file (`Screenshot … .png`,
/// `Screen Recording … .mov`) into its configured save location as soon as the
/// capture completes — independent of the floating thumbnail. The save
/// location is read from the `com.apple.screencapture` preference domain
/// (⌘⇧5 → Options → Save to, default Desktop; recordings may also land in
/// `~/Screen Recordings`). Those directories are watched with vnode event
/// sources; a newly appeared candidate is relocated (moved) into the Clipy
/// captures folder once its write has settled, a plain **file reference** is
/// placed on the pasteboard (no media duplication), and exactly one history
/// item classified as `.screenshot` is recorded.
/// Pure focused-display selection for ⌘⇧3 — value-type based so multi-monitor
/// arrangements are unit-testable without live NSScreen/CGWindow data.
///
/// Rule: the capture target is the ENTIRE display the user last worked on.
/// When the pointer was used last that is the display under it; when the
/// keyboard was used last it is the display containing the frontmost window of
/// the frontmost application. Each falls back to the other, then to the
/// primary screen.
enum FocusedDisplayResolver {

    /// One on-screen, layer-0 window. `bounds` uses CGWindow coordinates
    /// (top-left origin), exactly as returned by `kCGWindowBounds`.
    struct WindowHit {
        var ownerPID: pid_t
        var bounds: CGRect
    }

    /// Returns the NS frame (bottom-left origin space) of the display to
    /// capture. `screens` are NS frames; `primaryHeight` is the height of the
    /// screen whose frame origin is (0, 0) — used to flip between the two
    /// coordinate spaces.
    static func displayFrame(windowsFrontToBack: [WindowHit],
                             frontmostPID: pid_t?,
                             screens: [CGRect],
                             primaryHeight: CGFloat,
                             mouseLocation: CGPoint?,
                             pointerUsedLast: Bool = false) -> CGRect? {
        guard !screens.isEmpty else { return nil }
        // NSMouseInRect gives the row shared by stacked displays to one of them.
        let underPointer = mouseLocation.flatMap { point in
            screens.first { NSMouseInRect(point, $0, false) }
        }
        if pointerUsedLast, let underPointer { return underPointer }

        // 1. Frontmost window of the frontmost application → its display.
        //    The window list is already ordered front to back; ignore tiny
        //    degenerate rects (1×1 helpers some apps keep on-screen).
        if let frontmostPID {
            if let hit = windowsFrontToBack.first(where: {
                $0.ownerPID == frontmostPID && $0.bounds.width > 1 && $0.bounds.height > 1
            }) {
                let center = CGPoint(x: hit.bounds.midX,
                                     y: primaryHeight - hit.bounds.midY) // CG → NS flip
                if let match = screens.first(where: { $0.minX <= center.x && center.x <= $0.maxX &&
                                                         $0.minY <= center.y && center.y <= $0.maxY }) {
                    return match
                }
            }
        }
        // 2. No usable focused window → display under the cursor.
        if let underPointer { return underPointer }
        return screens.first
    }

    /// Converts an NS-space rect into the top-left-origin region rectangle
    /// `screencapture -R x,y,w,h` expects.
    static func screencaptureRegion(forNSFrame f: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: f.minX, y: primaryHeight - f.maxY, width: f.width, height: f.height)
    }
}

/// Remembers where the pointer was at the last key press, to tell whether the
/// user has since moved on to the mouse. Keeps no key codes or text.
struct PointerActivity {
    /// Movement below this is a nudge of the desk, not a change of display.
    static let nudge: CGFloat = 40

    private var typedAt: (point: CGPoint, date: Date)?

    mutating func keyPressed(pointer: CGPoint, now: Date = Date()) {
        typedAt = (pointer, now)
    }

    /// `sinceClickOrScroll`: seconds since the last mouse button or wheel event.
    func pointerUsedLast(pointer: CGPoint, sinceClickOrScroll: TimeInterval, now: Date = Date()) -> Bool {
        guard let typedAt else { return true }
        if hypot(pointer.x - typedAt.point.x, pointer.y - typedAt.point.y) > Self.nudge { return true }
        return sinceClickOrScroll < now.timeIntervalSince(typedAt.date)
    }

    static func secondsSinceClickOrScroll() -> TimeInterval {
        [CGEventType.leftMouseDown, .rightMouseDown, .scrollWheel]
            .map { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) }
            .min() ?? .infinity
    }
}

@MainActor
final class CaptureService {

    enum CaptureKind: String, Sendable {
        case screenshot
        case screenRecording
    }

    // MARK: Dependencies

    private unowned let store: ClipboardStore
    private unowned let monitor: ClipboardMonitor

    // MARK: State

    private struct Observation {
        var size: Int
        var lastChange: Date
    }

    /// path → last observed size/change time. Files leave this map once moved
    /// or rejected.
    private var pending: [String: Observation] = [:]
    /// Paths we deliberately stopped tracking (rejected or move failed).
    private var ignoredPaths: Set<String> = []
    /// Service start time — files older than this were on disk before we began
    /// watching and are never ingested.
    private var startedAt = Date()
    private var sources: [DispatchSourceFileSystemObject] = []
    private var settleTimer: Timer?

    /// Directories currently being watched (for tests/diagnostics).
    private(set) var watchedDirectories: [URL] = []

    /// Test hook: overrides the managed folder location so tests never touch
    /// the user's real `~/Pictures` directory.
    var managedFolderOverride: URL?

    // MARK: Init

    init(store: ClipboardStore, monitor: ClipboardMonitor) {
        self.store = store
        self.monitor = monitor
    }

    deinit {
        for source in sources { source.cancel() }
    }

    // MARK: Managed captures folder

    /// `~/Pictures/Clipy/Screenshots` — persistent, Finder-accessible,
    /// user-manageable; follows standard macOS directory APIs (no hardcoded
    /// absolute paths).
    nonisolated static func managedFolderURL(home: URL? = nil) -> URL {
        let pictures = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
            ?? (home ?? FileManager.default.homeDirectoryForCurrentUser)
                .appendingPathComponent("Pictures", isDirectory: true)
        return pictures
            .appendingPathComponent("Clipy", isDirectory: true)
            .appendingPathComponent("Screenshots", isDirectory: true)
    }

    /// Creates the managed folder if needed. Never throws to callers — a
    /// temporarily unavailable volume is logged and retried on next use.
    @discardableResult
    func ensureManagedFolder() -> URL? {
        let dir = managedFolderOverride ?? Self.managedFolderURL()
        if FileManager.default.fileExists(atPath: dir.path) { return dir }
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            AppLogger.store.info("Capture folder created: \(dir.path, privacy: .public)")
            return dir
        } catch {
            AppLogger.store.error("Capture folder unavailable: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// Opens the managed folder in Finder (the menu-bar "Screenshots" action).
    func openCapturesFolder() {
#if APPSTORE
        let folder = ScreenshotFolder.shared
        ScreenshotFolder.makePicturesFolder()
        guard let url = folder.keep ?? folder.url ?? ScreenshotFolder.pictures else { return }
        NSWorkspace.shared.open(url)
#else
        guard let dir = ensureManagedFolder() else { return }
        NSWorkspace.shared.open(dir)
#endif
    }

    // MARK: Watching

    func start() {
        stop()
        startedAt = Date()
        watchedDirectories = locations()
        for dir in watchedDirectories {
            guard FileManager.default.fileExists(atPath: dir.path) else { continue }
            let fd = open(dir.path, O_EVTONLY)
            guard fd >= 0 else {
                AppLogger.capture.warning("Cannot watch \(dir.path, privacy: .public) (fd open failed)")
                continue
            }
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd,
                eventMask: [.write, .delete, .rename],
                queue: .main
            )
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated { self?.scanWatchedDirectories() }
            }
            source.setCancelHandler { close(fd) }
            source.resume()
            sources.append(source)
            AppLogger.capture.info("Watching capture location: \(dir.path, privacy: .public)")
        }
        scanWatchedDirectories()
    }

    func stop() {
        for source in sources { source.cancel() }
        sources = []
        settleTimer?.invalidate()
        settleTimer = nil
        pending = [:]
    }

    /// Re-evaluates watched locations (e.g. after wake from sleep, when the
    /// user changed ⌘⇧5 Save-to, or when `~/Screen Recordings` appeared).
    func rescan() {
        let desired = locations()
        if desired != watchedDirectories {
            start()
            return
        }
        scanWatchedDirectories()
    }

    private func locations() -> [URL] {
#if APPSTORE
        return ScreenshotFolder.shared.watched
#else
        return Self.watchedDirectories()
#endif
    }

    /// The directories native captures can appear in: the configured
    /// `com.apple.screencapture location` (default Desktop) plus the
    /// per-user Screen Recordings folder used by newer macOS releases.
    nonisolated static func watchedDirectories(
        screencaptureLocation: URL? = nil,
        desktop: URL? = nil,
        home: URL? = nil
    ) -> [URL] {
        let fm = FileManager.default
        let resolvedLocation = screencaptureLocation ?? Self.screencaptureSaveLocation()
        let resolvedDesktop = desktop
            ?? fm.urls(for: .desktopDirectory, in: .userDomainMask).first
        let resolvedHome = home ?? fm.homeDirectoryForCurrentUser
        var dirs: [URL] = []
        if let resolvedLocation { dirs.append(resolvedLocation) }
        if let resolvedDesktop { dirs.append(resolvedDesktop) }
        dirs.append(resolvedHome.appendingPathComponent("Screen Recordings", isDirectory: true))
        var seen = Set<String>()
        return dirs.filter { seen.insert($0.standardizedFileURL.path).inserted }
    }

    /// Reads the user-configured screenshot save location
    /// (`defaults write com.apple.screencapture location …` /
    /// ⌘⇧5 → Options → Save to). Returns nil for the implicit default.
    nonisolated static func screencaptureSaveLocation(defaults: UserDefaults? = nil) -> URL? {
        guard let defaults = defaults ?? UserDefaults(suiteName: "com.apple.screencapture") else { return nil }
        guard let path = defaults.string(forKey: "location"), !path.isEmpty else { return nil }
        let expanded = (path as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded, isDirectory: true)
    }

    // MARK: Detection

    /// Scans all watched directories for new candidates and advances the
    /// settle logic. Cheap (one directory listing per folder), driven by
    /// vnode events plus a short-lived timer only while candidates pend.
    func scanWatchedDirectories(now: Date = Date()) {
        // A folder the user picked may hold anything, so there only the names
        // macOS gives its captures count.
        let designated = Edition.isAppStore ? [] : Self.designatedLocations()
        for dir in watchedDirectories {
            let contents = (try? FileManager.default.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.creationDateKey, .fileSizeKey],
                options: [])) ?? []
            for url in contents {
                observeCandidate(url, inDesignatedFolder: designated.contains(dir.standardizedFileURL.path), now: now)
            }
        }
        evaluatePending(now: now)
    }

    /// The one location macOS is configured to save captures into right now.
    nonisolated private static func designatedLocations() -> Set<String> {
        var set = Set<String>()
        if let loc = screencaptureSaveLocation() {
            set.insert(loc.standardizedFileURL.path)
        } else if let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first {
            set.insert(desktop.standardizedFileURL.path)
        }
        return set
    }

    private func observeCandidate(_ url: URL, inDesignatedFolder: Bool, now: Date) {
        let path = url.path
        guard !ignoredPaths.contains(path) else { return }
        guard pending[path] == nil else { return } // already tracked; size updated below
        guard !Self.isManagedCapture(url) else { return } // never re-ingest our own folder
        // Hidden dot-files are screencaptureui's in-progress temp writes; the
        // final artifact appears under its real name moments later.
        guard !url.lastPathComponent.hasPrefix(".") else { return }

        let values = try? url.resourceValues(forKeys: [.creationDateKey, .fileSizeKey])
        // Only files created after we started watching are genuine new
        // captures — pre-existing Desktop content is never touched.
        guard let created = values?.creationDate, created >= startedAt.addingTimeInterval(-5) else {
            return
        }
        guard let kind = Self.classifyNewFile(
            name: url.lastPathComponent,
            inDesignatedFolder: inDesignatedFolder,
            createdRecently: now.timeIntervalSince(created) < 300
        ) else { return }

        let size = values?.fileSize ?? 0
        pending[path] = Observation(size: size, lastChange: now)
        AppLogger.capture.debug("Capture candidate kind=\(kind.rawValue, privacy: .public) name=\(url.lastPathComponent, privacy: .public)")
    }

    /// Should this freshly appeared file be treated as a native capture?
    ///
    /// Rules (in order):
    /// 1. Screenshot/recording date-time naming pattern
    ///    (`… YYYY-MM-DD at HH.MM.SS`, locale-independent tail of every
    ///    native capture name, including custom prefixes).
    /// 2. English/native keywords ("Screenshot", "Screen Shot",
    ///    "Screen Recording") — covers renamed-prefix setups without dates.
    /// 3. Any recent image/movie inside the *designated* capture location
    ///    (when the user pointed ⌘⇧5 at a dedicated folder, anything new
    ///    there is a capture).
    nonisolated static func classifyNewFile(
        name: String,
        inDesignatedFolder: Bool,
        createdRecently: Bool,
        now: Date = Date(),
        fileManager: FileManager = .default
    ) -> CaptureKind? {
        let lower = name.lowercased()
        let isImage = ClipboardContentType.isImageName(name)
        let isMovie = ClipboardContentType.isMovieName(name)
        guard isImage || isMovie else { return nil }

        // 1. Locale-independent timestamp pattern of native capture names.
        //    Single-digit hours occur with 12-hour clock locales ("… at 4.09.02 AM").
        if name.range(of: #"(\d{4}-\d{2}-\d{2} at \d{1,2}\.\d{2}\.\d{2})"#, options: .regularExpression) != nil {
            return isMovie ? .screenRecording : .screenshot
        }
        // 2. Keyword prefixes.
        if lower.contains("screen shot") || lower.contains("screenshot") {
            return .screenshot
        }
        if lower.contains("screen recording") {
            return .screenRecording
        }
        // 3. Designated-folder fallback.
        if inDesignatedFolder, createdRecently {
            return isMovie ? .screenRecording : .screenshot
        }
        return nil
    }

    private func evaluatePending(now: Date) {
        guard !pending.isEmpty else {
            settleTimer?.invalidate()
            settleTimer = nil
            return
        }
        // Keep the settle loop alive while something pends.
        if settleTimer == nil || !(settleTimer?.isValid ?? false) {
            let t = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.scanWatchedDirectories()
                }
            }
            RunLoop.main.add(t, forMode: .common)
            settleTimer = t
        }

        // Refresh sizes from disk (a vnode event already triggered a scan;
        // this covers writers that modify in place without more events).
        for path in Array(pending.keys) {
            let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? nil
            if let size, size != pending[path]?.size {
                pending[path]?.size = size
                pending[path]?.lastChange = now
            }
        }

        var ready: [URL] = []
        for (path, observation) in pending {
            let quietFor = now.timeIntervalSince(observation.lastChange)
            let threshold: TimeInterval = observation.size > 0 ? (isMoviePath(path) ? 1.0 : 0.35) : 10
            if quietFor >= threshold && observation.size > 0 {
                ready.append(URL(fileURLWithPath: path))
            }
        }
        for path in ready {
            pending.removeValue(forKey: path.path)
            Task { [weak self] in
                await self?.takeOwnership(path, now: now)
            }
        }

        if pending.isEmpty {
            settleTimer?.invalidate()
            settleTimer = nil
        }
    }

    private func isMoviePath(_ path: String) -> Bool {
        ClipboardContentType.isMovieName((path as NSString).lastPathComponent)
    }

    /// True for files that already live inside the Clipy captures folder —
    /// never re-ingest our own storage.
    nonisolated static func isManagedCapture(_ url: URL) -> Bool {
        url.standardizedFileURL.path.hasPrefix(managedFolderURL().standardizedFileURL.path + "/")
    }

#if !APPSTORE
    // MARK: Focused-display capture (⌘⇧3)

    /// Captures ONLY the display in use (see `FocusedDisplayResolver`) and
    /// hands the result to macOS's own floating preview, exactly like ⌘⇧4:
    /// it can be dragged, marked up or swiped away. If it is left alone macOS
    /// writes the file to its save location, where the watcher adopts it into
    /// the managed folder, the clipboard and the history.
    ///
    /// Only used when `shouldTakeOverFullScreenShortcut` is true; otherwise
    /// the native ⌘⇧3 runs untouched.
    @discardableResult
    func captureFocusedScreen(pointerUsedLast: Bool) async -> Bool {
        // The save location may have changed since we started watching.
        rescan()

        // Gather live inputs (cheap reads) on the main actor…
        let screens = NSScreen.screens.map(\.frame)
        let primaryHeight = NSScreen.screens.first { $0.frame.origin == .zero }?.frame.height
            ?? NSScreen.screens.first?.frame.height
            ?? 0
        guard let nsFrame = FocusedDisplayResolver.displayFrame(
            windowsFrontToBack: Self.liveOnScreenWindows(),
            frontmostPID: NSWorkspace.shared.frontmostApplication?.processIdentifier,
            screens: screens,
            primaryHeight: primaryHeight,
            mouseLocation: NSEvent.mouseLocation,
            pointerUsedLast: pointerUsedLast
        ) else {
            AppLogger.capture.error("Focused-display capture skipped: no display resolved")
            return false
        }
        AppLogger.capture.info("Focused display selected frame=\(nsFrame.debugDescription, privacy: .public) by=\(pointerUsedLast ? "pointer" : "active window", privacy: .public)")
        let region = FocusedDisplayResolver.screencaptureRegion(forNSFrame: nsFrame, primaryHeight: primaryHeight)

        // …then run the system screencapture tool off-main.
        do {
            try await Task.detached(priority: .userInitiated) {
                try Self.runScreencapture(region: region)
            }.value
            return true
        } catch {
            AppLogger.capture.error("Focused-display capture failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    /// Whether Clipy should replace the native ⌘⇧3. It only improves on it
    /// with several displays (native captures all of them), and it can only do
    /// so with Screen Recording access. In every other case the keystroke is
    /// left to macOS, so ⌘⇧3 always takes a screenshot.
    nonisolated static func shouldTakeOverFullScreenShortcut(displayCount: Int, canRecordScreen: Bool) -> Bool {
        displayCount > 1 && canRecordScreen
    }

    /// On-screen, layer-0 windows ordered front-to-back (bounds only — no
    /// window names are requested, so no extra TCC permission is needed).
    nonisolated static func liveOnScreenWindows() -> [FocusedDisplayResolver.WindowHit] {
        guard let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID) as? [[String: Any]] else { return [] }
        var hits: [FocusedDisplayResolver.WindowHit] = []
        for dict in list {
            guard let layer = dict[kCGWindowLayer as String] as? Int, layer == 0,
                  let pid = dict[kCGWindowOwnerPID as String] as? pid_t,
                  let boundsDict = dict[kCGWindowBounds as String] as? [String: Any],
                  let width = boundsDict["Width"] as? CGFloat,
                  let height = boundsDict["Height"] as? CGFloat else { continue }
            let x = boundsDict["X"] as? CGFloat ?? 0
            let y = boundsDict["Y"] as? CGFloat ?? 0
            hits.append(.init(ownerPID: pid, bounds: CGRect(x: x, y: y, width: width, height: height)))
        }
        return hits
    }

    /// Arguments for a one-display capture that ends in the floating preview.
    /// `-u` presents the preview and ignores the output path, but the tool
    /// still insists on being given one.
    nonisolated static func screencaptureArguments(region: CGRect) -> [String] {
        ["-u",
         "-R\(Int(region.minX)),\(Int(region.minY)),\(Int(region.width)),\(Int(region.height))",
         FileManager.default.temporaryDirectory.appendingPathComponent("clipy-unused.png").path]
    }

    nonisolated static func runScreencapture(region: CGRect) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = screencaptureArguments(region: region)
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw NSError(domain: "com.clipy.capture", code: Int(process.terminationStatus),
                          userInfo: [NSLocalizedDescriptionKey: "screencapture exited non-zero"])
        }
    }
#endif

    // MARK: Ownership

    /// Moves the completed capture into the managed folder, puts a file
    /// reference on the clipboard and records ONE Screenshot history item.
    func takeOwnership(_ source: URL, now: Date = Date()) async {
        let kind = ClipboardContentType.isMovieName(source.lastPathComponent)
            ? CaptureKind.screenRecording : .screenshot

#if APPSTORE
        ignoredPaths.insert(source.path)
        guard (try? source.checkResourceIsReachable()) == true else { return }
        var file = source
        if let keep = ScreenshotFolder.shared.keep, keep.standardizedFileURL != source.deletingLastPathComponent().standardizedFileURL {
            if keep == ScreenshotFolder.pictures { ScreenshotFolder.makePicturesFolder() }
            let dest = Self.uniqueDestination(for: source.lastPathComponent, in: keep)
            ignoredPaths.insert(dest.path) // that folder may be watched too
            do {
                try FileManager.default.moveItem(at: source, to: dest)
                file = dest
            } catch {
                // Folder gone or full: the screenshot stays where macOS saved it.
                AppLogger.capture.error("Capture move failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        AppLogger.capture.info("Capture added kind=\(kind.rawValue, privacy: .public) moved=\(file != source, privacy: .public)")
        await ingest(CapturedMedia(url: file, kind: kind))
#else
        guard let destDir = ensureManagedFolder() else {
            // Folder temporarily unavailable — leave the file where it is and
            // retry on the next scan instead of losing the user's capture.
            ignoredPaths.insert(source.path)
            AppLogger.capture.error("Capture kept in place (folder unavailable): \(source.lastPathComponent, privacy: .public)")
            return
        }

        let dest = Self.uniqueDestination(for: source.lastPathComponent, in: destDir)
        do {
            try FileManager.default.moveItem(at: source, to: dest)
        } catch {
            // A vanished source is the normal temp-write race (screencaptureui
            // renames its dot-file into place); anything else is genuine.
            if (try? source.checkResourceIsReachable()) == true {
                AppLogger.capture.error("Capture move failed: \(error.localizedDescription, privacy: .public)")
            } else {
                AppLogger.capture.debug("Capture source vanished before adoption (temp write race): \(source.lastPathComponent, privacy: .public)")
            }
            ignoredPaths.insert(source.path)
            return
        }
        AppLogger.capture.info("Capture adopted kind=\(kind.rawValue, privacy: .public) name=\(dest.lastPathComponent, privacy: .public)")

        await ingest(CapturedMedia(url: dest, kind: kind))
#endif
    }

    /// Builds the clipboard file reference + history item for an adopted
    /// capture. Also used directly by tests.
    func ingest(_ media: CapturedMedia) async {
        let url = media.url
        let exists = (try? url.checkResourceIsReachable()) == true

        // Image dimensions via ImageIO properties only (no full decode);
        // recordings carry no pixel metadata.
        var width: Int?
        var height: Int?
        if media.kind == .screenshot,
           let src = CGImageSourceCreateWithURL(url as CFURL, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
            width = props[kCGImagePropertyPixelWidth] as? Int
            height = props[kCGImagePropertyPixelHeight] as? Int
        }

        let byteSize = media.byteSize ?? ((try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? nil)

        let payload = PasteboardPayload(fileUrls: [url], entries: [])
        let fingerprint = ClipboardItem.makeFingerprint(kind: .files, plainText: nil, url: nil, imageData: nil, filePaths: [url], rawEntries: [])
        let result = ClipboardCapture.Result(
            payload: payload,
            type: .screenshot,
            textPreview: url.lastPathComponent,
            fullPlainText: nil,
            characterCount: nil,
            url: nil,
            fileUrls: [url],
            fileNames: [url.lastPathComponent],
            filesMissing: !exists,
            imagePixelWidth: width,
            imagePixelHeight: height,
            imageByteSize: byteSize,
            imageFormat: media.kind == .screenRecording ? UTType.quickTimeMovie.identifier : UTType.png.identifier,
            fingerprint: fingerprint,
            pasteboardTypeCount: 1
        )

        // The pasteboard gets ONLY the file reference (no media bytes).
        // Suppress our own change so ClipboardMonitor does not create a
        // second, generic-Files entry — exactly one history item results.
        monitor.suppressNextChange()
        ClipboardWriter.write(payload)

        await store.record(result, sourceApp: ("com.apple.screencapture", "Screenshot"))
    }

    // MARK: Naming

    /// Finder-style collision-free destination: keeps the capture's name and
    /// appends " 2", " 3", … before the extension when taken. Timestamped
    /// capture names make collisions rare but rapid captures can still tie.
    nonisolated static func uniqueDestination(for fileName: String, in directory: URL, fileManager: FileManager = .default) -> URL {
        let base = (fileName as NSString).deletingPathExtension
        let ext = (fileName as NSString).pathExtension
        var candidate = directory.appendingPathComponent(fileName)
        var n = 1
        while fileManager.fileExists(atPath: candidate.path) {
            n += 1
            let suffixed = ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)"
            candidate = directory.appendingPathComponent(suffixed)
        }
        return candidate
    }
}
