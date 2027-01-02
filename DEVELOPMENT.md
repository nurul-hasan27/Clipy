# DEVELOPMENT

Architecture decisions, implementation details, testing strategy, performance notes and extension points.

## Project layout

```
Package.swift                  SPM package (no external dependencies)
Sources/
  ClipyKit/                    All application logic (framework-free library module)
    Core/                      Domain: content types, item model, payload, capture, writer, monitor, logging
    Store/                     DiskStore (actor, all disk I/O), ClipboardStore (MainActor history), ThumbnailService
    Hotkey/                    GlobalHotkeyManager (Carbon RegisterEventHotKey)
    Services/                  PasteService, CaptureService, PermissionManager, ActiveApplicationTracker, SettingsStore, URLSchemeHandler
    App/                       AppDelegate (composition root), MenuBarController, ToastController
    UI/                        ClipboardPanelController (NSPanel), SwiftUI views (history, cards, settings, onboarding)
  Clipy/                       Executable shell (main only)
  XCTestShim/                  Minimal XCTest-compatible harness for CLT-only environments
Tests/ClipyTests/              Test suites (191 tests) + shared fixtures
scripts/                       build-app.sh, run.sh, make-icons.sh, icongen.swift
Resources/AppIcon.icns         Generated app icon
```

`AppStore/` holds **Clipurr**, the sandboxed Mac App Store edition. It builds the same `ClipyKit` sources with the
`APPSTORE` flag from `AppStore/AppStore.xcodeproj`. Its name, version and build number are in `AppStore/Config.xcconfig`,
and its tests are in `AppStore/Tests`. `./scripts/run.sh` builds Clipy, the direct download.

Key rule: **`ClipyKit` contains all logic; `Clipy` is a thin `@main` shell.** This lets the
test executable link the same code the app runs (SPM executables cannot be linked against).

## Design decisions

### 1. Capture pipeline (`ClipboardCapture`)

Classification order matters and is deliberate:

1. **Files** (`public.file-url` present) → read via `readObjects(NSURL)` so multi-file copies round-trip; a legacy `NSFilenamesPboardType` list is written back too for Finder compatibility.

2. **Images** — prefer PNG → JPEG → TIFF data; pixel size read via `CGImageSourceCopyProperties` (no full decode).

3. **URLs** — `public.url` first; a *single bare URL typed as text* is also classified as a link (UX), but the payload preserves the original string representation so pasting keeps semantics.

4. **Rich text** — RTF and/or HTML kept together with the plain-text fallback.

5. **Plain text** — UTF-8 (UTF-16 fallback); CR line endings normalized.

6. **Generic** — anything else that can round-trip (dynamic `dyn.*` UTIs excluded — they cannot be re-registered).

Snapshots (`ClipboardCapture.snapshot`) capture *all* representations of the current clipboard for restoration, with a 20 MB cap.

### 2. Duplicate detection

`ClipboardItem.makeFingerprint` canonicalizes: text-ish items (plain + rich) hash their plain text; URLs their absolute string; images their raw data (SHA-256); files their sorted path list; generic items their entry bytes. Same fingerprint ⇒ existing item is promoted to top with a fresh `capturedAt` (no second entry). Case and whitespace differences are *different* items (exact-content semantics), verified by tests.

### 3. Persistence (`DiskStore` actor)

- `index.json` — `{version, savedAt, items[]}` metadata only; written atomically (`write tmp → rename(2)`), debounced 400 ms, flushed synchronously on quit.

- `items/<uuid>/payload.json` — representations; blobs >64 KB go to separate `blob-N.bin` files so the index-adjacent JSON stays small.

- `thumbs/<uuid>.png` — image-item thumbnails; file-item previews are stored as `thumbs/<uuid>-<mtime>.png` (cache identity = item + source-file modification time, so re-copied, changed files regenerate). Generated lazily off-main via Quick Look.

- On load: malformed index → preserved + empty history (never destroy user data); entries with missing payloads dropped; orphaned files cleaned.

- Migration: legacy bare-array indexes are recovered and re-saved in v1 format (test: `testMigrationFromLegacyIndex`).

### 4. Monitoring (`ClipboardMonitor`)

`changeCount` polling every 0.5 s on a main-run-loop timer (`.common` mode). This is the standard native approach — the check is a single Mach call; idle CPU measured at ~0.0–0.1%. Captures run on a detached task; the pasteboard is documented thread-safe. `suppressNextChange()` records the exact `changeCount` our write will produce and `checkPasteboard` skips exactly that count — even when several of our writes land between two polls, a later genuine user copy can never be swallowed. Pause re-syncs `lastChangeCount` so nothing captured while paused floods back on resume. Wake-from-sleep forces an immediate check.

