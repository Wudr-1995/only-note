# App Icon Design

## Goal

Create a macOS app icon for only-stickies that is recognizable at Dock size and visually consistent with the current sticky-note window UI.

## Direction

Use a skeuomorphic sticky-note icon:

- A pale yellow note as the primary object.
- A narrow top bar that echoes the app's custom note chrome.
- A mostly straight-edged note surface, matching the app's rectangular sticky windows.
- Subtle paper texture, depth, and shadow for macOS icon polish.
- Two or three soft content lines, including one heading-like line to suggest Markdown without adding clutter.

## Constraints

- The source artwork should be generated at 1024x1024.
- The final asset must be exported as a complete macOS `AppIcon.appiconset`.
- Small sizes must remain legible; avoid detailed checkbox, code, table, or link glyphs.
- The icon should not depend on paid Apple Developer credentials.
- Implementation must wire the asset through XcodeGen, not manual Xcode-only changes.

## Implementation Notes

- Add `only-stickies/Assets.xcassets/AppIcon.appiconset`.
- Configure `ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon` in `project.yml`.
- Run `xcodegen generate` after editing `project.yml`.
- Verify with a local Release DMG build.

## Self-Review

- No placeholder requirements remain.
- The design matches the user's selected option: skeuomorphic sticky note.
- The scope is limited to icon generation and project wiring.
