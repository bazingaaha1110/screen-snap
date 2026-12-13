#!/bin/zsh
set -euo pipefail

if (( $# )); then
    print -u2 -- 'Usage: zsh scripts/package-release.sh (configure packaging through SCREENSNAP_* environment variables)'
    exit 2
fi

build_dir="${SCREENSNAP_BUILD_DIR:-$HOME/Library/Developer/screen-snap/build}"
build_dir="${build_dir:A}"
mkdir -p "$build_dir"
zmodload zsh/system
: >> "$build_dir/.output.lock"
zsystem flock "$build_dir/.output.lock"
staging_dir=$(mktemp -d "$build_dir/.release.XXXXXXXX")
dmg_mount=""
cleanup() {
    if [[ -n "$dmg_mount" && -d "$dmg_mount" ]]; then
        hdiutil detach "$dmg_mount" >/dev/null 2>&1 || hdiutil detach -force "$dmg_mount" >/dev/null 2>&1 || true
    fi
    rm -rf -- "$staging_dir"
}
trap cleanup EXIT

SCREENSNAP_BUILD_DIR="$staging_dir" SCREENSNAP_CONFIGURATION=release zsh "${0:A:h}/build-app.sh"

app_name=screen-snap.app
app_dir="$staging_dir/$app_name"
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app_dir/Contents/Info.plist")
if [[ "${SCREENSNAP_UNIVERSAL:-0}" == 1 ]]; then
    arch=universal
else
    arch=$(uname -m)
fi
archive_name="screen-snap-$version-macos-$arch"
zip_file="$staging_dir/$archive_name.zip"
dmg_file="$staging_dir/$archive_name.dmg"
notary_profile="${SCREENSNAP_NOTARY_PROFILE:-}"
notary_keychain="${SCREENSNAP_NOTARY_KEYCHAIN:-}"
notary_keychain_args=()
if [[ -n "$notary_keychain" ]]; then
    notary_keychain_args=(--keychain "$notary_keychain")
fi
signing_identity="${SCREENSNAP_SIGNING_IDENTITY:--}"

# Apple accepts ZIP uploads, but the ticket must be stapled to the app inside.
if [[ -z "$notary_profile" || "$signing_identity" == - ]]; then
    print -- 'Skipping notarization. Set SCREENSNAP_NOTARY_PROFILE and use a Developer ID Application signing identity to enable it.'
else
    signature=$(codesign --display --verbose=2 "$app_dir" 2>&1)
    if [[ "$signature" != *$'\nAuthority=Developer ID Application: '* ]]; then
        print -u2 -- 'Notarization requires a Developer ID Application signing identity.'
        exit 1
    fi
    upload_zip="$staging_dir/notary-upload.zip"
    ditto -c -k --sequesterRsrc --keepParent "$app_dir" "$upload_zip"
    xcrun notarytool submit "$upload_zip" --keychain-profile "$notary_profile" "${notary_keychain_args[@]}" --wait
    xcrun stapler staple "$app_dir"
    codesign --verify --deep --strict "$app_dir"
fi

ditto -c -k --sequesterRsrc --keepParent "$app_dir" "$zip_file"
# Stage into a privately mounted HFS+ UDIF image before converting to UDZO:
# `hdiutil create -srcfolder` hits Spotlight "Resource busy" locks on macOS 26,
# while `hdiutil makehybrid -hfs` injects com.apple.FinderInfo detritus that breaks codesign.
app_mb=$(du -sm "$app_dir" | awk '{print $1}')
(( dmg_size_mb = app_mb * 2 + 24 ))
rw_dmg="$staging_dir/$archive_name-rw.dmg"
dmg_mount="$staging_dir/mnt"
mkdir "$dmg_mount"
hdiutil create -volname 'screen-snap' -size "${dmg_size_mb}m" -fs HFS+ -type UDIF "$rw_dmg" >/dev/null
hdiutil attach -readwrite -noverify -nobrowse -noautoopen -mountpoint "$dmg_mount" "$rw_dmg" >/dev/null
ditto "$app_dir" "$dmg_mount/$app_name"
ln -s /Applications "$dmg_mount/Applications"
sync
if ! hdiutil detach "$dmg_mount" >/dev/null 2>&1; then
    sleep 2
    hdiutil detach "$dmg_mount" >/dev/null 2>&1 || hdiutil detach -force "$dmg_mount" >/dev/null
fi
dmg_mount=""
hdiutil convert "$rw_dmg" -format UDZO -ov -o "$dmg_file"
rm -f -- "$rw_dmg"

if [[ -n "$notary_profile" && "$signing_identity" != - ]]; then
    codesign --force --sign "$signing_identity" --timestamp "$dmg_file"
    xcrun notarytool submit "$dmg_file" --keychain-profile "$notary_profile" "${notary_keychain_args[@]}" --wait
    xcrun stapler staple "$dmg_file"
fi
hdiutil verify "$dmg_file"

(
    cd "$staging_dir"
    shasum -a 256 "$archive_name.zip" "$archive_name.dmg" > SHA256SUMS.txt
)
rm -rf -- "$build_dir/$app_name"
mv "$app_dir" "$zip_file" "$dmg_file" "$staging_dir/SHA256SUMS.txt" "$build_dir/"
printf 'Packaged: %s\n' "$build_dir/$app_name" "$build_dir/$archive_name.zip" \
    "$build_dir/$archive_name.dmg" "$build_dir/SHA256SUMS.txt"
