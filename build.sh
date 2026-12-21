#!/bin/bash
# Builds Sunrice.app into build/ and zips it as build/Sunrice.zip.
# Needs a Mac with Xcode or the Command Line Tools (xcode-select --install).
# ARCHS="arm64" ./build.sh builds only for Apple silicon (faster); default is universal.
set -euo pipefail
cd "$(dirname "$0")"

ARCHS="${ARCHS:-arm64 x86_64}"
OUT="build"
APP="$OUT/Sunrice.app"
SDK="$(xcrun --sdk macosx --show-sdk-path)"

rm -rf "$OUT"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

BINARIES=()
for ARCH in $ARCHS; do
  echo "Compiling for $ARCH..."
  xcrun --sdk macosx swiftc -O -swift-version 5 -parse-as-library \
    -sdk "$SDK" -target "${ARCH}-apple-macos13.0" -module-name Sunrice \
    Sources/Sunrice.swift -o "$OUT/Sunrice-$ARCH"
  BINARIES+=("$OUT/Sunrice-$ARCH")
done
lipo -create -output "$APP/Contents/MacOS/Sunrice" "${BINARIES[@]}"
rm -f "${BINARIES[@]}"

cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Optional custom sounds: Resources/Sounds/focus.* and Resources/Sounds/break.*
mkdir -p "$APP/Contents/Resources/Sounds"
find Resources/Sounds -maxdepth 1 -type f \( -iname 'focus.*' -o -iname 'break.*' \) \
  -exec cp {} "$APP/Contents/Resources/Sounds/" \;

codesign --force --deep --sign - "$APP"
(cd "$OUT" && ditto -c -k --keepParent Sunrice.app Sunrice.zip)
echo "Done: $APP"
