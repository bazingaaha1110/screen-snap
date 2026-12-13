# screen-snap

[简体中文](README.zh-CN.md)

![macOS 14.0+](https://img.shields.io/badge/macOS-14.0%2B-263445)
![Swift 6](https://img.shields.io/badge/Swift-6-E65B36)
![Zero Dependencies](https://img.shields.io/badge/Zero_Dependencies-26785A)
![MIT License](https://img.shields.io/badge/MIT_License-466AA6)

**v1.0.0** is the first public release of screen-snap, a native screenshot and annotation app for **macOS 14.0 and later**. Capture a window or region, mark it up, and refine it for sharing. Image editing, OCR, and capture history all run locally. Released under the [MIT License](LICENSE).

![Refine & Beautify Editor](docs/images/beautify-editor.png)

## Showcase

<table>
  <tr>
    <td width="50%" valign="top"><img src="docs/images/capture-overlay.png" alt="Capture selection with editable annotations and a floating toolbar"><br><strong>Smart capture.</strong> Annotate and redact inside the selection.</td>
    <td width="50%" valign="top"><img src="docs/images/ocr-result.png" alt="Offline OCR result with editable text and paragraph controls"><br><strong>Offline OCR.</strong> Review structured text before copying.</td>
  </tr>
  <tr>
    <td valign="top"><img src="docs/images/history-browser.png" alt="Capture History with thumbnails and a detail inspector"><br><strong>Capture History.</strong> Browse and reuse recent captures.</td>
    <td valign="top"><img src="docs/images/settings-general.png" alt="General settings with native toolbar tabs and Screen Recording status"><br><strong>Settings.</strong> Find capture and permission controls in General.</td>
  </tr>
</table>

## Features

- **Smart capture.** Click a highlighted window to isolate it with transparent rounded corners, drag to select a region, or press `⌘A` for the display under the pointer. The crosshair and pixel magnifier show HEX and RGB values. Press `C` before selecting to copy HEX.
- **11 editable annotation tools.** Add rectangles, ellipses, lines, arrows, freehand strokes, highlights, numbered steps, or inline text with CJK input method support. The grouped redaction tools provide rectangular mosaic, brush mosaic, and Gaussian blur. Move, resize, restyle, or delete annotations and undo or redo up to 100 steps.
- **Refine & Beautify.** Keep vector annotations editable on a raised artboard against a recessed studio stage. Adjust padding, corner radius, shadow, and aspect ratio. Choose from nine built-in backgrounds, set a custom color, or import images in the multi-select file picker or by dragging them from Finder. Imported presets persist across launches, normalize EXIF orientation, and deduplicate by SHA-256. Remove a preset with its hover button or context menu.
- **Canvas zoom and pan.** Pinch on the trackpad, double-tap with two fingers for smart zoom, or hold `⌘` or `⌥` while scrolling to zoom around the pointer. Pan with `Space` + drag or middle-mouse drag. The editor displays the current zoom percentage and supports `⌘9` to fit and `⌘0` for 100%.
- **Structured offline OCR.** Apple Vision recognizes English, Simplified Chinese, and Traditional Chinese. Edit the text in a compact Liquid Glass window, switch between keeping line breaks and merging paragraphs, and expand the source preview. Copy a selection or the full result when ready. OCR leaves the clipboard untouched until you copy.
- **Floating Pins and export.** Pin several captures in independent windows with zoom and opacity controls. `PinZoomPolicy` caps zoom based on image size and the display. Quick Save and Save As support PNG and JPEG, and the rendering pipeline preserves Display P3 with incremental caching for large captures.
- **Local Capture History.** Open History with `⌘Y` to browse thumbnails and details, copy, save, pin, run OCR, or reopen an image in Refine & Beautify. SHA-256 deduplication keeps one copy of matching final PNGs. Redactions are flattened and irreversible in stored captures. Single-item deletion asks for confirmation. Set retention by count and age (50 items and 30 days by default), pause recording, or clear history in Settings.
- **Native controls.** On macOS 26, floating toolbars, the OCR result window, and other controls use Liquid Glass. macOS 14–15 use system materials. The status bar menu has four items (Capture, History, Settings, and Quit) and adds **Close All Pins** when pins are open. The native Settings toolbar has three grouped tabs, **General**, **Shortcuts**, and **Export & History**. Press `?` for the shortcuts cheat sheet, hover for instant tooltips, and use Launch at Login in General, powered by `SMAppService`.

## Installation

1. In this repository’s **Releases** tab, download the Universal DMG, ZIP, and `SHA256SUMS.txt` to the same folder. Both app archives support Apple silicon (`arm64`) and Intel (`x86_64`). From the download folder, verify both files.

   ```sh
   shasum -a 256 -c SHA256SUMS.txt
   ```

2. Open the DMG or extract the ZIP, drag `screen-snap.app` into **Applications**, and open the app from there. It appears in the menu bar.
3. If Gatekeeper blocks a verified, trusted ad-hoc build, go to **System Settings → Privacy & Security → Open Anyway** after the first launch attempt, then confirm **Open**. You can also clear extended attributes, including quarantine, on that app bundle with the command below. [Apple’s Gatekeeper guide](https://support.apple.com/en-us/102445)

   ```sh
   xattr -cr "/Applications/screen-snap.app"
   ```

4. Allow screen-snap in **System Settings → Privacy & Security → Screen Recording** (called **Screen & System Audio Recording** on newer macOS versions). Select **Restart & Check** in the app’s prompt or Settings, or quit and reopen the app. [Apple’s Screen Recording guide](https://support.apple.com/guide/mac-help/control-access-screen-system-audio-recording-mchld6aa7d23/27/mac/27)

If capture fails after replacing an ad-hoc build, quit the app, reset its Screen Recording authorization, then reopen, grant permission, and restart. Substitute your bundle ID if you changed it.

```sh
tccutil reset ScreenCapture io.github.screen-snap.app
```

You can also [build and package from source](#build-and-package-from-source).

## Quick start

Press `⌃⌘C`, the default global capture shortcut. Click a highlighted window or drag a region, then annotate, press `E` to open Refine & Beautify, or press `Return` to copy the capture.

| Shortcut | Action |
| --- | --- |
| `⌘A` | Select the display under the pointer |
| Arrow keys / `⇧` + arrow keys | Move / resize the selection in one-point steps |
| `C` before selecting | Copy the magnifier’s HEX value |
| `⌘Return` while editing an annotation | Commit inline text |
| `⌘Z` / `⇧⌘Z` | Undo / redo |
| `⇧⌘O` / `⇧⌘P` | Run OCR / pin to screen |
| `⌘S` / `⇧⌘S` | Quick Save / Save As |
| `⌘+` / `⌘−` | Zoom in / out in Refine & Beautify |
| `⌘0` / `⌘9` | Set canvas zoom to 100% / fit the canvas |
| `Space` + drag | Pan the zoomed canvas |
| `⌘Y` | Open Capture History (an optional global shortcut is available in Settings) |
| `?` | Toggle the shortcuts cheat sheet |

## Privacy and permissions

The app makes zero network requests, uploads zero data to the cloud, and collects zero telemetry. Screen Recording is the sole macOS permission screen-snap requests.

- `~/Library/Application Support/io.github.screen-snap.app/History/` stores only final copied or saved PNGs and their derived thumbnails. The directory uses `0700` permissions and files use `0600`. Time Machine backup exclusion is enabled. Settings lets you adjust automatic pruning, pause recording, or permanently clear history.
- `~/Library/Application Support/io.github.screen-snap.app/BeautifyPresets/` stores imported background images and thumbnails with `0700` directory and `0600` file permissions. Remove individual images anytime from the Presets grid.

Read the [security policy](SECURITY.md) for storage and disclosure details.

## Build and package from source

Use Xcode 16 or later with Swift 6. Run the following from the repository root. Xcode 26 and the macOS 26 SDK enable native Liquid Glass and the centered, shadow-free single-window capture path.

```sh
swift test
zsh scripts/build-app.sh
open "$HOME/Library/Developer/screen-snap/build/screen-snap.app"
```

The default build is an ad-hoc signed Release app. Set `SCREENSNAP_CONFIGURATION=debug` for Debug, `SCREENSNAP_BUILD_DIR` to change the output directory, or `SCREENSNAP_BUNDLE_ID` to change the bundle identifier. Using a consistent signing identity and bundle ID helps preserve Screen Recording authorization. Pass `--auto-sign` to use the only eligible Apple Development or Developer ID Application identity in your keychain, or set `SCREENSNAP_SIGNING_IDENTITY` explicitly.

```sh
SCREENSNAP_UNIVERSAL=1 zsh scripts/package-release.sh
```

This creates a Universal app, DMG, ZIP, and `SHA256SUMS.txt` in the build directory. Omit `SCREENSNAP_UNIVERSAL=1` to package only the build machine’s architecture.

To notarize, set `SCREENSNAP_SIGNING_IDENTITY` to a Developer ID Application identity and `SCREENSNAP_NOTARY_PROFILE` to a profile created with `xcrun notarytool store-credentials`. If the profile is in a custom keychain, set `SCREENSNAP_NOTARY_KEYCHAIN` to its path. The packaging script staples tickets to the app and DMG and includes the stapled app in the ZIP. [Apple’s notarization guide](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution/)

## Architecture

| SwiftPM target | Responsibilities |
| --- | --- |
| `ScreenSnapCore` | Capture and annotation geometry, Display P3 composition and incremental rendering with `LayeredCanvasRenderer`, `BeautifyComposer`, `BeautifyZoomPolicy`, local `BeautifyImagePresetStore` and `CaptureHistoryStore`, structured OCR, `PinZoomPolicy`, and ImageIO encoding. |
| `ScreenSnap` | Native AppKit and SwiftUI interface, capture and export coordination, Screen Recording permissions, `DesignSystem`, editor, OCR and history windows, floating Pins, shortcuts, Settings, and localization. |

## Verification and compatibility

| Coverage | v1.0.0 status |
| --- | --- |
| SwiftPM | 88 unit tests covering capture, annotations, rendering, history, OCR, presets, and zoom policies |
| Localization | 343 matching English and Simplified Chinese keys with format-specifier parity |
| macOS 26 on Apple silicon | Native Liquid Glass verified on a built-in Retina display. Synthetic window checks cover English Light and Simplified Chinese Dark. |
| macOS 14–15 material fallback | Release build checked with `-DSCREENSNAP_LEGACY_GLASS -warnings-as-errors`. GitHub Actions CI uses `macos-15`. |
| Multi-display capture | Mixed-scale geometry covered by synthetic display tests |
| Universal distribution | The Release workflow checks `arm64` and `x86_64`, the app signature, the DMG, and archive checksums. |

Community testing is welcome on Intel Macs, physical macOS 14–15 systems, and external mixed-scale displays.

## Roadmap

- Long screenshots with live stitching while you scroll.
- Region and window recording to MP4 and GIF, with optional system audio for video.

See the [changelog](CHANGELOG.md), [contributing guide](CONTRIBUTING.md), [code of conduct](CODE_OF_CONDUCT.md), and [security policy](SECURITY.md).
