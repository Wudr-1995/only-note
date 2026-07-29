import { EditorView, basicSetup } from 'codemirror';
import { Compartment, EditorState } from '@codemirror/state';
import { markdown } from '@codemirror/lang-markdown';
import { keymap } from '@codemirror/view';
import { defaultKeymap } from '@codemirror/commands';
import { markdownDecorations } from './decorations.js';
import { createHostBridge } from './hostBridge.js';
import { normalizeEditorMode, shouldUseLivePreview } from './modes.js';
import { createWebKitSelectionGuard } from './platformPatches/webkitSelectionPatch.js';
import { markdownKeymap } from './markdownKeymap.js';

function livePreviewExtensions(mode, disableDecorations, livePreviewExtension, host) {
  if (disableDecorations || !shouldUseLivePreview(mode)) return [];
  return [livePreviewExtension(host)];
}

export function buildEditorExtensions(options = {}) {
  const host = options.host ?? createHostBridge();
  const mode = normalizeEditorMode(options.mode);
  const disableDecorations = !!options.disableDecorations;
  const platform = options.platform ?? 'browser';
  const livePreviewExtension = options.livePreviewExtension ?? markdownDecorations;
  const webKitSelectionGuard = options.webKitSelectionGuard ?? createWebKitSelectionGuard;
  const modeCompartment = options.modeCompartment;
  const markdownKeymapExtension = options.markdownKeymapExtension ?? keymap.of(markdownKeymap);

  const extensions = [
    basicSetup,
    markdown(),
  ];

  if (platform === 'webkit') {
    extensions.push(webKitSelectionGuard(host));
  }

  const previewExtensions = livePreviewExtensions(mode, disableDecorations, livePreviewExtension, host);
  if (modeCompartment) {
    extensions.push(modeCompartment.of(previewExtensions));
  } else {
    extensions.push(...previewExtensions);
  }

  extensions.push(
    markdownKeymapExtension,
    keymap.of(defaultKeymap),
    EditorView.lineWrapping,
    EditorView.updateListener.of((update) => {
      if (!update.docChanged) return;
      host.emit('change', { text: update.state.doc.toString() });
    }),
  );

  return extensions;
}

export function createEditor(target, initialDoc = '', options = {}) {
  const host = options.host ?? createHostBridge();
  const modeCompartment = new Compartment();
  let currentMode = normalizeEditorMode(options.mode);
  const disableDecorations = !!options.disableDecorations;
  const platform = options.platform ?? 'browser';

  host.emit('log', {
    text: `boot: initialDoc.length=${(initialDoc || '').length} mode=${currentMode} platform=${platform} decoDisabled=${disableDecorations}`,
  });

  const view = new EditorView({
    parent: target,
    state: EditorState.create({
      doc: initialDoc || '',
      extensions: buildEditorExtensions({
        ...options,
        host,
        mode: currentMode,
        disableDecorations,
        platform,
        modeCompartment,
      }),
    }),
  });

  const controller = {
    view,
    setText(text) {
      view.dispatch({
        changes: { from: 0, to: view.state.doc.length, insert: text },
      });
      view.contentDOM.focus();
    },
    setMode(mode) {
      const nextMode = normalizeEditorMode(mode);
      if (nextMode === currentMode) return;
      currentMode = nextMode;
      view.dispatch({
        effects: modeCompartment.reconfigure(
          livePreviewExtensions(currentMode, disableDecorations, markdownDecorations, host),
        ),
      });
      host.emit('log', { text: `mode: ${currentMode}` });
    },
    focus() {
      view.contentDOM.focus();
    },
  };

  setTimeout(() => {
    controller.focus();
  }, 100);

  return controller;
}
