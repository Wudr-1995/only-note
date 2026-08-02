# Editor Regression Checklist

> Purpose: keep WKWebView and Electron editor behavior comparable while the
> Editor Web Core is being stabilized. Run this after changes to
> `editor-build/src/decorations.js`, `editor-build/src/boot.js`,
> `editor-build/src/platformPatches/`, `only-stickies/Editor/MarkdownEditor.swift`,
> or the editor CSS.

## Current Architecture Baseline

- Product shell: Swift/AppKit `NSPanel` + `WKWebView`.
- Editor core: CodeMirror 6 modules under `editor-build/src/`.
- App-level shortcuts are handled by AppKit. `Cmd+E` is routed through
  `StickyPanel.performKeyEquivalent` so the WebView does not swallow source/live
  toggles.
- Markdown formatting shortcuts are handled by the shared CodeMirror Web Core in
  `editor-build/src/markdownKeymap.js`.
- WKWebView-specific behavior:
  - enabled: `createWebKitSelectionGuard`
  - disabled: custom `beforeinput` interception
- Electron status: spike harness only, not product shell.
- Bundle rule: after JS/CSS editor changes, run `cd editor-build && npm run build`.
- Runtime rule: existing sticky windows do not hot reload the rebuilt bundle; quit and reopen the app before manual verification.

## Automated Checks

Run from repo root unless a command says otherwise.

```sh
cd editor-build
npm test
npm run build
```

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
xcodebuild -project only-stickies.xcodeproj \
  -scheme only-stickies \
  -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath build/DerivedData \
  build
```

Optional Electron smoke:

```sh
cd editor-build
ONLY_STICKIES_ELECTRON_SMOKE=1 npm run electron:dev
```

## Manual WKWebView Checklist

Use the Debug build at:

```text
build/DerivedData/Build/Products/Debug/only-stickies.app
```

Before testing, quit any already-running app instance and reopen the Debug build.

### Basic Editing

- Type plain English text continuously for at least 20 characters.
- Type Chinese text through IME composition.
- Press Enter several times between normal lines.
- Use Backspace across a line boundary.
- Paste multi-line plain text.
- Confirm text persists after closing and reopening the sticky.

Expected:

- Characters appear once.
- Cursor stays where typed.
- No input freezes.
- No recently typed text disappears after save/file watcher events.

### Source / Live Mode

- Press `Cmd+E` to enter source mode.
- Edit raw Markdown.
- Press `Cmd+E` again to return to live mode.
- Press `Cmd+Shift+E` once while editing.

Expected:

- Source mode shows raw Markdown markers.
- Live mode restores decorations.
- Cursor remains editable after both toggles.
- `Cmd+Shift+E` does not toggle source mode.

### Sticky Color

- Create or open a sticky.
- Change its color from the context menu.
- Repeat for at least two colors.

Expected:

- The titlebar and editor area use the same sticky background color.
- Markdown live-preview styling remains readable on the selected color.
- Changing color does not disturb focus, cursor position, or content.

### Shortcut Matrix

App-level shortcuts:

| Shortcut | Scope | Expected behavior |
| --- | --- | --- |
| `Cmd+E` | Sticky window | Toggle source/live mode. |
| `Cmd+W` | Sticky window/File menu | Close the current sticky window without deleting its note file. |
| `Cmd+Shift+N` | Global/app | Create a new sticky. |
| `Cmd+Shift+O` | File menu | Open the sticky search switcher. |
| `Cmd+Q` | App menu | Quit only-stickies. |

File menu:

- `Show Sticky` is a submenu of saved stickies.
- Items are sorted by `modifiedAt`, newest first.
- Item titles use `TitleExtractor`: the first non-blank note line, with leading
  Markdown heading markers removed.
- Visible stickies are checked in `Show Sticky`; hidden stickies are unchecked.
- Duplicate note titles are disambiguated with a compact modified timestamp.
- Selecting an item shows only that sticky; it does not show every hidden sticky.
- `Open Sticky...` opens a search window; typing filters titles and bodies.
- In the search window, Up/Down moves the selected result.
- In the search window, Return opens the selected sticky and Escape closes the window.
- Body matches show a compact preview around the matching text.
- A query with no matches shows `No stickies found`.

Settings:

- Open Settings with `Cmd+,`.
- Confirm Storage shows either `Default Location` or `Custom Location`.
- Confirm the storage path truncates in the middle when the window is narrow.
- Click `Reveal in Finder` and confirm Finder selects or opens the current storage folder.
- Click `Change...`, choose a folder, and confirm Storage switches to `Custom Location`.
- Click `Use Default` and confirm Storage returns to `~/Documents/only-stickies`.
- Confirm `Use Default` is disabled while the default storage folder is active.
- Move Default Font Size across the slider range and confirm it stays within 10...20 pt.

Markdown shortcuts:

| Shortcut | Expected behavior |
| --- | --- |
| `Cmd+B` / `Cmd+Shift+B` | Toggle bold using `**text**`. |
| `Cmd+I` / `Cmd+Shift+I` | Toggle italic using `*text*`. |
| ``Cmd+` `` | Toggle inline code using backticks. |
| `Cmd+K` / `Cmd+Shift+K` | Insert `[text](url)` link Markdown. |
| `Cmd+Option+1` | Toggle heading level 1. |
| `Cmd+Option+2` | Toggle heading level 2. |
| `Cmd+Option+3` | Toggle heading level 3. |
| `Cmd+Shift+.` | Toggle blockquote markers. |
| `Cmd+Shift+8` | Toggle unordered list markers. |
| `Cmd+Shift+7` | Toggle ordered list markers. |
| `Cmd+Shift+C` | Toggle fenced code block. |

