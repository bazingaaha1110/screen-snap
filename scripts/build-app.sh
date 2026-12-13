#!/bin/zsh
set -euo pipefail

usage() {
    cat <<'USAGE'
Usage: zsh scripts/build-app.sh [--auto-sign]

Environment:
  SCREENSNAP_BUILD_DIR         Output directory (default: ~/Library/Developer/screen-snap/build)
  SCREENSNAP_CONFIGURATION     release (default) or debug
  SCREENSNAP_BUNDLE_ID         Bundle identifier (default: io.github.screen-snap.app)
  SCREENSNAP_SIGNING_IDENTITY  Code signing name or hash (default: - for ad-hoc)
  SCREENSNAP_UNIVERSAL         Set to 1 to build for arm64 and x86_64 (default: 0)

--auto-sign selects the only available Apple Development or Developer ID
Application identity when SCREENSNAP_SIGNING_IDENTITY is unset.
USAGE
}

auto_sign=0
while (( $# )); do
    case "$1" in
        --auto-sign) auto_sign=1 ;;
        -h|--help) usage; exit 0 ;;
        *) print -u2 -- "Unknown option: $1"; usage >&2; exit 2 ;;
    esac
    shift
done

build_dir="${SCREENSNAP_BUILD_DIR:-$HOME/Library/Developer/screen-snap/build}"
build_dir="${build_dir:A}"
app_dir="$build_dir/screen-snap.app"
configuration="${SCREENSNAP_CONFIGURATION:-release}"
bundle_id="${SCREENSNAP_BUNDLE_ID:-io.github.screen-snap.app}"
signing_identity="${SCREENSNAP_SIGNING_IDENTITY:-}"
universal="${SCREENSNAP_UNIVERSAL:-0}"

if [[ "$configuration" != release && "$configuration" != debug ]]; then
    print -u2 -- 'SCREENSNAP_CONFIGURATION must be release or debug.'
    exit 2
fi
if [[ ! "$bundle_id" =~ '^[A-Za-z0-9.-]+$' ]]; then
    print -u2 -- 'SCREENSNAP_BUNDLE_ID may only contain letters, digits, dots and hyphens.'
    exit 2
fi

build_args=(-c "$configuration" -Xswiftc -warnings-as-errors)
case "$universal" in
    0) ;;
    1) build_args+=(--arch arm64 --arch x86_64) ;;
    *) print -u2 -- 'SCREENSNAP_UNIVERSAL must be 0 or 1.'; exit 2 ;;
esac

if [[ -z "$signing_identity" ]]; then
    if (( auto_sign )); then
        candidates=$(/usr/bin/security find-identity -v -p codesigning |
            /usr/bin/awk -F '"' '$2 ~ /^(Apple Development|Developer ID Application): / { print $2 }')
        case "$candidates" in
            '') print -u2 -- 'No eligible signing identity found. Run without --auto-sign for ad-hoc signing or set SCREENSNAP_SIGNING_IDENTITY.'
                exit 1 ;;
            *$'\n'*) print -u2 -- 'Multiple eligible signing identities found. Set SCREENSNAP_SIGNING_IDENTITY to the intended identity.'
                exit 1 ;;
        esac
        signing_identity="$candidates"
    else
        signing_identity=-
    fi
fi

sign_args=(--force --deep --sign "$signing_identity" --identifier "$bundle_id")
if [[ "$signing_identity" == - ]]; then
    print -- 'Signing ad-hoc. A rebuild may require granting Screen Recording permission again.'
else
    # Match the certificate name even when the caller supplied a hash or a name fragment.
    if [[ "$signing_identity" == 'Developer ID Application:'* ]] ||
        /usr/bin/security find-identity -v -p codesigning |
        SCREENSNAP_IDENTITY_QUERY="$signing_identity" /usr/bin/awk -F '"' '
            BEGIN { query = ENVIRON["SCREENSNAP_IDENTITY_QUERY"] }
            NF > 1 {
                split($1, fields, " ")
                if (tolower(fields[2]) == tolower(query) || $2 == query) {
                    exact = $2
                } else if (index($2, query)) {
                    partial = $2
                    partial_count++
                }
            }
            END {
                certificate = exact ? exact : (partial_count == 1 ? partial : "")
                exit (certificate !~ /^Developer ID Application: /)
            }'
    then
        sign_args+=(--options runtime --timestamp)
    fi
fi

cd "${0:A:h:h}"
mkdir -p "$build_dir"
# Publish only complete bundles, and serialize writes to a shared output directory.
zmodload zsh/system
: >> "$build_dir/.output.lock"
zsystem flock "$build_dir/.output.lock"
staging_dir=$(mktemp -d "$build_dir/.app.XXXXXXXX")
build_scratch=''
trap 'rm -rf -- "$staging_dir" "$build_scratch"' EXIT

# SwiftPM embeds its resource fallback path, and Swift can embed source paths
# in runtime diagnostics. Build a snapshot under a temporary system directory.
build_scratch=$(mktemp -d /tmp/screen-snap.swiftpm.XXXXXXXX)
compile_dir="$build_scratch/screen-snap"
mkdir "$compile_dir"
cp -R Package.swift Sources Tests "$compile_dir/"
build_args+=(--package-path "$compile_dir" --scratch-path "$build_scratch/build")

swift build "${build_args[@]}"
binary_dir=$(swift build "${build_args[@]}" --show-bin-path)

staged_app="$staging_dir/${app_dir:t}"
app_contents="$staged_app/Contents"
app_resources="$app_contents/Resources"
mkdir -p "$app_contents/MacOS" "$app_resources"
staged_binary="$app_contents/MacOS/screen-snap"
cp "$binary_dir/screen-snap" "$staged_binary"
if [[ "$universal" == 1 ]]; then
    archs=$(lipo -archs "$staged_binary")
    if [[ " $archs " != *' arm64 '* || " $archs " != *' x86_64 '* ]]; then
        print -u2 -- "Expected arm64 and x86_64 in the staged binary, found: $archs"
        exit 1
    fi
    print -- "Universal binary architectures: $archs"
fi
cp Resources/Info.plist "$app_contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $bundle_id" "$app_contents/Info.plist"

source_resources="$compile_dir/Sources/ScreenSnap/Resources"
cp -R "$source_resources/en.lproj" "$source_resources/zh-Hans.lproj" "$app_resources/"
swiftpm_bundle="$binary_dir/screen-snap_ScreenSnap.bundle"
if [[ -d "$swiftpm_bundle" ]]; then
    cp -R "$swiftpm_bundle" "$app_resources/"
fi

iconset="$staging_dir/screen-snap.iconset"
mkdir "$iconset"
swift -warnings-as-errors scripts/make-icon.swift "$iconset"
iconutil -c icns "$iconset" -o "$app_resources/screen-snap.icns"

for attribute in com.apple.FinderInfo com.apple.ResourceFork com.apple.quarantine; do
    xattr -dr "$attribute" "$staged_app" 2>/dev/null || true
done
codesign "${sign_args[@]}" "$staged_app"
plutil -lint "$app_contents/Info.plist"
codesign --verify --deep --strict "$staged_app"

rm -rf -- "$app_dir"
mv "$staged_app" "$app_dir"
printf 'Built: %s\n' "$app_dir"
