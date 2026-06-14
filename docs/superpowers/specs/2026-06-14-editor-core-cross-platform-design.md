# Editor Core Cross-Platform Refactor Design

**Date:** 2026-06-14
**Status:** Approved for phase 1 implementation

## Goal

Prepare only-stickies for a possible future Electron migration without rewriting the app now. The current Swift/AppKit macOS shell remains the product shell. The CodeMirror editor is refactored into a host-agnostic Editor Web Core that can run in WKWebView today and in a browser or Electron spike later.

## Decision

Do not migrate the whole app to Electron yet. First extract the editor into a reusable web core, add a real source/live mode boundary, and isolate WKWebView-specific selection patches. After that, build a small Electron spike that runs the same Editor Web Core against the historical cursor/rendering bug cases. Only if the spike is clearly more stable should Electron become the cross-platform product shell.

## Architecture

```text
only-stickies
  Platform Shell
    macOS today: Swift/AppKit/WKWebView
    future spike: Electron BrowserWindow

  Editor Web Core
    CodeMirror boot and teardown
    host bridge abstraction
    source/live/reading mode state
    Markdown live preview decorations
    WKWebView-specific platform patches
    browser debug harness

  Storage Core
    db.json schema
    notes/<uuid>.md
    title extraction
    file watcher behavior
```

## Editor Web Core Boundary

The editor core must not directly depend on Swift, WKWebView, or Electron. It exposes a small browser-level API:

```js
window.__editorBoot(target, initialDoc, options)
window.__editorSetText(text)
window.__editorSetSourceMode(source)
```

Internally, the editor talks to a host object:

```js
host.emit('ready')
host.emit('change', { text })
host.emit('log', { text })
host.emit('error', { text })
```

The WKWebView host adapter is the only module allowed to call `window.webkit.messageHandlers.editor.postMessage`. A future Electron adapter can implement the same host contract through preload or IPC.

## Modes

The first implementation supports two real modes:

- `live`: current Obsidian-like behavior. Markdown markers are hidden and styled off the active line; the active line keeps raw Markdown markers.
- `source`: raw Markdown editing. Live preview decorations are disabled. CodeMirror basics remain active.

`reading` is reserved as a future mode but is not implemented in this phase.

`Cmd+E` in Swift continues to call `setSourceMode`. Unlike the current no-op, the JS side must reconfigure the editor between source and live.

## WKWebView Patches

The current cursor fixes are preserved but moved behind a named patch module:

- selection guard for spurious `select -> 0` transactions
- capture-phase `beforeinput` handling for plain `insertText`
- DOM selection reassertion after manual dispatch

These patches are enabled for the WKWebView host and disabled by default in browser/Electron debug contexts. That keeps future Chromium testing from inheriting WebKit-only behavior.

## Debug Harness

Add a browser-loadable editor harness under `editor-build/dev/`. It must run the same Editor Web Core without Swift. The harness is used to test:

- source/live switching
- headings
- emphasis
- inline code
- fenced and indented code blocks
- blockquotes
- bullet and ordered lists
- historical cursor cases

This harness is not a product UI. It is a debugging and regression surface.

## Migration Gate

Electron migration is not part of phase 1. The gate for a later migration is:

1. The Editor Web Core runs in the browser harness.
2. The same core runs in a minimal Electron spike.
3. Historical cursor bugs are materially easier to debug or do not reproduce in Chromium.
4. Multi-window sticky behavior and filesystem watching are feasible in the spike.
5. The benefit justifies losing some macOS-native lightness.

## Non-Goals

- No full Electron app in this phase.
- No Tauri spike in this phase.
- No storage schema rewrite.
- No new Markdown feature expansion beyond source/live mode.
- No change to `.md + db.json` persistence.
- No removal of current Swift/AppKit windows.

## Acceptance Criteria

- Editor core no longer calls `window.webkit` outside the WKWebView host adapter.
- Swift/WKWebView still boots the editor and receives ready/change/log/error messages.
- `Cmd+E` switches between raw source mode and live preview mode.
- WKWebView cursor patches are isolated in a named platform patch module.
- `editor-build/dev/index.html` can run the same editor core in a normal browser-like environment.
- Existing CodeMirror bundle build still succeeds with `npm run build`.
