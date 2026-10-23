import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { JSDOM } from 'jsdom';
import { createEditor } from '../src/boot.js';
import { createHostBridge } from '../src/hostBridge.js';
import { insertNewlineContinueMarkup } from '@codemirror/lang-markdown';
import { runScopeHandlers } from '@codemirror/view';
import { undo, redo } from '@codemirror/commands';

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

async function createTestEditor(doc, selection = doc.length) {
  installDom();
  const controller = createEditor(document.getElementById('editor'), doc, {
    host: createHostBridge(),
    platform: 'browser',
  });
  controller.view.dispatch({
    selection: typeof selection === 'number' ? { anchor: selection } : selection,
  });
  await new Promise((resolve) => setTimeout(resolve, 20));
  return controller;
}

async function pressEditorKey(view, key, options = {}) {
  const event = new window.KeyboardEvent('keydown', {
    key,
    shiftKey: !!options.shiftKey,
    bubbles: true,
    cancelable: true,
  });
  const handled = runScopeHandlers(view, event, 'editor');
  await new Promise((resolve) => setTimeout(resolve, 20));
  return handled;
}

async function createTestEditorWithMessages(doc, selection = doc.length) {
  installDom();
  const messages = [];
  const controller = createEditor(document.getElementById('editor'), doc, {
    host: createHostBridge({ postMessage: (message) => messages.push(message) }),
    platform: 'browser',
  });
  controller.view.dispatch({ selection: { anchor: selection } });
  await new Promise((resolve) => setTimeout(resolve, 20));
  return { controller, messages };
}

test('deleting an ordered row renumbers siblings and undo restores the complete edit', async () => {
  const doc = '1. one\n2. two\n3. three';
  const { view } = await createTestEditor(doc);
  view.dispatch({ changes: { from: 0, to: 7 }, selection: { anchor: 0 }, userEvent: 'delete.selection' });
  assert.equal(view.state.doc.toString(), '1. two\n2. three');
  assert.equal(view.state.selection.main.from, 0);
  assert.equal(undo(view), true);
  assert.equal(view.state.doc.toString(), doc);
  assert.equal(redo(view), true);
  assert.equal(view.state.doc.toString(), '1. two\n2. three');
});

test('Backspace deleting several selected rows renumbers the remaining ordered list', async () => {
  const doc = '1. one\n2. two\n3. three\n4. four\n5. five';
  const from = doc.indexOf('2. two');
  const to = doc.indexOf('4. four');
  const { view } = await createTestEditor(doc, { anchor: from, head: to });
  assert.equal(await pressEditorKey(view, 'Backspace'), true);
  assert.equal(view.state.doc.toString(), '1. one\n2. four\n3. five');
  assert.equal(view.state.selection.main.from, from);
});

test('deleting nested rows renumbers letters and roman numerals without altering other lists', async () => {
  for (const [doc, removed, expected] of [
    ['1. parent\n  a. one\n  b. two\n  c. three\n2. next', '  a. one\n', '1. parent\n  a. two\n  b. three\n2. next'],
    ['1. parent\n  a. child\n    i. one\n    ii. two\n    iii. three\n    iv. four\n2. next', '    ii. two\n', '1. parent\n  a. child\n    i. one\n    ii. three\n    iii. four\n2. next'],
  ]) {
    const suffix = '\n\n7. unrelated\n8. list';
    const { view } = await createTestEditor(doc + suffix);
    const from = doc.indexOf(removed);
    view.dispatch({ changes: { from, to: from + removed.length }, userEvent: 'delete.selection' });
    assert.equal(view.state.doc.toString(), expected + suffix);
  }
});

test('deleting ordinary text or externally replacing notes does not renumber lists', async () => {
  const { view, setText } = await createTestEditor('7. item\n8. next');
  view.dispatch({ changes: { from: 3, to: 4 }, userEvent: 'delete.backward' });
  assert.equal(view.state.doc.toString(), '7. tem\n8. next');
  setText('4. imported\n5. list');
  assert.equal(view.state.doc.toString(), '4. imported\n5. list');
});

test('deleting rows inside fenced code preserves literal numbering', async () => {
  const doc = '```\n1. one\n2. two\n3. three\n```';
  const { view } = await createTestEditor(doc);
  view.dispatch({ changes: { from: 4, to: 11 }, userEvent: 'delete.selection' });
  assert.equal(view.state.doc.toString(), '```\n2. two\n3. three\n```');
});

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

test('inactive strikethrough hides delimiters and styles content', async () => {
  const lines = await renderEditor('~~done~~\nplain');

  assert.equal(lines[0].textContent, 'done');
  assert.equal(lines[0].querySelector('.cm-strikethrough')?.textContent, 'done');
});

