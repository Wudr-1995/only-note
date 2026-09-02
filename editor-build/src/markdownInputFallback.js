import { Transaction } from '@codemirror/state';
import { EditorView } from '@codemirror/view';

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

function nextOrderedValue(value) {
  if (/^\d+$/.test(value)) return String(Number(value) + 1);
  const base = value.toLowerCase();
  if (/^i+$/.test(base)) return `${base}i`;
  const code = base.charCodeAt(base.length - 1);
  if (code >= 97 && code < 122) return `${base.slice(0, -1)}${String.fromCharCode(code + 1)}`;
  return value;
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

  const indent = indentForDepth(Math.floor(indentColumns(parsed.indent) / 2));
  const marker = `${nextOrderedValue(parsed.value)}${parsed.punctuation}`;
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
      userEvent: 'input',
    });
  });
}
