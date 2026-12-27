<p align="center">
  <img src="docs/images/banner.webp" alt="Clipy, the clipboard macOS forgot to build. The panel shows recent clips as coloured tiles, with a black cat stretching on top." width="100%">
</p>

<p align="center">
  <a href="https://github.com/nurul-hasan27/Clipy/releases/latest/download/Clipy.dmg"><img src="https://img.shields.io/badge/Download_for_Mac-0A6FE8?style=for-the-badge&logo=apple&logoColor=white" alt="Download for Mac"></a>
  <a href="https://clipy-lac.vercel.app/"><img src="https://img.shields.io/badge/Website-F59A2E?style=for-the-badge" alt="Website"></a>
</p>

<p align="center">Free · macOS 13 or later · Apple silicon (M1 or newer)</p>

**Clipy remembers everything you copy.** Press `⌘⇧V` in any app, click a clip, and it's pasted. What you had copied before is put back.

## Set it up

<img src="docs/images/setup.webp" alt="Three steps: drag Clipy into Applications, follow the setup guide, then press Command Shift V." width="100%">

<details>
<summary><b>Mac won't open Clipy?</b></summary>
<br>

This build isn't notarized yet, so Apple hasn't checked it and macOS may stop it the first time.

1. Open Clipy once, then close the warning.
2. Open **System Settings → Privacy & Security**.
3. Scroll down and choose **Open Anyway** for Clipy.

No **Open Anyway** button? Open Clipy again first. The button goes away after about an hour.
</details>

## Use it

<img src="docs/images/find.webp" alt="Clipy in dark mode, showing the Pinned tab with seven pinned clips." width="100%">

| Press | To |
|---|---|
| `⌘⇧V` | Open Clipy |
| Arrows, then `↩` | Choose a clip and paste it |
| `⌘1` to `⌘9` | Select one of the first nine clips |
| `⌫` | Delete the selected clip |
| `⌘,` | Open Settings |

Text, links, images, files, code and colours each get their own look, and the newest clip is always first.

<img src="docs/images/screenshots.webp" alt="Two displays. Only the one in use is captured, with a preview in its corner." width="100%">

Your screenshots and recordings join your clips too, saved in `Pictures/Clipy/Screenshots`.

<img src="docs/images/cats.webp" alt="The Clipy cat in six moods: stretching, playful, washing, relaxing, drowsy and sleeping." width="100%">

Prefer one mood, or no cat? Choose in **Settings → Cat**.

## Private by design

- **Stays on your Mac.** Clipy never goes online. No account, no cloud, no tracking.
- **You decide what's saved.** Skip apps such as your password manager, or pause saving, in **Settings → Privacy**.
- **Two permissions.** *Accessibility* lets Clipy paste for you. *Screen Recording* is optional, for capturing one display with `⌘⇧3`.

## Build it yourself

```bash
git clone https://github.com/nurul-hasan27/Clipy.git
cd Clipy
./scripts/run.sh
```

How it works, tests and releases: [DEVELOPMENT.md](DEVELOPMENT.md)
