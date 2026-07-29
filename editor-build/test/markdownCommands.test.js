import test from 'node:test';
import assert from 'node:assert/strict';
import { JSDOM } from 'jsdom';
import { EditorState } from '@codemirror/state';
import { EditorView } from '@codemirror/view';
import {
  insertLink,
  toggleBold,
  toggleFencedCode,
  toggleHeading,
  toggleInlineCode,
  toggleItalic,
  toggleOrderedList,
  toggleQuote,
  toggleUnorderedList,
} from '../src/markdownCommands.js';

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

function normalizeSelection(selection) {
  if (typeof selection === 'number') {
    return { anchor: selection };
  }
  return selection;
}

function runCommand(doc, selection, command) {
  installDom();
  const view = new EditorView({
    parent: document.getElementById('editor'),
    state: EditorState.create({
      doc,
      selection: normalizeSelection(selection),
    }),
  });

  assert.equal(command(view), true);

  return {
    doc: view.state.doc.toString(),
    selection: view.state.selection.main,
  };
}

test('toggleBold wraps and unwraps selected text', () => {
  assert.equal(runCommand('hello', { anchor: 0, head: 5 }, toggleBold).doc, '**hello**');
  assert.equal(runCommand('**hello**', { anchor: 2, head: 7 }, toggleBold).doc, 'hello');
});

test('toggleItalic wraps and unwraps selected text', () => {
  assert.equal(runCommand('hello', { anchor: 0, head: 5 }, toggleItalic).doc, '*hello*');
  assert.equal(runCommand('*hello*', { anchor: 1, head: 6 }, toggleItalic).doc, 'hello');
});

test('toggleInlineCode wraps and unwraps selected text', () => {
  assert.equal(runCommand('code', { anchor: 0, head: 4 }, toggleInlineCode).doc, '`code`');
  assert.equal(runCommand('`code`', { anchor: 1, head: 5 }, toggleInlineCode).doc, 'code');
});

test('insertLink wraps selected text and inserts a placeholder for empty selections', () => {
  assert.equal(runCommand('site', { anchor: 0, head: 4 }, insertLink).doc, '[site](url)');

  const result = runCommand('', 0, insertLink);
  assert.equal(result.doc, '[text](url)');
  assert.equal(result.selection.from, 1);
  assert.equal(result.selection.to, 5);
});

test('toggleHeading applies and removes ATX heading markers', () => {
  assert.equal(runCommand('Title', 0, toggleHeading(2)).doc, '## Title');
  assert.equal(runCommand('## Title', 3, toggleHeading(2)).doc, 'Title');
  assert.equal(runCommand('# Title', 2, toggleHeading(3)).doc, '### Title');
});

test('toggleQuote applies and removes quote markers across selected lines', () => {
  assert.equal(runCommand('a\nb', { anchor: 0, head: 3 }, toggleQuote).doc, '> a\n> b');
  assert.equal(runCommand('> a\n> b', { anchor: 0, head: 7 }, toggleQuote).doc, 'a\nb');
});

test('toggleUnorderedList applies and removes bullet markers across selected lines', () => {
  assert.equal(runCommand('a\nb', { anchor: 0, head: 3 }, toggleUnorderedList).doc, '- a\n- b');
  assert.equal(runCommand('- a\n- b', { anchor: 0, head: 7 }, toggleUnorderedList).doc, 'a\nb');
});

test('toggleOrderedList applies and removes numbered markers across selected lines', () => {
  assert.equal(runCommand('a\nb', { anchor: 0, head: 3 }, toggleOrderedList).doc, '1. a\n2. b');
  assert.equal(runCommand('1. a\n2. b', { anchor: 0, head: 9 }, toggleOrderedList).doc, 'a\nb');
});

test('toggleFencedCode wraps and unwraps selected lines', () => {
  assert.equal(runCommand('print(1)', { anchor: 0, head: 8 }, toggleFencedCode).doc, '```\nprint(1)\n```');
  assert.equal(runCommand('```\nprint(1)\n```', { anchor: 4, head: 12 }, toggleFencedCode).doc, 'print(1)');
});
