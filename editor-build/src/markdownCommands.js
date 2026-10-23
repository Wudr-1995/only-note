import { insertNewlineContinueMarkup } from '@codemirror/lang-markdown';
import { EditorState } from '@codemirror/state';
import { syntaxTree } from '@codemirror/language';
import { nextOrderedValue } from './orderedListNumbering.js';

function mainRange(view) {
  return view.state.selection.main;
}

function selectedText(state, range) {
  return state.doc.sliceString(range.from, range.to);
}

function dispatchChange(view, changes, selection) {
  view.dispatch({ changes, selection, scrollIntoView: true, userEvent: 'input' });
  return true;
}

function dispatchEdits(view, changes) {
  view.dispatch({ changes, userEvent: 'input' });
  return true;
}

function wrappedBy(state, range, open, close) {
  if (range.empty) return false;
  const beforeFrom = range.from - open.length;
  const afterTo = range.to + close.length;
  if (beforeFrom < 0 || afterTo > state.doc.length) return false;
  return (
    state.doc.sliceString(beforeFrom, range.from) === open &&
    state.doc.sliceString(range.to, afterTo) === close
  );
}

function toggleWrap(view, open, close = open, placeholder = 'text') {
  const range = mainRange(view);
  const state = view.state;

  if (wrappedBy(state, range, open, close)) {
    const from = range.from - open.length;
    const to = range.to + close.length;
    const text = selectedText(state, range);
    return dispatchChange(view, { from, to, insert: text }, {
      anchor: from,
      head: from + text.length,
    });
  }

  const text = range.empty ? placeholder : selectedText(state, range);
  const insert = `${open}${text}${close}`;
  return dispatchChange(view, { from: range.from, to: range.to, insert }, {
    anchor: range.from + open.length,
    head: range.from + open.length + text.length,
  });
}

export function toggleBold(view) {
  return toggleWrap(view, '**');
}

export function toggleItalic(view) {
  return toggleWrap(view, '*');
}

export function toggleInlineCode(view) {
  return toggleWrap(view, '`');
}

export function insertLink(view) {
  const range = mainRange(view);
  const text = range.empty ? 'text' : selectedText(view.state, range);
  const insert = `[${text}](url)`;
  return dispatchChange(view, { from: range.from, to: range.to, insert }, {
    anchor: range.from + 1,
    head: range.from + 1 + text.length,
  });
}

function selectedLineRange(state) {
  const range = state.selection.main;
  const startLine = state.doc.lineAt(range.from);
  const endPos = range.to > range.from && range.to === state.doc.lineAt(range.to).from
    ? range.to - 1
    : range.to;
  const endLine = state.doc.lineAt(Math.max(range.from, endPos));
  return { startLine, endLine };
}

function selectedLines(state) {
  const { startLine, endLine } = selectedLineRange(state);
  const lines = [];
  for (let number = startLine.number; number <= endLine.number; number += 1) {
    lines.push(state.doc.line(number));
  }
  return lines;
}

function replaceSelectedLines(view, transformLines) {
  const lines = selectedLines(view.state);
  const from = lines[0].from;
  const to = lines[lines.length - 1].to;
  const nextText = transformLines(lines.map((line) => line.text)).join('\n');
  return dispatchChange(view, { from, to, insert: nextText }, {
    anchor: from,
    head: from + nextText.length,
  });
}

export function toggleHeading(level) {
  const prefix = `${'#'.repeat(level)} `;
  return (view) => {
    const line = view.state.doc.lineAt(mainRange(view).from);
    const text = line.text;
    const withoutHeading = text.replace(/^#{1,6}\s+/, '');
    const nextText = text.startsWith(prefix) ? withoutHeading : `${prefix}${withoutHeading}`;
    return dispatchChange(view, { from: line.from, to: line.to, insert: nextText }, {
      anchor: line.from + nextText.length,
    });
  };
}

function everyLineMatches(lines, pattern) {
  return lines.every((line) => line === '' || pattern.test(line));
}

function stripPrefix(line, pattern) {
  return line.replace(pattern, '');
}

const LIST_LINE = /^(\s*)((?:[-*+])|(?:(\d+|[A-Za-z]+)([.)])))(\s+)/;
const ORDERED_MARKERS = ['1', 'a', 'i'];

function indentColumns(indent) {
  return [...indent].reduce((sum, ch) => sum + (ch === '\t' ? 2 : 1), 0);
}

function indentDepth(indent) {
  return Math.max(0, Math.floor(indentColumns(indent) / 2));
}

function indentForDepth(depth) {
  return '  '.repeat(Math.max(0, depth));
}

function orderedMarkerForDepth(depth, punctuation = '.') {
  return `${ORDERED_MARKERS[depth % ORDERED_MARKERS.length]}${punctuation}`;
}

function orderedValueForDepth(depth, index) {
  let value = ORDERED_MARKERS[depth % ORDERED_MARKERS.length];
  for (let i = 1; i < index; i += 1) {
    value = nextOrderedValue(value, depth);
  }
  return value;
}

