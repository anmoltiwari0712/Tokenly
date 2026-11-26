#!/bin/sh
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
build_dir="$root/.build/local"
bundle="$build_dir/Tokenly.app"
sdk=$(xcrun --sdk macosx --show-sdk-path)
arch=$(uname -m)

mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" "$build_dir/ModuleCache"
cp "$root/Tokenly/Resources/Tokenly.icns" "$bundle/Contents/Resources/Tokenly.icns"
cp "$root/Tokenly/Info.plist" "$bundle/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string com.tokenly.app "$bundle/Contents/Info.plist"
plutil -replace CFBundleURLTypes.0.CFBundleURLName -string com.tokenly.app "$bundle/Contents/Info.plist"
plutil -remove TokenlyAppGroup "$bundle/Contents/Info.plist"
plutil -replace TokenlyGoogleOAuthClientID -string "${TOKENLY_GOOGLE_OAUTH_CLIENT_ID:-}" "$bundle/Contents/Info.plist"

xcrun --sdk macosx swiftc \
    -sdk "$sdk" \
    -target "$arch-apple-macosx14.0" \
    -module-name Tokenly \
    -swift-version 5 \
    -strict-concurrency=complete \
    -warnings-as-errors \
    -module-cache-path "$build_dir/ModuleCache" \
    "$root"/Tokenly/App/*.swift \
    "$root"/Tokenly/Design/*.swift \
    "$root"/Tokenly/Domain/*.swift \
    "$root"/Tokenly/MenuBar/*.swift \
    "$root"/Tokenly/Overview/*.swift \
    "$root"/Tokenly/Persistence/*.swift \
    "$root"/Tokenly/Providers/*.swift \
    "$root"/Tokenly/WidgetShared/*.swift \
    -o "$bundle/Contents/MacOS/Tokenly"

codesign --force --sign - "$bundle"
codesign --verify --strict "$bundle"
printf '%s\n' "$bundle"
