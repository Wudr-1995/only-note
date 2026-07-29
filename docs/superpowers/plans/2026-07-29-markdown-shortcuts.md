# Markdown Shortcuts Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add host-agnostic Markdown keyboard shortcuts and first-pass syntax commands to the CodeMirror editor.

**Architecture:** Markdown command behavior lives in `editor-build/src/markdownCommands.js` and is exercised by Node tests. Shortcut binding lives in `editor-build/src/markdownKeymap.js` and is added to the shared CodeMirror extension list in `boot.js`, so WKWebView and Electron use the same implementation.

**Tech Stack:** CodeMirror 6, Node `node:test`, jsdom, esbuild, Swift/AppKit/WKWebView host.

## Global Constraints

- Formatting shortcuts stay inside Editor Web Core, not Swift/AppKit.
- Swift/AppKit keeps application-level shortcuts such as `Cmd+N`, `Cmd+W`, `Cmd+Shift+N`, and current `Cmd+E`.
- Commands dispatch CodeMirror transactions only and avoid WKWebView-specific DOM manipulation.
- First pass supports ATX headings, blockquote markers, unordered lists, ordered lists, inline code, bold, italic, links, and fenced code blocks.
- Deferred syntax features are tables, task list toggling, images, footnotes, strikethrough, nested list indentation commands, and language-aware fenced code autocomplete/highlighting.

---

### Task 1: Markdown Command Helpers

**Files:**
- Create: `editor-build/src/markdownCommands.js`
- Create: `editor-build/test/markdownCommands.test.js`

**Interfaces:**
- Produces: `toggleBold(view): boolean`
- Produces: `toggleItalic(view): boolean`
- Produces: `toggleInlineCode(view): boolean`
- Produces: `insertLink(view): boolean`
- Produces: `toggleHeading(level: 1 | 2 | 3): (view) => boolean`
- Produces: `toggleQuote(view): boolean`
- Produces: `toggleUnorderedList(view): boolean`
- Produces: `toggleOrderedList(view): boolean`
- Produces: `toggleFencedCode(view): boolean`

- [ ] **Step 1: Write failing inline command tests**

Create `editor-build/test/markdownCommands.test.js` with tests that construct an `EditorView` in jsdom and call `toggleBold`, `toggleItalic`, `toggleInlineCode`, and `insertLink`.

Expected examples:

```js
assert.equal(runCommand('hello', { anchor: 0, head: 5 }, toggleBold).doc, '**hello**');
assert.equal(runCommand('**hello**', { anchor: 2, head: 7 }, toggleBold).doc, 'hello');
assert.equal(runCommand('hello', { anchor: 0, head: 5 }, toggleItalic).doc, '*hello*');
assert.equal(runCommand('`code`', { anchor: 1, head: 5 }, toggleInlineCode).doc, 'code');
assert.equal(runCommand('site', { anchor: 0, head: 4 }, insertLink).doc, '[site](url)');
```

- [ ] **Step 2: Verify inline command tests fail**

Run: `cd editor-build && npm test -- markdownCommands`

Expected: FAIL because `../src/markdownCommands.js` does not exist.

- [ ] **Step 3: Implement inline commands**

Implement helper functions:

```js
function wrapSelection(view, marker, placeholder)
function selectionHasWrapping(state, range, open, close)
function replaceSelection(view, changes, selection)
```

Use `view.state.selection.main` for the first pass. For empty selections, insert placeholder text and select the placeholder.

- [ ] **Step 4: Verify inline command tests pass**

Run: `cd editor-build && npm test -- markdownCommands`

Expected: PASS for inline command tests.

- [ ] **Step 5: Add failing block command tests**

Extend `markdownCommands.test.js` for:

```js
assert.equal(runCommand('Title', 0, toggleHeading(2)).doc, '## Title');
assert.equal(runCommand('## Title', 3, toggleHeading(2)).doc, 'Title');
assert.equal(runCommand('a\nb', { anchor: 0, head: 3 }, toggleQuote).doc, '> a\n> b');
assert.equal(runCommand('- a\n- b', { anchor: 0, head: 7 }, toggleUnorderedList).doc, 'a\nb');
assert.equal(runCommand('a\nb', { anchor: 0, head: 3 }, toggleOrderedList).doc, '1. a\n2. b');
assert.equal(runCommand('print(1)', { anchor: 0, head: 8 }, toggleFencedCode).doc, '```\nprint(1)\n```');
```

- [ ] **Step 6: Verify block command tests fail**

Run: `cd editor-build && npm test -- markdownCommands`

Expected: FAIL because block commands are not implemented.

- [ ] **Step 7: Implement block commands**

Implement line-range helpers:

```js
function selectedLineRange(state)
function mapSelectedLines(state, transformLine)
function toggleLinePrefix(view, prefix, existingPrefixPattern)
```

Implement fenced-code wrap/unwrap around selected lines. Use plain triple backticks without language for first pass.

- [ ] **Step 8: Verify command tests pass**

Run: `cd editor-build && npm test -- markdownCommands`

Expected: PASS.

---

### Task 2: Markdown Keymap Integration

**Files:**
- Create: `editor-build/src/markdownKeymap.js`
- Create: `editor-build/test/markdownKeymap.test.js`
- Modify: `editor-build/src/boot.js`
- Modify: `editor-build/test/boot.test.js`

