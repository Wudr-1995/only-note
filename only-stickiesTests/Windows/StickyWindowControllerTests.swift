import AppKit
import XCTest
@testable import only_stickies

final class StickyWindowControllerTests: XCTestCase {
    func testSourceModeShortcutMatchesCommandEKeyDown() throws {
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [.command],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "e",
            charactersIgnoringModifiers: "e",
            isARepeat: false,
            keyCode: 14
        ))

        XCTAssertTrue(StickyWindowController.isSourceModeShortcut(event))
    }
}
