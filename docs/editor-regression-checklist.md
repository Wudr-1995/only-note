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

### Delete Sticky

- Create a sticky with recognizable first-line text.
- Right-click the sticky and choose `Delete`.
- Confirm the destructive alert appears; click `Delete`.
- Confirm the sticky disappears from the screen.
- Confirm the note no longer appears under `File > Show Sticky`.
- Confirm the note's `.md` file is no longer under the active storage `notes/` folder.
- Confirm the deleted `.md` file is in Trash when the active storage volume supports Trash.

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
- Click `Change...`, choose a folder, and confirm a dialog offers `Move Existing Stickies`, `Use This Folder Only`, and `Cancel`.
- Choose `Use This Folder Only` and confirm Storage switches to `Custom Location` without moving old files.
- Choose `Move Existing Stickies` with an empty folder and confirm `db.json`, `notes/`, and `assets/` are copied to the selected folder.
- Choose `Move Existing Stickies` with a folder that already contains `db.json`, `notes/`, or `assets/`; confirm an error appears and Storage remains unchanged.
- Restart the app and confirm stickies are loaded from the newly selected folder.
- Click `Export Backup...`, choose a folder, and confirm a timestamped `only-stickies-backup-*` folder is created.
- Confirm the backup folder contains `db.json` and `notes/`.
- Export twice within the same minute and confirm the second export does not overwrite the first.
- Click `Use Default` and confirm Storage returns to `~/Documents/only-stickies`.
- Confirm `Use Default` is disabled while the default storage folder is active.
- Move Default Font Size across the slider range and confirm it stays within 10...20 pt.

External edit conflicts:

- Create or open a sticky and type `original`.
- Edit the same sticky in the app so the open editor contains `local`.
- In Finder or Terminal, edit the corresponding `notes/<uuid>.md` file so it contains `external`.
- Return to the app and wait for the file watcher.
- Confirm an alert appears with `Keep Mine`, `Use Disk Version`, and `Save Copy`.
- Choose `Keep Mine` and confirm the `.md` file contains `local`.
- Repeat the conflict and choose `Use Disk Version`; confirm the sticky shows `external`.
- Repeat the conflict and choose `Save Copy`; confirm a second sticky is created for the disk version while the original keeps the local text.

First launch:

- On a fresh profile, confirm the onboarding window appears.
- Click `Use Default Location` and confirm the app starts with `~/Documents/only-stickies`.
- On a fresh profile, click `Choose...`, select a custom folder, then click `Get Started`.
- Confirm Settings shows `Custom Location` for the chosen folder.

Release packaging:

- Run `./make-dmg.sh` and confirm a `.dmg` is created under `dist/`.
- Mount the `.dmg` and confirm it contains `only-stickies.app` and an `Applications` shortcut.
- Drag the app to `Applications` and launch it.
- Confirm the app icon, signing identity, and notarization status before external distribution.

Markdown shortcuts:

| Shortcut | Expected behavior |
| --- | --- |
| `Cmd+B` / `Cmd+Shift+B` | Toggle bold using `**text**`. |
| `Cmd+I` / `Cmd+Shift+I` | Toggle italic using `*text*`. |
| ``Cmd+Option+` `` | Toggle inline code using backticks. |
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

### Links

Input:

```markdown
[OpenAI](https://openai.com)
[Mail](mailto:name@example.com)
```

Steps:

- Put the cursor on a different line.
- `Cmd`-click the rendered link label.
- Put the cursor inside the link line.
- Toggle source/live mode with `Cmd+E`.

Expected:

- Inactive Markdown links hide `[`, `]`, `(`, URL, and `)` markers.
- Inactive links show only the label with link styling.
- `Cmd`-click opens `http`, `https`, and `mailto` links without adding an extra cursor.
- Active link lines show raw Markdown so the URL remains editable.
- Source mode always shows raw Markdown.

### Footnotes

Input:

```markdown
Text with a note[^1]

[^1]: Footnote body
```

Steps:

- Put the cursor on a different line.
- Put the cursor inside the footnote reference line.
- Put the cursor inside the footnote definition line.
- Toggle source/live mode with `Cmd+E`.

Expected:

- Inactive footnote references hide `[^` and `]` and show the label as a small superscript.
- Inactive footnote definitions hide `[^`, `]`, and `:` and keep the footnote body visible.
- Active footnote lines show raw Markdown so the reference and definition remain editable.
- Source mode always shows raw Markdown.

### Images

Input:

```markdown
![Alt](../assets/<note-id>/photo.png)
```

Steps:

- Drag a `.png` or `.jpg` from Finder into the sticky editor.
- Drag the same file again.
- Copy a `.png` or `.jpg` from Finder and paste it into the sticky editor.
- Copy a screenshot or bitmap image and paste it into the sticky editor.
- Put the cursor inside the generated image Markdown line.
- Toggle source/live mode with `Cmd+E`.

Expected:

- The image file is copied under `assets/<note-id>/`.
- The note receives an inserted `![name](../assets/<note-id>/<file>)` Markdown image.
- Pasted bitmap images are saved as `Pasted Image.png` with duplicate suffixes as needed.
- Duplicate filenames are preserved by appending `-1`, `-2`, and so on.
- Inactive image lines render as image previews.
- Active image lines show raw Markdown so the path remains editable.
- Source mode always shows raw Markdown.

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

### Tables

Input:

```markdown
| Name | Done |
| --- | --- |
| Task | yes |
```

Steps:

- Put the cursor below the table.
- Put the cursor inside the header, separator, and body rows.
- Toggle source/live mode with `Cmd+E`.

Expected:

- Inactive table rows render with cell styling.
- The separator row renders as a divider instead of raw `---` text.
- When the cursor enters any table row, the whole table block shows raw Markdown for editing.
- Source mode always shows raw Markdown.
- Editing outside the table remains responsive.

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
- Select `alpha`, press ``Cmd+Option+` ``.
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

### Sticky window cycling

- With three visible stickies, press ``Cmd+` `` repeatedly: visit each sticky and wrap around.
- Press ``Cmd+Shift+` `` to cycle backward. Hidden stickies should be skipped.
- The shortcuts must work while another app remains active, without changing note text.
