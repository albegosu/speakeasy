#!/usr/bin/env bash
# Package SpeakEasy.app into a distributable DMG.
# Usage: bash macos/make-dmg.sh   (build the app first: bash macos/build.sh)
set -euo pipefail

cd "$(dirname "$0")/.."
DIR="$(pwd)"
APP="$DIR/SpeakEasy.app"

[ -d "$APP" ] || { echo "SpeakEasy.app not found — run: bash macos/build.sh" >&2; exit 1; }

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
OUT="$DIR/SpeakEasy-$VERSION.dmg"

STAGING="$(mktemp -d)"
trap 'rm -rf "$STAGING"' EXIT
cp -R "$APP" "$STAGING/"
ln -s /Applications "$STAGING/Applications"

rm -f "$OUT"
hdiutil create -volname "SpeakEasy" -srcfolder "$STAGING" -ov -format UDZO "$OUT" > /dev/null
codesign --force --sign - "$OUT" 2>/dev/null || true
echo "OK: $OUT"