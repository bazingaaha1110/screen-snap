# Changelog

All notable changes to `screen-snap` are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.1] - 2026-12-19

### Added

- **Live text border dragging.** Move active inline text annotations by dragging their outer border (with zoom-aware hit area, hand cursors, and CJK IME marked-text protection). Pressing `Esc` rolls back both text and position changes; `⌘↩` commits in a single undo step.
- **Direct selection of previous annotations.** Click or hover any existing annotation—text, shapes, strokes, step counters, or redactions—even while a drawing tool is active, to select, move, resize, or double-click text to edit without switching back to `Select / Edit (V)`. Empty-space clicks continue drawing with the active tool.
- **Keyboard nudge, duplicate, and layer order.** Nudge selected annotations by `1 pt` with arrow keys or `10 pt` with `⇧`/`⌥` + arrows in both Capture Overlay and Refine & Beautify (preserving selection nudging when no annotation is selected). Duplicate with `⌘D` (auto-incrementing step counters and clamping inside bounds), reorder layers across all 11 annotation types with `⌘]` / `⌘[` / `⇧⌘]` / `⇧⌘[`, or use the new right-click context menu. Updated the `?` shortcuts overlay and EN/ZH localization (353 keys).

### Fixed

- Clicking outside an active text editor now commits the text cleanly without passing the click through to create a new box or drag the selection.
- Newly created annotations (including text and step counters) are now automatically selected while keeping the current tool active for continuous drawing.
- Edge resize handles and dashed selection frames are no longer clipped by the Capture Overlay selection rect or the Refine & Beautify foreground rounded corner/output frame.
- Hit testing now respects `tolerance` for text, step counters, filled shapes, and solid redaction areas, and both canvases accurately sync `InlineTextEditor` border/I-Beam cursors.

## [1.0.0] - 2026-12-12

First public release of screen-snap for macOS 14.0 and later under the MIT License.

### Added

- **Smart capture.** Isolate a window with transparent rounded corners, drag to capture a region, or select the display under the pointer with `⌘A`. The pixel magnifier shows HEX and RGB values. Press `C` to copy HEX before selecting.
- **11 editable annotation tools.** Draw shapes, lines, arrows, freehand strokes, highlights, numbered steps, and inline text with CJK input method support. Redaction groups rectangular mosaic, brush mosaic, and Gaussian blur. Edit existing annotations and undo or redo up to 100 steps.
- **Refine & Beautify.** Edit vectors on a raised artboard against a recessed studio stage. Adjust padding, corners, shadows, and aspect ratio. Choose from nine built-in backgrounds, set a custom color, or import multiple images through the file picker or Finder drag-and-drop. The preset library persists across launches, normalizes EXIF orientation, and deduplicates by SHA-256. Remove imports with the hover control or context menu.
- **Canvas navigation.** Pinch to zoom, double-tap with two fingers for smart zoom, or hold `⌘` or `⌥` while scrolling to zoom around the pointer. Pan with `Space` + drag or middle-mouse drag. The toolbar shows the current zoom percentage and offers Fit and 100% controls.
- **Structured offline OCR.** Apple Vision recognizes English and Simplified or Traditional Chinese. Edit recognized text in a compact Liquid Glass window, switch between line breaks and merged paragraphs, inspect the source preview, and copy when ready.
- **Floating Pins and export.** Pin multiple captures with independent zoom and opacity controls. `PinZoomPolicy` caps zoom based on the image and display. Quick Save and Save As support PNG and JPEG with Display P3 rendering and incremental caching.
- **Local Capture History.** Browse thumbnails and details with `⌘Y`. History stores final PNGs with irreversible redaction and SHA-256 deduplication, supports reopening, copying, pinning, OCR and saving, and confirms single-item deletion. Use Settings to configure retention, pause recording, or clear history.
- **Native macOS controls.** The shared `DesignSystem` uses native Liquid Glass on macOS 26 and system materials on macOS 14–15. The four-item status bar menu offers Capture, History, Settings, and Quit, plus Close All Pins while pins are open. Settings has three grouped tabs (General, Shortcuts, and Export & History). The `?` shortcut opens the cheat sheet, hover tooltips show controls, and `SMAppService` handles Launch at Login.
- **Local processing and minimal permissions.** Capture, annotation, export, OCR, and history run on device. The app has zero third-party dependencies, network requests, cloud uploads, or telemetry. Screen Recording is its sole macOS permission.
- **Release verification.** 88 unit tests and 343 matching localization keys in English and Simplified Chinese. GitHub Actions CI verifies builds and localization. The Universal Release workflow packages `arm64` and `x86_64` together as DMG and ZIP archives with SHA-256 checksums, with optional Developer ID signing and notarization.
