# Editor Core Cross-Platform Refactor Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Extract the CodeMirror editor into a host-agnostic Editor Web Core while preserving the current macOS WKWebView behavior.

**Architecture:** Keep Swift/AppKit as the macOS shell. Split the editor JavaScript into boot, bridge, mode, and WKWebView patch modules. Use tests around the host bridge and mode extension selection before changing production code.

**Tech Stack:** Swift/AppKit/WKWebView, CodeMirror 6, esbuild, Node test runner, jsdom.

---

## File Structure

- Create `editor-build/src/hostBridge.js`: host abstraction and WKWebView adapter.
- Create `editor-build/src/modes.js`: editor mode constants and mode helpers.
- Create `editor-build/src/platformPatches/webkitSelectionPatch.js`: WKWebView selection guard and beforeinput patch.
- Create `editor-build/src/boot.js`: `createEditor` and editor reconfiguration logic.
- Modify `editor-build/src/editor.js`: thin global API wrapper.
- Create `editor-build/test/hostBridge.test.js`: host adapter tests.
- Create `editor-build/test/modes.test.js`: source/live mode tests.
- Modify `editor-build/package.json`: add Node test command.
- Create `editor-build/dev/index.html`: browser debug harness.
- Modify `only-stickies/Editor/Resources/editor.html`: pass WKWebView host options into `__editorBoot`.
- Modify `only-stickies/Editor/MarkdownEditor.swift`: call JS source mode setter when `Cmd+E` toggles mode.

## Task 1: Host Bridge

**Files:**
- Create: `editor-build/test/hostBridge.test.js`
- Create: `editor-build/src/hostBridge.js`
- Modify: `editor-build/package.json`

- [ ] **Step 1: Write the failing test**

```js
import test from 'node:test';
import assert from 'node:assert/strict';
import { createHostBridge } from '../src/hostBridge.js';

test('createHostBridge posts structured messages through a supplied postMessage function', () => {
  const messages = [];
  const host = createHostBridge({
    postMessage: (message) => messages.push(message),
  });

  host.emit('ready');
  host.emit('change', { text: 'hello' });
  host.emit('log', { text: 'debug' });

  assert.deepEqual(messages, [
    { type: 'ready' },
    { type: 'change', text: 'hello' },
    { type: 'log', text: 'debug' },
  ]);
});

test('createHostBridge is safe when no postMessage function exists', () => {
  const host = createHostBridge();

  assert.doesNotThrow(() => {
    host.emit('error', { text: 'not connected' });
  });
});
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd editor-build && npm test -- hostBridge`

Expected: fails with module not found for `../src/hostBridge.js`.

- [ ] **Step 3: Implement host bridge and test command**

```js
export function createHostBridge(options = {}) {
  const postMessage = typeof options.postMessage === 'function'
    ? options.postMessage
    : null;

  return {
    emit(type, payload = {}) {
      if (!postMessage) return;
      postMessage({ type, ...payload });
    },
  };
}

export function createWebKitHostBridge(win = window) {
  const postMessage = win.webkit?.messageHandlers?.editor?.postMessage;
  return createHostBridge({
    postMessage: typeof postMessage === 'function'
      ? (message) => postMessage.call(win.webkit.messageHandlers.editor, message)
      : null,
  });
}
```

Add this script to `editor-build/package.json`:

```json
"test": "node --test"
```

- [ ] **Step 4: Run test to verify it passes**

Run: `cd editor-build && npm test -- hostBridge`

Expected: test passes.

## Task 2: Mode Helpers

**Files:**
- Create: `editor-build/test/modes.test.js`
- Create: `editor-build/src/modes.js`

- [ ] **Step 1: Write the failing test**

```js
import test from 'node:test';
import assert from 'node:assert/strict';
import {
  EDITOR_MODES,
  normalizeEditorMode,
  shouldUseLivePreview,
} from '../src/modes.js';

test('normalizeEditorMode accepts live and source', () => {
  assert.equal(normalizeEditorMode('live'), EDITOR_MODES.live);
  assert.equal(normalizeEditorMode('source'), EDITOR_MODES.source);
});

test('normalizeEditorMode defaults unknown values to live', () => {
  assert.equal(normalizeEditorMode(undefined), EDITOR_MODES.live);
  assert.equal(normalizeEditorMode('reading'), EDITOR_MODES.live);
});

test('shouldUseLivePreview only enables decorations for live mode', () => {
  assert.equal(shouldUseLivePreview('live'), true);
  assert.equal(shouldUseLivePreview('source'), false);
});
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd editor-build && npm test -- modes`

Expected: fails with module not found for `../src/modes.js`.

- [ ] **Step 3: Implement mode helpers**

```js
export const EDITOR_MODES = Object.freeze({
  live: 'live',
  source: 'source',
});

export function normalizeEditorMode(mode) {
  return mode === EDITOR_MODES.source ? EDITOR_MODES.source : EDITOR_MODES.live;
}

export function shouldUseLivePreview(mode) {
  return normalizeEditorMode(mode) === EDITOR_MODES.live;
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `cd editor-build && npm test -- modes`

Expected: test passes.

## Task 3: Boot Module And WKWebView Patch Isolation

**Files:**
- Create: `editor-build/src/platformPatches/webkitSelectionPatch.js`
- Create: `editor-build/src/boot.js`
- Modify: `editor-build/src/editor.js`

- [ ] **Step 1: Move WKWebView selection code into `webkitSelectionPatch.js`**

Move the current `selectionGuard`, `setDomSelectionToState`, and `beforeinput` listener from `editor.js` into:

```js
import { EditorState, Transaction } from '@codemirror/state';

