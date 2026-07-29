# Electron Spike

This is a small feasibility shell for the Editor Web Core. It is not the product
app and does not replace the Swift/AppKit macOS shell.

## Run

```sh
cd editor-build
npm run electron:dev
```

The window loads the same built Editor Web Core bundle used by the WKWebView
host, then `electron/renderer.js` boots it with an Electron preload bridge.

## Smoke Verification

```sh
cd editor-build
ONLY_STICKIES_ELECTRON_SMOKE=1 npm run electron:dev
```

Smoke mode opens the Electron window, runs renderer DOM checks, prints
`[electron-smoke] PASS` or `[electron-smoke] FAIL`, then exits.

If Electron exits with `SIGKILL`, the local npm Electron binary may have a bad
signature after extraction. Rebuild and ad-hoc sign the local dev binary:

```sh
cd editor-build
npm rebuild electron
codesign --force --deep --sign - node_modules/electron/dist/Electron.app
```

## Scope

- Verifies that Electron can host the extracted Editor Web Core.
- Uses a preload bridge that forwards editor messages to the Electron main
  process.
- Keeps `platform: 'browser'` so WebKit-specific selection patches are not used.
- Checks heading, blockquote, inline code, fenced code block background,
  fenced code token highlighting, and source/live mode switching.
- Does not implement note storage, sticky window management, menus, or native
  cross-platform packaging.
