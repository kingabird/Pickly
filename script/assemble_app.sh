#!/usr/bin/env bash
# Assemble a fresh app bundle. The caller chooses the signing policy.
set -euo pipefail

CONFIGURATION="${1:?expected debug or release}"
BUILD_BINARY="${2:?missing SwiftPM executable}"
APP_BUNDLE="${3:?missing output path}"
WORK_DIR="${4:?missing staging directory}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Pickly"
# Keep the original identifier for existing preferences and macOS permissions.
BUNDLE_ID="com.kingabird.PopBar"
MIN_SYSTEM_VERSION="15.0"
VERSION="${PICKLY_VERSION-${POPBAR_VERSION:-0.8.0}}"
BUILD_NUMBER="${PICKLY_BUILD_NUMBER-${POPBAR_BUILD_NUMBER:-1}}"
REPOSITORY="${PICKLY_GITHUB_REPOSITORY-${POPBAR_GITHUB_REPOSITORY:-}}"
if [[ ! "$VERSION" =~ ^[0-9]+[.][0-9]+([.][0-9]+)?$ || ! "$BUILD_NUMBER" =~ ^[1-9][0-9]*$ ]]; then
  echo "Invalid Pickly version or build number." >&2
  exit 1
fi
if [[ -n "$REPOSITORY" && ! "$REPOSITORY" =~ ^[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9_][A-Za-z0-9_.-]*$ ]]; then
  echo "PICKLY_GITHUB_REPOSITORY must be owner/repo." >&2
  exit 1
fi
APP_CONTENTS="$APP_BUNDLE/Contents"
APP_MACOS="$APP_CONTENTS/MacOS"
APP_RESOURCES="$APP_CONTENTS/Resources"
APP_BINARY="$APP_MACOS/$APP_NAME"
INFO_PLIST="$APP_CONTENTS/Info.plist"
ICON_SOURCE="$ROOT_DIR/Assets/Pickly-icon.png"
ICON_FILE="AppIcon.icns"

if [[ ! -f "$ICON_SOURCE" ]]; then
  echo "Missing app icon source at $ICON_SOURCE" >&2
  exit 1
fi

if [[ "$CONFIGURATION" != debug && "$CONFIGURATION" != release ]] || [[ -e "$APP_BUNDLE" ]]; then
  echo "Expected debug or release and a new bundle path." >&2
  exit 1
fi

mkdir -p "$APP_MACOS" "$APP_RESOURCES"
cp "$BUILD_BINARY" "$APP_BINARY"
cp "$ROOT_DIR"/{LICENSE,THIRD_PARTY_NOTICES.md,PRIVACY.md} "$APP_RESOURCES/"
# Optional local artwork stays outside the package and never ships in Release.
if [[ "$CONFIGURATION" == debug ]]; then
  icons="$APP_RESOURCES/DevelopmentIcons"
  for file in "$ROOT_DIR"/Assets/ActionIcons/{ChatGPT,Hermes,Orca,Paseo,GitHub}.png; do
    if [[ -f "$file" ]]; then
      mkdir -p "$icons"
      cp "$file" "$icons/"
    fi
  done
  for file in "$ROOT_DIR"/Assets/SearchIcons/{baidu,bilibili,microsoftbing,stackoverflow,xiaohongshu,zhihu}.svg "$ROOT_DIR"/Assets/SearchIcons/{jd,taobao}.ico; do
    if [[ -f "$file" ]]; then
      mkdir -p "$icons/SearchIcons"
      cp "$file" "$icons/SearchIcons/"
    fi
  done
fi
chmod +x "$APP_BINARY"

ICONSET_DIR="$WORK_DIR/AppIcon.iconset"
mkdir "$ICONSET_DIR"
/usr/bin/sips -z 16 16 "$ICON_SOURCE" --out "$ICONSET_DIR/icon_16x16.png" >/dev/null
/usr/bin/sips -z 32 32 "$ICON_SOURCE" --out "$ICONSET_DIR/icon_16x16@2x.png" >/dev/null
/usr/bin/sips -z 32 32 "$ICON_SOURCE" --out "$ICONSET_DIR/icon_32x32.png" >/dev/null
/usr/bin/sips -z 64 64 "$ICON_SOURCE" --out "$ICONSET_DIR/icon_32x32@2x.png" >/dev/null
/usr/bin/sips -z 128 128 "$ICON_SOURCE" --out "$ICONSET_DIR/icon_128x128.png" >/dev/null
/usr/bin/sips -z 256 256 "$ICON_SOURCE" --out "$ICONSET_DIR/icon_128x128@2x.png" >/dev/null
/usr/bin/sips -z 256 256 "$ICON_SOURCE" --out "$ICONSET_DIR/icon_256x256.png" >/dev/null
/usr/bin/sips -z 512 512 "$ICON_SOURCE" --out "$ICONSET_DIR/icon_256x256@2x.png" >/dev/null
/usr/bin/sips -z 512 512 "$ICON_SOURCE" --out "$ICONSET_DIR/icon_512x512.png" >/dev/null
/usr/bin/sips -z 1024 1024 "$ICON_SOURCE" --out "$ICONSET_DIR/icon_512x512@2x.png" >/dev/null
/usr/bin/iconutil -c icns "$ICONSET_DIR" -o "$APP_RESOURCES/$ICON_FILE"

cat >"$INFO_PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>$APP_NAME</string>
  <key>CFBundleIdentifier</key>
  <string>$BUNDLE_ID</string>
  <key>CFBundleDisplayName</key>
  <string>$APP_NAME</string>
  <key>CFBundleName</key>
  <string>$APP_NAME</string>
  <key>CFBundleShortVersionString</key>
  <string>$VERSION</string>
  <key>CFBundleVersion</key>
  <string>$BUILD_NUMBER</string>
  <key>PicklyGitHubRepository</key>
  <string>$REPOSITORY</string>
  <key>LSMultipleInstancesProhibited</key>
  <true/>
  <key>CFBundleIconFile</key>
  <string>${ICON_FILE%.icns}</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>LSMinimumSystemVersion</key>
  <string>$MIN_SYSTEM_VERSION</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
</dict>
</plist>
PLIST
