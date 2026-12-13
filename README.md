# screen-snap

[简体中文](README.zh-CN.md)

![macOS 14.0+](https://img.shields.io/badge/macOS-14.0%2B-263445)
![Swift 6](https://img.shields.io/badge/Swift-6-E65B36)
![Zero Dependencies](https://img.shields.io/badge/Zero_Dependencies-26785A)
![MIT License](https://img.shields.io/badge/MIT_License-466AA6)

A fast, native screenshot, annotation, beautify studio, and offline OCR app for **macOS 14.0+**. Pure Swift, zero dependencies, 100% local.

![Refine & Beautify Studio](docs/images/beautify-editor.png)

## Features

- **Smart Capture** — Click a window (transparent rounded corners), drag a region, or press `⌘A` for the active display. Live pixel magnifier with HEX/RGB (`C` to copy).
- **11 Editable Annotations** — Shapes, arrows, freehand, highlighter, step counters, CJK inline text, plus rectangular mosaic, brush mosaic, and Gaussian blur (100-step undo/redo).
- **Refine & Beautify** — Adjustable padding, radius, shadow, and aspect ratio over 9 built-in backgrounds, custom colors, or imported images. Smooth pinch/scroll zoom and `Space` + drag pan.
- **Offline OCR** — On-device Apple Vision recognition (English, Simplified & Traditional Chinese) with editable text, paragraph merging, and source preview.
- **Floating Pins & Local History** — Pin multiple captures on screen with zoom and opacity controls; browse, copy, OCR, or re-edit recent captures (`⌘Y`).
- **Native macOS UI** — Liquid Glass on macOS 26, system materials on macOS 14–15, Display P3 color retention, and zero third-party dependencies.

## Screenshots

<table>
  <tr>
    <td width="50%" valign="top"><img src="docs/images/capture-overlay.png" alt="Smart capture overlay"><br><strong>Capture & Annotate</strong></td>
    <td width="50%" valign="top"><img src="docs/images/ocr-result.png" alt="Offline OCR result window"><br><strong>Offline OCR</strong></td>
  </tr>
  <tr>
    <td valign="top"><img src="docs/images/history-browser.png" alt="Local capture history"><br><strong>Capture History</strong></td>
    <td valign="top"><img src="docs/images/settings-general.png" alt="General settings"><br><strong>Native Settings</strong></td>
  </tr>
</table>

## Install

1. Download the Universal **DMG** or **ZIP** (`arm64` + `x86_64`) from [Releases](https://github.com/bazingaaha1110/screen-snap/releases/latest).
2. Drag `screen-snap.app` into **Applications** and open it from the menu bar.
3. Grant **Screen Recording** permission in **System Settings → Privacy & Security → Screen Recording**, then click **Restart & Check**.

<details>
<summary>Verify checksum & Gatekeeper note (ad-hoc build)</summary>

Download `SHA256SUMS.txt` alongside the archive and verify:

```sh
shasum -a 256 -c SHA256SUMS.txt
```

If Gatekeeper warns on first launch, open **System Settings → Privacy & Security → Open Anyway** ([Apple guide](https://support.apple.com/en-us/102445)), or clear quarantine on the verified bundle:

```sh
xattr -cr "/Applications/screen-snap.app"
```

If capture stops working after replacing an ad-hoc build, reset the permission and relaunch:

```sh
tccutil reset ScreenCapture io.github.screen-snap.app
```

</details>

## Shortcuts

Default global capture shortcut: `⌃⌘C` (customizable in Settings). Press `?` inside the overlay for the full cheat sheet.

| Shortcut | Action |
| --- | --- |
| `⌃⌘C` | Start capture |
| `⌘A` / `C` | Select active display / copy HEX color before selecting |
| `Return` / `E` | Copy capture / open Refine & Beautify |
| `⇧⌘O` / `⇧⌘P` | Run offline OCR / pin to screen |
| `⌘S` / `⇧⌘S` | Quick Save / Save As (PNG or JPEG) |
| `⌘Z` / `⇧⌘Z` | Undo / redo annotation |
| `⌘+` / `⌘−` / `⌘9` / `⌘0` | Zoom in / out / fit / 100% (`Space` + drag to pan) |
| `⌘Y` | Open Capture History |

## Privacy & Permissions

- **100% offline** — Zero network requests, zero telemetry, zero cloud sync.
- **Single permission** — Only requests **Screen Recording**.
- **Private local storage** — Stored under `~/Library/Application Support/io.github.screen-snap.app/` with `0700` directories and `0600` files:
  - `History/` — Final copied/saved PNGs (Time Machine excluded; configurable retention or pause/clear in Settings).
  - `BeautifyPresets/` — User-imported background images (removable anytime).

## Build from Source

Requires Xcode 16+ and Swift 6 (Xcode 26 / macOS 26 SDK enables native Liquid Glass).

```sh
swift test
zsh scripts/build-app.sh
open "$HOME/Library/Developer/screen-snap/build/screen-snap.app"
```

<details>
<summary>Universal DMG/ZIP packaging & optional Apple notarization</summary>

```sh
SCREENSNAP_UNIVERSAL=1 zsh scripts/package-release.sh
```

Set `SCREENSNAP_SIGNING_IDENTITY` (Developer ID Application), `SCREENSNAP_NOTARY_PROFILE`, and optionally `SCREENSNAP_NOTARY_KEYCHAIN` to sign, notarize, and staple the app and DMG.

</details>

---

[Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Code of Conduct](CODE_OF_CONDUCT.md) · [Security](SECURITY.md) · [MIT License](LICENSE)
