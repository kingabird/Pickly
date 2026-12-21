#!/usr/bin/env bash
# Local packaging only. This script never submits an app or publishes a release.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
case "${1:-}" in
    "") ./script/build_release.sh ;;
    --use-existing) ;;
    *) echo "Usage: $0 [--use-existing]" >&2; exit 2 ;;
esac
OUT="$PWD/dist/Release"
APP="$OUT/Pickly.app"
codesign --verify --deep --strict "$APP"
INFO="$(codesign -dvv "$APP" 2>&1)"
grep -q '^Authority=Developer ID Application:' <<<"$INFO"
grep -q '^CodeDirectory .*flags=.*(runtime)' <<<"$INFO"
grep -q '^Timestamp=' <<<"$INFO"
WORK="$(mktemp -d "$OUT/.dmg.XXXXXXXX")"
trap 'rm -rf "$WORK"' EXIT
VERSION="$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")"
BUILD="$(plutil -extract CFBundleVersion raw "$APP/Contents/Info.plist")"
NAME="Pickly-$VERSION-$BUILD-$(lipo -archs "$APP/Contents/MacOS/Pickly" | tr ' ' '-')"
mkdir "$WORK/payload"
ditto "$APP" "$WORK/payload/Pickly.app"
ln -s /Applications "$WORK/payload/Applications"
hdiutil create -quiet -volname Pickly -fs HFS+ -format UDZO -srcfolder "$WORK/payload" "$WORK/$NAME.dmg"
codesign -d --extract-certificates="$WORK/cert" "$APP"
IDENTITY="$(shasum -a 1 "$WORK/cert0" | awk '{print $1}')"
codesign --force --timestamp --sign "$IDENTITY" "$WORK/$NAME.dmg"
codesign --verify --strict --verbose=2 "$WORK/$NAME.dmg"
hdiutil verify -quiet "$WORK/$NAME.dmg"
mv "$WORK/$NAME.dmg" "$OUT/$NAME.dmg"
echo "Signed local DMG, not notarized: $OUT/$NAME.dmg"