export function createWebKitSelectionGuard(host) {
  return EditorState.transactionFilter.of((tr) => {
    const ue = tr.annotation(Transaction.userEvent);
    if (ue !== 'select') return tr;
    if (tr.docChanged) return tr;
    if (!tr.selection) return tr;
    const next = tr.selection.main;
    if (next.head !== 0 || next.anchor !== 0) return tr;
    const prev = tr.startState.selection.main;
    if (prev.head === 0 && prev.anchor === 0) return tr;
    if (tr.startState.doc.length === 0) return tr;
    host.emit('log', { text: `selectionGuard: dropped spurious select->0` });
    return [];
  });
}

export function installWebKitBeforeInputPatch(view) {
  const setDomSelectionToState = (v) => {
    try {
      const doc = v.contentDOM.ownerDocument;
      const sel = doc.getSelection();
      if (!sel) return;
      const s = v.state.selection.main;
      const head = v.domAtPos(s.head, s.head > s.anchor ? -1 : 1);
      const anchor = v.domAtPos(s.anchor, s.anchor > s.head ? -1 : 1);
      const range = doc.createRange();
      range.setStart(anchor.node, anchor.offset);
      range.setEnd(head.node, head.offset);
      sel.removeAllRanges();
      sel.addRange(range);
    } catch {
      // best-effort
    }
  };

  view.contentDOM.addEventListener('beforeinput', (event) => {
    if (event.inputType !== 'insertText' || !event.data) return;
    if (view.inputState && view.inputState.composing >= 0) return;
    event.preventDefault();
    const main = view.state.selection.main;
    const text = event.data;
    const head = main.head;
    view.dispatch({
      changes: { from: head, to: head, insert: text },
      selection: { anchor: head + text.length, head: head + text.length },
      userEvent: 'input.type',
    });
    queueMicrotask(() => setDomSelectionToState(view));
  }, true);
}
```

- [ ] **Step 2: Create `boot.js`**

Create `createEditor(target, initialDoc, options)` that builds the CodeMirror view. Options:

```js
{
  host,
  mode: 'live',
  disableDecorations: false,
  platform: 'webkit' | 'browser'
}
```

Live mode includes `markdownDecorations()`. Source mode excludes it. WebKit platform includes the WebKit selection guard and beforeinput patch.

- [ ] **Step 3: Convert `editor.js` to a thin global wrapper**

`editor.js` should import `createEditor`, `createWebKitHostBridge`, and mode helpers. It should expose:

```js
window.__editorBoot = function(target, initialDoc, options = {}) { ... }
window.__editorSetText = function(text) { ... }
window.__editorSetSourceMode = function(source) { ... }
```

`__editorSetSourceMode(true)` switches to source mode. `false` switches to live mode.

- [ ] **Step 4: Run bundle build**

Run: `cd editor-build && npm run build`

Expected: esbuild succeeds.

## Task 4: Browser Debug Harness

**Files:**
- Create: `editor-build/dev/index.html`

- [ ] **Step 1: Add the debug harness**

Create a minimal page that loads `../src/editor.js` as a module in development mode if possible, or documents that it uses the built bundle after `npm run build`. The page includes buttons for source/live and sample Markdown text.

- [ ] **Step 2: Verify the harness file is static and harmless**

Run: `sed -n '1,220p' editor-build/dev/index.html`

Expected: page exists and does not reference Swift or WKWebView APIs directly.

## Task 5: Swift Source Mode Hook

**Files:**
- Modify: `only-stickies/Editor/MarkdownEditor.swift`

- [ ] **Step 1: Update `setSourceMode`**

After setting `isSourceMode`, call:

```swift
webView.evaluateJavaScript("window.__editorSetSourceMode(\(source ? "true" : "false"))",
                           completionHandler: nil)
```

- [ ] **Step 2: Run focused build**

Run: `xcodebuild -project only-stickies.xcodeproj -scheme only-stickies -configuration Debug -destination 'platform=macOS' build`

Expected: build succeeds.

## Task 6: Verification

**Files:**
- Modify as needed only to fix failures discovered by tests/build.

- [ ] **Step 1: Run editor tests**

Run: `cd editor-build && npm test`

Expected: all Node tests pass.

- [ ] **Step 2: Run editor bundle**

Run: `cd editor-build && npm run build`

Expected: bundle and sourcemap regenerate successfully.

- [ ] **Step 3: Run macOS build**

Run: `xcodebuild -project only-stickies.xcodeproj -scheme only-stickies -configuration Debug -destination 'platform=macOS' build`

Expected: build succeeds.

- [ ] **Step 4: Report dirty tree clearly**

Run: `git status --short`

Expected: only planned docs and editor refactor files are changed in addition to the pre-existing debug changes.
