import { EditorView, basicSetup } from 'codemirror';
import { EditorState } from '@codemirror/state';
import { markdown } from '@codemirror/lang-markdown';
import { keymap } from '@codemirror/view';
import { defaultKeymap } from '@codemirror/commands';
import { markdownDecorations } from './decorations.js';

// Expose for Phase 2 to wire into Swift via window.editor
window.__editorBoot = function(target, initialDoc) {
  const view = new EditorView({
    parent: target,
    state: EditorState.create({
      doc: initialDoc || '',
      extensions: [
        basicSetup,
        markdown(),
        markdownDecorations(),
        keymap.of(defaultKeymap),
        EditorView.lineWrapping,
        // Notify Swift on every content change. Phase 2 will set
        // up the message handler.
        EditorView.updateListener.of((update) => {
          if (update.docChanged && window.webkit?.messageHandlers?.editor) {
            window.webkit.messageHandlers.editor.postMessage({
              type: 'change',
              text: update.state.doc.toString(),
            });
          }
        }),
      ],
    }),
  });
  window.__editorView = view;
  return view;
};

window.__editorSetText = function(text) {
  if (!window.__editorView) return;
  window.__editorView.dispatch({
    changes: { from: 0, to: window.__editorView.state.doc.length, insert: text },
  });
};
