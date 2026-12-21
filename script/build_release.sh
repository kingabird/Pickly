#!/usr/bin/env bash
# Local Developer ID build only. Never launch, notarize or publish here.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# Select only valid Developer ID Application identities with a private key.
# Require an explicit choice when several certificates are installed.
IDENTITY="$(security find-identity -v -p codesigning | awk -v wanted="${PICKLY_SIGNING_SHA1-${POPBAR_SIGNING_SHA1:-}}" '
  $3 == "\"Developer" && $4 == "ID" && $5 == "Application:" &&
  (wanted == "" || toupper($2) == toupper(wanted)) {print $2}
' | sort -u)"
if [[ ! "$IDENTITY" =~ ^[0-9A-Fa-f]{40}$ ]]; then
  echo "Expected one valid Developer ID Application identity. Check security find-identity -v -p codesigning and set PICKLY_SIGNING_SHA1." >&2
  exit 1
fi

OUT="$PWD/dist/Release"
mkdir -p "$OUT"
WORK_DIR="$(mktemp -d "$OUT/.build.XXXXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT
PACKAGE_DIR="$WORK_DIR/Pickly"
APP="$WORK_DIR/Pickly.app"
mkdir "$PACKAGE_DIR"
cp -R Package.swift Sources Tests "$PACKAGE_DIR/"
swift build --package-path "$PACKAGE_DIR" -c release
BIN_DIR="$(swift build --package-path "$PACKAGE_DIR" -c release --show-bin-path)"
./script/assemble_app.sh release "$BIN_DIR/Pickly" "$APP" "$WORK_DIR"

codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"
INFO="$(codesign --display --verbose=4 "$APP" 2>&1)"
grep -q '^Authority=Developer ID Application:' <<<"$INFO"
grep -q '^CodeDirectory .*flags=.*(runtime)' <<<"$INFO"
grep -q '^Timestamp=' <<<"$INFO"

if [[ -e "$OUT/Pickly.app" ]]; then mv "$OUT/Pickly.app" "$WORK_DIR/previous.app"; fi
if ! mv "$APP" "$OUT/Pickly.app"; then
  if [[ -e "$WORK_DIR/previous.app" ]]; then mv "$WORK_DIR/previous.app" "$OUT/Pickly.app"; fi
  exit 1
fi
echo "Signed, not notarized: $OUT/Pickly.app"