test('active strikethrough keeps delimiters visible as editing anchors', async () => {
  const lines = await renderEditor('~~done~~', 8);

  assert.equal(lines[0].textContent, '~~done~~');
  assert.equal(lines[0].querySelectorAll('.cm-mark-hidden').length, 0);
  assert.equal(lines[0].querySelector('.cm-strikethrough')?.textContent, 'done');
});

test('inactive markdown links hide syntax and style link text', async () => {
  const lines = await renderEditor('[OpenAI](https://openai.com)\nplain');

  assert.equal(lines[0].textContent, 'OpenAI');
  assert.equal(lines[0].querySelector('.cm-link')?.textContent, 'OpenAI');
});

test('command clicking an inactive markdown link opens it without editor selection handling', async () => {
  const { lines, messages } = await renderEditorWithMessages('[OpenAI](https://openai.com)\nplain');
  const link = lines[0].querySelector('.cm-link');

  const event = new window.MouseEvent('mousedown', {
    bubbles: true,
    cancelable: true,
    metaKey: true,
  });
  const allowedDefault = link.dispatchEvent(event);

  assert.equal(allowedDefault, false);
  assert.equal(event.defaultPrevented, true);
  assert.deepEqual(messages.find((message) => message.type === 'openURL'), {
    type: 'openURL',
    text: 'https://openai.com',
  });
});

test('inactive markdown images render as image previews', async () => {
  const lines = await renderEditor('![Alt](../assets/id/photo.png)\nplain');

  const image = lines[0].querySelector('.cm-image-preview');
  assert.equal(lines[0].textContent, '');
  assert.equal(lines[0].classList.contains('cm-image-preview-line'), true);
  assert.equal(image?.getAttribute('src'), '../assets/id/photo.png');
  assert.equal(image?.getAttribute('alt'), 'Alt');
});

test('markdown image previews resolve stored asset paths from the injected assets root', async () => {
  installDom();
  window.__editorAssetsRootURL = 'only-stickies-asset://assets';
  const doc = '![Alt](../assets/id/photo%20space.png)\nplain';
  const controller = createEditor(document.getElementById('editor'), doc, {
    host: createHostBridge(),
    platform: 'browser',
  });
  controller.view.dispatch({ selection: { anchor: doc.length } });
  await new Promise((resolve) => setTimeout(resolve, 20));

  const image = document.querySelector('.cm-image-preview');
  assert.equal(image?.getAttribute('src'), 'only-stickies-asset://assets/id/photo%20space.png');
});

test('pasting an image file emits an image asset message instead of inserting text', async () => {
  const { controller, messages } = await createTestEditorWithMessages('');
  const imageFile = new window.File([new Uint8Array([1, 2, 3])], 'Clipboard Photo.png', {
    type: 'image/png',
  });
  const event = new window.Event('paste', { bubbles: true, cancelable: true });
  Object.defineProperty(event, 'clipboardData', {
    value: {
      items: [{
        kind: 'file',
        type: 'image/png',
        getAsFile: () => imageFile,
      }],
    },
  });

  const allowedDefault = controller.view.contentDOM.dispatchEvent(event);
  await new Promise((resolve) => setTimeout(resolve, 40));

  const message = messages.find((candidate) => candidate.type === 'pasteImageAsset');
  assert.equal(allowedDefault, false);
  assert.equal(event.defaultPrevented, true);
  assert.equal(message?.text.startsWith('{"name":"Clipboard Photo.png","mimeType":"image/png","dataURL":"data:image/png;base64,'), true);
});

test('markdown image previews do not add paragraph-like vertical margins', () => {
  const css = readFileSync(resolve('../only-stickies/Editor/Resources/editor.css'), 'utf8');
  const rule = css.match(/\.sticky-editor \.cm-image-preview \{(?<body>[^}]+)\}/)?.groups?.body;

  assert.match(rule, /margin:\s*0;/);
});

test('whole-line markdown image previews collapse the surrounding text line height', () => {
  const css = readFileSync(resolve('../only-stickies/Editor/Resources/editor.css'), 'utf8');
  const rule = css.match(/\.sticky-editor \.cm-image-preview-line \{(?<body>[^}]+)\}/)?.groups?.body;

  assert.match(rule, /line-height:\s*0;/);
});

test('active markdown images keep raw markdown editable', async () => {
  const lines = await renderEditor('![Alt](../assets/id/photo.png)', 3);

  assert.equal(lines[0].textContent, '![Alt](../assets/id/photo.png)');
  assert.equal(lines[0].querySelector('.cm-image-preview'), null);
});

