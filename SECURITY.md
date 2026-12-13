# Security policy

## Privacy and permissions

screen-snap captures, annotates, exports, and stores optional Capture History on your Mac. Apple Vision handles OCR on the device. The app makes zero network requests, uploads zero data to the cloud, and sends zero telemetry. Screen Recording is the sole macOS permission the app requests.

- `~/Library/Application Support/<BundleID>/History/` stores only final copied or saved PNGs and their derived thumbnails. Redaction is flattened into the saved image. The directory uses `0700` permissions and files use `0600`. The store sets `isExcludedFromBackup` for Time Machine. Settings lets you configure automatic pruning by count and age, pause recording, or permanently clear history.
- `~/Library/Application Support/<BundleID>/BeautifyPresets/` stores user-imported background image presets and their thumbnails. The directory uses `0700` permissions and files use `0600`. Remove presets individually from the Presets grid in Refine & Beautify.

The default bundle ID is `io.github.screen-snap.app`.

## Reporting a vulnerability

On the GitHub repository, open **Security** (or **Security and quality**), select **Report a vulnerability**, and submit the private advisory form. If private reporting is unavailable, open an issue asking maintainers for a private contact channel and keep vulnerability details out of the public issue. [GitHub’s private reporting guide](https://docs.github.com/en/code-security/how-tos/report-and-fix-vulnerabilities/report-privately)

In the private report, include the affected app version, macOS version, architecture, a description of the impact, and enough sanitized detail for maintainers to reproduce the issue. Replace real screenshots and sensitive data with synthetic examples.

Coordinate disclosure with maintainers through the private advisory so they can verify the report, prepare a fix, and publish guidance.
