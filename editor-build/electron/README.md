# Electron Spike

This is a small feasibility shell for the Editor Web Core. It is not the product
app and does not replace the Swift/AppKit macOS shell.

## Run

```sh
cd editor-build
npm run electron:dev
```

The window loads `electron/renderer.js`, which imports the same editor core from
`../src/boot.js`, `../src/hostBridge.js`, and `../src/modes.js`.

## Smoke Verification

```sh
cd editor-build
ONLY_STICKIES_ELECTRON_SMOKE=1 npm run electron:dev
```

Smoke mode opens the Electron window, waits for the renderer to finish loading,
then quits automatically.

## Scope

- Verifies that Electron can host the extracted Editor Web Core.
- Uses a preload bridge that forwards editor messages to the Electron main
  process.
- Keeps `platform: 'browser'` so WebKit-specific selection patches are not used.
- Does not implement note storage, sticky window management, menus, or native
  cross-platform packaging.