test('active markdown links keep raw markdown editable', async () => {
  const lines = await renderEditor('[OpenAI](https://openai.com)', 3);

  assert.equal(lines[0].textContent, '[OpenAI](https://openai.com)');
  assert.equal(lines[0].querySelector('.cm-link')?.textContent, 'OpenAI');
});

test('inactive footnote references hide syntax and style the label', async () => {
  const lines = await renderEditor('See note[^1]\nplain');

  assert.equal(lines[0].textContent, 'See note1');
  assert.equal(lines[0].querySelector('.cm-footnote-ref')?.textContent, '1');
});

test('active footnote references keep raw markdown editable', async () => {
  const lines = await renderEditor('See note[^1]', 10);

  assert.equal(lines[0].textContent, 'See note[^1]');
  assert.equal(lines[0].querySelector('.cm-footnote-ref'), null);
});

test('inactive footnote definitions hide syntax and style the label', async () => {
  const lines = await renderEditor('[^1]: Footnote body\nplain');

  assert.equal(lines[0].textContent, '1 Footnote body');
  assert.equal(lines[0].querySelector('.cm-footnote-def-label')?.textContent, '1');
});

test('strikethrough styling stops at the closing delimiter', async () => {
  const lines = await renderEditor('~~done~~ next\nplain');

  assert.equal(lines[0].textContent, 'done next');
  assert.equal(lines[0].querySelector('.cm-strikethrough')?.textContent, 'done');
});

test('ordered lists before strikethrough do not stop later decorations', async () => {
  const { lines, messages } = await renderEditorWithMessages('1. item\n2. item\n~~done~~\nplain');

  assert.equal(messages.some((message) => message.type === 'error'), false);
  assert.equal(lines[2].querySelector('.cm-strikethrough')?.textContent, 'done');
});

test('task list markers render as checkboxes', async () => {
  const lines = await renderEditor('- [ ] task\n- [x] done\nplain');

  const unchecked = lines[0].querySelector('.cm-task-checkbox');
  const checked = lines[1].querySelector('.cm-task-checkbox');
  assert.equal(unchecked?.getAttribute('aria-checked'), 'false');
  assert.equal(checked?.getAttribute('aria-checked'), 'true');
  assert.equal(lines[0].textContent, ' task');
  assert.equal(lines[1].textContent, ' done');
});

test('inactive pipe tables render as table rows', async () => {
  const lines = await renderEditor('| Name | Done |\n| --- | --- |\n| Task | yes |\n\nplain');

  assert.equal(lines[0].classList.contains('cm-table-row'), true);
  assert.equal(lines[0].classList.contains('cm-table-header-row'), true);
  assert.equal(lines[0].querySelectorAll('.cm-table-cell').length, 2);
  assert.equal(lines[0].textContent, 'NameDone');
  assert.equal(lines[1].classList.contains('cm-table-separator-row'), true);
  assert.equal(lines[1].textContent, '');
  assert.equal(lines[2].classList.contains('cm-table-row'), true);
  assert.equal(lines[2].querySelectorAll('.cm-table-cell').length, 2);
  assert.equal(lines[2].textContent, 'Taskyes');
  assert.equal(lines[4].classList.contains('cm-table-row'), false);
});

test('active pipe tables keep raw markdown editable', async () => {
  const doc = '| Name | Done |\n| --- | --- |\n| Task | yes |';
  const lines = await renderEditor(doc, 3);

  assert.equal(lines[0].classList.contains('cm-table-row'), false);
  assert.equal(lines[0].textContent, '| Name | Done |');
  assert.equal(lines[1].textContent, '| --- | --- |');
  assert.equal(lines[2].textContent, '| Task | yes |');
});

