# Release Preparation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a repeatable pre-release pipeline for only-stickies that supports local DMG smoke builds now and Developer ID notarized releases once credentials are available.

**Architecture:** Keep the app code unchanged for the first release-prep pass. Improve the shell release boundary around the existing Xcode project, then document the exact bundle ID, signing, notarization, icon, and smoke-test requirements that remain.

**Tech Stack:** Swift/AppKit, XcodeGen, `xcodebuild`, `codesign`, `spctl`, `hdiutil`, `xcrun notarytool`, `xcrun stapler`.

**Spec:** This plan implements the release-prep scope requested in the project conversation on 2026-09-03: app icon, Release build, DMG, signing/notarization approach, and first-launch readiness.

## Global Constraints

- Do not invent Apple Developer credentials, Team ID, bundle identifier, or signing identity.
- Keep local unsigned/ad-hoc DMG builds working without notarization credentials.
- Use `notarytool`, not the deprecated `altool`, for notarization.
- Leave Markdown/editor behavior unchanged during release-prep script work.
- Keep generated CodeMirror bundle behavior governed by the existing prebuild script.

---

### Task 1: Release Checklist

**Files:**
- Create: `docs/release-checklist.md`
- Create: `docs/superpowers/plans/2026-09-03-release-prep.md`

**Interfaces:**
- Consumes: `project.yml`, `make-dmg.sh`, `only-stickies/Info.plist`, `only-stickies/only-stickies.entitlements`.
- Produces: A human release checklist that names exact environment variables and commands for local, signed, and notarized builds.

- [x] **Step 1: Write the release checklist**

Create `docs/release-checklist.md` with sections for current state, local smoke, Developer ID release, notarization, and remaining product work.

- [x] **Step 2: Write this implementation plan**

Create `docs/superpowers/plans/2026-09-03-release-prep.md` so future release-prep work has a stable task boundary.

### Task 2: Harden DMG Script

**Files:**
- Modify: `make-dmg.sh`

**Interfaces:**
- Consumes: environment variables `ONLY_STICKIES_BUNDLE_ID`, `ONLY_STICKIES_DEVELOPMENT_TEAM`, `ONLY_STICKIES_CODE_SIGN_IDENTITY`, `ONLY_STICKIES_NOTARY_PROFILE`, `DEVELOPER_DIR`.
- Produces: `dist/only-stickies-<version>-<build>-<date>.dmg`.

- [x] **Step 1: Add explicit archive arguments**

Update `make-dmg.sh` so it invokes:

```bash
xcodebuild \
  -project only-stickies.xcodeproj \
  -scheme only-stickies \
  -configuration "$CONFIG" \
  -destination "generic/platform=macOS" \
  -archivePath "$ARCHIVE_PATH" \
  archive
```

- [x] **Step 2: Add optional signing overrides**

Append these build settings only when their environment variables are non-empty:

```bash
PRODUCT_BUNDLE_IDENTIFIER="$ONLY_STICKIES_BUNDLE_ID"
DEVELOPMENT_TEAM="$ONLY_STICKIES_DEVELOPMENT_TEAM"
CODE_SIGN_IDENTITY="$ONLY_STICKIES_CODE_SIGN_IDENTITY"
```

- [x] **Step 3: Name artifacts with version and build**

Read `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` from `xcodebuild -showBuildSettings`, then set:

```bash
DMG_NAME="only-stickies-${MARKETING_VERSION}-${CURRENT_PROJECT_VERSION}-$(date +%Y%m%d)"
```

- [x] **Step 4: Verify app signature**

After copying the app into the DMG staging folder, run:

```bash
codesign --verify --deep --strict --verbose=2 "$APP_PATH"
```

Run `spctl --assess --type execute "$APP_PATH"` as warning-only so local ad-hoc builds still produce a DMG.

- [x] **Step 5: Add optional notarization**

If `ONLY_STICKIES_NOTARY_PROFILE` is set, run:

```bash
xcrun notarytool submit "$DMG_PATH" --keychain-profile "$ONLY_STICKIES_NOTARY_PROFILE" --wait
xcrun stapler staple "$DMG_PATH"
xcrun stapler validate "$DMG_PATH"
```

- [x] **Step 6: Run local smoke**

Run:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer ./make-dmg.sh
```

Expected: DMG is created under `dist/`; unsigned Gatekeeper assessment may warn but the script completes.

### Task 3: Release Metadata Follow-Up

**Files:**
- Modify: `only-stickies/Info.plist`
- Modify later: `project.yml`
- Create later: `only-stickies/Assets.xcassets/AppIcon.appiconset`

**Interfaces:**
- Consumes: final bundle identifier, Apple Developer Team ID, app icon source artwork.
- Produces: app metadata suitable for Developer ID distribution.

- [x] **Step 0: Set App Store category**

Add `LSApplicationCategoryType` as `public.app-category.productivity`.

- [ ] **Step 1: Set real bundle identifier**

Replace `PRODUCT_BUNDLE_IDENTIFIER: com.example.onlystickies` with the final reverse-DNS identifier chosen by the project owner.

- [ ] **Step 2: Set signing team**

Set `DEVELOPMENT_TEAM` in `project.yml` after the Apple Developer Team ID is known.

- [ ] **Step 3: Add app icon**

Create an app icon asset catalog and set:

```yaml
ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon
```

- [ ] **Step 4: Regenerate project**

Run:

```bash
xcodegen generate
```

Expected: `only-stickies.xcodeproj` reflects the metadata settings.

## Self-Review

- Spec coverage: local DMG, Developer ID signing, notarization, app icon, and remaining first-launch readiness are covered.
- Placeholder scan: no `TBD` or unspecified implementation steps remain; credential-dependent steps explicitly name the required input.
- Type consistency: environment variable names are consistent between checklist and script plan.
