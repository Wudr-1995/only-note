import test from 'node:test';
import assert from 'node:assert/strict';
import { JSDOM } from 'jsdom';
import { EditorState, StateEffect } from '@codemirror/state';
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

test('native newline fallback advances roman numerals and preserves alphabetical numbering', async () => {
  for (const [doc, expected] of [
    ['    iii. item', '    iii. item\n    iv. '],
    ['    iv. item', '    iv. item\n    v. '],
    ['    ix. item', '    ix. item\n    x. '],
    ['  i. item', '  i. item\n  j. '],
  ]) {
    const view = await createView(doc);
    view.dispatch({
      changes: { from: doc.length, insert: '\n' },
      selection: { anchor: doc.length + 1 },
      userEvent: 'input.type',
    });
    await new Promise((resolve) => setTimeout(resolve, 20));
    assert.equal(view.state.doc.toString(), expected);
    assert.equal(view.state.selection.main.from, expected.length);
    view.destroy();
  }
});

test('native newline fallback reveals the completed marker at the bottom of the note', async () => {
  const doc = `${'paragraph\n'.repeat(40)}\n    iii. item`;
  const view = await createView(doc);
  const transactions = [];
  view.dispatch({ effects: StateEffect.appendConfig.of(
    EditorView.updateListener.of((update) => transactions.push(...update.transactions)),
  ) });
  view.dispatch({
    changes: { from: doc.length, insert: '\n   ' },
    selection: { anchor: doc.length + 4 },
    userEvent: 'input.type',
  });
  await new Promise((resolve) => setTimeout(resolve, 20));
  const patch = transactions.find((tr) => tr.isUserEvent('input') && !tr.isUserEvent('input.type'));
  assert.ok(patch);
  assert.equal(patch.scrollIntoView, true);
  assert.equal(view.state.doc.toString(), `${doc}\n    iv. `);
  assert.equal(view.state.selection.main.head, view.state.doc.length);
  view.destroy();
});