test('clicking a rendered task checkbox toggles the markdown marker', async () => {
  installDom();
  const controller = createEditor(document.getElementById('editor'), '- [ ] task', {
    host: createHostBridge(),
    platform: 'browser',
  });
  await new Promise((resolve) => setTimeout(resolve, 20));

  document.querySelector('.cm-task-checkbox').dispatchEvent(new window.MouseEvent('mousedown', { bubbles: true }));
  await new Promise((resolve) => setTimeout(resolve, 20));

  assert.equal(controller.view.state.doc.toString(), '- [x] task');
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

test('editor keymap indents ordered list rows one level at a time', async () => {
  const controller = await createTestEditor('1. parent\n2. child');

  assert.equal(await pressEditorKey(controller.view, 'Tab'), true);

  assert.equal(controller.view.state.doc.toString(), '1. parent\n  a. child');
});

test('editor keymap does not introduce tabs when continuing then indenting ordered lists', async () => {
  const controller = await createTestEditor('1. parent');

  assert.equal(await pressEditorKey(controller.view, 'Enter'), true);
  assert.equal(controller.view.state.doc.toString(), '1. parent\n2. ');

  assert.equal(await pressEditorKey(controller.view, 'Tab'), true);
  assert.equal(controller.view.state.doc.toString(), '1. parent\n  a. ');
});

test('editor keymap continues nested ordered outline rows', async () => {
  let controller = await createTestEditor('  a. child');

  assert.equal(await pressEditorKey(controller.view, 'Enter'), true);
  assert.equal(controller.view.state.doc.toString(), '  a. child\n  b. ');

  controller = await createTestEditor('    i. child');

  assert.equal(await pressEditorKey(controller.view, 'Enter'), true);
  assert.equal(controller.view.state.doc.toString(), '    i. child\n    ii. ');
});

test('editor keymap exits ordered list after pressing enter on empty marker', async () => {
  const controller = await createTestEditor('1. item');

  assert.equal(await pressEditorKey(controller.view, 'Enter'), true);
  assert.equal(controller.view.state.doc.toString(), '1. item\n2. ');

  assert.equal(await pressEditorKey(controller.view, 'Enter'), true);
  assert.equal(controller.view.state.doc.toString(), '1. item\n');
});

test('editor keymap renumbers ordered siblings after middle insert', async () => {
  const controller = await createTestEditor('1. a\n2. b\n3. c', 9);

  assert.equal(await pressEditorKey(controller.view, 'Enter'), true);

  assert.equal(controller.view.state.doc.toString(), '1. a\n2. b\n3. \n4. c');
});

test('editor keymap renumbers outer ordered siblings after indenting inserted item', async () => {
  const controller = await createTestEditor('1. sadas\n2. dasda\n3. dasdas', 8);

  assert.equal(await pressEditorKey(controller.view, 'Enter'), true);
  assert.equal(await pressEditorKey(controller.view, 'Tab'), true);

  assert.equal(controller.view.state.doc.toString(), '1. sadas\n  a. \n2. dasda\n3. dasdas');
});

test('editor keymap renumbers ordered siblings after shift tab promotes nested item', async () => {
  const controller = await createTestEditor('1. parent\n  a. child\n2. next', 19);

  assert.equal(await pressEditorKey(controller.view, 'Tab', { shiftKey: true }), true);

  assert.equal(controller.view.state.doc.toString(), '1. parent\n2. child\n3. next');
});

test('editor keymap renumbers once after tab indents selected ordered rows', async () => {
  const controller = await createTestEditor(
    '1. sadas\n2. dsada\n3. dasd\n4. dasdas',
    { anchor: 17, head: 24 },
  );

  assert.equal(await pressEditorKey(controller.view, 'Tab'), true);

  assert.equal(controller.view.state.doc.toString(), '1. sadas\n  a. dsada\n  b. dasd\n2. dasdas');
});

test('editor keymap renumbers once after shift tab promotes selected ordered rows', async () => {
  const controller = await createTestEditor(
    '1. parent\n  a. one\n  b. two\n  c. three\n2. next',
    { anchor: 10, head: 34 },
  );

  assert.equal(await pressEditorKey(controller.view, 'Tab', { shiftKey: true }), true);

  assert.equal(controller.view.state.doc.toString(), '1. parent\n2. one\n3. two\n4. three\n5. next');
});

test('setFontSize reconfigures editor theme and refreshes cursor layer', async () => {
  installDom();
  const controller = createEditor(document.getElementById('editor'), 'hello', {
    host: createHostBridge(),
    platform: 'browser',
  });
  controller.view.dispatch({ selection: { anchor: 5 } });
  await new Promise((resolve) => setTimeout(resolve, 20));

  controller.setFontSize(18);
  await new Promise((resolve) => setTimeout(resolve, 20));

  assert.equal(controller.view.dom.style.fontSize, '18px');
  assert.equal(controller.view.contentDOM.style.fontSize, '18px');
  assert.equal(document.querySelector('.cm-cursorLayer') !== null, true);
});

test('setFontFamily applies a stable editor font family', async () => {
  const controller = await createTestEditor('text');

  controller.setFontFamily('mono');

  assert.match(document.documentElement.style.getPropertyValue('--sticky-font-family'), /SF Mono/);
  assert.match(controller.view.dom.style.fontFamily, /SF Mono/);
  assert.match(controller.view.contentDOM.style.fontFamily, /SF Mono/);
});

test('insertMarkdown inserts text at the current selection', async () => {
  const controller = await createTestEditor('hello world', 6);

  controller.insertMarkdown('![photo](../assets/id/photo.png)');

  assert.equal(controller.view.state.doc.toString(), 'hello ![photo](../assets/id/photo.png)world');
});
