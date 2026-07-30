# Show Sticky Menu Polish Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Improve `File > Show Sticky` with visible-window checkmarks and duplicate-title timestamp disambiguation.

**Architecture:** Keep the feature inside `WindowManager`, because it already owns the menu delegate, sticky controllers, and note loading. Add small private helpers for menu title formatting so the behavior is testable through `populateShowStickyMenu(_:)` without introducing a new subsystem.

**Tech Stack:** Swift, AppKit `NSMenu`/`NSMenuItem`, XCTest, existing `NoteStore` and `TitleExtractor`.

## Global Constraints

- Preserve existing `modifiedAt` descending sort order with `createdAt` descending as the tie breaker.
- Selecting a menu item opens or focuses only that note.
- Only duplicate base titles get timestamp suffixes.
- Checked state is informational and must not change selection behavior.
- Use TDD: write failing tests before production changes.

---

### Task 1: Polish Show Sticky Menu Items

**Files:**
- Modify: `only-stickiesTests/Windows/WindowManagerTests.swift`
- Modify: `only-stickies/Windows/WindowManager.swift`
- Modify: `docs/editor-regression-checklist.md`

**Interfaces:**
- Consumes: `WindowManager.populateShowStickyMenu(_ menu: NSMenu)`, `TitleExtractor.extract(from:)`, `Note.modifiedAt`, `StickyWindowController.window?.isVisible`
- Produces: Updated `populateShowStickyMenu(_:)` behavior with duplicate title suffixes and menu item checked state.

- [ ] **Step 1: Write failing tests**

Add these tests to `only-stickiesTests/Windows/WindowManagerTests.swift`:

```swift
func testDuplicateShowStickyMenuTitlesIncludeModifiedTimestamps() throws {
    let manager = WindowManager(store: store)
    let olderID = UUID()
    let newerID = UUID()
    let oldDate = Date(timeIntervalSince1970: 1_722_250_200)
    let newDate = Date(timeIntervalSince1970: 1_722_311_400)
    try store.writeNote(id: olderID, body: "Repeated\nold")
    try store.writeNote(id: newerID, body: "Repeated\nnew")
    try store.saveDatabase(Database(notes: [
        olderID.uuidString: Note(id: olderID, color: .yellow, frame: .default, pinned: false,
                                 createdAt: oldDate, modifiedAt: oldDate),
        newerID.uuidString: Note(id: newerID, color: .blue, frame: .default, pinned: false,
                                 createdAt: newDate, modifiedAt: newDate),
    ]))

    let menu = NSMenu()
    manager.populateShowStickyMenu(menu)

    XCTAssertEqual(menu.items.map(\.title), [
        "Repeated  7/30 11:50",
        "Repeated  7/29 18:50",
    ])
}

func testUniqueShowStickyMenuTitlesDoNotIncludeModifiedTimestamps() throws {
    let manager = WindowManager(store: store)
    let firstID = UUID()
    let secondID = UUID()
    let firstDate = Date(timeIntervalSince1970: 1_722_250_200)
    let secondDate = Date(timeIntervalSince1970: 1_722_311_400)
    try store.writeNote(id: firstID, body: "Alpha\nbody")
    try store.writeNote(id: secondID, body: "Beta\nbody")
    try store.saveDatabase(Database(notes: [
        firstID.uuidString: Note(id: firstID, color: .yellow, frame: .default, pinned: false,
                                 createdAt: firstDate, modifiedAt: firstDate),
        secondID.uuidString: Note(id: secondID, color: .blue, frame: .default, pinned: false,
                                  createdAt: secondDate, modifiedAt: secondDate),
    ]))

    let menu = NSMenu()
    manager.populateShowStickyMenu(menu)

    XCTAssertEqual(menu.items.map(\.title), ["Beta", "Alpha"])
}

func testShowStickyMenuChecksOnlyVisibleStickies() throws {
    let manager = WindowManager(store: store)
    let visible = try XCTUnwrap(manager.createNewSticky())
    let hidden = try XCTUnwrap(manager.createNewSticky())

    visible.window?.orderFront(nil)
    hidden.window?.orderOut(nil)

    let menu = NSMenu()
    manager.populateShowStickyMenu(menu)

    let visibleItem = try XCTUnwrap(menu.items.first {
        ($0.representedObject as? String) == visible.noteID.uuidString
    })
    let hiddenItem = try XCTUnwrap(menu.items.first {
        ($0.representedObject as? String) == hidden.noteID.uuidString
    })
    XCTAssertEqual(visibleItem.state, .on)
    XCTAssertEqual(hiddenItem.state, .off)
}
```

