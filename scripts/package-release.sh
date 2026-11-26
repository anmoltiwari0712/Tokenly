#!/bin/sh
set -eu

if [ "$#" -ne 2 ]; then
    printf 'Usage: %s path/to/exported/Tokenly.app notary-keychain-profile\n' "$0" >&2
    exit 2
fi

fail() {
    printf '%s\n' "$1" >&2
    exit 1
}

root=$(cd "$(dirname "$0")/.." && pwd)
input=$(cd "$1" && pwd)
profile=$2
app_plist="$input/Contents/Info.plist"
widget="$input/Contents/PlugIns/TokenlyWidgets.appex"

[ -d "$widget" ] || fail "The exported app must contain the Tokenly widget extension."
[ -f "$input/Contents/Resources/Tokenly.icns" ] || fail "The exported app is missing Tokenly’s icon."
/usr/bin/codesign --verify --deep --strict "$input"
metadata=$(/usr/bin/codesign -dv --verbose=4 "$input" 2>&1)
printf '%s\n' "$metadata" | /usr/bin/grep -q '^Authority=Developer ID Application:' ||
    fail "Export the app from Xcode with a Developer ID Application signature."
printf '%s\n' "$metadata" | /usr/bin/grep -q 'flags=.*runtime' ||
    fail "The exported app must use hardened runtime."
widget_metadata=$(/usr/bin/codesign -dv --verbose=4 "$widget" 2>&1)
team=$(printf '%s\n' "$metadata" | /usr/bin/sed -n 's/^TeamIdentifier=//p')
widget_team=$(printf '%s\n' "$widget_metadata" | /usr/bin/sed -n 's/^TeamIdentifier=//p')
[ -n "$team" ] && [ "$team" = "$widget_team" ] || fail "Sign the app and widget with the same team."

build_dir="$root/.build/release"
mkdir -p "$build_dir"
stage=$(mktemp -d "$build_dir/stage.XXXXXX")
trap 'rm -rf "$stage"' EXIT
trap 'exit 1' HUP INT TERM

group=$(/usr/bin/plutil -extract TokenlyAppGroup raw "$app_plist")
widget_group=$(/usr/bin/plutil -extract TokenlyAppGroup raw "$widget/Contents/Info.plist")
[ -n "$group" ] && [ "$group" = "$widget_group" ] || fail "The app and widget must use the same App Group."
for bundle in "$input" "$widget"; do
    /usr/bin/codesign -d --entitlements :- "$bundle" > "$stage/entitlements.plist" 2>/dev/null
    entitled_group=$(/usr/libexec/PlistBuddy -c 'Print :com.apple.security.application-groups:0' "$stage/entitlements.plist")
    [ "$entitled_group" = "$group" ] || fail "The App Group is missing from the signed entitlements."
done

version=$(/usr/bin/plutil -extract CFBundleShortVersionString raw "$app_plist")
build=$(/usr/bin/plutil -extract CFBundleVersion raw "$app_plist")
case "$version-$build" in
    *[!0-9.-]*) fail "The exported bundle has an invalid version or build number." ;;
esac
output="$build_dir/Tokenly-$version-$build.zip"
[ ! -e "$output" ] || fail "A package for this version and build already exists."

app="$stage/Tokenly.app"
ditto "$input" "$app"
ditto -c -k --keepParent "$app" "$stage/notarization.zip"
if ! xcrun notarytool submit "$stage/notarization.zip" --keychain-profile "$profile" --wait --output-format plist > "$stage/response.plist"; then
    [ -s "$stage/response.plist" ] || fail "The notary service did not return a submission result."
fi
result=$(/usr/bin/plutil -extract status raw "$stage/response.plist")
if [ "$result" != "Accepted" ]; then
    submission=$(/usr/bin/plutil -extract id raw "$stage/response.plist")
    fail "Notarization status is $result. Request the log for submission $submission."
fi
xcrun stapler staple "$app"
xcrun stapler validate "$app"
/usr/bin/codesign --verify --deep --strict "$app"
/usr/sbin/spctl --assess --type execute "$app"
ditto -c -k --keepParent "$app" "$stage/distribution.zip"
/usr/bin/unzip -tq "$stage/distribution.zip"
ln "$stage/distribution.zip" "$output"
printf '%s\n' "$output"
/usr/bin/shasum -a 256 "$output"
