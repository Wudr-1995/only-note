import test from 'node:test';
import assert from 'node:assert/strict';
import { JSDOM } from 'jsdom';
import { EditorState } from '@codemirror/state';
import { EditorView } from '@codemirror/view';
import { createMarkdownInputFallback } from '../src/markdownInputFallback.js';

function installDom() {
  const dom = new JSDOM('<!doctype html><div id="editor"></div>');
  dom.window.requestAnimationFrame = (callback) => setTimeout(callback, 0);
  dom.window.cancelAnimationFrame = (id) => clearTimeout(id);
  dom.window.Range.prototype.getClientRects = () => [];
  dom.window.Range.prototype.getBoundingClientRect = () => ({
    left: 0,
    right: 0,
    top: 0,
    bottom: 0,
    width: 0,
    height: 0,
  });

  globalThis.window = dom.window;
  globalThis.document = dom.window.document;
  globalThis.MutationObserver = dom.window.MutationObserver;
  globalThis.Window = dom.window.Window;
  globalThis.Node = dom.window.Node;
  globalThis.HTMLElement = dom.window.HTMLElement;
}

async function createView(doc) {
  installDom();
  const view = new EditorView({
    parent: document.getElementById('editor'),
    state: EditorState.create({
      doc,
      selection: { anchor: doc.length },
      extensions: [createMarkdownInputFallback()],
    }),
  });
  await new Promise((resolve) => setTimeout(resolve, 20));
  return view;
}

test('markdown input fallback continues nested ordered outlines after native newline insertion', async () => {
  const view = await createView('1. title\n  a. title');

  view.dispatch({
    changes: { from: view.state.doc.length, insert: '\n' },
    selection: { anchor: view.state.doc.length + 1 },
    userEvent: 'input.type',
  });
  await new Promise((resolve) => setTimeout(resolve, 20));

  assert.equal(view.state.doc.toString(), '1. title\n  a. title\n  b. ');
});

test('markdown input fallback replaces whitespace-only native indents for roman outlines', async () => {
  const view = await createView('1. title\n  a. title\n    i. title');

  view.dispatch({
    changes: { from: view.state.doc.length, insert: '\n   ' },
    selection: { anchor: view.state.doc.length + 4 },
    userEvent: 'input.type',
  });
  await new Promise((resolve) => setTimeout(resolve, 20));

  assert.equal(view.state.doc.toString(), '1. title\n  a. title\n    i. title\n    ii. ');
});

test('markdown input fallback ignores ordinary paragraph newline insertion', async () => {
  const view = await createView('plain');

  view.dispatch({
    changes: { from: view.state.doc.length, insert: '\n' },
    selection: { anchor: view.state.doc.length + 1 },
    userEvent: 'input.type',
  });
  await new Promise((resolve) => setTimeout(resolve, 20));

  assert.equal(view.state.doc.toString(), 'plain\n');
});
