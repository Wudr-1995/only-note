# Sticky Search Switcher Design

## Goal

Add a fast way to find and open one saved sticky when the user has more notes than the `File > Show Sticky` submenu can comfortably hold.

## Scope

- Add `File > Open Sticky...` with `Cmd+Shift+O`.
- Open a small app-level search window.
- Search note title and body using case-insensitive substring matching.
- Sort results by `modifiedAt` descending.
- Press Return or double-click to open/focus only the selected sticky.
- Press Escape or close the window to dismiss the search window.
- Do not add full-text indexing, fuzzy ranking, tags, recent-query history, or cross-window search state.

## Architecture

Search is split into two pieces:

- `StickySearchIndex`: pure search/result construction over `NoteStore`, `Database`, `TitleExtractor`, and note bodies.
- `StickySearchWindowController`: AppKit window with a search field and result list. It calls an injected `onOpen(UUID)` closure when the user chooses a result.

`WindowManager` owns the search window controller because it already owns sticky window opening/focusing. `AppDelegate` only wires the menu item to `WindowManager.openStickySearchFromMenu()`.

## Search Behavior

Each result contains:

- note `id`
- extracted `title`
- a compact preview line
- `modifiedAt`

An empty query shows all notes, sorted by newest modified first. A non-empty query matches if the normalized query appears in either the extracted title or the note body. Matching is case-insensitive and trims leading/trailing query whitespace.

If loading the database fails, the search window shows no results. If reading one note body fails, that note still appears with the title extracted from an empty body when the query is empty.

## UI Behavior

The window is intentionally modest: search field at the top, results below. Results show title, preview, and a compact modified timestamp. The first result is selected automatically after each search update.

Opening a result closes the search window and asks `WindowManager` to show that note. If there are no results, Return does nothing.

## Tests

Add tests for:

- Empty query returns all notes sorted by newest `modifiedAt`.
- Query matches title and body case-insensitively.
- WindowManager can open a note by id through a non-file pathway.
- `Open Sticky...` menu item is documented in the shortcut checklist.

Manual testing covers the AppKit window interaction: shortcut opens the search window, typing filters results, Return opens the selected note, Escape closes the search window.
