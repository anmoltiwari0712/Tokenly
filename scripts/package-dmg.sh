#!/bin/sh
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
dist_dir="$root/.build/dist"
staging_dir="$dist_dir/dmg-staging"
app_bundle="$root/.build/local/Tokenly.app"
dmg_path="$dist_dir/Tokenly-direct.dmg"

sh "$root/scripts/build-local.sh"

rm -rf "$staging_dir"
mkdir -p "$staging_dir" "$dist_dir"
cp -R "$app_bundle" "$staging_dir/Tokenly.app"

if [ -n "${CODESIGN_IDENTITY:-}" ]; then
    echo "Signing Tokenly.app with Developer ID: $CODESIGN_IDENTITY"
    codesign --force --deep --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$staging_dir/Tokenly.app"
    codesign --verify --strict --deep "$staging_dir/Tokenly.app"
fi

ln -s /Applications "$staging_dir/Applications"

rm -f "$dmg_path"
hdiutil create \
    -volname "Tokenly" \
    -srcfolder "$staging_dir" \
    -ov \
    -format UDZO \
    "$dmg_path"

if [ -n "${CODESIGN_IDENTITY:-}" ]; then
    codesign --force --timestamp --sign "$CODESIGN_IDENTITY" "$dmg_path"
fi

if [ -n "${NOTARY_PROFILE:-}" ]; then
    echo "Submitting $dmg_path for Apple notarization (profile: $NOTARY_PROFILE)..."
    xcrun notarytool submit "$dmg_path" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$dmg_path"
fi

rm -rf "$staging_dir"
printf 'Created direct-download DMG: %s\n' "$dmg_path"