### 5. Screenshot / screen-recording integration (`CaptureService`)

Clipy integrates with the **native** macOS capture flow — Apple's UI untouched for ⌘⇧4 / ⌘⇧5:

1. macOS writes the finished capture (`Screenshot … .png` / `Screen Recording … .mov`) into its
   configured save location as soon as the capture/recording completes, independent of the floating
   thumbnail. The location is read from `UserDefaults(suiteName: "com.apple.screencapture")`
   (`location`, ⌘⇧5 → Options → Save to); default Desktop; newer releases may use `~/Screen Recordings`.

2. Those directories are watched with vnode `DispatchSource`s (`.write`) plus a short-lived settle
   timer only while candidates pend (zero idle cost). A file is a candidate when it was created after
   service start AND matches: the locale-independent `… YYYY-MM-DD at HH.MM.SS` name pattern
   (covers every localization + custom prefixes + single-digit 12-hour hours), or English/native
   keywords, or any recent image/movie inside the user-designated save location. Unrelated Desktop
   files are never taken.

3. A candidate is adopted once its size is stable (0.35 s images / 1 s movies — recordings are written
   progressively and only finalize on stop). It is then **moved** into the managed folder
   `~/Pictures/Clipy/Screenshots` (`Pictures` via standard directory APIs; collision-free Finder-style
   " 2", " 3" suffixes), never left on the Desktop.

4. The pasteboard receives ONLY a file reference: one `NSPasteboardItem` carrying `public.file-url`,
   plus legacy `NSFilenamesPboardType` + path text (Finder parity) — no media bytes. The write is
   suppressed from ClipboardMonitor, and exactly ONE history item is recorded directly via
   `store.record`, classified `.screenshot` (both screenshots and recordings). Fingerprint = file-path
   hash, so a later Finder copy of the same managed file promotes instead of duplicating.

5. Missing/renamed managed captures degrade gracefully: Quick Look preview yields nil → card falls back
   to an icon+name list ("Capture missing"); nothing crashes. Users manage the folder freely in Finder.
   
6. Status menu "Screenshots" opens the folder via `NSWorkspace.open`. Rescan on wake-from-sleep;
   watcher set recomputed if the configured location changes.

**⌘⇧3 focused-display takeover**: Carbon `RegisterEventHotKey` fires alongside the system screenshot
shortcut without consuming it on current macOS, so an active **CGEventTap**
(`.cgSessionEventTap`, `.headInsertEventTap`, `.defaultTap`) intercepts keyDown(3)+⌘⇧ and returns nil,
fully suppressing Apple's capture-every-display flow (requires Accessibility — retried automatically
when trust changes). `FocusedDisplayResolver` picks the ENTIRE display last worked on: the one
under the pointer if the mouse was moved, clicked or scrolled since the last key press (`PointerActivity`),
otherwise the one holding the frontmost app's frontmost window (CGWindowList layer-0 bounds → NSScreen),
and `/usr/sbin/screencapture -u -R x,y,w,h <unused path>` captures it into macOS's own floating
preview. Left alone, macOS saves the file to its normal location and the adoption pipeline above picks it up.
The takeover happens only with several displays *and* Screen Recording access
(`CaptureService.shouldTakeOverFullScreenShortcut`); otherwise the keystroke reaches macOS untouched.
Clipy asks for that access at launch, and a short-lived copy of itself (`--screen-recording-status`) re-checks it,
because macOS caches the answer per process.

The `.screenshot` content type is listed under Images and reuses the existing single-file Quick Look preview
pipeline (poster frame for `.mov` with a ▶ badge).

### 6. Settings navigation

The settings window uses direct icon-button navigation (`SettingsCategory`: General / Appearance /
Cat / Privacy / Permissions / Maintenance). Deliberately NOT a SwiftUI `TabView` — on macOS that renders as
an NSToolbar whose labeled items overflow into a ">>" overflow menu ("Navigation Tab Bar").
Buttons switch pages directly; the glass window resizes per page (`SettingsCategory.height`).

`CatMode` decides the cat's pose: `CatMoods` (weighted draw on every panel open, the default), `CatClock` or a fixed one, all pure and tested; `CatRenderer` animates it in a click-through child window.

### 6b. Setup guide (`SetupGuide`)