function parseListLine(line) {
  const match = line.match(LIST_LINE);
  if (!match) return null;
  const [, indent, marker, orderedValue, punctuation, space] = match;
  return {
    indent,
    marker,
    orderedValue,
    punctuation,
    space,
    isOrdered: !!orderedValue,
    prefixLength: indent.length + marker.length + space.length,
  };
}

function isListLine(line) {
  return parseListLine(line) !== null;
}

function isEmptyListItem(line, parsed) {
  return !/\S/.test(line.slice(parsed.prefixLength));
}

function indentWidth(line) {
  if (line.startsWith('  ')) return 2;
  if (line.startsWith('\t')) return 1;
  if (line.startsWith(' ')) return 1;
  return 0;
}

export function toggleQuote(view) {
  return replaceSelectedLines(view, (lines) => {
    const remove = everyLineMatches(lines, /^>\s?/);
    return lines.map((line) => (remove ? stripPrefix(line, /^>\s?/) : `> ${line}`));
  });
}

export function toggleUnorderedList(view) {
  return replaceSelectedLines(view, (lines) => {
    const remove = everyLineMatches(lines, /^[-*+]\s+/);
    return lines.map((line) => (remove ? stripPrefix(line, /^[-*+]\s+/) : `- ${line}`));
  });
}

export function toggleOrderedList(view) {
  return replaceSelectedLines(view, (lines) => {
    const remove = everyLineMatches(lines, /^\d+\.\s+/);
    return lines.map((line, index) => (
      remove ? stripPrefix(line, /^\d+\.\s+/) : `${index + 1}. ${line}`
    ));
  });
}

export function indentListItem(view) {
  const lines = selectedLines(view.state);
  const changes = lines
    .map((line) => ({ line, parsed: parseListLine(line.text) }))
    .filter(({ parsed }) => parsed)
    .map(({ line, parsed }) => {
      const shouldNormalizeOnly = parsed.indent.includes('\t') && isEmptyListItem(line.text, parsed);
      const depth = indentDepth(parsed.indent) + (shouldNormalizeOnly ? 0 : 1);
      const indent = indentForDepth(depth);
      const marker = parsed.isOrdered
        ? orderedMarkerForDepth(depth, parsed.punctuation)
        : parsed.marker;
      return {
        from: line.from,
        to: line.from + parsed.prefixLength,
        insert: `${indent}${marker}${parsed.space}`,
      };
    });
  if (!changes.length) return false;
  dispatchEdits(view, changes);
  renumberOrderedListAroundLines(view, lines[0].number, lines[lines.length - 1].number);
  return true;
}

export function outdentListItem(view) {
  const lines = selectedLines(view.state);
  const changes = lines
    .map((line) => ({ line, parsed: parseListLine(line.text), width: indentWidth(line.text) }))
    .filter(({ parsed, width }) => parsed && width > 0)
    .map(({ line, parsed }) => {
      const depth = Math.max(0, indentDepth(parsed.indent) - 1);
      const indent = indentForDepth(depth);
      const marker = parsed.isOrdered
        ? orderedMarkerForDepth(depth, parsed.punctuation)
        : parsed.marker;
      return {
        from: line.from,
        to: line.from + parsed.prefixLength,
        insert: `${indent}${marker}${parsed.space}`,
      };
    });
  if (!changes.length) return false;
  dispatchEdits(view, changes);
  renumberOrderedListAroundLines(view, lines[0].number, lines[lines.length - 1].number);
  return true;
}

function renumberFollowingOrderedSiblings(state, fromLineNumber, parsedCurrent, insertedValue) {
  const baseDepth = indentDepth(parsedCurrent.indent);
  let nextValue = nextOrderedValue(insertedValue, baseDepth);
  const changes = [];

  for (let number = fromLineNumber + 1; number <= state.doc.lines; number += 1) {
    const line = state.doc.line(number);
    const parsed = parseListLine(line.text);
    if (!parsed) break;

    const depth = indentDepth(parsed.indent);
    if (depth < baseDepth) break;
    if (depth > baseDepth) continue;
    if (!parsed.isOrdered) break;

    const marker = `${nextValue}${parsed.punctuation}`;
    changes.push({
      from: line.from + parsed.indent.length,
      to: line.from + parsed.indent.length + parsed.marker.length,
      insert: marker,
    });
    nextValue = nextOrderedValue(nextValue, baseDepth);
  }

  return changes;
}

function listBlockRangeAroundLines(state, startLineNumber, endLineNumber) {
  let start = startLineNumber;
  while (start > 1 && isListLine(state.doc.line(start - 1).text)) {
    start -= 1;
  }

  let end = endLineNumber;
  while (end < state.doc.lines && isListLine(state.doc.line(end + 1).text)) {
    end += 1;
  }

  return { start, end };
}

