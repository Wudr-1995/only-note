export const EDITOR_MODES = Object.freeze({
  live: 'live',
  source: 'source',
});

export function normalizeEditorMode(mode) {
  return mode === EDITOR_MODES.source ? EDITOR_MODES.source : EDITOR_MODES.live;
}

export function shouldUseLivePreview(mode) {
  return normalizeEditorMode(mode) === EDITOR_MODES.live;
}
