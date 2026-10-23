import test from 'node:test';
import assert from 'node:assert/strict';
import { normalizeVimMode, resolveVimMode, VIM_MODES } from '../src/vimMode.js';

test('normalizeVimMode maps the three top-level modes', () => {
  assert.equal(normalizeVimMode('normal'), 'normal');
  assert.equal(normalizeVimMode('insert'), 'insert');
  assert.equal(normalizeVimMode('visual'), 'visual');
});

test('normalizeVimMode collapses the two visual sub-modes', () => {
  // The vim plugin appends " line" / " block" to the visual mode.
  assert.equal(normalizeVimMode('visual line'), 'visual');
  assert.equal(normalizeVimMode('visual block'), 'visual');
});

test('normalizeVimMode is case and whitespace insensitive', () => {
  assert.equal(normalizeVimMode('NORMAL'), 'normal');
  assert.equal(normalizeVimMode('  Insert  '), 'insert');
});

test('normalizeVimMode treats replace mode as an insert variant', () => {
  // Vim's replace mode is an insert variant; the chip has no letter for it.
  assert.equal(normalizeVimMode('replace'), 'insert');
});

test('normalizeVimMode returns null for missing or unknown modes', () => {
  assert.equal(normalizeVimMode(null), null);
  assert.equal(normalizeVimMode(undefined), null);
  assert.equal(normalizeVimMode(''), null);
  assert.equal(normalizeVimMode('operator-pending'), null);
  assert.equal(normalizeVimMode(42), null);
});

test('normalizeVimMode only ever returns a known mode', () => {
  const samples = ['normal', 'insert', 'visual', 'visual line', 'visual block', 'x', '', null];
  for (const sample of samples) {
    const mode = normalizeVimMode(sample);
    if (mode === null) continue;
    assert.ok(VIM_MODES.includes(mode), `unexpected mode: ${mode}`);
  }
});

test('resolveVimMode prefers the explicit mode string', () => {
  assert.equal(resolveVimMode({ mode: 'visual line' }), 'visual');
  assert.equal(resolveVimMode({ mode: 'insert' }), 'insert');
});

test('resolveVimMode derives the mode from the flags when mode is unset', () => {
  // The vim plugin leaves `mode` undefined until the first mode change.
  assert.equal(resolveVimMode({ insertMode: false, visualMode: false }), 'normal');
  assert.equal(resolveVimMode({ insertMode: true, visualMode: false }), 'insert');
  assert.equal(resolveVimMode({ insertMode: false, visualMode: true }), 'visual');
});

test('resolveVimMode returns null when there is no vim state at all', () => {
  assert.equal(resolveVimMode(null), null);
  assert.equal(resolveVimMode(undefined), null);
});
