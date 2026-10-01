# Nonactivating Panel Edit Shortcuts Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make Command-C, Command-X, Command-V, and Command-A reach the focused sticky editor without activating only-stickies.

**Architecture:** Keep `StickyPanel` nonactivating and extend its existing `performKeyEquivalent(with:)` boundary. Recognized standard edit shortcuts are sent through the panel's current first-responder chain; unhandled events continue to AppKit.

**Tech Stack:** Swift 5.9, AppKit, XCTest, WKWebView/CodeMirror 6

**Spec:** `docs/superpowers/specs/2026-10-01-nonactivating-panel-edit-shortcuts-design.md`

## Global Constraints

- Preserve `NSWindow.StyleMask.nonactivatingPanel`.
- Handle only key-down events with exactly the Command modifier.
- Do not intercept modified variants such as Command-Shift-V.
- Return `false` when the responder chain cannot handle the edit selector.
- Do not change CodeMirror, clipboard contents, storage, or window presentation.

## Review Focus

- Command key-up events must not execute edit actions; test this in Task 1.
- Command-Shift edit variants must remain available to AppKit; test Command-Shift-V in Task 1.
- Unsupported Command shortcuts must still fall through; test Command-B in Task 1.
- A missing or incapable first responder must return `false`; test an incapable responder in Task 1.
- Existing custom shortcuts must retain precedence and behavior; rerun the existing Command-W and font-size tests in Task 1.

---

### Task 1: Route Standard Edit Shortcuts Through the Panel Responder Chain

**Files:**
- Modify: `only-stickies/Windows/StickyWindowController.swift:9-27`
- Test: `only-stickiesTests/Windows/StickyWindowControllerTests.swift`

**Interfaces:**
- Consumes: `StickyPanel.firstResponder`, `NSResponder.tryToPerform(_:with:)`, and the existing `makeKeyEvent(...)` test helper.
- Produces: `StickyPanel.performKeyEquivalent(with:) -> Bool` support for Command-C/X/V/A without changing its public API.

- [ ] **Step 1: Write failing responder-chain regression tests**

Add a private `EditCommandRecordingView: NSView` test helper exposing Objective-C `copy:`, `cut:`, `paste:`, and `selectAll:` actions. Add `testStandardEditShortcutsReachPanelFirstResponder` to install that view as the panel's first responder, send Command-C/X/V/A, assert each call returns `true`, and assert the matching action was recorded.

Add focused negative tests for key-up Command-C, Command-Shift-V, Command-B, and a first responder that cannot handle `copy:`; assert the edit recorder is unchanged and the event is not claimed by the new routing path.

- [ ] **Step 2: Run the regression tests and verify RED**

Run:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project only-stickies.xcodeproj \
  -scheme only-stickies \
  -destination 'platform=macOS' \
  -only-testing:only-stickiesTests/StickyWindowControllerTests/testStandardEditShortcutsReachPanelFirstResponder \
  test
```

Expected: FAIL because `StickyPanel` does not yet dispatch standard edit selectors to its first responder.

- [ ] **Step 3: Implement minimal standard edit dispatch**

In `StickyPanel`, add a private helper with signature:

```swift
private func performStandardEditShortcut(with event: NSEvent) -> Bool
```

It must map exact-Command key-down events for `c`, `x`, `v`, and `a` to `#selector(NSText.copy(_:))`, `cut:`, `paste:`, and `selectAll:` respectively, then call `firstResponder?.tryToPerform(action, with: nil)`. Call it from `performKeyEquivalent(with:)` after the existing custom shortcut checks and before `super`.

- [ ] **Step 4: Run focused tests and verify GREEN**

Run the full `StickyWindowControllerTests` class:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project only-stickies.xcodeproj \
  -scheme only-stickies \
  -destination 'platform=macOS' \
  -only-testing:only-stickiesTests/StickyWindowControllerTests \
  test
```

Expected: PASS, including the new responder-chain cases and existing custom-shortcut cases.

- [ ] **Step 5: Run full verification**

Run:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project only-stickies.xcodeproj \
  -scheme only-stickies \
  -destination 'platform=macOS' \
  test

DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project only-stickies.xcodeproj \
  -scheme only-stickies \
  -configuration Debug \
  -destination 'platform=macOS' \
  build
```

Expected: both commands exit 0 with no test failures or compiler errors.

- [ ] **Step 6: Commit the implementation**

```bash
git add only-stickies/Windows/StickyWindowController.swift \
  only-stickiesTests/Windows/StickyWindowControllerTests.swift
git commit -m "Fix edit shortcuts in nonactivating stickies"
```
