# Contributing to screen-snap

## Development setup

Use macOS 14 or later and a compatible Xcode 16 or later toolchain with Swift 6.0 or later. Keep the app native, offline, and free of third-party dependencies. Screen Recording is the sole macOS permission for capture. Keep new work within that permission model.

From the repository root, run the tests, compile Release with warnings treated as errors, and build the app bundle.

```sh
swift test
swift build -c release -Xswiftc -warnings-as-errors
zsh scripts/build-app.sh
```

The build script defaults to ad-hoc signing, so contributors can build a verified app bundle without an Apple certificate. The default output is `$HOME/Library/Developer/screen-snap/build/screen-snap.app`. Open it and follow the [permission setup guide](README.md#installation) when testing capture.

## Localization

Keep the keys in `en.lproj/Localizable.strings` and `zh-Hans.lproj/Localizable.strings` in sync. Preserve format placeholders and test UI changes in English and Simplified Chinese.

```sh
python3 - <<'PY'
from pathlib import Path
from plistlib import loads
from subprocess import check_call, check_output

resources = Path("Sources/ScreenSnap/Resources")
english = resources / "en.lproj/Localizable.strings"
chinese = resources / "zh-Hans.lproj/Localizable.strings"
check_call(["plutil", "-lint", "Resources/Info.plist", english, chinese])

en_keys = loads(check_output(["plutil", "-convert", "xml1", "-o", "-", english])).keys()
zh_keys = loads(check_output(["plutil", "-convert", "xml1", "-o", "-", chinese])).keys()
if en_keys != zh_keys:
    raise SystemExit(f"Missing from en: {sorted(zh_keys - en_keys)}\n"
                     f"Missing from zh-Hans: {sorted(en_keys - zh_keys)}")
print(f"Localization key parity: {len(en_keys)} keys per language")
PY
```

## Commits and pull requests

Use Lore-style commit messages. Lead with the reason for the change, then use the body for context or the decision. Add Git trailers where they record useful constraints, rejected options, confidence, scope, or verification gaps.

```text
Preserve sharp exports on mixed-scale displays

Use the largest intersecting display scale when composing a cross-display capture.

Constraint: The output must retain the highest available pixel density.
Confidence: high
Scope-risk: narrow
Tested: Synthetic mixed-scale geometry cases.
Not-tested: Physical external displays.
```

Before opening a pull request, check that you have covered the following.

- [ ] Describe the change, why it is needed, and any related issue.
- [ ] Run `swift test`, the Release warnings-as-errors build, and the ad-hoc bundle build.
- [ ] Validate plist syntax and English and Simplified Chinese key parity.
- [ ] For visible changes, include screenshots with synthetic content and list the macOS version, architecture, and appearance tested.
- [ ] Preserve local processing, zero third-party dependencies, and the single-permission model.
- [ ] Keep private data, machine-specific paths, and signing credentials out of changes and attachments.

For suspected vulnerabilities, follow the [security policy](SECURITY.md).
