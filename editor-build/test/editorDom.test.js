import test from 'node:test';
import assert from 'node:assert/strict';
import { JSDOM } from 'jsdom';
import { createEditor } from '../src/boot.js';
import { createHostBridge } from '../src/hostBridge.js';
import { insertNewlineContinueMarkup } from '@codemirror/lang-markdown';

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

async function renderEditorWithMessages(doc, selection = doc.length) {
  installDom();
  const messages = [];
  const controller = createEditor(document.getElementById('editor'), doc, {
    host: createHostBridge({ postMessage: (message) => messages.push(message) }),
    platform: 'browser',
  });
  controller.view.dispatch({ selection: { anchor: selection } });
  await new Promise((resolve) => setTimeout(resolve, 20));
  return {
    lines: [...document.querySelectorAll('.cm-line')],
    messages,
  };
}

test('fenced code hides opening fence and language when cursor is on closing fence line', async () => {
  const fence = '```';
  const lines = await renderEditor(`${fence}python\n import\n${fence}`);

  assert.equal(lines[0].textContent, '');
  assert.equal(lines[1].textContent, ' import');
  assert.equal(lines[2].textContent, fence);
});

test('inactive fenced python code highlights keyword tokens', async () => {
  const fence = '```';
  const lines = await renderEditor(`${fence}python\nimport pathlib\n${fence}`);

  assert.equal(lines[1].textContent, 'import pathlib');
  assert.equal(lines[1].querySelector('.cm-code-keyword')?.textContent, 'import');
});

test('inactive empty blockquote line keeps a blockquote rendering anchor', async () => {
  const lines = await renderEditor('> a\n>\nnext');

  assert.equal(lines[1].querySelector('.cm-blockquote') !== null, true);
});

test('multi-line blockquote does not break later live preview decorations', async () => {
  const fence = '```';
  const { lines, messages } = await renderEditorWithMessages(`# Heading

> quote
>
> next quote

${fence}python
import pathlib
${fence}`);

  assert.equal(messages.some((message) => message.type === 'error'), false);
  assert.equal(lines[0].querySelector('.cm-heading-1') !== null, true);
  assert.equal(lines[2].querySelector('.cm-blockquote')?.textContent, 'quote');
  assert.equal(lines[7].querySelector('.cm-code-keyword')?.textContent, 'import');
});

test('inactive bullet list markers stay visible as editing anchors', async () => {
  const lines = await renderEditor('- a\n- b');

  assert.equal(lines[0].textContent, '- a');
  assert.equal(lines[1].textContent, '- b');
});

test('inactive ordered list markers stay visible as editing anchors', async () => {
  const lines = await renderEditor('1. a\n2. b');

  assert.equal(lines[0].textContent, '1. a');
  assert.equal(lines[1].textContent, '2. b');
});

test('continued list marker remains visible after markdown enter command', async () => {
  installDom();
  const controller = createEditor(document.getElementById('editor'), '- a', {
    host: createHostBridge(),
    platform: 'browser',
  });
  controller.view.dispatch({ selection: { anchor: controller.view.state.doc.length } });

  assert.equal(insertNewlineContinueMarkup(controller.view), true);
  await new Promise((resolve) => setTimeout(resolve, 20));

  const lines = [...document.querySelectorAll('.cm-line')];
  assert.equal(lines[1].textContent, '- ');
});
