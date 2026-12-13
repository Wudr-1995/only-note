import { EditorView, basicSetup } from 'codemirror';
import { Annotation, Compartment, EditorState, Prec, Transaction } from '@codemirror/state';
import { markdown } from '@codemirror/lang-markdown';
import { keymap } from '@codemirror/view';
import { defaultKeymap, redo, redoDepth, undo, undoDepth } from '@codemirror/commands';
import { vim, getCM } from '@replit/codemirror-vim';
import { markdownDecorations } from './decorations.js';
import { markdownFootnoteDecorations } from './footnoteDecorations.js';
import { markdownTableDecorations } from './tableDecorations.js';
import { markdownExtensions } from './markdownExtensions.js';
import { createMarkdownInputFallback } from './markdownInputFallback.js';
import { createHostBridge } from './hostBridge.js';
import { normalizeEditorMode, shouldUseLivePreview } from './modes.js';
import { createWebKitSelectionGuard } from './platformPatches/webkitSelectionPatch.js';
import { markdownKeymap } from './markdownKeymap.js';
import { createOrderedListRenumbering } from './markdownCommands.js';
import { normalizeVimMode, resolveVimMode } from './vimMode.js';

const loadedFromHost = Annotation.define();

function livePreviewExtensions(mode, disableDecorations, livePreviewExtension, host) {
  if (disableDecorations || !shouldUseLivePreview(mode)) return [];
  return [livePreviewExtension(host), markdownTableDecorations(), markdownFootnoteDecorations()];
}

function normalizeFontSize(size) {
  const numeric = Number(size);
  return Number.isFinite(numeric) && numeric > 0 ? numeric : 13;
}

function fontSizeExtension(size) {
  const px = `${normalizeFontSize(size)}px`;
  return EditorView.theme({
    '&': { fontSize: px },
    '.cm-content': { fontSize: px },
    '.cm-cursorLayer': { fontSize: px, lineHeight: '1.5' },
    '.cm-cursor': { fontSize: px, lineHeight: '1.5' },
  });
}

function normalizeFontFamily(family) {
  const value = String(family ?? 'sans');
  return ['sans', 'serif', 'handwriting', 'mono', 'rounded'].includes(value)
    ? value
    : 'sans';
}

function fontFamilyCSS(family) {
  switch (normalizeFontFamily(family)) {
    case 'serif':
      return '"Noto Serif SC", "Songti SC", "Source Han Serif SC", SimSun, serif';
    case 'handwriting':
      return '"Caveat", "Kaiti SC", STKaiti, cursive, sans-serif';
    case 'mono':
      return 'ui-monospace, "SF Mono", Menlo, Consolas, Monaco, monospace';
    case 'rounded':
      return '"M PLUS Rounded 1c", "PingFang SC", -apple-system, sans-serif';
    case 'sans':
    default:
      return '-apple-system, BlinkMacSystemFont, "SF Pro Text", "PingFang SC", sans-serif';
  }
}

// Tracks the vim plugin's current mode and reports every change to the host
// so the sticky note's toolbar chip can show NORMAL / INSERT / VISUAL.
//
// The plugin raises its own "vim-mode-change" signal on every transition,
// which is the only reliable source: it mutates `state.vim.mode` outside the
// transaction, so a view update listener can miss the change. The adapter
// only exists while Vim is enabled, so the subscription is (re)bound whenever
// the vim compartment changes.
function createVimModeTracker(host) {
  let lastMode = null;
  let subscription = null;

  function publish(mode) {
    if (mode === lastMode) return;
    lastMode = mode;
    host.emit('vimMode', { mode });
  }

  function detach() {
    if (!subscription) return;
    subscription.cm.off('vim-mode-change', subscription.handler);
    subscription = null;
  }

  return {
    sync(view) {
      const cm = getCM(view);
      if (cm !== (subscription && subscription.cm)) {
        detach();
        if (cm) {
          const handler = (event) => publish(normalizeVimMode(event?.mode) ?? 'normal');
          cm.on('vim-mode-change', handler);
          subscription = { cm, handler };
        }
      }
      publish(cm ? resolveVimMode(cm.state?.vim ?? null) : null);
    },
  };
}

