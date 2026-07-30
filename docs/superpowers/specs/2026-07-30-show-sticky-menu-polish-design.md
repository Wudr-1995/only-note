# Show Sticky Menu Polish Design

## Goal

Improve `File > Show Sticky` so it stays useful when several notes share weak titles or some notes are already visible.

## Scope

- Keep the existing `File > Show Sticky` submenu.
- Keep the existing sort order: `modifiedAt` descending, with `createdAt` descending as the tie breaker.
- Keep selection behavior unchanged: choosing an item opens or focuses only that note.
- Add checked state for currently visible sticky windows.
- Disambiguate duplicate menu titles by appending a compact modified timestamp only to duplicates.
- Do not add a search window, new shortcut, or deletion behavior in this change.

## Menu Titles

The base title remains `TitleExtractor.extract(from:)`.

When two or more notes have the same base title, every item in that duplicate group appends its modified timestamp:

```text
Meeting notes  7/30 10:42
Meeting notes  7/29 18:05
```

Unique titles remain unchanged. Empty notes continue to use the existing fallback from `TitleExtractor`, so duplicate untitled notes are also disambiguated with timestamps.

## Checked State

Each menu item is checked when `WindowManager` already has a controller for that note and its window is visible. Hidden windows, closed/hid stickies, and not-yet-restored controllers are unchecked.

The checked state is informational only. Selecting a checked item still focuses that sticky.

## Error Handling

If the database cannot be loaded, the submenu shows one disabled `Unable to Load Stickies` item.

If an individual note body cannot be read, the title uses an empty body and therefore falls back through `TitleExtractor`.

## Tests

Add focused `WindowManagerTests` coverage for:

- Duplicate base titles receive modified timestamp suffixes.
- Unique titles do not receive timestamp suffixes.
- Visible stickies are checked, hidden stickies are unchecked.

Run the focused `WindowManagerTests`, then the full macOS test suite and a Debug build before manual testing.
