import { createEditor } from './boot.js';
import { createWebKitHostBridge } from './hostBridge.js';
import { EDITOR_MODES } from './modes.js';

window.__editorBoot = function(target, initialDoc, options = {}) {
  const decoDisabled = !!window.__editorDisableDecorations;
  const controller = createEditor(target, initialDoc, {
    host: options.host ?? createWebKitHostBridge(window),
    platform: options.platform ?? 'webkit',
    mode: options.mode ?? EDITOR_MODES.live,
    disableDecorations: options.disableDecorations ?? decoDisabled,
  });
  window.__editorController = controller;
  window.__editorView = controller.view;
  return controller.view;
};

window.__editorSetText = function(text) {
  window.__editorController?.setText(text);
};

window.__editorSetSourceMode = function(source) {
  window.__editorController?.setMode(source ? EDITOR_MODES.source : EDITOR_MODES.live);
};

window.__editorSetVimEnabled = function(enabled) {
  window.__editorController?.setVimEnabled(enabled);
};

window.__editorSetFontSize = function(size) {
  window.__editorController?.setFontSize(size);
};

window.__editorSetFontFamily = function(family) {
  window.__editorController?.setFontFamily(family);
};

window.__editorSetAssetsRootURL = function(url) {
  window.__editorAssetsRootURL = url;
};

window.__editorInsertMarkdown = function(markdown) {
  window.__editorController?.insertMarkdown(markdown);
};

// Undo / redo against CodeMirror's history.
//
// The Edit menu's Undo/Redo have to reach into the page — NSUndoManager
// has no idea the editor keeps its own history.
window.__editorUndo = function() {
  return window.__editorController?.undo() ?? false;
};

window.__editorRedo = function() {
  return window.__editorController?.redo() ?? false;
};
