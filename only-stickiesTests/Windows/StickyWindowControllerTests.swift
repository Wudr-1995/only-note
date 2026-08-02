import AppKit
import XCTest
@testable import only_stickies

final class StickyWindowControllerTests: XCTestCase {
    func testInstallsStickyContextMenuOnEditorWebView() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let note = Note(
            id: UUID(),
            color: .yellow,
            frame: Frame(origin: .zero, size: CGSize(width: 320, height: 240)),
            pinned: false,
            createdAt: Date(),
            modifiedAt: Date()
        )
        let controller = StickyWindowController(note: note, store: store)
        defer { controller.window?.close() }

        let editor = try XCTUnwrap(controller.editor)
        let webView = try XCTUnwrap(editor.subviews.first)

        XCTAssertNotNil(webView.menu)
        XCTAssertNotNil(webView.menu(for: NSEvent()))
        XCTAssertEqual(webView.menu?.items.first?.title, "Color")
        XCTAssertEqual(webView.menu(for: NSEvent())?.items.first?.title, "Color")
    }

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