// Tracks whether the editor's own history has anything to undo or redo.
//
// CodeMirror 6 keeps its history inside the page. NSUndoManager knows
// nothing about it, so the native Edit menu can't drive it on its own —
// the host asks for the state here and routes Undo/Redo back in through
// the controller.
function createHistoryStateTracker(host) {
  let lastCanUndo = null;
  let lastCanRedo = null;

  return {
    sync(view) {
      const canUndo = undoDepth(view.state) > 0;
      const canRedo = redoDepth(view.state) > 0;
      if (canUndo === lastCanUndo && canRedo === lastCanRedo) return;
      lastCanUndo = canUndo;
      lastCanRedo = canRedo;
      host.emit('historyState', { canUndo, canRedo });
    },
  };
}

function clipboardImageFiles(event) {
  const items = Array.from(event.clipboardData?.items ?? []);
  return items
    .filter((item) => item.kind === 'file' && /^image\//i.test(item.type || ''))
    .map((item) => item.getAsFile())
    .filter(Boolean);
}

function installImagePasteHandler(view, host) {
  view.contentDOM.addEventListener('paste', (event) => {
    const files = clipboardImageFiles(event);
    if (files.length === 0) return;
    event.preventDefault();
    event.stopPropagation();

    for (const file of files) {
      const reader = new view.win.FileReader();
      reader.addEventListener('load', () => {
        host.emit('pasteImageAsset', {
          text: JSON.stringify({
            name: file.name || 'Pasted Image.png',
            mimeType: file.type || 'image/png',
            dataURL: String(reader.result || ''),
          }),
        });
      });
      reader.readAsDataURL(file);
    }
  }, { capture: true });
}

export function buildEditorExtensions(options = {}) {
  const host = options.host ?? createHostBridge();
  const mode = normalizeEditorMode(options.mode);
  const disableDecorations = !!options.disableDecorations;
  const platform = options.platform ?? 'browser';
  const livePreviewExtension = options.livePreviewExtension ?? markdownDecorations;
  const webKitSelectionGuard = options.webKitSelectionGuard ?? createWebKitSelectionGuard;
  const markdownInputFallback = options.markdownInputFallback ?? createMarkdownInputFallback;
  const modeCompartment = options.modeCompartment;
  const fontSizeCompartment = options.fontSizeCompartment;
  const vimCompartment = options.vimCompartment;
  const vimModeTracker = options.vimModeTracker ?? null;
  const historyStateTracker = options.historyStateTracker ?? null;
  const fontSize = normalizeFontSize(options.fontSize);
  const markdownKeymapExtension = options.markdownKeymapExtension
    ?? Prec.highest(keymap.of(markdownKeymap));

  const extensions = [
    ...(vimCompartment ? [vimCompartment.of([])] : []),
    basicSetup,
    markdown({ extensions: markdownExtensions }),
    createOrderedListRenumbering(),
  ];

  if (platform === 'webkit') {
    extensions.push(webKitSelectionGuard(host));
    extensions.push(markdownInputFallback());
  }

  const previewExtensions = livePreviewExtensions(mode, disableDecorations, livePreviewExtension, host);
  if (modeCompartment) {
    extensions.push(modeCompartment.of(previewExtensions));
  } else {
    extensions.push(...previewExtensions);
  }

  if (fontSizeCompartment) {
    extensions.push(fontSizeCompartment.of(fontSizeExtension(fontSize)));
  } else {
    extensions.push(fontSizeExtension(fontSize));
  }

  extensions.push(
    markdownKeymapExtension,
    keymap.of(defaultKeymap),
    EditorView.lineWrapping,
    EditorView.updateListener.of((update) => {
      vimModeTracker?.sync(update.view);
      historyStateTracker?.sync(update.view);
      if (!update.docChanged) return;
      if (update.transactions.every(tr => !tr.docChanged || tr.annotation(loadedFromHost))) return;
      host.emit('change', { text: update.state.doc.toString() });
    }),
  );

  return extensions;
}

export function createEditor(target, initialDoc = '', options = {}) {
  const host = options.host ?? createHostBridge();
  const modeCompartment = new Compartment();
  const fontSizeCompartment = new Compartment();
  const vimCompartment = new Compartment();
  const vimModeTracker = createVimModeTracker(host);
  const historyStateTracker = createHistoryStateTracker(host);
  let vimEnabled = false;
  let modeBeforeVim = null;
  let currentMode = normalizeEditorMode(options.mode);
  let currentFontSize = normalizeFontSize(options.fontSize);
  let currentFontFamily = normalizeFontFamily(options.fontFamily);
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
        fontSizeCompartment,
        vimCompartment,
        vimModeTracker,
        historyStateTracker,
        fontSize: currentFontSize,
      }),
    }),
  });

  // The first update doesn't run the update listener, so the host would
  // never learn that the history starts out empty. Report it once here.
  historyStateTracker.sync(view);

  function applyFontSizeToDOM(size) {
    const px = `${normalizeFontSize(size)}px`;
    view.dom.style.fontSize = px;
    view.contentDOM.style.fontSize = px;
  }

  function applyFontFamilyToDOM(family) {
    const css = fontFamilyCSS(family);
    document.documentElement.style.setProperty('--sticky-font-family', css);
    view.dom.style.fontFamily = css;
    view.contentDOM.style.fontFamily = css;
  }

  applyFontSizeToDOM(currentFontSize);
  applyFontFamilyToDOM(currentFontFamily);
  installImagePasteHandler(view, host);

  const controller = {
    view,
    setText(text) {
      view.dispatch({
        changes: { from: 0, to: view.state.doc.length, insert: text },
        // Loading from disk must not echo a stale change or make the empty boot document undoable.
        annotations: [loadedFromHost.of(true), Transaction.addToHistory.of(false)],
      });
      view.contentDOM.focus();
    },
    setMode(mode) {
      if (vimEnabled) return;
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
    setVimEnabled(enabled) {
      const next = !!enabled;
      if (next === vimEnabled) return;
      if (next) modeBeforeVim = currentMode;
      currentMode = next ? 'source' : modeBeforeVim;
      vimEnabled = next;
      view.dispatch({
        effects: [
          // status:false drops the always-on "-- NORMAL --" status bar. The
          // sticky note shows the mode in its toolbar chip instead, and the
          // editor keeps its full height. The command-line dialog panel is
          // unaffected — it only mounts while a vim dialog is open.
          vimCompartment.reconfigure(next ? Prec.highest(vim({ status: false })) : []),
          modeCompartment.reconfigure(
            livePreviewExtensions(currentMode, disableDecorations, markdownDecorations, host),
          ),
        ],
      });
      vimModeTracker.sync(view);
      host.emit('log', { text: `vim: enabled=${next}` });
    },
    setFontSize(size) {
      currentFontSize = normalizeFontSize(size);
      applyFontSizeToDOM(currentFontSize);
      view.dispatch({
        effects: fontSizeCompartment.reconfigure(fontSizeExtension(currentFontSize)),
        selection: view.state.selection,
      });
      view.requestMeasure();
      view.win.requestAnimationFrame(() => view.requestMeasure());
    },
    setFontFamily(family) {
      currentFontFamily = normalizeFontFamily(family);
      applyFontFamilyToDOM(currentFontFamily);
      view.requestMeasure();
      view.win.requestAnimationFrame(() => view.requestMeasure());
    },
    insertMarkdown(markdown) {
      const text = String(markdown ?? '');
      const range = view.state.selection.main;
      view.dispatch({
        changes: { from: range.from, to: range.to, insert: text },
        selection: { anchor: range.from + text.length },
        userEvent: 'input',
      });
      view.contentDOM.focus();
    },
    // Undo / redo against CodeMirror's own history.
    //
    // The native Edit menu used to drive NSUndoManager, which knows
    // nothing about the history that lives in this page — so Undo did
    // nothing to the text. These go straight at the history instead.
    undo() {
      const applied = undo(view);
      if (applied) view.contentDOM.focus();
      return applied;
    },
    redo() {
      const applied = redo(view);
      if (applied) view.contentDOM.focus();
      return applied;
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
