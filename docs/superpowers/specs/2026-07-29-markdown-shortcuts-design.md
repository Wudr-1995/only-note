# Markdown Shortcuts And Syntax Support Design

## Goal

Add keyboard-first Markdown editing commands to only-stickies while keeping the editor architecture host-agnostic. Formatting commands should live in the CodeMirror Editor Web Core so the current WKWebView app and the Electron spike share the same behavior.

## Scope

This design covers the first keyboard workflow pass:

- Inline formatting shortcuts: bold, italic, inline code, link.
- Block formatting shortcuts: headings, quote, unordered list, ordered list, fenced code block.
- Markdown syntax behavior needed by those shortcuts: toggle semantics, selected text wrapping, current-line transforms, and predictable placeholder insertion.
- Tests for the command helpers and key bindings.

This does not include a visual toolbar, link popovers, rich image rendering, table editing, or a full command palette.

## Architecture

Add a Markdown command layer under `editor-build/src/`:

- `markdownCommands.js`: pure-ish command helpers that receive a CodeMirror `EditorView` and dispatch edits.
- `markdownKeymap.js`: maps macOS shortcuts to commands.
- `boot.js`: includes the keymap in the shared editor extensions.

Swift/AppKit keeps application-level shortcuts:

- `Cmd+N`: new sticky.
- `Cmd+W`: close current sticky.
- `Cmd+Shift+N`: global new sticky.
- Existing `Cmd+E`: source/live toggle for now.

Markdown formatting shortcuts stay inside Web Core:

| Shortcut | Command | Behavior |
| --- | --- | --- |
| `Cmd+B` | Toggle bold | Wrap selection with `**`; unwrap when selection is already bold. |
| `Cmd+I` | Toggle italic | Wrap selection with `*`; unwrap when selection is already italic. |
| ``Cmd+` `` | Toggle inline code | Wrap selection with backticks; unwrap when already inline code. |
| `Cmd+K` | Insert link | Selection becomes `[selection](url)`; empty selection inserts `[text](url)` and selects `text`. |
| `Cmd+Option+1` | Heading 1 | Toggle current line to `# `. |
| `Cmd+Option+2` | Heading 2 | Toggle current line to `## `. |
| `Cmd+Option+3` | Heading 3 | Toggle current line to `### `. |
| `Cmd+Shift+.` | Quote | Toggle `> ` on current line or selected lines. |
| `Cmd+Shift+8` | Unordered list | Toggle `- ` on current line or selected lines. |
| `Cmd+Shift+7` | Ordered list | Toggle `1. `, `2. `... on current line or selected lines. |
| `Cmd+Shift+C` | Fenced code | Wrap selected lines in triple backticks; unwrap when selection is already fenced. |

## Markdown Syntax Support

The first syntax support target is "editing commands produce stable Markdown that live preview already understands."

Supported in this pass:

- ATX headings `#`, `##`, `###`.
- Blockquote markers `>`.
- Unordered list markers `-`.
- Ordered list markers using numeric prefixes.
- Inline code with single backticks.
- Bold and italic using `**` and `*`.
- Links using `[label](url)`.
- Fenced code blocks using triple backticks.

Deferred:

- Tables.
- Task list toggling.
- Images and image preview.
- Footnotes.
- Strikethrough.
- Nested list indentation commands.
- Language-aware fenced code autocomplete and syntax highlighting.

## Editing Rules

Commands should be toggle-first:

- If the target syntax is present, remove it.
- If it is absent, add it.
- Preserve surrounding text and cursor position as much as practical.
- For selected ranges, operate on the selected text or selected lines.
- For empty selections, insert a useful placeholder and select the placeholder text when possible.

Commands should avoid WKWebView-specific DOM manipulation. They should dispatch CodeMirror transactions only.

## Data Flow

1. User presses a shortcut inside CodeMirror.
2. `markdownKeymap.js` invokes a command from `markdownCommands.js`.
3. The command computes text changes from `view.state`.
4. The command dispatches a transaction.
5. Existing change handling emits updated Markdown through `hostBridge`.
6. Swift receives the change and `NoteStore` auto-saves the `.md` file.

## Testing

Add Node tests under `editor-build/test/`:

- Inline wrapping and unwrapping.
- Empty-selection placeholder insertion.
- Heading line toggle.
- Quote/list multi-line toggle.
- Ordered list numbering.
- Fenced code wrap and unwrap.
- Keymap exports expected bindings.

Run:

```sh
cd editor-build
npm test
npm run build
```

Then run:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
xcodebuild -project only-stickies.xcodeproj \
  -scheme only-stickies \
  -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath build/DerivedData \
  build
```

Manual verification should follow `docs/editor-regression-checklist.md`, plus these shortcut cases:

- Toggle inline syntax with and without selection.
- Apply block syntax to one line and multiple selected lines.
- Toggle source/live mode after using shortcuts.
- Quit and reopen the app to confirm saved Markdown remains plain and readable.

## Risks

- `Cmd+I` may conflict with browser or system italic behavior if CodeMirror keymap ordering is wrong.
- `Cmd+Shift+7` and `Cmd+Shift+8` can vary by keyboard layout; tests can cover command behavior, but manual WKWebView testing is needed.
- Bold/italic unwrapping can become ambiguous around nested markup. First pass handles simple symmetric wrapping and leaves complex nested Markdown unchanged.

## Success Criteria

- Markdown shortcuts work in WKWebView without breaking text input.
- Generated Markdown remains readable in source mode.
- Existing live preview behavior remains unchanged except for documents produced by new shortcuts.
- Full Node tests and Xcode Debug build pass.
