#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$PROJECT_DIR"

CONFIG="${1:-Release}"
APP_NAME="only-stickies"
DMG_NAME="${APP_NAME}-$(date +%Y%m%d)"

xcodebuild -scheme "$APP_NAME" -configuration "$CONFIG" -derivedDataPath build archive

# Convert archive → .app
APP_PATH=$(find build -name "${APP_NAME}.app" -type d | head -1)
test -n "$APP_PATH"

# Build the .dmg
mkdir -p dist
DMG_TMP="$(mktemp -d)"
cp -R "$APP_PATH" "$DMG_TMP/"
ln -s /Applications "$DMG_TMP/Applications"

hdiutil create -volname "$APP_NAME" \
    -srcfolder "$DMG_TMP" \
    -ov -format UDZO \
    "dist/${DMG_NAME}.dmg"

rm -rf "$DMG_TMP"
echo "Created dist/${DMG_NAME}.dmg"
