# Sticky Search Switcher Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add `File > Open Sticky...` (`Cmd+Shift+O`) with a small search window for opening one saved sticky.

**Architecture:** Put search rules in `StickySearchIndex` so they are testable without AppKit UI. Put the window in `StickySearchWindowController`, and let `WindowManager` own/show it because `WindowManager` already opens sticky windows.

**Tech Stack:** Swift 5.9, AppKit, XCTest, XcodeGen.

## Global Constraints

- Search title and body with trimmed, case-insensitive substring matching.
- Empty query returns all notes sorted by newest `modifiedAt`.
- Opening a result focuses only that sticky.
- No fuzzy ranking, full-text index, tags, or history.
- Use TDD before production implementation.

---

### Task 1: Search Index

**Files:**
- Create: `only-stickies/Search/StickySearchIndex.swift`
- Create: `only-stickiesTests/Search/StickySearchIndexTests.swift`
- Modify: `project.yml` only if needed; otherwise run `xcodegen generate` after creating new files.

**Interfaces:**
- Produces: `struct StickySearchResult`, `enum StickySearchIndex`, `StickySearchIndex.search(store:query:) throws -> [StickySearchResult]`

- [ ] Write failing tests for empty query sorting and case-insensitive title/body matching.
- [ ] Run focused search index tests and confirm failure.
- [ ] Implement `StickySearchResult` and `StickySearchIndex.search(store:query:)`.
- [ ] Run focused search index tests and confirm pass.

### Task 2: WindowManager Opening Surface

**Files:**
- Modify: `only-stickies/Windows/WindowManager.swift`
- Modify: `only-stickiesTests/Windows/WindowManagerTests.swift`

**Interfaces:**
- Produces: `@discardableResult func showSticky(id noteID: UUID) -> Bool`

- [ ] Write a failing test proving `WindowManager.showSticky(id:)` opens a hidden or not-yet-open sticky by id.
- [ ] Run focused `WindowManagerTests` and confirm failure because `showSticky(id:)` is private.
- [ ] Make `showSticky(id:)` internal instead of private.
- [ ] Run focused `WindowManagerTests` and confirm pass.

### Task 3: Search Window UI and Menu Wiring

**Files:**
- Create: `only-stickies/Search/StickySearchWindowController.swift`
- Modify: `only-stickies/Windows/WindowManager.swift`
- Modify: `only-stickies/App/AppDelegate.swift`
- Modify: `docs/editor-regression-checklist.md`

**Interfaces:**
- Consumes: `StickySearchIndex.search(store:query:)`, `WindowManager.showSticky(id:)`
- Produces: `@objc func openStickySearchFromMenu()`

- [ ] Add `StickySearchWindowController` with an `NSSearchField`, `NSTableView`, Return-to-open, double-click-to-open, and Escape-to-close behavior.
- [ ] Add `WindowManager.openStickySearchFromMenu()` that creates/reuses the search window and opens selected notes via `showSticky(id:)`.
- [ ] Add `File > Open Sticky...` menu item with `Cmd+Shift+O`.
- [ ] Update the regression checklist with the new shortcut and manual checks.
- [ ] Run `xcodegen generate` because new Swift files were added.
- [ ] Run focused tests, full tests, and Debug build.
- [ ] Restart the app for manual testing.

## Self-Review

- Spec coverage: menu shortcut, search behavior, UI opening behavior, and manual test scope are represented.
- Placeholder scan: no TBD/TODO placeholders remain.
- Type consistency: names used in later tasks are produced by earlier tasks.
