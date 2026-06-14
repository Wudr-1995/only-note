import test from 'node:test';
import assert from 'node:assert/strict';
import { JSDOM } from 'jsdom';
import { createEditor } from '../src/boot.js';
import { createHostBridge } from '../src/hostBridge.js';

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
  return dom;
}

async function renderEditor(doc, selection = doc.length) {
  installDom();
  const controller = createEditor(document.getElementById('editor'), doc, {
    host: createHostBridge(),
    platform: 'browser',
  });
  controller.view.dispatch({ selection: { anchor: selection } });
  await new Promise((resolve) => setTimeout(resolve, 20));
  return [...document.querySelectorAll('.cm-line')];
}

test('fenced code hides opening fence and language when cursor is on closing fence line', async () => {
  const fence = '```';
  const lines = await renderEditor(`${fence}python\n import\n${fence}`);

  assert.equal(lines[0].textContent, '');
  assert.equal(lines[1].textContent, ' import');
  assert.equal(lines[2].textContent, fence);
});

test('inactive empty blockquote line keeps a blockquote rendering anchor', async () => {
  const lines = await renderEditor('> a\n>\nnext');

  assert.equal(lines[1].querySelector('.cm-blockquote') !== null, true);
});
