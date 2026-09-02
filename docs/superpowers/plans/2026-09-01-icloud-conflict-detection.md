# iCloud Conflict Detection Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add lightweight external-change conflict detection so open stickies are not silently overwritten by divergent iCloud or external edits.

**Architecture:** Add a pure conflict resolver, add body snapshot tracking to `StickyWindowController`, add a `NoteStore` duplicate helper for `Save Copy`, and let `WindowManager` show the conflict alert when reconciliation returns a conflict.

**Tech Stack:** Swift 5.9, AppKit, existing `NoteStore` JSON-plus-Markdown storage, existing `FileWatcher`, XCTest.

**Spec:** `docs/superpowers/specs/2026-09-01-icloud-conflict-detection-design.md`

## Global Constraints

- Keep the feature limited to `notes/*.md` body conflict detection.
- Do not implement automatic Markdown merge in this pass.
- Do not change the storage layout.
- Preserve existing self-write suppression behavior.

---

### Task 1: Pure Conflict Decision

**Files:**
- Create: `only-stickies/Sync/NoteConflictResolver.swift`
- Test: `only-stickiesTests/Sync/NoteConflictResolverTests.swift`

**Interfaces:**
- Produces: `enum NoteExternalChangeDecision: Equatable` with cases `acceptDisk`, `ignore`, `conflict`.
- Produces: `enum NoteConflictResolver { static func decide(lastLoaded: String, current: String, disk: String) -> NoteExternalChangeDecision }`.

- [x] **Step 1: Write failing tests for all decision branches.**
- [x] **Step 2: Run `xcodebuild ... -only-testing:only-stickiesTests/NoteConflictResolverTests test` and verify failures.**
- [x] **Step 3: Implement `NoteConflictResolver.decide`.**
- [x] **Step 4: Re-run the targeted test and verify it passes.**

---

### Task 2: Duplicate Disk Version For Save Copy

**Files:**
- Modify: `only-stickies/Storage/NoteStore.swift`
- Test: `only-stickiesTests/Storage/NoteStoreTests.swift`

**Interfaces:**
- Produces: `func duplicateNote(from source: Note, body: String, createdAt: Date) throws -> Note`.

- [x] **Step 1: Write a failing test proving duplicate creates a new `.md` file and `db.json` entry.**
- [x] **Step 2: Implement the minimal helper using a new UUID and copied note metadata.**
- [x] **Step 3: Re-run `NoteStoreTests`.**

---

### Task 3: Reconcile Open Sticky Body

**Files:**
- Modify: `only-stickies/Windows/StickyWindowController.swift`
- Test: `only-stickiesTests/Windows/StickyWindowControllerTests.swift`

**Interfaces:**
- Produces: `func reconcileExternalBody(_ diskBody: String) -> StickyExternalChangeResult`.
- Produces: `func resolveConflict(_ resolution: StickyConflictResolution, diskBody: String) throws -> Note?`.

- [x] **Step 1: Write failing tests for accept-disk and conflict results.**
- [x] **Step 2: Track `currentBody` and `lastLoadedBody` in editor callbacks.**
- [x] **Step 3: Implement conflict resolution actions.**
- [x] **Step 4: Re-run controller tests.**

---

### Task 4: Wire Alert From FileWatcher

**Files:**
- Modify: `only-stickies/Windows/WindowManager.swift`
- Test: `only-stickiesTests/Windows/WindowManagerTests.swift`

**Interfaces:**
- Consumes: `StickyExternalChangeResult`.
- Produces: per-note conflict alert with `Keep Mine`, `Use Disk Version`, and `Save Copy`.

- [x] **Step 1: Update external refresh to reconcile each open note instead of unconditional `setContent`.**
- [x] **Step 2: Show an `NSAlert` only when reconciliation reports a conflict.**
- [x] **Step 3: Re-run all XCTest and the editor JS tests.**

---

### Task 5: Manual Verification

**Files:**
- Modify: `docs/editor-regression-checklist.md`
- Modify: `docs/polish-todo.md`

- [x] **Step 1: Add manual conflict testing steps.**
- [x] **Step 2: Build Debug app and restart it.**
- [x] **Step 3: Ask the user to test external edit conflict behavior.**