`SetupGuide` holds the first-launch logic (page order, permission, trying the shortcut) and is unit-tested; `SetupGuideController` owns the window and the cat. While the guide shows, it checks Accessibility every 0.5 s and moves on by itself once granted. On the shortcut page the guide answers the global shortcut instead of the panel. Closed early, it returns at the next launch. It also opens after every new install, including updates: `SettingsStore` remembers the date macOS recorded for the copy of the app the guide was finished in.

### 7. Paste flow (`PasteService`)

```
snapshot clipboard → resolve paste target (ActiveApplicationTracker) →
suppress + write item → verify board contents (file items: requested == on-board) →
record post-write changeCount → CGEvent ⌘V postToPid(pid) →
wait 350 ms → if changeCount still == recorded: suppress + write snapshot back
```

- **Multi-file restores replicate Finder**: one plain `NSPasteboardItem` per file carrying only its `public.file-url` (captured order), plus a pasteboard-level legacy `NSFilenamesPboardType` list with ALL paths in order, plus an UTF-8 path list on item 1. Writing raw items avoids nothing per se — AppKit synthesizes the single-URL `'url '` flavor for any file-url board (Finder copies carry it too) — but the level-API write is required because the item-level API rejects the legacy non-UTI name. A pre-⌘V verification logs `requested / itemsOnPasteboard / fileUrlCountOnBoard` so a degraded restore is visible immediately.
- The **non-activating panel** means the previous app stays frontmost, so the saved PID remains valid even if the user clicks cards.
- The 350 ms restore delay is *not* load-bearing for correctness: before restoring we verify the pasteboard still holds exactly our write (the recorded post-write `changeCount`); if the user copied during the window, restore is skipped (tested). If the payload write itself fails, the snapshot is written back immediately.
- No Accessibility ⇒ graceful fallback: item is copied, a toast explains, nothing crashes. Note: ad-hoc re-signing invalidates a previously granted Accessibility approval — re-tick Clipy after rebuilding.
- Target died mid-flight ⇒ detected via `kill(pid,0)`; fallback to copy.

### 8. Panel (`ClipboardPanelController`)

`NSPanel` with `.borderless + .nonactivatingPanel + .utilityWindow`, `canBecomeKey` override, transparent background, SwiftUI material background clipped to a rounded rect, `.floating` level, `canJoinAllSpaces + fullScreenAuxiliary` (works over full-screen apps). Positioned near the cursor on whichever screen contains the cursor, clamped to the visible frame (menu-bar safe). Fade in 140 ms / out 100 ms. A local `keyDown` monitor routes every key through `PanelKeyboardRouter` (pure, unit-tested): arrows/Enter/Esc/Home/End/PgUp/PgDn, Delete (⌫/⌦) removes the selected entry while a filter is not being edited, `⌘1–9`, bare digits when the search field is not focused — and, crucially, **standard Edit commands**: because the accessory app stays *inactive* while this non-activating panel is key, AppKit never dispatches menu key equivalents, so ⌘C/⌘V/⌘X/⌘A are routed explicitly through `NSApp.sendAction(_, to: nil, _)` onto the search field's native field editor (`paste:`/`copy:`/… selectors). While a query is being typed, ←/→/Home/End become caret movement and ↑/↓ keep navigating results; with an empty query all arrows navigate the grid. ⌘⇧V never matches the router (Shift present) so the Carbon global hotkey stays authoritative. The monitor honors the "consumed" contract exactly (`nil` returned ⇒ event dropped): re-delivering consumed events caused double pastes historically. A global click monitor dismisses on outside clicks; `didResignKey` hides.

### 8b. File previews (`ThumbnailService`)

File clipboard items stay file items (never re-typed as images); their cards show a native Quick Look thumbnail of the first existing referenced file — poster frame for video, first page for PDFs/documents, downsampled bitmap for images/HEIC — generated asynchronously by `QLThumbnailGenerator` inside the actor, never on main. Fallback chain: Quick Look → ImageIO downsample (images) → CGPDF render (PDFs) → nil, which makes the card fall back to its per-file icon list (also used when files are missing). Memory cache (NSCache) plus disk cache keyed `item-uuid + mtime`. Thumbnails load concurrently per panel show via a task group.

### 8c. Clip kinds (`ClipKind`)
`ClipboardContentType` is what the pasteboard held; `ClipKind` is what the tile shows. It is derived at display
time and never stored, so the rules can change without migrating history. Text is tested in order: `ClipColor`,
`RichText.isCode` / `CodeDetector`, `RichText.isFormatted`, plain text. Rules and limits are covered by `ClipKindTests`.