**Interfaces:**
- Consumes command exports from `markdownCommands.js`.
- Produces: `markdownKeymap: Array<{ key: string, run: (view) => boolean }>`

- [ ] **Step 1: Write failing keymap tests**

Create `markdownKeymap.test.js`:

```js
import test from 'node:test';
import assert from 'node:assert/strict';
import { markdownKeymap } from '../src/markdownKeymap.js';

test('markdownKeymap exports expected macOS markdown bindings', () => {
  const keys = markdownKeymap.map((binding) => binding.key).sort();
  assert.deepEqual(keys, [
    'Mod-Alt-1',
    'Mod-Alt-2',
    'Mod-Alt-3',
    'Mod-B',
    'Mod-I',
    'Mod-K',
    'Mod-Shift-.',
    'Mod-Shift-7',
    'Mod-Shift-8',
    'Mod-Shift-C',
    'Mod-`',
  ].sort());
});
```

- [ ] **Step 2: Verify keymap test fails**

Run: `cd editor-build && npm test -- markdownKeymap`

Expected: FAIL because `markdownKeymap.js` does not exist.

- [ ] **Step 3: Implement keymap module**

Create `markdownKeymap.js` and map:

- `Mod-B` → `toggleBold`
- `Mod-I` → `toggleItalic`
- ``Mod-` `` → `toggleInlineCode`
- `Mod-K` → `insertLink`
- `Mod-Alt-1/2/3` → `toggleHeading(1/2/3)`
- `Mod-Shift-.` → `toggleQuote`
- `Mod-Shift-8` → `toggleUnorderedList`
- `Mod-Shift-7` → `toggleOrderedList`
- `Mod-Shift-C` → `toggleFencedCode`

- [ ] **Step 4: Verify keymap test passes**

Run: `cd editor-build && npm test -- markdownKeymap`

Expected: PASS.

- [ ] **Step 5: Write failing boot integration test**

Extend `boot.test.js` with a test that passes a sentinel keymap:

```js
test('buildEditorExtensions includes markdown keymap before default keymap', () => {
  const markdownKeyBinding = { key: 'Mod-B', run: () => true };
  const extensions = buildEditorExtensions({
    markdownKeymapExtension: keymap.of([markdownKeyBinding]),
  });

  assert.equal(extensions.includes(markdownKeyBinding), false);
  assert.equal(extensions.some((extension) => String(extension).includes('Mod-B')), true);
});
```

If direct keymap extension introspection is brittle, instead export `buildMarkdownKeymapExtension(markdownKeymap)` from `boot.js` and assert it is included by identity.

- [ ] **Step 6: Verify boot integration test fails**

Run: `cd editor-build && npm test -- boot`

Expected: FAIL because `boot.js` does not expose or include the injected markdown keymap extension.

- [ ] **Step 7: Integrate keymap in `boot.js`**

Import `markdownKeymap` and add a small injection point:

```js
const markdownKeymapExtension = options.markdownKeymapExtension ?? keymap.of(markdownKeymap);
extensions.push(markdownKeymapExtension);
```

Place it before `keymap.of(defaultKeymap)`.

- [ ] **Step 8: Verify boot integration passes**

Run: `cd editor-build && npm test -- boot`

Expected: PASS.

---

### Task 3: Build, App Verification, And Docs

**Files:**
- Modify: `docs/editor-regression-checklist.md`

**Interfaces:**
- Consumes keymap integrated by Task 2.
- Produces tested build artifact consumed by the macOS app.

- [ ] **Step 1: Add shortcut cases to regression checklist**

Append manual checks for each first-pass shortcut:

- Inline: `Cmd+B`, `Cmd+I`, ``Cmd+` ``, `Cmd+K`.
- Block: `Cmd+Option+1/2/3`, `Cmd+Shift+.`, `Cmd+Shift+7`, `Cmd+Shift+8`, `Cmd+Shift+C`.
- Confirm source/live toggle still works after applying shortcuts.
- Confirm app restart preserves plain Markdown.

- [ ] **Step 2: Run Node tests**

Run: `cd editor-build && npm test`

Expected: PASS.

- [ ] **Step 3: Rebuild editor bundle**

Run: `cd editor-build && npm run build`

Expected: PASS and regenerates ignored `only-stickies/Editor/Resources/codemirror.bundle.js`.

- [ ] **Step 4: Run Xcode Debug build**

Run:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
xcodebuild -project only-stickies.xcodeproj \
  -scheme only-stickies \
  -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath build/DerivedData \
  build
```

Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 5: Manual smoke**

Open:

```sh
open build/DerivedData/Build/Products/Debug/only-stickies.app
```

Manual expected result:

- Each shortcut changes Markdown as designed.
- Text remains editable in WKWebView.
- `Cmd+E` still switches source/live.
- Quit and reopen restores the note content.

- [ ] **Step 6: Commit implementation**

Run:

```sh
git add editor-build/src/markdownCommands.js editor-build/src/markdownKeymap.js editor-build/src/boot.js editor-build/test/markdownCommands.test.js editor-build/test/markdownKeymap.test.js editor-build/test/boot.test.js docs/editor-regression-checklist.md
git commit -m "feat(editor): add markdown shortcuts"
```
