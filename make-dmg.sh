#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$PROJECT_DIR"

CONFIG="${1:-Release}"
APP_NAME="only-stickies"
PROJECT_FILE="only-stickies.xcodeproj"
BUILD_ROOT="$PROJECT_DIR/build/release"
ARCHIVE_PATH="$BUILD_ROOT/${APP_NAME}.xcarchive"

BUILD_SETTINGS=()
if [[ -n "${ONLY_STICKIES_BUNDLE_ID:-}" ]]; then
    BUILD_SETTINGS+=(PRODUCT_BUNDLE_IDENTIFIER="$ONLY_STICKIES_BUNDLE_ID")
fi
if [[ -n "${ONLY_STICKIES_DEVELOPMENT_TEAM:-}" ]]; then
    BUILD_SETTINGS+=(DEVELOPMENT_TEAM="$ONLY_STICKIES_DEVELOPMENT_TEAM")
fi
if [[ -n "${ONLY_STICKIES_CODE_SIGN_IDENTITY:-}" ]]; then
    BUILD_SETTINGS+=(CODE_SIGN_IDENTITY="$ONLY_STICKIES_CODE_SIGN_IDENTITY")
fi

if ((${#BUILD_SETTINGS[@]})); then
    BUILD_SETTINGS_OUTPUT="$(
        xcodebuild \
            -project "$PROJECT_FILE" \
            -scheme "$APP_NAME" \
            -configuration "$CONFIG" \
            -showBuildSettings \
            "${BUILD_SETTINGS[@]}"
    )"
else
    BUILD_SETTINGS_OUTPUT="$(
        xcodebuild \
            -project "$PROJECT_FILE" \
            -scheme "$APP_NAME" \
            -configuration "$CONFIG" \
            -showBuildSettings
    )"
fi

MARKETING_VERSION="$(
    printf '%s\n' "$BUILD_SETTINGS_OUTPUT" | awk -F ' = ' '/ MARKETING_VERSION / { print $2; exit }'
)"
CURRENT_PROJECT_VERSION="$(
    printf '%s\n' "$BUILD_SETTINGS_OUTPUT" | awk -F ' = ' '/ CURRENT_PROJECT_VERSION / { print $2; exit }'
)"
MARKETING_VERSION="${MARKETING_VERSION:-0.0.0}"
CURRENT_PROJECT_VERSION="${CURRENT_PROJECT_VERSION:-0}"
DMG_NAME="${APP_NAME}-${MARKETING_VERSION}-${CURRENT_PROJECT_VERSION}-$(date +%Y%m%d)"
DMG_PATH="$PROJECT_DIR/dist/${DMG_NAME}.dmg"

rm -rf "$BUILD_ROOT"
mkdir -p "$BUILD_ROOT" dist

if ((${#BUILD_SETTINGS[@]})); then
    xcodebuild \
        -project "$PROJECT_FILE" \
        -scheme "$APP_NAME" \
        -configuration "$CONFIG" \
        -destination "generic/platform=macOS" \
        -archivePath "$ARCHIVE_PATH" \
        archive \
        "${BUILD_SETTINGS[@]}"
else
    xcodebuild \
        -project "$PROJECT_FILE" \
        -scheme "$APP_NAME" \
        -configuration "$CONFIG" \
        -destination "generic/platform=macOS" \
        -archivePath "$ARCHIVE_PATH" \
        archive
fi

APP_PATH="$ARCHIVE_PATH/Products/Applications/${APP_NAME}.app"
test -d "$APP_PATH"

# CLI 必须跟着 App 一起走 —— 设置页的「装到 PATH」靠的就是包里这个二进制。
CLI_PATH="$APP_PATH/Contents/Resources/onlystick"
if [[ ! -x "$CLI_PATH" ]]; then
    echo "Error: the onlystick CLI is missing from the app bundle ($CLI_PATH)."
    echo "       The 'Embed onlystick CLI' build phase did not run."
    exit 1
fi

codesign --verify --deep --strict --verbose=2 "$APP_PATH"
if ! spctl --assess --type execute --verbose=2 "$APP_PATH"; then
    echo "Warning: Gatekeeper assessment failed. This is expected for local unsigned or non-notarized builds."
fi

DMG_TMP="$(mktemp -d)"
cleanup() {
    rm -rf "$DMG_TMP"
}
trap cleanup EXIT

cp -R "$APP_PATH" "$DMG_TMP/"
ln -s /Applications "$DMG_TMP/Applications"

hdiutil create -volname "$APP_NAME" \
    -srcfolder "$DMG_TMP" \
    -ov -format UDZO \
    "$DMG_PATH"

if [[ -n "${ONLY_STICKIES_NOTARY_PROFILE:-}" ]]; then
    xcrun notarytool submit "$DMG_PATH" \
        --keychain-profile "$ONLY_STICKIES_NOTARY_PROFILE" \
        --wait
    xcrun stapler staple "$DMG_PATH"
    xcrun stapler validate "$DMG_PATH"
fi

echo "Created $DMG_PATH"
