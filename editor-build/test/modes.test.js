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