function orderedListRenumberChanges(state, startLineNumber, endLineNumber) {
  const { start, end } = listBlockRangeAroundLines(state, startLineNumber, endLineNumber);
  const counters = [];
  const changes = [];

  for (let number = start; number <= end; number += 1) {
    const line = state.doc.line(number);
    const parsed = parseListLine(line.text);
    if (!parsed) {
      counters.length = 0;
      continue;
    }

    const depth = indentDepth(parsed.indent);
    counters.length = depth + 1;
    if (!parsed.isOrdered) continue;

    counters[depth] = (counters[depth] ?? 0) + 1;
    const marker = `${orderedValueForDepth(depth, counters[depth])}${parsed.punctuation}`;
    if (marker === parsed.marker) continue;

    changes.push({
      from: line.from + parsed.indent.length,
      to: line.from + parsed.indent.length + parsed.marker.length,
      insert: marker,
    });
  }

  return changes;
}

function renumberOrderedListAroundLines(view, startLineNumber, endLineNumber) {
  const changes = orderedListRenumberChanges(view.state, startLineNumber, endLineNumber);
  if (changes.length) dispatchEdits(view, changes);
}

function isCodeLine(state, line) {
  for (let node = syntaxTree(state).resolveInner(line.from, 1); node; node = node.parent) {
    if (node.name === 'FencedCode' || node.name === 'CodeBlock') return true;
  }
  return false;
}

export function createOrderedListRenumbering() {
  return EditorState.transactionFilter.of((transaction) => {
    if (!transaction.docChanged
      || !(transaction.isUserEvent('delete') || transaction.isUserEvent('input'))) {
      return transaction;
    }

    const changesByPosition = new Map();
    transaction.changes.iterChanges((fromA, toA, fromB, toB) => {
      // Ordinary text edits must not reset numbering. Only removal of a list
      // line boundary triggers automatic renumbering.
      if (!transaction.startState.doc.sliceString(fromA, toA).includes('\n')) return;
      const first = transaction.startState.doc.lineAt(fromA).number;
      const last = transaction.startState.doc.lineAt(toA).number;
      let removedListRow = false;
      for (let number = first; number <= last; number += 1) {
        const line = transaction.startState.doc.line(number);
        if (parseListLine(line.text)?.isOrdered && !isCodeLine(transaction.startState, line)) {
          removedListRow = true;
          break;
        }
      }
      if (!removedListRow) return;

      const state = transaction.state;
      const start = state.doc.lineAt(fromB).number;
      const end = state.doc.lineAt(toB).number;
      for (let number = start; number <= end; number += 1) {
        const line = state.doc.line(number);
        if (!isListLine(line.text) || isCodeLine(state, line)) continue;
        for (const change of orderedListRenumberChanges(state, number, number)) {
          changesByPosition.set(change.from, change);
        }
      }
    });

    if (!changesByPosition.size) return transaction;
    return [transaction, {
      changes: [...changesByPosition.values()].sort((a, b) => a.from - b.from),
      sequential: true,
    }];
  });
}

export function continueListMarkup(view) {
  const range = mainRange(view);
  if (!range.empty) return false;
  const line = view.state.doc.lineAt(range.from);
  const parsed = parseListLine(line.text);

  if (!parsed || !parsed.isOrdered) {
    return insertNewlineContinueMarkup(view);
  }

  if (range.from - line.from < parsed.prefixLength) return false;

  if (isEmptyListItem(line.text, parsed)) {
    return dispatchChange(view, { from: line.from, to: line.to, insert: '' }, {
      anchor: line.from,
    });
  }

  const indent = indentForDepth(indentDepth(parsed.indent));
  const insertedValue = nextOrderedValue(parsed.orderedValue, indentDepth(parsed.indent));
  const marker = `${insertedValue}${parsed.punctuation}`;
  const insert = `\n${indent}${marker}${parsed.space}`;
  const renumberChanges = renumberFollowingOrderedSiblings(
    view.state,
    line.number,
    parsed,
    insertedValue,
  );

  return dispatchChange(view, [
    { from: range.from, insert },
    ...renumberChanges,
  ], {
    anchor: range.from + insert.length,
  });
}

export function toggleFencedCode(view) {
  const lines = selectedLines(view.state);
  const from = lines[0].from;
  const to = lines[lines.length - 1].to;
  const text = view.state.doc.sliceString(from, to);
  const before = view.state.doc.lineAt(from);
  const after = view.state.doc.lineAt(to);

  if (before.number > 1 && after.number < view.state.doc.lines) {
    const previous = view.state.doc.line(before.number - 1);
    const next = view.state.doc.line(after.number + 1);
    if (previous.text.trim() === '```' && next.text.trim() === '```') {
      return dispatchChange(view, { from: previous.from, to: next.to, insert: text }, {
        anchor: previous.from,
        head: previous.from + text.length,
      });
    }
  }

  const insert = `\`\`\`\n${text}\n\`\`\``;
  return dispatchChange(view, { from, to, insert }, {
    anchor: from + 4,
    head: from + 4 + text.length,
  });
}
