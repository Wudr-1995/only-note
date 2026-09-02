# iCloud Conflict Detection Design

## Goal

Prevent external or iCloud-synced file changes from silently overwriting an open sticky when the in-app editor content and the on-disk note have diverged.

## Scope

This first pass implements lightweight conflict detection for note body files under `notes/*.md`. It does not attempt automatic Markdown merging, `db.json` conflict merging, or full storage migration rollback. Those remain separate data-safety tasks.

## Behavior

For each open sticky, the app tracks:

- `lastLoadedBody`: the last body loaded from disk or accepted as synchronized.
- `currentBody`: the latest body reported by the editor.
- `diskBody`: the body read from the `.md` file after `FileWatcher` reports an external change.

When `FileWatcher` reports a change:

- If `diskBody == currentBody`, the file and editor already agree; update `lastLoadedBody`.
- If `currentBody == lastLoadedBody`, the user has no divergent in-editor content; load `diskBody`.
- If `diskBody == lastLoadedBody`, the external event did not introduce new body content; ignore it.
- Otherwise show a conflict alert.

The conflict alert offers:

- `Keep Mine`: write `currentBody` back to disk and mark it synchronized.
- `Use Disk Version`: load `diskBody` into the editor and mark it synchronized.
- `Save Copy`: create a new sticky containing `diskBody`, keep the current sticky unchanged, and mark the original current body synchronized after rewriting it to disk.

## Architecture

Conflict classification lives in a pure Swift helper so tests can cover it without AppKit or WebKit. `StickyWindowController` owns per-window body tracking and exposes a method for `WindowManager` to reconcile a disk body. `WindowManager` remains responsible for reading note files after file watcher events and for showing UI when a conflict requires user choice.

## Testing

Unit tests cover the conflict decision matrix and the note duplication helper. Manual testing covers editing a note, modifying its `.md` file externally, and verifying that the alert appears only for divergent content.
