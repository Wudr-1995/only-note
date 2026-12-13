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

async function createTestEditor(doc) {
  installDom();
  const messages = [];
  const controller = createEditor(document.getElementById('editor'), doc, {
    host: createHostBridge({ postMessage: (message) => messages.push(message) }),
    platform: 'browser',
  });
  await new Promise((resolve) => setTimeout(resolve, 20));
  return { controller, messages };
}

function historyStates(messages) {
  return messages.filter((message) => message.type === 'historyState');
}

test('loading a sticky cannot be undone to a blank document or echoed as typing', async () => {
  const { controller, messages } = await createTestEditor('');
  controller.setText('saved');
  assert.equal(messages.some((message) => message.type === 'change'), false);
  assert.equal(controller.undo(), false);
  assert.equal(controller.view.state.doc.toString(), 'saved');
  controller.view.dispatch({ changes: { from: 5, insert: '!' }, userEvent: 'input' });
  assert.equal(controller.undo(), true);
  assert.equal(controller.view.state.doc.toString(), 'saved');
  assert.equal(controller.undo(), false);
});

test('undo goes back to the content before the last edit', async () => {
  const { controller } = await createTestEditor('hello');
  controller.view.dispatch({
    changes: { from: 5, to: 5, insert: ' world' },
    selection: { anchor: 11 },
    userEvent: 'input',
  });
  assert.equal(controller.view.state.doc.toString(), 'hello world');

  assert.equal(controller.undo(), true);
  assert.equal(controller.view.state.doc.toString(), 'hello');
});

test('redo puts the undone edit back', async () => {
  const { controller } = await createTestEditor('hello');
  controller.view.dispatch({
    changes: { from: 5, to: 5, insert: ' world' },
    selection: { anchor: 11 },
    userEvent: 'input',
  });

  assert.equal(controller.undo(), true);
  assert.equal(controller.redo(), true);
  assert.equal(controller.view.state.doc.toString(), 'hello world');
});

test('undo reports failure when there is nothing to undo', async () => {
  const { controller } = await createTestEditor('hello');
  assert.equal(controller.undo(), false);
  assert.equal(controller.redo(), false);
});

test('the host learns that there is something to undo and to redo', async () => {
  const { controller, messages } = await createTestEditor('hello');

  const initial = historyStates(messages).at(-1);
  assert.equal(initial.canUndo, false);
  assert.equal(initial.canRedo, false);

  controller.view.dispatch({
    changes: { from: 5, to: 5, insert: '!' },
    selection: { anchor: 6 },
    userEvent: 'input',
  });

  const afterEdit = historyStates(messages).at(-1);
  assert.equal(afterEdit.canUndo, true);
  assert.equal(afterEdit.canRedo, false);

  controller.undo();

  const afterUndo = historyStates(messages).at(-1);
  assert.equal(afterUndo.canUndo, false, '撤完就没得撤了');
  assert.equal(afterUndo.canRedo, true);
});

test('an undo reaches the host as a content change so it gets written out', async () => {
  const { controller, messages } = await createTestEditor('hello');
  controller.view.dispatch({
    changes: { from: 5, to: 5, insert: '!' },
    selection: { anchor: 6 },
    userEvent: 'input',
  });

  controller.undo();

  const changes = messages.filter((message) => message.type === 'change');
  assert.equal(changes.at(-1).text, 'hello');
});
