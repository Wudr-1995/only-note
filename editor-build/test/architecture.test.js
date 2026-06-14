import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';

const srcRoot = new URL('../src/', import.meta.url);

test('only hostBridge.js talks directly to window.webkit', () => {
  const files = [
    'boot.js',
    'decorations.js',
    'editor.js',
    'modes.js',
    'platformPatches/webkitSelectionPatch.js',
  ];

  const offenders = files.filter((file) => {
    const source = readFileSync(join(srcRoot.pathname, file), 'utf8');
    return source.includes('window.webkit');
  });

  assert.deepEqual(offenders, []);
});
