import { RangeSetBuilder } from '@codemirror/state';
import { Decoration, ViewPlugin, WidgetType } from '@codemirror/view';

const TABLE_SEPARATOR_CELL = /^\s*:?-{3,}:?\s*$/;

class TableSeparatorWidget extends WidgetType {
  toDOM() {
    const element = document.createElement('span');
    element.className = 'cm-table-separator';
    return element;
  }

  ignoreEvent() {
    return true;
  }
}

function splitTableLine(text) {
  if (!text.includes('|')) return null;
  const startsWithPipe = text.trimStart().startsWith('|');
  const endsWithPipe = text.trimEnd().endsWith('|');
  const rawCells = text.split('|');
  const first = startsWithPipe ? 1 : 0;
  const last = rawCells.length - (endsWithPipe ? 1 : 0);
  const cells = [];
  let offset = 0;

  for (let index = 0; index < rawCells.length; index += 1) {
    const raw = rawCells[index];
    const from = offset;
    const to = offset + raw.length;
    if (index >= first && index < last) {
      const leading = raw.match(/^\s*/)[0].length;
      const trailing = raw.match(/\s*$/)[0].length;
      cells.push({
        from,
        to,
        contentFrom: from + leading,
        contentTo: to - trailing,
        text: raw.trim(),
      });
    }
    offset = to + 1;
  }

  return cells.length >= 2 ? cells : null;
}

function isSeparatorLine(text) {
  const cells = splitTableLine(text);
  return !!cells && cells.every((cell) => TABLE_SEPARATOR_CELL.test(cell.text));
}

function tableBlockAt(doc, startLineNumber) {
  if (startLineNumber >= doc.lines) return null;
  const header = doc.line(startLineNumber);
  const separator = doc.line(startLineNumber + 1);
  if (!splitTableLine(header.text) || !isSeparatorLine(separator.text)) return null;

  let endLineNumber = startLineNumber + 1;
  while (endLineNumber + 1 <= doc.lines) {
    const next = doc.line(endLineNumber + 1);
    if (!splitTableLine(next.text)) break;
    endLineNumber += 1;
  }

  return { fromLine: startLineNumber, toLine: endLineNumber };
}

function isSelectionInBlock(doc, selection, block) {
  const headLine = doc.lineAt(selection.head).number;
  const anchorLine = doc.lineAt(selection.anchor).number;
  return (headLine >= block.fromLine && headLine <= block.toLine) ||
    (anchorLine >= block.fromLine && anchorLine <= block.toLine);
}

function addTableCellDecorations(builder, line, isHeader) {
  const cells = splitTableLine(line.text);
  if (!cells) return;

  let cursor = line.from;
  for (const cell of cells) {
    const from = line.from + cell.from;
    const to = line.from + cell.to;
    const contentFrom = line.from + cell.contentFrom;
    const contentTo = line.from + cell.contentTo;

    if (cursor < contentFrom) {
      builder.add(cursor, contentFrom, Decoration.replace({}));
    }
    if (contentFrom < contentTo) {
      builder.add(
        contentFrom,
        contentTo,
        Decoration.mark({ class: `cm-table-cell${isHeader ? ' cm-table-header-cell' : ''}` }),
      );
    }
    cursor = Math.max(cursor, contentTo);
    if (cursor < to) {
      builder.add(cursor, to, Decoration.replace({}));
      cursor = to;
    }
    if (cursor < line.to) {
      builder.add(cursor, cursor + 1, Decoration.replace({}));
      cursor += 1;
    }
  }
  if (cursor < line.to) {
    builder.add(cursor, line.to, Decoration.replace({}));
  }
}

function buildTableDecorations(view) {
  const builder = new RangeSetBuilder();
  const { doc, selection } = view.state;
  let lineNumber = 1;

  while (lineNumber <= doc.lines) {
    const block = tableBlockAt(doc, lineNumber);
    if (!block) {
      lineNumber += 1;
      continue;
    }

    if (isSelectionInBlock(doc, selection.main, block)) {
      lineNumber = block.toLine + 1;
      continue;
    }

    for (let current = block.fromLine; current <= block.toLine; current += 1) {
      const line = doc.line(current);
      if (current === block.fromLine + 1) {
        builder.add(line.from, line.from, Decoration.line({ class: 'cm-table-row cm-table-separator-row' }));
        builder.add(line.from, line.to, Decoration.replace({ widget: new TableSeparatorWidget() }));
      } else {
        const isHeader = current === block.fromLine;
        builder.add(
          line.from,
          line.from,
          Decoration.line({ class: `cm-table-row${isHeader ? ' cm-table-header-row' : ''}` }),
        );
        addTableCellDecorations(builder, line, isHeader);
      }
    }

    lineNumber = block.toLine + 1;
  }

  return builder.finish();
}

export function markdownTableDecorations() {
  return ViewPlugin.fromClass(
    class {
      constructor(view) {
        this.decorations = buildTableDecorations(view);
      }

      update(update) {
        if (update.docChanged || update.viewportChanged || update.selectionSet) {
          this.decorations = buildTableDecorations(update.view);
        }
      }
    },
    { decorations: (plugin) => plugin.decorations },
  );
}
