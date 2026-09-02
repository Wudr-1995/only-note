import { RangeSetBuilder } from '@codemirror/state';
import { Decoration, ViewPlugin } from '@codemirror/view';

const FOOTNOTE_REF = /\[\^([A-Za-z0-9_-]+)\]/g;
const FOOTNOTE_DEF = /^(\s*)\[\^([A-Za-z0-9_-]+)\]:/;

function activeLineNumbers(view) {
  const selection = view.state.selection.main;
  const doc = view.state.doc;
  return new Set([
    doc.lineAt(selection.head).number,
    doc.lineAt(selection.anchor).number,
  ]);
}

function buildFootnoteDecorations(view) {
  const builder = new RangeSetBuilder();
  const doc = view.state.doc;
  const activeLines = activeLineNumbers(view);

  for (const range of view.visibleRanges) {
    let pos = range.from;
    while (pos <= range.to) {
      const line = doc.lineAt(pos);
      if (!activeLines.has(line.number)) {
        const text = line.text;
        const definition = text.match(FOOTNOTE_DEF);
        let referenceSearchStart = 0;
        if (definition) {
          const markerStart = line.from + definition[1].length;
          const labelStart = markerStart + 2;
          const labelEnd = labelStart + definition[2].length;
          const colonStart = labelEnd + 1;
          builder.add(labelStart - 1, labelStart, Decoration.replace({}));
          builder.add(labelStart, labelEnd, Decoration.mark({ class: 'cm-footnote-def-label' }));
          builder.add(colonStart, colonStart + 1, Decoration.replace({}));
          referenceSearchStart = definition[0].length;
        }

        FOOTNOTE_REF.lastIndex = referenceSearchStart;
        let match = FOOTNOTE_REF.exec(text);
        while (match) {
          const markerStart = line.from + match.index;
          const labelStart = markerStart + 2;
          const labelEnd = labelStart + match[1].length;
          builder.add(labelStart - 1, labelStart, Decoration.replace({}));
          builder.add(labelStart, labelEnd, Decoration.mark({ class: 'cm-footnote-ref' }));
          match = FOOTNOTE_REF.exec(text);
        }
      }
      if (line.to >= range.to) break;
      pos = line.to + 1;
    }
  }

  return builder.finish();
}

export function markdownFootnoteDecorations() {
  return ViewPlugin.fromClass(
    class {
      constructor(view) {
        this.decorations = buildFootnoteDecorations(view);
      }

      update(update) {
        if (update.docChanged || update.viewportChanged || update.selectionSet) {
          this.decorations = buildFootnoteDecorations(update.view);
        }
      }
    },
    { decorations: (value) => value.decorations },
  );
}
