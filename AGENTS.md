# AGENTS.md — only-stickies

## What this is

macOS sticky-notes app (SwiftUI + AppKit). Each note is a standalone `.md` file managed by `NoteStore`. The editor is CodeMirror 6 running inside a `WKWebView`.

## Project generation

`project.yml` → XcodeGen → `only-stickies.xcodeproj`. The `.xcodeproj` is checked in but **must be regenerated** after editing `project.yml`:

```
xcodegen generate
```

If `xcodegen` is not installed: `brew install xcodegen`.

## Build & test commands

All commands require setting `DEVELOPER_DIR` if Xcode CLI tools point elsewhere:

```
# Build
xcodebuild -project only-stickies.xcodeproj -scheme only-stickies -configuration Debug -destination 'platform=macOS' build

# Run all tests
xcodebuild -project only-stickies.xcodeproj -scheme only-stickies -destination 'platform=macOS' test

# Run a single test class
xcodebuild ... -only-testing:only-stickiesTests/NoteStoreTests test
```

## CodeMirror editor bundle

`editor-build/` contains a small Node project that bundles CodeMirror 6 via esbuild. The Xcode prebuild script runs `npm install && npm run build` automatically, outputting `only-stickies/Editor/Resources/codemirror.bundle.js`.

- **Both `codemirror.bundle.js` and `codemirror.bundle.js.map` are gitignored** — they are build artifacts.
- To rebuild manually: `cd editor-build && npm run build`
- `editor-build/node_modules/` is also gitignored; `npm install` runs on first build.

## Architecture (key wiring)

```
only_stickiesApp (@main) → AppDelegate → WindowManager → StickyWindowController → MarkdownEditor (WKWebView)
```

- **AppDelegate** (`App/AppDelegate.swift`): builds menu bar, inits `NoteStore`, creates `WindowManager`, registers global hotkey (Cmd+Shift+N).
- **WindowManager** (`Windows/WindowManager.swift`): owns all `StickyWindowController` instances, handles create/restore/delete, wires `FileWatcher` for external edits.
- **NoteStore** (`Storage/NoteStore.swift`): filesystem layer — `db.json` (JSON) + `notes/<uuid>.md` files. Has a static `lastSelfWriteTime` mechanism to suppress FileWatcher feedback loops.
- **SettingsStore** (`Settings/SettingsStore.swift`): singleton wrapping `UserDefaults`. Handles storage path via security-scoped bookmarks.
- **MarkdownEditor** (`Editor/MarkdownEditor.swift`): WKWebView hosting CodeMirror 6. Communicates via `window.webkit.messageHandlers.editor`. JS exposes `window.__editorSetText(json)`.

## Storage layout

```
<notesRoot>/
  db.json          # Database struct: { schemaVersion, notes: { [uuid]: Note } }
  notes/
    <uuid>.md      # One file per note
```

Default `notesRoot` is `~/Documents/only-stickies`; user can override via Settings (stored as security-scoped bookmark).

## Testing patterns

- Tests use `TestStorage` (`only-stickiesTests/Mocks/TestStorage.swift`) — creates a temp directory that auto-cleans in `deinit`. Each test gets an isolated store.
- Test files mirror source structure: `Storage/NoteStoreTests.swift`, `Models/NoteTests.swift`, etc.
- No CI configured — tests run locally via xcodebuild.

## Distribution

`make-dmg.sh` builds a Release archive and packages it into a `.dmg` in `dist/`.

## Gotchas

- App sandbox is **disabled** (`com.apple.security.app-sandbox: false`) in entitlements.
- `DEVELOPMENT_TEAM` is empty in `project.yml` — must be set for code signing, or use automatic signing in Xcode.
- `MarkdownEditor.setContent` deduplicates identical calls to prevent file-watcher feedback loops from clobbering the cursor. Don't bypass this.
- `FileWatcher` + `NoteStore.lastSelfWriteTime` together prevent write→watch→setContent→cursor-reset cycles. Changes to either side need the other.
