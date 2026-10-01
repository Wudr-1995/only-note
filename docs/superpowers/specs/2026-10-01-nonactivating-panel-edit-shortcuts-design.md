# Nonactivating Panel Edit Shortcuts Design

## Goal

Restore Command-C, Command-X, Command-V, and Command-A inside sticky-note editors while preserving the existing nonactivating-panel behavior.

## Root Cause

Sticky windows use `NSWindow.StyleMask.nonactivatingPanel`, so clicking a sticky can give its editor keyboard focus without activating only-stickies. The standard edit shortcuts are currently declared only as main-menu key equivalents. When another application remains active, those key equivalents do not reliably reach the sticky editor's responder chain.

## Design

`StickyPanel.performKeyEquivalent(with:)` will recognize the four standard edit shortcuts and dispatch their AppKit selectors (`copy:`, `cut:`, `paste:`, and `selectAll:`) through the panel's current first responder. Existing custom shortcuts and the fallback to `super.performKeyEquivalent(with:)` remain unchanged.

The implementation will accept only key-down events with exactly the Command modifier. It will not take over modified variants such as Command-Shift-V.

If the current responder chain cannot handle a selector, the panel will return `false` so AppKit retains its normal fallback behavior.

## Testing

Add regression tests that install a real test responder as the panel's first responder, send Command-C, Command-X, Command-V, and Command-A events through `performKeyEquivalent(with:)`, and verify that the matching responder method runs. Also verify that an unsupported Command shortcut still falls through.

The tests must be observed failing before the production change and passing afterward. Final verification consists of the full macOS test suite and a Debug build.

## Non-Goals

- Removing `nonactivatingPanel` or activating the application when a sticky is clicked.
- Reimplementing clipboard behavior in JavaScript.
- Changing CodeMirror content, image-paste handling, storage, or window presentation.