### 9. Concurrency model

`ClipboardStore` and UI are `@MainActor`; `DiskStore` and `ThumbnailService` are actors (all file I/O and image work off main); capture is detached. The package builds in Swift 5 language mode (strict-concurrency-ready structure, but avoids AppKit/Sendable friction).

### 10. Testing harness

Apple's XCTest is not shipped with Command Line Tools, so `Sources/XCTestShim` implements the used subset (`XCTestCase`, assertions, `measure`) with a typed suite-builder. If you move to full Xcode you can port the suites to a real test bundle with minimal changes (the test bodies are plain `async` methods). Run with `swift run ClipyTests [--filter=…]`.

## Testing strategy

- **Unit**: fingerprints/equality, ordering, duplicate promotion, pinning, limits (10/100/1000/unlimited + pinned survival), retention, search, grid navigation math.
- **Persistence**: round-trips, restart simulation (fresh store over same directory), malformed index, missing payloads, deletion, legacy migration, large blobs (>64 KB path).
- **Integration (real NSPasteboard)**: capture of text/image/URL/file/RTF/generic; multi-representation round-trips; monitor-driven flows (two texts → image → URL → file, order asserted); own-write suppression; pause; duplicate promotion live; snapshot/restore semantics for text/image/URL/file; restore-skip when the user copies during the paste window; multi-file selection round-trips (capture order → persisted payload → single multi-item pasteboard write with ordered file URLs + legacy flavors).
- **Keyboard routing**: `PanelKeyboardRouter` table tests — Edit commands only while focused, ⌘⇧V never intercepted, digits jump-vs-type, arrows caret-vs-grid.
- **Thumbnails**: real generated fixtures (PNG/JPEG/HEIC/PDF/H.264 MOV) through the Quick Look pipeline; missing-file and unsupported-type fallbacks; item-level generation + disk cache keying.
- **Screenshot integration**: managed-folder path/creation/idempotency, collision-free naming, candidate classification (English + localized date-pattern + custom prefix + designated-folder fallback + rejections), watched-directory resolution & dedup, `com.apple.screencapture` location reading, end-to-end ownership (move → file-url clipboard write with NO media payload → exactly one `.screenshot` history item), rapid-capture uniqueness, Finder-copy dedup promotion, category filtering, missing/renamed capture resilience, tag-color distinctness, exact status-menu structure.
- **Performance/stress**: 1,000 text records (~0.7 s), search over 1,000 items (µs-scale), 2,000 records with churn + limit, 700 mixed items, 400×400 thumbnail generation, `measure`d real-pasteboard capture.

## Performance notes

- Idle: ~0.0–0.1 % CPU, ~27–57 MB RSS (grows with visible thumbnails only; full images stay on disk).
- Thumbnails: `CGImageSourceCreateThumbnailAtIndex` down-sampling (never full decode), NSCache (300 items / 64 MB) + disk cache.
- Grid: `LazyVGrid`; only visible cards instantiate.
- Search: linear scan over precomputed lowercase `searchText` — µs per query at 1,000 items; index if histories grow to ~10⁵.
- Persistence: debounced atomic index writes; payloads written once at capture.

## Extension points (designed-for, not yet built)

- **Sensitive-content protection**: `monitor.excludedBundleIDs` already exists (UI in Privacy settings); natural additions are per-app pause, OTP/password regex expiry.
- **URL metadata**: `PreviewService` slot is offline-only today; an optional, non-blocking metadata fetcher could slot into card rendering.
- **iCloud-free sync**: none, by design.
- **Rich text preview rendering**: payloads already keep RTF/HTML; cards currently show the plain-text projection.

## Debugging

- Logs: `log stream --info --debug --predicate 'subsystem == "com.clipy.app"'` (categories: clipboard, store, paste, hotkey, ui). Content is never logged.
- `clipy://toggle` / `clipy://settings` / `clipy://guide` URL schemes (handy for scripting and UI verification).
- `scripts/make-icons.sh` regenerates the light/dark icon from `Resources/Logo/` (needs Xcode; the results are committed).

## Storage

All data stays on this Mac under:

```
~/Library/Application Support/Clipy/
```

