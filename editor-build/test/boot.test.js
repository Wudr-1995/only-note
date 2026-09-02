import test from 'node:test';
import assert from 'node:assert/strict';
import { buildEditorExtensions } from '../src/boot.js';

test('buildEditorExtensions includes live preview extension only in live mode', () => {
  const livePreview = { name: 'live-preview' };

  const liveExtensions = buildEditorExtensions({
    mode: 'live',
    livePreviewExtension: () => livePreview,
  });
  const sourceExtensions = buildEditorExtensions({
    mode: 'source',
    livePreviewExtension: () => livePreview,
  });

  assert.equal(liveExtensions.includes(livePreview), true);
  assert.equal(sourceExtensions.includes(livePreview), false);
});

test('buildEditorExtensions disables live preview when requested', () => {
  const livePreview = { name: 'live-preview' };

  const extensions = buildEditorExtensions({
    mode: 'live',
    disableDecorations: true,
    livePreviewExtension: () => livePreview,
  });

  assert.equal(extensions.includes(livePreview), false);
});

test('buildEditorExtensions includes WebKit guard only for WebKit platform', () => {
  const guard = { name: 'webkit-guard' };

  const webkitExtensions = buildEditorExtensions({
    platform: 'webkit',
    webKitSelectionGuard: () => guard,
  });
  const browserExtensions = buildEditorExtensions({
    platform: 'browser',
    webKitSelectionGuard: () => guard,
  });

  assert.equal(webkitExtensions.includes(guard), true);
  assert.equal(browserExtensions.includes(guard), false);
});

test('buildEditorExtensions includes markdown input fallback only for WebKit platform', () => {
  const fallback = { name: 'markdown-input-fallback' };

  const webkitExtensions = buildEditorExtensions({
    platform: 'webkit',
    webKitSelectionGuard: () => [],
    markdownInputFallback: () => fallback,
  });
  const browserExtensions = buildEditorExtensions({
    platform: 'browser',
    markdownInputFallback: () => fallback,
  });

  assert.equal(webkitExtensions.includes(fallback), true);
  assert.equal(browserExtensions.includes(fallback), false);
});

test('buildEditorExtensions includes markdown keymap before default keymap', () => {
  const markdownKeymapExtension = { name: 'markdown-keymap' };

  const extensions = buildEditorExtensions({
    markdownKeymapExtension,
  });

  assert.equal(extensions.includes(markdownKeymapExtension), true);
  assert.equal(
    extensions.indexOf(markdownKeymapExtension) < extensions.length - 1,
    true,
  );
});
