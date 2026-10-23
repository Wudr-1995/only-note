import test from 'node:test';
import assert from 'node:assert/strict';
import { JSDOM } from 'jsdom';
import { Vim, getCM } from '@replit/codemirror-vim';
import { createEditor } from '../src/boot.js';
import { createHostBridge } from '../src/hostBridge.js';

function editor(doc = '**hello**\nworld', mode = 'live', options = {}) {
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
  return createEditor(document.getElementById('editor'), doc, { platform: 'webkit', mode, ...options });
}

test('Vim enables per editor in Normal mode and restores preview when disabled', async () => {
  const first = editor();
  const second = editor();
  try {
    first.setVimEnabled(true);
    assert.ok(getCM(first.view));
    assert.equal(getCM(first.view).state.vim.insertMode, false);
    // The mode lives in the toolbar chip, so the editor no longer mounts
    // the always-on "-- NORMAL --" status bar.
    assert.equal(first.view.dom.querySelector('.cm-vim-panel'), null);
    assert.equal(getCM(second.view), null);
    assert.equal(first.view.dom.querySelector('.cm-line').textContent, '**hello**');
    first.setVimEnabled(false);
    assert.equal(getCM(first.view), null);
    first.view.dispatch({ selection: { anchor: first.view.state.doc.length } });
    await new Promise((resolve) => setTimeout(resolve, 20));
    assert.equal(first.view.dom.querySelector('.cm-line').textContent, 'hello');
  } finally {
    first.view.destroy(); second.view.destroy();
  }
});

test('Vim supports movement, insert, visual selection, delete and undo without losing text on toggle', () => {
  const controller = editor('hello\nworld', 'source');
  try {
    controller.setVimEnabled(true);
    const cm = getCM(controller.view);
    Vim.handleKey(cm, 'l');
    assert.equal(controller.view.state.selection.main.head, 1);
    Vim.handleKey(cm, '0');
    assert.equal(controller.view.state.selection.main.head, 0);
    Vim.handleKey(cm, 'y'); Vim.handleKey(cm, 'y');
    Vim.handleKey(cm, 'p');
    assert.equal(controller.view.state.doc.toString(), 'hello\nhello\nworld');
    Vim.handleKey(cm, 'u');
    Vim.handleKey(cm, 'g'); Vim.handleKey(cm, 'g');
    Vim.handleKey(cm, 'i');
    assert.equal(cm.state.vim.insertMode, true);
    cm.replaceSelection('X');
    Vim.handleKey(cm, '<Esc>');
    Vim.handleKey(cm, 'v');
    Vim.handleKey(cm, 'l');
    assert.equal(controller.view.state.selection.main.empty, false);
    Vim.handleKey(cm, '<Esc>');
    Vim.handleKey(cm, 'd'); Vim.handleKey(cm, 'd');
    assert.equal(controller.view.state.doc.toString(), 'world');
    Vim.handleKey(cm, 'u');
    assert.equal(controller.view.state.doc.toString(), 'Xhello\nworld');
    controller.setVimEnabled(false);
    assert.equal(controller.view.state.doc.toString(), 'Xhello\nworld');
    assert.equal(controller.view.dom.querySelector('.cm-mark-hidden'), null);
  } finally { controller.view.destroy(); }
});

test('Vim handles real keyboard events only while enabled and keeps source mode locked', () => {
  const controller = editor('hello', 'source');
  try {
    const key = (key) => controller.view.contentDOM.dispatchEvent(
      new window.KeyboardEvent('keydown', { key, bubbles: true, cancelable: true }),
    );
    controller.setVimEnabled(true);
    key('l');
    assert.equal(controller.view.state.selection.main.head, 1);
    key('i');
    assert.equal(getCM(controller.view).state.vim.insertMode, true);
    key('Escape');
    assert.equal(getCM(controller.view).state.vim.insertMode, false);
    controller.setMode('live');
    controller.setVimEnabled(false);
    assert.equal(getCM(controller.view), null);
    key('l');
    assert.equal(controller.view.state.doc.toString(), 'hello');
    assert.equal(controller.view.dom.querySelector('.cm-vim-panel'), null);
  } finally { controller.view.destroy(); }
});

test('reports the vim mode to the host whenever it changes', () => {
  const events = [];
  const host = createHostBridge({ postMessage: (message) => events.push(message) });
  const controller = editor('hello', 'source', { host });
  try {
    controller.setVimEnabled(true);
    const modes = () => events.filter((e) => e.type === 'vimMode').map((e) => e.mode);
    assert.deepEqual(modes(), ['normal']);

    Vim.handleKey(getCM(controller.view), 'i');
    assert.deepEqual(modes(), ['normal', 'insert']);

    Vim.handleKey(getCM(controller.view), '<Esc>');
    assert.deepEqual(modes(), ['normal', 'insert', 'normal']);

    Vim.handleKey(getCM(controller.view), 'v');
    assert.deepEqual(modes(), ['normal', 'insert', 'normal', 'visual']);

    controller.setVimEnabled(false);
    assert.deepEqual(modes(), ['normal', 'insert', 'normal', 'visual', null]);
  } finally { controller.view.destroy(); }
});

test('does not report a mode change when the mode is unchanged', () => {
  const events = [];
  const host = createHostBridge({ postMessage: (message) => events.push(message) });
  const controller = editor('hello', 'source', { host });
  try {
    controller.setVimEnabled(true);
    const before = events.filter((e) => e.type === 'vimMode').length;
    Vim.handleKey(getCM(controller.view), 'l');
    Vim.handleKey(getCM(controller.view), 'h');
    const after = events.filter((e) => e.type === 'vimMode').length;
    assert.equal(after, before);
  } finally { controller.view.destroy(); }
});
