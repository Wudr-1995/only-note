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
- **NoteStore** (`Storage/NoteStore.swift`): filesystem layer — `db.json` (JSON) + `notes/<uuid>.md` files. Keeps an in-memory copy of `db.json` so metadata edits don't re-read it from disk.
- **SettingsStore** (`Settings/SettingsStore.swift`): singleton wrapping `UserDefaults`. Handles storage path via security-scoped bookmarks **plus a plain-path fallback** (the bookmark dies when the app's signature changes).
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

- **跑 `xcodebuild test` 会打开用户真实的 notes 库 —— 不要在没隔离的情况下跑。**
  测试宿主就是这个 App 本体（不是 mock）：它按用户的 `storagePathBookmark`
  打开真实的 iCloud Drive 目录、给每条便签建控制器、跑完退出时 flush。
  2026-10-23 就是这么把用户全部 6 条便签正文清成 0 字节的。
  `AppDelegate.isRunningUnderTests` 为真时一律用临时目录 —— **别绕过它**。
- **落盘前必须先知道磁盘上原本是什么。** `StickyWindowController.lastKnownDiskBody`
  为 nil（还没从磁盘读过）时**不许写盘** —— 那种情况下 `currentBody` 是空的，
  写下去就是把用户的便签清空。空字符串是最危险的"有效值"。
- **存储位置解析失败不许删书签。** 书签是 security-scoped 的，绑在"创建它的
  那个 App"上；重新构建 = 新的 ad-hoc 签名 = 旧书签作废。删了就等于把用户
  的存储设置删掉，App 静默退回默认位置，用户看到的是"便签全没了"。
  现在靠 `SettingsStore` 里存的纯路径兜底自愈；实在打不开要说出来，不要静默换库。
- **db.json 读不出来不许抛错**：0 字节 / 解析失败 → 当成空库 + 备份 +
  告诉用户。直接抛错会让「新建便签」静默失败（只留孤儿 .md，不开窗）。
- **新建便签失败要清场 + 报错**（`WindowManager.creationFailurePresenter`）：
  不留孤儿 .md，并且把原因说出来，别只有一行 NSLog。
- App sandbox is **disabled** (`com.apple.security.app-sandbox: false`) in entitlements.
- `DEVELOPMENT_TEAM` is empty in `project.yml` — must be set for code signing, or use automatic signing in Xcode.
- `MarkdownEditor.setContent` deduplicates identical calls to prevent file-watcher feedback loops from clobbering the cursor. Don't bypass this.
- `FileWatcher` + 内容比对（`lastKnownDiskBody`）一起防止 write→watch→setContent→cursor-reset 循环。以前靠 0.5 秒时间窗，**那半秒里真·外部的改动会被静默吞掉** —— 已经换成比内容。
