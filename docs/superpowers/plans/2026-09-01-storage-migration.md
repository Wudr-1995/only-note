# Storage Migration Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add safe storage migration from Settings while retaining the old storage folder.

**Architecture:** `StorageMigrator` owns staging, validation, commit, and cleanup. `SettingsActions` invokes migration and switches storage only after success. `SettingsView` presents a three-choice confirmation.

**Tech Stack:** Swift 5.9, Foundation filesystem APIs, SwiftUI/AppKit Settings UI, XCTest.

**Spec:** `docs/superpowers/specs/2026-09-01-storage-migration-design.md`

## Global Constraints

- Do not delete the old storage folder.
- Do not overwrite a target that already contains `db.json`, `notes/`, or `assets/`.
- Do not update the storage bookmark unless migration succeeds.
- Do not implement merge behavior in this pass.

---

### Task 1: StorageMigrator Core

**Files:**
- Create: `only-stickies/Storage/StorageMigrator.swift`
- Test: `only-stickiesTests/Storage/StorageMigratorTests.swift`

- [x] Write failing tests for successful copy, source retention, asset copy, target overwrite refusal, and invalid staged data.
- [x] Implement staging copy into `.only-stickies-migration-staging`.
- [x] Validate staged `db.json` and listed note files.
- [x] Commit staged files into target and clean staging on success/failure.
- [x] Run targeted `StorageMigratorTests`.

---

### Task 2: SettingsActions Integration

**Files:**
- Modify: `only-stickies/Settings/SettingsView.swift`
- Test: `only-stickiesTests/Settings/SettingsStoreTests.swift`

- [x] Write failing test proving `moveStorage` migrates before switching bookmark.
- [x] Implement `SettingsActions.moveStorage(to:settings:)`.
- [x] Keep `changeStorage` as the no-migration path.
- [x] Run targeted `SettingsStoreTests`.

---

### Task 3: Settings UI Flow

**Files:**
- Modify: `only-stickies/Settings/SettingsView.swift`
- Modify: `docs/editor-regression-checklist.md`
- Modify: `docs/polish-todo.md`

- [x] Show a three-choice confirmation after folder selection.
- [x] Show success/failure alerts for migration.
- [x] Update manual regression checklist and todo state.
- [x] Run related XCTest groups, editor JS tests, Debug build, and restart app for manual testing.

Note: full `xcodebuild ... test` was attempted twice and hung in Xcode's test runner at `waiting for workers to materialize`; targeted XCTest groups for the changed storage/settings/window code passed.
