# only-stickies Release Checklist

## Current State

- App target: `only-stickies`
- Scheme: `only-stickies`
- Bundle identifier: `com.example.onlystickies`
- Marketing version: `0.1.0`
- Build number: `1`
- macOS deployment target: `14.0`
- Hardened runtime: enabled
- App sandbox: disabled
- App category: Productivity
- DMG script: `make-dmg.sh`
- App icon asset catalog: not present

## Local Release Smoke

Run this before sharing a build with testers:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer ./make-dmg.sh
```

Expected output:

- `dist/only-stickies-<version>-<build>-<date>.dmg` exists.
- The script verifies the app bundle with `codesign --verify`.
- The script runs `spctl --assess` as a warning-only check for unsigned/local builds.

## App Icon

The icon source and macOS icon set are committed under `only-stickies/Assets.xcassets`.

Regenerate the icon after visual tweaks:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer ./scripts/generate-app-icon.swift
```

Expected output:

- `only-stickies/Assets.xcassets/app-icon-source-1024.png` is 1024x1024.
- `only-stickies/Assets.xcassets/AppIcon.appiconset` contains ten production PNGs and `Contents.json`.
- Release builds compile `AppIcon.icns` and `Assets.car` into the app bundle.

## Developer ID Release

Before distributing outside your machine, set a real bundle identifier and team:

```bash
export ONLY_STICKIES_BUNDLE_ID="com.yourdomain.onlystickies"
export ONLY_STICKIES_DEVELOPMENT_TEAM="TEAMID1234"
export ONLY_STICKIES_CODE_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID1234)"
```

Then build the DMG:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer ./make-dmg.sh Release
```

Expected:

- Archive succeeds with Developer ID signing.
- `codesign --verify --deep --strict --verbose=2 <app>` succeeds.
- `spctl --assess --type execute <app>` succeeds after notarization.

## Notarization

Apple's current command-line workflow uses `notarytool` and `stapler`.

Store credentials once:

```bash
xcrun notarytool store-credentials only-stickies-notary
```

Then build, submit, and staple:

```bash
export ONLY_STICKIES_NOTARY_PROFILE="only-stickies-notary"
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer ./make-dmg.sh Release
```

Expected:

- `xcrun notarytool submit ... --wait` returns success.
- `xcrun stapler staple <dmg>` succeeds.
- `xcrun stapler validate <dmg>` succeeds.

## Remaining Product Work

- Replace `com.example.onlystickies` with the final bundle identifier.
- Set `DEVELOPMENT_TEAM` in `project.yml` or pass `ONLY_STICKIES_DEVELOPMENT_TEAM`.
- Add `Assets.xcassets/AppIcon.appiconset` and wire `ASSETCATALOG_COMPILER_APPICON_NAME`.
- Decide whether to keep app sandbox disabled for the first release.
- Add a short first-run storage explanation once the default storage path is final.
