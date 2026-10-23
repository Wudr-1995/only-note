import test from 'node:test';
import assert from 'node:assert/strict';
import { markdownKeymap } from '../src/markdownKeymap.js';

test('markdownKeymap exports expected markdown shortcut bindings', () => {
  const keys = markdownKeymap.map((binding) => binding.key).sort();

  assert.deepEqual(keys, [
    'Enter',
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
    'Mod-Alt-`',
    'Tab',
  ].sort());
});

test('window cycling shortcuts are reserved for macOS instead of inline code', () => {
  assert.equal(markdownKeymap.some((binding) => binding.key === 'Mod-`' || binding.key === 'Mod-Shift-`'), false);
  assert.equal(typeof markdownKeymap.find((binding) => binding.key === 'Mod-Alt-`')?.run, 'function');
});

test('markdownKeymap bindings all run commands', () => {
  for (const binding of markdownKeymap) {
    assert.equal(typeof binding.run, 'function');
  }
});

test('Tab binding handles Shift-Tab through CodeMirror shift command', () => {
  const tab = markdownKeymap.find((binding) => binding.key === 'Tab');

  assert.equal(typeof tab?.run, 'function');
  assert.equal(typeof tab?.shift, 'function');
  assert.equal(markdownKeymap.some((binding) => binding.key === 'Shift-Tab'), false);
});
