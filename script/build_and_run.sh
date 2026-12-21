#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-run}"
APP_NAME="Pickly"
BUNDLE_ID="com.kingabird.PopBar"
# Prefer the only available development identity; otherwise sign locally.
SIGNING_IDENTITY="${PICKLY_DEVELOPMENT_IDENTITY:-}"
if [[ -z "$SIGNING_IDENTITY" ]]; then
  SIGNING_IDENTITY="$(security find-identity -v -p codesigning | awk '
    $3 == "\"Apple" && $4 == "Development:" { ids[$2] = 1 }
    END { for (id in ids) { identity = id; count++ } print (count == 1 ? identity : "-") }
  ')"
fi

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
APP_BINARY="$APP_BUNDLE/Contents/MacOS/$APP_NAME"

cd "$ROOT_DIR"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT
PACKAGE_DIR="$ROOT_DIR"
if [[ "${PICKLY_ISOLATED_BUILD-${POPBAR_ISOLATED_BUILD:-0}}" == "1" ]]; then
  # Keep private configuration and previous build products out of the SwiftPM workspace.
  PACKAGE_DIR="$WORK_DIR/Pickly"
  mkdir "$PACKAGE_DIR"
  cp -R Package.swift Sources Tests "$PACKAGE_DIR/"
fi
swift build --package-path "$PACKAGE_DIR"
BUILD_BINARY="$(swift build --package-path "$PACKAGE_DIR" --show-bin-path)/$APP_NAME"

"$ROOT_DIR/script/assemble_app.sh" debug "$BUILD_BINARY" "$WORK_DIR/$APP_NAME.app" "$WORK_DIR"

/usr/bin/codesign \
  --force \
  --sign "$SIGNING_IDENTITY" \
  --timestamp=none \
  "$WORK_DIR/$APP_NAME.app"
/usr/bin/codesign --verify --strict --verbose=2 "$WORK_DIR/$APP_NAME.app"

# Only stop development copies from this checkout, including the pre-rename build.
for name in "$APP_NAME" PopBar; do
  while read -r pid; do
    if [[ "$(ps -p "$pid" -o comm=)" == "$DIST_DIR/$name.app/Contents/MacOS/$name" ]]; then
      kill "$pid" 2>/dev/null || true
      for _ in {1..40}; do
        if ! kill -0 "$pid" 2>/dev/null; then break; fi
        sleep 0.05
      done
      if kill -0 "$pid" 2>/dev/null; then
        echo "Please quit $name before launching $APP_NAME." >&2
        exit 1
      fi
    fi
  done < <(pgrep -x "$name" || true)
done
mkdir -p "$DIST_DIR"
if [[ -e "$APP_BUNDLE" ]]; then mv "$APP_BUNDLE" "$WORK_DIR/previous.app"; fi
mv "$WORK_DIR/$APP_NAME.app" "$APP_BUNDLE"

open_app() {
  /usr/bin/open -n "$APP_BUNDLE"
}

case "$MODE" in
  run)
    open_app
    ;;
  --debug|debug)
    lldb -- "$APP_BINARY"
    ;;
  --logs|logs)
    open_app
    /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\""
    ;;
  --telemetry|telemetry)
    open_app
    /usr/bin/log stream --info --style compact --predicate "subsystem == \"$BUNDLE_ID\""
    ;;
  --verify|verify)
    open_app
    sleep 1
    ps -axo comm= | grep -Fx "$APP_BINARY" >/dev/null
    ;;
  *)
    echo "usage: $0 [run|--debug|--logs|--telemetry|--verify]" >&2
    exit 2
    ;;
esac
