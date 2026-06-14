import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { existsSync } from 'node:fs';
import { join } from 'node:path';

const root = new URL('..', import.meta.url);

async function readProjectFile(path) {
  return readFile(new URL(path, root), 'utf8');
}

test('Electron spike files live under editor-build and reuse Editor Web Core', async () => {
  const files = [
    'electron/main.js',
    'electron/preload.js',
    'electron/index.html',
    'electron/renderer.js',
  ];

  for (const file of files) {
    assert.equal(existsSync(join(root.pathname, file)), true, `${file} should exist`);
  }

  const renderer = await readProjectFile('electron/renderer.js');
  assert.match(renderer, /from '\.\.\/src\/boot\.js'/);
  assert.match(renderer, /from '\.\.\/src\/hostBridge\.js'/);
  assert.match(renderer, /platform:\s*'browser'/);
});

test('Electron spike exposes a dev script without changing the macOS app entrypoint', async () => {
  const pkg = JSON.parse(await readProjectFile('package.json'));

  assert.equal(pkg.scripts['electron:dev'], 'electron electron/main.js');
  assert.equal(pkg.devDependencies.electron, '^31.0.0');
  assert.equal(pkg.scripts.build, 'node esbuild.config.mjs');
});

test('Electron preload exposes the same host message shape as the WebKit bridge', async () => {
  const preload = await readProjectFile('electron/preload.js');

  assert.match(preload, /contextBridge\.exposeInMainWorld\('onlyStickiesHost'/);
  assert.match(preload, /editor:message/);
  assert.match(preload, /type:\s*'ready'/);
  assert.match(preload, /type:\s*'change'/);
});

test('Electron main process supports command-line smoke verification', async () => {
  const main = await readProjectFile('electron/main.js');

  assert.match(main, /ONLY_STICKIES_ELECTRON_SMOKE/);
  assert.match(main, /did-finish-load/);
  assert.match(main, /app\.quit\(\)/);
});
