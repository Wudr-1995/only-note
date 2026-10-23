import test from 'node:test';
import assert from 'node:assert/strict';
import { JSDOM } from 'jsdom';
import { EditorState } from '@codemirror/state';
import { cursorLineBoundaryLeft } from '@codemirror/commands';
import { createEditor } from '../src/boot.js';
import { createWebKitSelectionGuard } from '../src/platformPatches/webkitSelectionPatch.js';

test('WebKit guard allows line-start navigation on the first line', () => {
  const dom = new JSDOM('<!doctype html><div id="editor"></div>');
  dom.window.requestAnimationFrame = (callback) => setTimeout(callback, 0);
  dom.window.cancelAnimationFrame = clearTimeout;
  dom.window.Range.prototype.getClientRects = () => [];
  dom.window.Range.prototype.getBoundingClientRect = () => ({
    left: 0, right: 0, top: 0, bottom: 0, width: 0, height: 0,
  });
  Object.assign(globalThis, {
    window: dom.window, document: dom.window.document,
    MutationObserver: dom.window.MutationObserver, Window: dom.window.Window,
    Node: dom.window.Node, HTMLElement: dom.window.HTMLElement,
  });
  const controller = createEditor(document.getElementById('editor'), 'hello\nworld', {
    platform: 'webkit', mode: 'source',
  });
  try {
    controller.view.dispatch({ selection: { anchor: 4 } });
    assert.equal(cursorLineBoundaryLeft(controller.view), true);
    assert.equal(controller.view.state.selection.main.head, 0);
  } finally {
    controller.view.destroy();
  }
});

test('WebKit guard still rejects an unsolicited collapsed selection reset to zero', () => {
  const state = EditorState.create({
    doc: 'hello\nworld', selection: { anchor: 4 },
    extensions: [createWebKitSelectionGuard()],
  });
  const transaction = state.update({ selection: { anchor: 0 }, userEvent: 'select' });
  assert.equal(transaction.state.selection.main.head, 4);
});
