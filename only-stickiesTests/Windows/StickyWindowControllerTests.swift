import AppKit
import XCTest
@testable import only_stickies

final class StickyWindowControllerTests: XCTestCase {
    func testSourceModeShortcutMatchesCommandEKeyDown() throws {
        let event = try makeKeyEvent(modifierFlags: [.command])

        XCTAssertTrue(StickyWindowController.isSourceModeShortcut(event))
    }

    func testSourceModeShortcutDoesNotMatchShiftCommandE() throws {
        let event = try makeKeyEvent(modifierFlags: [.command, .shift])

        XCTAssertFalse(StickyWindowController.isSourceModeShortcut(event))
    }

    func testSourceModeShortcutDoesNotMatchKeyUp() throws {
        let event = try makeKeyEvent(type: .keyUp, modifierFlags: [.command])

        XCTAssertFalse(StickyWindowController.isSourceModeShortcut(event))
    }

    private func makeKeyEvent(
        type: NSEvent.EventType = .keyDown,
        modifierFlags: NSEvent.ModifierFlags
    ) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(
            with: type,
            location: .zero,
            modifierFlags: modifierFlags,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "e",
            charactersIgnoringModifiers: "e",
            isARepeat: false,
            keyCode: 14
        ))
    }
}
