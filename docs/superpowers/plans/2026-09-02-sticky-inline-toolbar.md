# Sticky Inline Toolbar Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Bring the sticky window UI closer to the reference React stickies app by adding a narrow in-window toolbar, double-click collapse, a visible pin button, and per-note font families.

**Architecture:** Keep the current native `NSPanel` shell and CodeMirror `WKWebView` editor. Add AppKit views above the editor inside each sticky window, persist new note presentation state in `db.json`, and pass font-family changes into the editor via CSS variables.

**Tech Stack:** Swift/AppKit, WKWebView, CodeMirror 6, Xcode/XCTest, Node editor tests.

**Spec:** Conversation-approved scope on 2026-09-02: collapse only by double-clicking the top bar; no maximize/restore in this phase; visible pin button in the top bar; sharper rectangular appearance; narrow top bar matching the remote React reference; per-note font family options `sans`, `serif`, `handwriting`, `mono`, `rounded`.

## Global Constraints

- Do not change the storage layout away from `db.json`, `notes/*.md`, and `assets/<note-id>/`.
- Existing notes without the new fields must decode and load with defaults.
- Do not implement maximize/restore in this phase.
- Keep existing right-click menu, main menu, shortcuts, Markdown rendering, drag/paste image, and file-watcher behavior intact.
- Use `xcodegen generate` only if project membership changes; otherwise avoid project churn.

---

### Task 1: Persist Presentation Fields

**Files:**
- Modify: `only-stickies/Models/Note.swift`
- Modify: `only-stickies/Windows/StickyWindowController.swift`
- Test: `only-stickiesTests/Models/NoteTests.swift`
- Test: `only-stickiesTests/Windows/StickyWindowControllerTests.swift`

**Interfaces:**
- Produces: `enum NoteFontFamily: String, Codable, CaseIterable`
- Produces: `Note.fontFamily: NoteFontFamily`
- Produces: `Note.collapsed: Bool`
- Produces: `StickyWindowController.currentFontFamily`

- [ ] **Step 1: Write failing decode/default tests**
- [ ] **Step 2: Run model tests and verify failure**
- [ ] **Step 3: Add `NoteFontFamily`, custom `Note` decoding defaults, and update new-note creation sites**
- [ ] **Step 4: Run targeted model/controller tests**

### Task 2: Collapse By Double-Clicking The Top Bar

**Files:**
- Modify: `only-stickies/Windows/StickyWindowController.swift`
- Test: `only-stickiesTests/Windows/StickyWindowControllerTests.swift`

**Interfaces:**
- Produces: `StickyWindowController.toggleCollapsed()`
- Produces: `StickyWindowController.isCollapsed`
- Produces: `StickyWindowController.collapsedPreviewText`

- [ ] **Step 1: Write failing tests for frame collapse/restore and preview text**
- [ ] **Step 2: Run targeted controller tests and verify failure**
- [ ] **Step 3: Implement collapse state, preserve expanded frame, and persist `collapsed`**
- [ ] **Step 4: Run targeted controller tests**

### Task 3: Add Narrow In-Window Toolbar

**Files:**
- Modify: `only-stickies/Windows/StickyWindowController.swift`
- Modify: `only-stickies/Windows/StickyContextMenu.swift`
- Modify: `only-stickies/Editor/MarkdownEditor.swift`
- Modify: `only-stickies/Editor/Resources/editor.css`
- Test: `only-stickiesTests/Windows/StickyWindowControllerTests.swift`
- Test: `only-stickiesTests/only_stickiesTests.swift`

**Interfaces:**
- Produces: `StickyWindowController.toolbarView`
- Produces: `StickyWindowController.setFontFamily(_:)`
- Consumes: existing `setColor`, `togglePin`, `revealInFinder`, `requestDelete`

- [ ] **Step 1: Write failing tests for toolbar existence, pin button state, and font menus**
- [ ] **Step 2: Run targeted UI-structure tests and verify failure**
- [ ] **Step 3: Add toolbar, sharper window/content styling, visible pin/color/font/more buttons, and double-click gesture**
- [ ] **Step 4: Pass font family to CodeMirror and keep editor below the toolbar**
- [ ] **Step 5: Run targeted tests, `npm test`, `npm run build`, Debug build, and restart app for manual testing**
