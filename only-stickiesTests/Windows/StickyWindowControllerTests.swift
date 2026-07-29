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

    func testCloseStickyShortcutMatchesCommandWKeyDown() throws {
        let event = try makeKeyEvent(characters: "w", keyCode: 13, modifierFlags: [.command])

        XCTAssertTrue(StickyWindowController.isCloseStickyShortcut(event))
    }

    func testCloseStickyShortcutDoesNotMatchShiftCommandW() throws {
        let event = try makeKeyEvent(characters: "w", keyCode: 13, modifierFlags: [.command, .shift])

        XCTAssertFalse(StickyWindowController.isCloseStickyShortcut(event))
    }

    private func makeKeyEvent(
        type: NSEvent.EventType = .keyDown,
        characters: String = "e",
        keyCode: UInt16 = 14,
        modifierFlags: NSEvent.ModifierFlags
    ) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(
            with: type,
            location: .zero,
            modifierFlags: modifierFlags,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: false,
            keyCode: keyCode
        ))
    }
}
