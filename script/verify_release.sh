#!/usr/bin/env bash
# A reused app must meet the same requirements as a fresh release build.
set -euo pipefail
APP="${1:?missing Pickly.app path}"
BINARY="$APP/Contents/MacOS/Pickly"
codesign --verify --deep --strict --all-architectures "$APP"
for arch in arm64 x86_64; do
  if ! lipo "$BINARY" -verify_arch "$arch"; then
    echo "Expected a universal Pickly release. Missing $arch in $BINARY" >&2
    exit 1
  fi
  INFO="$(codesign --display --arch "$arch" --verbose=4 "$APP" 2>&1)"
  grep -q '^Authority=Developer ID Application:' <<<"$INFO"
  grep -q '^CodeDirectory .*flags=.*(runtime)' <<<"$INFO"
  grep -q '^Timestamp=' <<<"$INFO"
done