### Headings

Input:

```markdown
# Heading
## Heading 2
```

Expected:

- Inactive heading markers are hidden in live mode.
- Heading text is styled.
- Active heading line remains editable and does not jump to document start.

### Blockquote

Input:

```markdown
> a
>
> b
```

Steps:

- Type `> a`, press Enter.
- Confirm a continued `>` line appears.
- Press Enter on an empty quote line.

Expected:

- Quote text is styled.
- Empty quote line has visible quote styling, not a blank dead line.
- Pressing Enter on an empty quote line exits quote mode cleanly.

### Inline Code

Input:

```markdown
`code`
```

Expected:

- Backticks hide when inactive.
- Code text remains visible and styled.
- Editing inside the inline code does not freeze input.

### Fenced Code

Input:

````markdown
```python
import pathlib
print(pathlib.Path.cwd())
```
````

Expected:

- Opening fence and language hide when inactive.
- Closing fence is visible when active.
- Code block rows share a continuous block background.
- Python, JavaScript/TypeScript/JSX/TSX, Swift, and Shell highlight keywords,
  strings, numbers, and comments.
- JSON, HTML, and CSS aliases currently receive lightweight generic token
  styling where the tokenizer can identify strings, numbers, and comments; they
  are not full language parsers.
- Typing inside the code block remains editable.

### Lists

Input:

```markdown
- a
- b

1. a
2. b
```

Steps:

- Type `- a`, press Enter.
- Type another item.
- Press Enter on an empty list item.
- Repeat with `1. a`.

Expected:

- Bullet and ordered markers stay visible as editing anchors.
- Continued list marker after Enter is visible.
- Empty list item Enter exits the list cleanly.
- Cursor does not disappear or jump to the start.

### Markdown Shortcuts

Use both selected text and an empty cursor where applicable.

Input:

```markdown
alpha
beta
```

Steps:

- Select `alpha`, press `Cmd+B`; also verify `Cmd+Shift+B` if your keyboard layout requires it.
- Select `alpha`, press `Cmd+I`; also verify `Cmd+Shift+I` if your keyboard layout requires it.
- Select `alpha`, press ``Cmd+` ``.
- Select `alpha`, press `Cmd+K`; also verify `Cmd+Shift+K` if your keyboard layout requires it.
- Put the cursor on a normal line and press `Cmd+Option+1`, `Cmd+Option+2`, and `Cmd+Option+3`.
- Select two lines and press `Cmd+Shift+.`, `Cmd+Shift+8`, and `Cmd+Shift+7`.
- Select one or more lines and press `Cmd+Shift+C`.
- Toggle each shortcut a second time where the command is intended to remove syntax.
- Press `Cmd+E` after using shortcuts, then press `Cmd+E` again.

Expected:

- Inline shortcuts produce `**text**`, `*text*`, `` `text` ``, and `[text](url)`.
- Empty inline shortcut selections insert a useful placeholder and keep it selected.
- Heading, quote, list, and fenced-code commands operate on the current line or selected lines.
- Repeating toggle shortcuts removes the generated Markdown for simple cases.
- Source mode shows plain Markdown, live mode renders it, and editing remains responsive.
- Quit and reopen the app; generated Markdown persists in the note.

## Electron Spike Comparison

Run:

```sh
cd editor-build
npm run electron:dev
```

Use the same manual checklist above inside the Electron spike window.
For automated coverage of the core live-preview cases:

```sh
cd editor-build
ONLY_STICKIES_ELECTRON_SMOKE=1 npm run electron:dev
```

Expected: exits with `[electron-smoke] PASS` after checking heading,
blockquote, inline code, fenced code block styling, fenced code highlighting,
and source/live mode switching.

Record differences in `docs/editor-debug-notes.md` under a dated entry:

- Scenario
- WKWebView result
- Electron result
- Whether the difference points to Web Core, WKWebView host, or Electron host

Decision rule:

- If a bug reproduces in both WKWebView and Electron, treat it as Editor Web Core.
- If a bug reproduces only in WKWebView, inspect Swift/WKWebView host and WebKit patches first.
- If a bug reproduces only in Electron, keep it inside the spike and do not change the product shell.
