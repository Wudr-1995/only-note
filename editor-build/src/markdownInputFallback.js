import { Transaction } from '@codemirror/state';
import { EditorView } from '@codemirror/view';
import { nextOrderedValue } from './orderedListNumbering.js';

const ORDERED_LIST_LINE = /^(\s*)(\d+|[A-Za-z]+)([.)])(\s+)/;

function indentColumns(indent) {
  return [...indent].reduce((sum, ch) => sum + (ch === '\t' ? 2 : 1), 0);
}

function indentForDepth(depth) {
  return '  '.repeat(Math.max(0, depth));
}

function parseOrderedListLine(text) {
  const match = text.match(ORDERED_LIST_LINE);
  if (!match) return null;
  const [, indent, value, punctuation, space] = match;
  return {
    indent,
    value,
    punctuation,
    space,
    prefixLength: indent.length + value.length + punctuation.length + space.length,
  };
}

function shouldPatchContinuation(state) {
  const range = state.selection.main;
  if (!range.empty) return null;

  const line = state.doc.lineAt(range.from);
  if (!/^\s*$/.test(line.text)) return null;
  if (line.number <= 1) return null;

  const previous = state.doc.line(line.number - 1);
  const parsed = parseOrderedListLine(previous.text);
  if (!parsed) return null;
  if (!/\S/.test(previous.text.slice(parsed.prefixLength))) return null;

  const depth = Math.floor(indentColumns(parsed.indent) / 2);
  const indent = indentForDepth(depth);
  const marker = `${nextOrderedValue(parsed.value, depth)}${parsed.punctuation}`;
  return {
    from: line.from,
    to: line.to,
    insert: `${indent}${marker}${parsed.space}`,
  };
}

export function createMarkdownInputFallback() {
  return EditorView.updateListener.of((update) => {
    if (!update.docChanged) return;
    const isNativeTyping = update.transactions.some((tr) => (
      tr.annotation(Transaction.userEvent) === 'input.type'
    ));
    if (!isNativeTyping) return;
    const patch = shouldPatchContinuation(update.state);
    if (!patch) return;
    update.view.dispatch({
      changes: { from: patch.from, to: patch.to, insert: patch.insert },
      selection: { anchor: patch.from + patch.insert.length },
      scrollIntoView: true,
      userEvent: 'input',
    });
  });
}