- [ ] **Step 2: Run focused test to verify RED**

Run:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project only-stickies.xcodeproj -scheme only-stickies -destination 'platform=macOS' -only-testing:only-stickiesTests/WindowManagerTests test
```

Expected: FAIL because duplicate titles do not yet include timestamps and visible items are not checked.

- [ ] **Step 3: Implement minimal production behavior**

In `only-stickies/Windows/WindowManager.swift`, update `populateShowStickyMenu(_:)` to compute base titles first:

```swift
let entries = notes.map { note -> ShowStickyMenuEntry in
    let body = (try? store.readNote(id: note.id)) ?? ""
    return ShowStickyMenuEntry(note: note, baseTitle: TitleExtractor.extract(from: body))
}
let duplicateTitles = Dictionary(grouping: entries, by: \.baseTitle)
    .filter { $0.value.count > 1 }
    .map(\.key)
```

Add a private nested struct and private helpers:

```swift
private struct ShowStickyMenuEntry {
    let note: Note
    let baseTitle: String
}

private static let showStickyMenuDateFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "Asia/Taipei")
    formatter.dateFormat = "M/d HH:mm"
    return formatter
}()

private func title(for entry: ShowStickyMenuEntry, duplicateTitles: Set<String>) -> String {
    guard duplicateTitles.contains(entry.baseTitle) else {
        return entry.baseTitle
    }
    return "\(entry.baseTitle)  \(Self.showStickyMenuDateFormatter.string(from: entry.note.modifiedAt))"
}

private func isStickyVisible(id: UUID) -> Bool {
    controllers[id]?.window?.isVisible == true
}
```

When creating each `NSMenuItem`, use `title(for:duplicateTitles:)` and set:

```swift
item.state = isStickyVisible(id: note.id) ? .on : .off
```

- [ ] **Step 4: Run focused test to verify GREEN**

Run the same focused `WindowManagerTests` command.

Expected: PASS.

- [ ] **Step 5: Update regression checklist**

In `docs/editor-regression-checklist.md`, extend the `File menu` section with:

```markdown
- Visible stickies are checked in `Show Sticky`; hidden stickies are unchecked.
- Duplicate note titles are disambiguated with a compact modified timestamp.
```

- [ ] **Step 6: Run full verification**

Run:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project only-stickies.xcodeproj -scheme only-stickies -destination 'platform=macOS' test
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project only-stickies.xcodeproj -scheme only-stickies -configuration Debug -destination 'platform=macOS' build
```

Expected: full test suite passes and Debug build succeeds.

- [ ] **Step 7: Manual test and commit**

Restart the Debug app and manually verify:

- A visible sticky has a checkmark in `File > Show Sticky`.
- A hidden sticky has no checkmark.
- Two notes with the same first line show timestamp suffixes.
- A note with a unique first line does not show a timestamp suffix.

Commit:

```bash
git add docs/superpowers/specs/2026-07-30-show-sticky-menu-polish-design.md docs/superpowers/plans/2026-07-30-show-sticky-menu-polish.md docs/editor-regression-checklist.md only-stickies/Windows/WindowManager.swift only-stickiesTests/Windows/WindowManagerTests.swift
git commit -m "feat(window): polish sticky switcher menu"
```

## Self-Review

- Spec coverage: checked state, duplicate title suffixes, unchanged sort and selection behavior are covered in Task 1.
- Placeholder scan: no TBD/TODO placeholders remain.
- Type consistency: all names match existing Swift symbols or new helpers introduced in Task 1.
