import test from 'node:test';
import assert from 'node:assert/strict';
import { markdownKeymap } from '../src/markdownKeymap.js';

test('markdownKeymap exports expected markdown shortcut bindings', () => {
  const keys = markdownKeymap.map((binding) => binding.key).sort();

  assert.deepEqual(keys, [
    'Mod-Alt-1',
    'Mod-Alt-2',
    'Mod-Alt-3',
    'Mod-b',
    'Mod-i',
    'Mod-k',
    'Mod-Shift-.',
    'Mod-Shift-7',
    'Mod-Shift-8',
    'Mod-Shift-b',
    'Mod-Shift-c',
    'Mod-Shift-i',
    'Mod-Shift-k',
    'Mod-`',
  ].sort());
});

test('markdownKeymap bindings all run commands', () => {
  for (const binding of markdownKeymap) {
    assert.equal(typeof binding.run, 'function');
  }
});