| Path | What’s inside |
|---|---|
| `index.json` | Small metadata index `{version, savedAt, items[]}` — written atomically (tmp → `rename(2)`), debounced 400 ms, flushed on quit. |
| `items/<uuid>/payload.json` | Per-item representations (text, RTF/HTML, URL, image data, file paths, generic entries). Blobs >64 KB go to `blob-N.bin` so JSON stays small. |
| `thumbs/<uuid>.png` | Image thumbnails; file previews are `thumbs/<uuid>-<mtime>.png` (keyed by item + source-file modification time, generated lazily via Quick Look off-main). |
| `~/Pictures/Clipy/Screenshots/` | Managed screenshots/recordings adopted from the system save location (collision-free Finder-style “ 2”, “ 3” suffixes). |

On load: malformed `index.json` is preserved and history starts empty (never destroys user data); entries with missing payloads are dropped; orphaned files are cleaned. Legacy bare-array indexes are migrated to v1 format.

To reset: Settings → Maintenance → Clear, or quit Clipy and delete `~/Library/Application Support/Clipy/`.

## Building the DMG

Run the tests with `swift run ClipyTests`, or `swift run ClipyTests --filter=search` for a subset. `./scripts/build-app.sh release 2.1.0` builds `build/Clipy.app` with an explicit version.

> **Note for rebuilds:** `build-app.sh` signs with this Mac's Developer ID certificate if there is one, so permissions survive rebuilds. Without one it signs ad-hoc, and you must remove and re-add Clipy in System Settings → Accessibility after each rebuild.

For maintainers — produce a distributable disk image:

```bash
./scripts/release.sh          # → build/Clipy.dmg (version 2.1.0, build = git rev count)
./scripts/release.sh 1.2.0    # → build/Clipy.dmg with CFBundleShortVersionString=1.2.0
./scripts/build-dmg.sh        # alias for release.sh
```

What it does:

1. Resolves the repository root robustly.

2. Builds Clipy in release mode (`swift build -c release --product Clipy`).

3. Assembles `build/Clipy.app` (writes `Info.plist`, `PkgInfo`, copies binary & `AppIcon.icns`, `codesign`).

4. Validates the bundle (`codesign --verify`, `spctl` informational).

5. Stages `Clipy.app`, the `Applications → /Applications` symlink and the window picture in a temp directory.

6. Creates a writable disk image, has Finder arrange its window (`scripts/arrange-installer.applescript`; your terminal needs permission to control Finder), then compresses it to `build/Clipy.dmg`.

7. Verifies the DMG (`hdiutil imageinfo`, mount + check contents, `readlink`).

8. Keeps a persistent staging copy at `build/dmg/` for inspection.

Output is always `build/Clipy.dmg`. The script uses only macOS built-ins (`swift`, `hdiutil`, `ditto`, `codesign`, `spctl`, `ln`, `cp`, `mktemp`) and fails cleanly on error (`set -euo pipefail`).

The window picture comes from `Resources/Installer/background.html`; after changing it, run `./scripts/make-installer-background.sh`.

## README images

`docs/images/` holds the pictures in the README. They show the real app with sample clips, placed on artwork; the installer and the two-display picture are drawn. Never use a real history for these.

## Website

`website/` is the Clipy site: plain HTML, CSS and JavaScript with no build step. Open `website/index.html` to preview it, or upload the folder to any static host.

## Known Limitations

- **Not notarized** — macOS stops the first launch; use System Settings → Privacy & Security → Open Anyway. Accessibility grants don’t survive ad-hoc rebuilds.

- **Accessibility required** for automatic `⌘V` paste; without it Clipy falls back to copy-only with a toast.

- **Paste into password-secured fields** (e.g. terminals with “secure keyboard entry”) is blocked by macOS by design.

- **Very large items** (>20 MB payload / >5 MB text) are skipped rather than stored.

- **URL titles** are not fetched from the network (offline-first); cards show domain/path.

- **Multi-display** positioning follows the mouse cursor; verified on single display and by code review for multi-display geometry.

- **Promised pasteboard data** (lazy drag promises) is not captured — only realized content.

## Manual Verification

Automated tests cover the core; these need a human:

1. Launch `build/Clipy.app` → menu bar icon appears.

2. Copy text → `⌘⇧V` → panel near cursor.

3. Arrows + Enter → text pastes; clipboard afterwards holds what was there before.

4. Copy image → `⌘⇧V` → thumbnail → Enter → image pastes.

5. Copy file in Finder → `⌘⇧V` → file card → Enter → Finder duplicates the file.

6. Quit & relaunch → history intact.

7. Settings → change shortcut → works; revert.

8. Remove Accessibility → select item → toast explains fallback; re-grant → paste works.
