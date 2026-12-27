# Clipy

A native macOS clipboard manager. Menu-bar app that keeps clipboard history locally and lets you quickly search and paste previous items.

```
Copy anything  →  press ⌘⇧V anywhere  →  pick an item  →  it pastes instantly,
and your previous clipboard is restored afterwards.
```

![platform](https://img.shields.io/badge/platform-macOS%2013%2B-black) ![Swift](https://img.shields.io/badge/swift-5.9%2B-orange)

## Download

For most users, download the latest DMG — no Xcode or command-line tools needed.

**[Download Clipy.dmg](https://github.com/nurul-hasan27/Clipy/releases/latest/download/Clipy.dmg)** 

Or grab it from **Releases** on GitHub: `https://github.com/nurul-hasan27/Clipy/releases`

Install:

1. Download `Clipy.dmg`.
2. Double-click `Clipy.dmg` to open it.
3. Drag `Clipy.app` to `Applications`.
4. Launch `Clipy` from `Applications` (or Spotlight).
5. Follow the setup guide, which opens after every new install: it explains privacy, helps you allow pasting (Accessibility), and lets you try `⌘⇧V`. To see it again, run `open clipy://guide`.


> **macOS stops Clipy?** This build isn't notarized yet, so Apple hasn't checked it. Open Clipy once and close the warning, then go to **System Settings → Privacy & Security**, scroll down and choose **Open Anyway**. No such button? Open Clipy again first; it goes away after about an hour. Clipy needs a Mac with Apple silicon.

## Features

- **Automatic clipboard history** — every change is captured: plain text, rich text (RTF/HTML with plain-text fallback), URLs, images, copied files/folders, screenshots/screen recordings, and generic pasteboard data.
- **Clip types at a glance** — each tile is tinted and labelled Text, Rich text, Link, Image, Screenshot, File, Code or Colour. Colour: the whole clip is a colour value. Code: marked as code by the web page, copied from a terminal or editor, or reads like code. Rich text: formatting varies within the clip. Detection runs on your Mac.

- **Text** — UTF-8/UTF-16, CR normalization; URLs typed as bare text are recognized as links.

- **Rich text** — RTF and HTML preserved alongside plain text.

- **URLs** — `public.url` and single bare URLs, preview shows domain/path (no network fetch).

- **Images** — PNG/JPEG/TIFF via `CGImageSource` (pixel size without full decode), thumbnails generated off-main.

- **Copied files/folders** — multi-file copies via `public.file-url`, Finder-compatible (`NSFilenamesPboardType`), Quick Look thumbnails.

- **Screenshots & recordings** — native `⌘⇧4`/`⌘⇧5` captures adopted into `~/Pictures/Clipy/Screenshots` (file-reference only, dedicated filter). `⌘⇧3` now shows the native corner preview too: drag it anywhere, or leave it and it is saved like the others.
- **Search** — instant, case-insensitive across text, URLs, filenames and source apps.

- **Filtering** — tabs for All / Text / Links / Images / Files / Pinned. Screenshots are under Images.
- **Duplicate handling** — same content promotes the existing entry (fingerprint via SHA-256) instead of duplicating.

- **Pinning** — pinned items are never removed by history limits or retention.

- **Persistence** — history survives restarts/reboots (atomic, debounced writes).

- **Global keyboard shortcut** — `⌘⇧V` (configurable) opens a floating, Spotlight-style `NSPanel` near your cursor on the active display.

- **Instant paste** — snapshot clipboard → write item → `CGEvent` `⌘V` to the previous app → restore snapshot after 350 ms.

- **Clipboard restoration** — your previous clipboard is restored after pasting; skipped if you copy something else mid-paste.

- **Menu bar app** — no Dock icon (`LSUIElement`); open, pause, clear, configure and quit from the status item.

- **Local-first privacy** — no network, no accounts, everything stays on this Mac.

## How to Use

```
Copy something
  ↓
Press ⌘⇧V
  ↓
Select an item (arrows / click / 1-9 / type to search)
  ↓
Clipy pastes it into the app you were using
  ↓
Previous clipboard is restored
```

- **Search** — just type in the panel; results filter instantly. Press `Esc` to clear.

- **Filters** — click `Text` / `Links` / `Images` / `Files` / `Pinned`, or combine with search. Every tab shows the newest first.

- **Pin** — hover a card → pin icon. An outlined pin pins; pinned cards always show a filled one, which unpins; pinning never moves a clip. The `Pinned` tab lists them all, and they survive limits.

- **Delete** — select a card → `⌫`/`⌦` removes it (when search is not focused).

- **Pause** — Settings → Privacy → turn off *Save what I copy*; nothing you copy is recorded until you turn it back on.

- **Clear** — Settings → Maintenance → Clear History.

- **Cat** — Settings → Cat: choose its colour, let its mood be random on every open (default), follow the time of day or stay the same, or hide it.
- **Settings** — menu bar → *Settings*, `⌘,` in the panel (or `clipy://settings`) to change hotkey, appearance, limits, exclusions, retention.

- **Change shortcut** — Settings → General → Global shortcut, press new combination.

## Permissions

| Permission | Required for | If denied |
|---|---|---|
| **Accessibility** | Sending the synthetic `⌘V` that pastes into your apps (and, with several displays, letting `⌘⇧3` capture only the one in use via `CGEventTap`). | Selecting an item still **copies** it to the clipboard; Clipy shows a hint toast. Grant in **System Settings → Privacy & Security → Accessibility** (or via the in-app button). |
| **Screen Recording** | Optional. With several displays, lets `⌘⇧3` capture only the one you're using. Not needed for clipboard history. | `⌘⇧3` works the normal macOS way (one shot per display), still with the corner preview. |
| **Full Disk Access** | *Not required by Clipy.* | — |

> **Note for rebuilds:** `build-app.sh` signs with this Mac's Developer ID certificate if there is one, so permissions survive rebuilds. Without one it signs ad-hoc, and you must remove and re-add Clipy in System Settings → Accessibility after each rebuild.

## Privacy

Clipboard contents are extremely sensitive. Clipy is built so that it *cannot* leak:

- **No network access.** No analytics, no telemetry, no accounts, no cloud sync. You can verify: search the sources for `URLSession` — there are none; the binary links no networking code path.

- **No content logging.** Logs record only type names and byte sizes (e.g. `type=image types=1 bytes=20481`), never content. View with `log stream --predicate 'subsystem == "com.clipy.app"'`.

- **Local storage only.** Everything lives in `~/Library/Application Support/Clipy/` (see Storage).

- **Optional app exclusions.** Settings → Privacy → Exclude apps (e.g. password managers) from capture.

- **Pause anytime.** Settings → Privacy → *Save what I copy* stops recording instantly.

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

## Requirements

- **macOS 13 Ventura** or newer — built and tested on **macOS 26** (Apple Silicon). `LSMinimumSystemVersion` is `13.0`.

- **Apple Silicon (arm64)** — current release builds are `arm64` only (verified via `file`/`lipo -info`). Intel is not included. A Universal binary is possible without code changes (`swift build --arch arm64 --arch x86_64`) but is not shipped by default.

- No third-party dependencies — only system frameworks (AppKit, SwiftUI, Carbon, CoreGraphics, ImageIO, ServiceManagement, CryptoKit).

## Installation for Developers

```bash
git clone https://github.com/YOUR_USERNAME/Clipy.git
cd Clipy
./scripts/run.sh            # build release, assemble build/Clipy.app, launch
```

Or step by step:

```bash
swift build                 # debug build
./scripts/build-app.sh      # assemble build/Clipy.app (signed)
./scripts/build-app.sh release 2.1.0   # with explicit version
open build/Clipy.app
```

Scripts are portable — they resolve the repository root via `BASH_SOURCE` and work from any working directory:

```bash
./scripts/run.sh
/some/path/Clipy/scripts/run.sh
```

Tests:

```bash
swift run ClipyTests                        # full suite
swift run ClipyTests --filter=search        # subset
```

## Building the DMG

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

## Website

`website/` is the Clipy site: plain HTML, CSS and JavaScript with no build step. Open `website/index.html` to preview it, or upload the folder to any static host.

## Technical Overview

- **Clipboard monitoring** — `ClipboardMonitor` polls `NSPasteboard.changeCount` every 0.5 s (single Mach call, ~0% CPU). Captures run detached; thread-safe pasteboard.

- **Pasteboard classification** — `ClipboardCapture` in order: file URLs → images (PNG/JPEG/TIFF) → URLs → rich text (RTF/HTML) → plain text → generic (excludes `dyn.*`).

- **Local persistence** — `DiskStore` (actor, all I/O) + `ClipboardStore` (`@MainActor` history) with atomic index, per-item payloads, thumbnail disk cache.

- **Search/index** — `ClipboardStore.searchItems` linear scan over precomputed lowercase `searchText`; filter by category; µs-scale at 1k items.

- **Global shortcut** — `GlobalHotkeyManager` via Carbon `RegisterEventHotKey` (`⌘⇧V`), `CGEventTap` for `⌘⇧3` suppression.

- **Floating NSPanel** — borderless, non-activating, `canBecomeKey`, vibrant material, rounded, shadowed, `.floating`/`fullScreenAuxiliary`, positioned near cursor, `PanelKeyboardRouter` (pure, tested).

- **Paste mechanism** — `PasteService`: snapshot → `ClipboardWriter` → `CGEvent` `⌘V` post to `pid` → 350 ms → restore snapshot if `changeCount` unchanged; own writes suppressed.

- **Clipboard restoration** — replicates Finder parity for multi-file restores (`public.file-url` + legacy `NSFilenamesPboardType`); skips restore if user copied mid-window.

- **Menu bar integration** — `MenuBarController` (status item), `SettingsStore`, `ActiveApplicationTracker`, `CaptureService` (vnode `DispatchSource` for screenshots), `ThumbnailService` (actor, `QLThumbnailGenerator`).


See `DEVELOPMENT.md` for full architecture and decisions.


## Known Limitations

- **Ad-hoc / non-notarized** — Gatekeeper shows a warning on first launch; use Right-click → Open. Accessibility grants don’t survive ad-hoc rebuilds.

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


---

See `DEVELOPMENT.md` for architecture, design decisions, persistence format, and debugging tips.
