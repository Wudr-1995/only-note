import { EditorState, Transaction } from '@codemirror/state';
export function createWebKitSelectionGuard(host) {
  return EditorState.transactionFilter.of((tr) => {
    const userEvent = tr.annotation(Transaction.userEvent);
    if (userEvent !== 'select') return tr;
    if (tr.docChanged) return tr;
    if (!tr.selection) return tr;
    // CodeMirror navigation commands request scrolling; unsolicited DOM
    // selection resets do not. Keep intentional navigation to position 0.
    if (tr.scrollIntoView) return tr;

    const next = tr.selection.main;
    if (next.head !== 0 || next.anchor !== 0) return tr;

    const previous = tr.startState.selection.main;
    if (previous.head === 0 && previous.anchor === 0) return tr;
    if (tr.startState.doc.length === 0) return tr;

    host?.emit?.('log', {
      text: `selectionGuard: dropped spurious select->0 (prev=${JSON.stringify(previous)})`,
    });
    return [];
  });
}
