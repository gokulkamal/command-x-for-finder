#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
destination="${1:-"$root/build"}"
archs="${FOLDERSHIFT_ARCHS:-arm64 x86_64}"
identity="${FOLDERSHIFT_SIGN_IDENTITY:--}"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
temporary="$(mktemp -d "${TMPDIR:-/tmp}/foldershift.XXXXXXXX")"
trap 'rm -rf "$temporary"' EXIT
export CLANG_MODULE_CACHE_PATH="$temporary/module-cache"

app="$destination/Command X.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$root/Tools/Info.plist" "$app/Contents/Info.plist"

xcrun swift "$root/Tools/MakeIcon.swift" "$root/Tools/AppIcon.png" "$app/Contents/Resources/AppIcon.icns"

binaries=()
for arch in $archs; do
    binary="$temporary/FolderShift-$arch"
    xcrun swiftc -O -swift-version 5 -module-name FolderShift -sdk "$sdk" \
        -target "$arch-apple-macosx14.0" "$root"/Sources/FolderShift/*.swift -o "$binary"
    binaries+=("$binary")
done
xcrun lipo -create "${binaries[@]}" -output "$app/Contents/MacOS/FolderShift"

if [[ "$identity" == "-" ]]; then
    codesign --force --sign - "$app"
else
    codesign --force --sign "$identity" --options runtime --timestamp "$app"
fi
codesign --verify --strict "$app"
printf '%s\n' "$app"
