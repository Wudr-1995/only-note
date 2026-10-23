// Vim mode strings come from the CodeMirror vim plugin's `state.vim.mode`.
// The plugin reports "normal" / "insert" / "visual", and appends
// " line" or " block" to the two visual sub-modes. The sticky note's mode
// chip only distinguishes the three top-level states, so this normalizer
// collapses the sub-modes back into "visual".

export const VIM_MODES = Object.freeze(['normal', 'insert', 'visual']);

/**
 * @param {string | null | undefined} mode raw mode string from the vim plugin
 * @returns {'normal' | 'insert' | 'visual' | null}
 */
export function normalizeVimMode(mode) {
  if (mode === null || mode === undefined) return null;
  const value = String(mode).trim().toLowerCase();
  if (!value) return null;
  if (value.startsWith('insert') || value.startsWith('replace')) return 'insert';
  if (value.startsWith('visual')) return 'visual';
  if (value.startsWith('normal')) return 'normal';
  return null;
}

/**
 * Resolves the mode from the vim plugin's state object.
 *
 * The plugin only fills `state.vim.mode` after the first mode change — it
 * is `undefined` while Vim sits in its initial state. Before that we derive
 * the mode from the boolean flags Vim always keeps in sync.
 *
 * @param {{mode?: string, insertMode?: boolean, visualMode?: boolean} | null | undefined} vimState
 * @returns {'normal' | 'insert' | 'visual' | null}
 */
export function resolveVimMode(vimState) {
  if (!vimState) return null;
  const explicit = normalizeVimMode(vimState.mode);
  if (explicit) return explicit;
  if (vimState.insertMode) return 'insert';
  if (vimState.visualMode) return 'visual';
  return 'normal';
}
