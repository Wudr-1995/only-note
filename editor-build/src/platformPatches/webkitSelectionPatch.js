import { EditorState, Transaction } from '@codemirror/state';

export function createWebKitSelectionGuard(host) {
  return EditorState.transactionFilter.of((tr) => {
    const userEvent = tr.annotation(Transaction.userEvent);
    if (userEvent !== 'select') return tr;
    if (tr.docChanged) return tr;
    if (!tr.selection) return tr;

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

function setDomSelectionToState(view) {
  try {
    const doc = view.contentDOM.ownerDocument;
    const selection = doc.getSelection();
    if (!selection) return;

    const stateSelection = view.state.selection.main;
    const head = view.domAtPos(
      stateSelection.head,
      stateSelection.head > stateSelection.anchor ? -1 : 1,
    );
    const anchor = view.domAtPos(
      stateSelection.anchor,
      stateSelection.anchor > stateSelection.head ? -1 : 1,
    );

    if (selection.rangeCount === 1 && selection.isCollapsed) {
      const range = selection.getRangeAt(0);
      if (
        range.startContainer === head.node &&
        range.startOffset === head.offset &&
        range.endContainer === anchor.node &&
        range.endOffset === anchor.offset
      ) {
        return;
      }
    }

    const range = doc.createRange();
    range.setStart(anchor.node, anchor.offset);
    range.setEnd(head.node, head.offset);
    selection.removeAllRanges();
    selection.addRange(range);
  } catch {
    // best-effort
  }
}

export function installWebKitBeforeInputPatch(view) {
  view.contentDOM.addEventListener(
    'beforeinput',
    (event) => {
      if (event.inputType !== 'insertText' || !event.data) return;
      if (view.inputState && view.inputState.composing >= 0) return;

      event.preventDefault();
      const main = view.state.selection.main;
      const text = event.data;
      const head = main.head;
      view.dispatch({
        changes: { from: head, to: head, insert: text },
        selection: { anchor: head + text.length, head: head + text.length },
        userEvent: 'input.type',
      });
      queueMicrotask(() => {
        setDomSelectionToState(view);
      });
    },
    true,
  );
}
