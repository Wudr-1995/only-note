import test from 'node:test';
import assert from 'node:assert/strict';
import { JSDOM } from 'jsdom';
import { EditorState } from '@codemirror/state';
import { EditorView } from '@codemirror/view';
import { insertNewlineContinueMarkup, markdown } from '@codemirror/lang-markdown';
import { markdownExtensions } from '../src/markdownExtensions.js';
import {
  insertLink,
  indentListItem,
  continueListMarkup,
  outdentListItem,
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
  const transactions = [];
  const view = new EditorView({
    parent: document.getElementById('editor'),
    state: EditorState.create({
      doc,
      selection: normalizeSelection(selection),
      extensions: [EditorView.updateListener.of((update) => transactions.push(...update.transactions))],
    }),
  });

  assert.equal(command(view), true);

  return {
    doc: view.state.doc.toString(),
    selection: view.state.selection.main,
    transactions,
  };
}

function runCommandThenTypeAndContinue(doc, selection, command, text) {
  installDom();
  const view = new EditorView({
    parent: document.getElementById('editor'),
    state: EditorState.create({
      doc,
      selection: normalizeSelection(selection),
      extensions: [markdown({ extensions: markdownExtensions })],
    }),
  });

  assert.equal(command(view), true);
  const range = view.state.selection.main;
  view.dispatch({
    changes: { from: range.from, to: range.to, insert: text },
    selection: { anchor: range.from + text.length },
    userEvent: 'input',
  });
  assert.equal(continueListMarkup(view), true);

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

test('indentListItem indents bullet ordered and task list rows', () => {
  assert.equal(runCommand('- a\n1. b\n- [ ] c', { anchor: 0, head: 15 }, indentListItem).doc, '  - a\n  a. b\n  - [ ] c');
});

test('indentListItem preserves cursor so typing continues inside the list item', () => {
  const result = runCommand('- ', 2, indentListItem);

  assert.equal(result.doc, '  - ');
  assert.equal(result.selection.from, 4);
  assert.equal(result.selection.to, 4);
});

test('indented bullet item continues markup after typing content', () => {
  const result = runCommandThenTypeAndContinue('- ', 2, indentListItem, 'abc');

  assert.equal(result.doc, '  - abc\n  - ');
});

test('indented task item continues task markup after typing content', () => {
  const result = runCommandThenTypeAndContinue('- [ ] ', 6, indentListItem, 'abc');

  assert.equal(result.doc, '  - [ ] abc\n  - [ ] ');
});

test('outdentListItem removes one nested list level', () => {
  assert.equal(runCommand('  - a\n    - b\nplain', { anchor: 0, head: 12 }, outdentListItem).doc, '- a\n  - b\nplain');
});

test('ordered list items can be indented and outdented repeatedly', () => {
  let result = runCommand('1. item', 7, indentListItem);
  assert.equal(result.doc, '  a. item');

  result = runCommand(result.doc, result.selection.from, indentListItem);
  assert.equal(result.doc, '    i. item');

  result = runCommand(result.doc, result.selection.from, indentListItem);
  assert.equal(result.doc, '      1. item');

  result = runCommand(result.doc, result.selection.from, outdentListItem);
  assert.equal(result.doc, '    i. item');

  result = runCommand(result.doc, result.selection.from, outdentListItem);
  assert.equal(result.doc, '  a. item');

  result = runCommand(result.doc, result.selection.from, outdentListItem);
  assert.equal(result.doc, '1. item');
});

test('lettered and roman ordered list markers can be indented and outdented', () => {
  assert.equal(runCommand('a. item', 7, indentListItem).doc, '  a. item');
  assert.equal(runCommand('  i. item', 9, outdentListItem).doc, '1. item');
});

test('ordered list indentation normalizes tabs to two-space levels', () => {
  assert.equal(runCommand('\ta. item', 8, indentListItem).doc, '    i. item');
  assert.equal(runCommand('\t\ti. item', 9, outdentListItem).doc, '  a. item');
});

test('indentListItem normalizes empty tab-indented ordered rows without jumping levels', () => {
  assert.equal(runCommand('\ta. ', 4, indentListItem).doc, '  a. ');
});

test('ordered list indentation continues past three levels', () => {
  let result = runCommand('1. item', 7, indentListItem);
  result = runCommand(result.doc, result.selection.from, indentListItem);
  result = runCommand(result.doc, result.selection.from, indentListItem);
  result = runCommand(result.doc, result.selection.from, indentListItem);

  assert.equal(result.doc, '        a. item');
});

test('indentListItem renumbers outer ordered siblings after making a nested item', () => {
  let result = runCommand('1. sadas\n2. dasda\n3. dasdas', 8, continueListMarkup);
  result = runCommand(result.doc, result.selection.from, indentListItem);

  assert.equal(result.doc, '1. sadas\n  a. \n2. dasda\n3. dasdas');
});

test('indentListItem renumbers once when indenting multiple selected ordered rows', () => {
  const doc = '1. sadas\n2. dsada\n3. dasd\n4. dasdas';
  const result = runCommand(doc, { anchor: 17, head: 24 }, indentListItem);

  assert.equal(result.doc, '1. sadas\n  a. dsada\n  b. dasd\n2. dasdas');
});

test('outdentListItem renumbers ordered siblings after promoting a nested item', () => {
  const result = runCommand('1. parent\n  a. child\n2. next', 19, outdentListItem);

  assert.equal(result.doc, '1. parent\n2. child\n3. next');
});

test('outdentListItem renumbers once when promoting multiple selected ordered rows', () => {
  const doc = '1. parent\n  a. one\n  b. two\n  c. three\n2. next';
  const result = runCommand(doc, { anchor: 10, head: 34 }, outdentListItem);

  assert.equal(result.doc, '1. parent\n2. one\n3. two\n4. three\n5. next');
});

test('continueListMarkup continues lettered and roman ordered lists', () => {
  assert.equal(runCommand('  a. item', 9, continueListMarkup).doc, '  a. item\n  b. ');
  assert.equal(runCommand('    i. item', 11, continueListMarkup).doc, '    i. item\n    ii. ');
});

test('Enter at the end of an ordered outline reveals the new cursor line', () => {
  const prefix = `${'paragraph\n'.repeat(40)}\n`;
  for (const item of ['1. item', '  a. item', '    iii. item', '2. ']) {
    const doc = prefix + item;
    const result = runCommand(doc, doc.length, continueListMarkup);
    const transaction = result.transactions.find((tr) => tr.docChanged);
    assert.equal(transaction.scrollIntoView, true);
    assert.equal(result.selection.head, result.doc.length);
  }
});

test('continueListMarkup advances roman numerals at the third outline level', () => {
  for (const [value, next] of [
    ['iii', 'iv'], ['iv', 'v'], ['v', 'vi'], ['viii', 'ix'], ['ix', 'x'],
    ['x', 'xi'], ['xxxix', 'xl'], ['xlix', 'l'], ['xcix', 'c'],
  ]) {
    const doc = `    ${value}. item`;
    const result = runCommand(doc, doc.length, continueListMarkup);
    assert.equal(result.doc, `${doc}\n    ${next}. `);
    assert.equal(result.selection.from, result.doc.length);
  }
  const doc = '          iii) item';
  assert.equal(runCommand(doc, doc.length, continueListMarkup).doc, `${doc}\n          iv) `);
});

test('continueListMarkup keeps roman-looking letters alphabetical at the second level', () => {
  for (const [value, next] of [['i', 'j'], ['v', 'w'], ['x', 'y'], ['c', 'd']]) {
    const doc = `  ${value}. item`;
    assert.equal(runCommand(doc, doc.length, continueListMarkup).doc, `${doc}\n  ${next}. `);
  }
});

test('continueListMarkup renumbers roman siblings after a middle insertion', () => {
  const before = '    iii. three';
  const doc = `${before}\n    iv. four\n    v. five`;
  assert.equal(runCommand(doc, before.length, continueListMarkup).doc,
    `${before}\n    iv. \n    v. four\n    vi. five`);
});

test('indenting multiple ordered rows assigns canonical roman numerals', () => {
  const doc = '  a. one\n  b. two\n  c. three\n  d. four\n  e. five';
  assert.equal(runCommand(doc, { anchor: 0, head: doc.length }, indentListItem).doc,
    '    i. one\n    ii. two\n    iii. three\n    iv. four\n    v. five');
});

test('continueListMarkup normalizes tab indentation in ordered outlines', () => {
  assert.equal(runCommand('\ta. item', 8, continueListMarkup).doc, '\ta. item\n  b. ');
  assert.equal(runCommand('\t\ti. item', 9, continueListMarkup).doc, '\t\ti. item\n    ii. ');
});

test('continueListMarkup exits empty ordered outline rows', () => {
  let result = runCommand('1. item', 7, continueListMarkup);
  assert.equal(result.doc, '1. item\n2. ');

  result = runCommand(result.doc, result.selection.from, continueListMarkup);
  assert.equal(result.doc, '1. item\n');
  assert.equal(result.selection.from, '1. item\n'.length);

  assert.equal(runCommand('  a. ', 5, continueListMarkup).doc, '');
});

test('continueListMarkup renumbers following ordered siblings after middle insert', () => {
  const result = runCommand('1. a\n2. b\n3. c', 9, continueListMarkup);

  assert.equal(result.doc, '1. a\n2. b\n3. \n4. c');
  assert.equal(result.selection.from, '1. a\n2. b\n3. '.length);
});

test('continueListMarkup preserves nested ordered numbering when renumbering siblings', () => {
  const result = runCommand('1. a\n2. b\n  a. child\n3. c', 9, continueListMarkup);

  assert.equal(result.doc, '1. a\n2. b\n3. \n  a. child\n4. c');
});

test('continueListMarkup continues ordered outline rows after indenting', () => {
  let result = runCommand('1. item', 7, indentListItem);
  result = runCommand(result.doc, result.selection.from, continueListMarkup);
  assert.equal(result.doc, '  a. item\n  b. ');

  result = runCommand('  a. item', 9, indentListItem);
  result = runCommand(result.doc, result.selection.from, continueListMarkup);
  assert.equal(result.doc, '    i. item\n    ii. ');
});

test('deep bullet and task list items can still be outdented', () => {
  assert.equal(runCommand('      - item', 12, outdentListItem).doc, '    - item');
  assert.equal(runCommand('      - [ ] item', 16, outdentListItem).doc, '    - [ ] item');
});

test('toggleFencedCode wraps and unwraps selected lines', () => {
  assert.equal(runCommand('print(1)', { anchor: 0, head: 8 }, toggleFencedCode).doc, '```\nprint(1)\n```');
  assert.equal(runCommand('```\nprint(1)\n```', { anchor: 4, head: 12 }, toggleFencedCode).doc, 'print(1)');
});
