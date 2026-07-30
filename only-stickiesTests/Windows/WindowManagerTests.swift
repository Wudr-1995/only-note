import AppKit
import XCTest
@testable import only_stickies

final class WindowManagerTests: XCTestCase {
    var storage: TestStorage!
    var store: NoteStore!

    override func setUpWithError() throws {
        try super.setUpWithError()
        storage = try TestStorage()
        try storage.bootstrap()
        store = try NoteStore(rootURL: storage.url)
    }

    func testPopulateShowStickyMenuUsesRecentNotesAndExtractedTitles() throws {
        let manager = WindowManager(store: store)
        let olderID = UUID()
        let newerID = UUID()
        let oldDate = Date(timeIntervalSince1970: 100)
        let newDate = Date(timeIntervalSince1970: 200)
        try store.writeNote(id: olderID, body: "# Older title\nbody")
        try store.writeNote(id: newerID, body: "Newer first line\nbody")
        try store.saveDatabase(Database(notes: [
            olderID.uuidString: Note(id: olderID, color: .yellow, frame: .default, pinned: false,
                                     createdAt: oldDate, modifiedAt: oldDate),
            newerID.uuidString: Note(id: newerID, color: .blue, frame: .default, pinned: false,
                                     createdAt: newDate, modifiedAt: newDate),
        ]))

        let menu = NSMenu()
        manager.populateShowStickyMenu(menu)

        XCTAssertEqual(menu.items.map(\.title), ["Newer first line", "Older title"])
        XCTAssertEqual(menu.items[0].representedObject as? String, newerID.uuidString)
        XCTAssertEqual(menu.items[1].representedObject as? String, olderID.uuidString)
    }

    func testDuplicateShowStickyMenuTitlesIncludeModifiedTimestamps() throws {
        let manager = WindowManager(store: store)
        let olderID = UUID()
        let newerID = UUID()
        let oldDate = Date(timeIntervalSince1970: 1_722_250_200)
        let newDate = Date(timeIntervalSince1970: 1_722_311_400)
        try store.writeNote(id: olderID, body: "Repeated\nold")
        try store.writeNote(id: newerID, body: "Repeated\nnew")
        try store.saveDatabase(Database(notes: [
            olderID.uuidString: Note(id: olderID, color: .yellow, frame: .default, pinned: false,
                                     createdAt: oldDate, modifiedAt: oldDate),
            newerID.uuidString: Note(id: newerID, color: .blue, frame: .default, pinned: false,
                                     createdAt: newDate, modifiedAt: newDate),
        ]))

        let menu = NSMenu()
        manager.populateShowStickyMenu(menu)

        XCTAssertEqual(menu.items.map(\.title), [
            "Repeated  7/30 11:50",
            "Repeated  7/29 18:50",
        ])
    }

    func testUniqueShowStickyMenuTitlesDoNotIncludeModifiedTimestamps() throws {
        let manager = WindowManager(store: store)
        let firstID = UUID()
        let secondID = UUID()
        let firstDate = Date(timeIntervalSince1970: 1_722_250_200)
        let secondDate = Date(timeIntervalSince1970: 1_722_311_400)
        try store.writeNote(id: firstID, body: "Alpha\nbody")
        try store.writeNote(id: secondID, body: "Beta\nbody")
        try store.saveDatabase(Database(notes: [
            firstID.uuidString: Note(id: firstID, color: .yellow, frame: .default, pinned: false,
                                     createdAt: firstDate, modifiedAt: firstDate),
            secondID.uuidString: Note(id: secondID, color: .blue, frame: .default, pinned: false,
                                      createdAt: secondDate, modifiedAt: secondDate),
        ]))

        let menu = NSMenu()
        manager.populateShowStickyMenu(menu)

        XCTAssertEqual(menu.items.map(\.title), ["Beta", "Alpha"])
    }

    func testShowStickyMenuChecksOnlyVisibleStickies() throws {
        let manager = WindowManager(store: store)
        let visible = try XCTUnwrap(manager.createNewSticky())
        let hidden = try XCTUnwrap(manager.createNewSticky())

        visible.window?.orderFront(nil)
        hidden.window?.orderOut(nil)

        let menu = NSMenu()
        manager.populateShowStickyMenu(menu)

        let visibleItem = try XCTUnwrap(menu.items.first {
            ($0.representedObject as? String) == visible.noteID.uuidString
        })
        let hiddenItem = try XCTUnwrap(menu.items.first {
            ($0.representedObject as? String) == hidden.noteID.uuidString
        })
        XCTAssertEqual(visibleItem.state, .on)
        XCTAssertEqual(hiddenItem.state, .off)
    }

    func testOpenStickyFromMenuShowsOnlySelectedHiddenSticky() throws {
        let manager = WindowManager(store: store)
        let first = try XCTUnwrap(manager.createNewSticky())
        let second = try XCTUnwrap(manager.createNewSticky())

        first.window?.orderOut(nil)
        second.window?.orderOut(nil)
        XCTAssertEqual(first.window?.isVisible, false)
        XCTAssertEqual(second.window?.isVisible, false)

        let item = NSMenuItem()
        item.representedObject = first.noteID.uuidString
        manager.openStickyFromMenu(item)

        XCTAssertEqual(first.window?.isVisible, true)
        XCTAssertEqual(second.window?.isVisible, false)
    }

    func testShowStickyByIDOpensOnlyRequestedSticky() throws {
        let manager = WindowManager(store: store)
        let first = try XCTUnwrap(manager.createNewSticky())
        let second = try XCTUnwrap(manager.createNewSticky())

        first.window?.orderOut(nil)
        second.window?.orderOut(nil)

        XCTAssertEqual(manager.showSticky(id: second.noteID), true)

        XCTAssertEqual(first.window?.isVisible, false)
        XCTAssertEqual(second.window?.isVisible, true)
    }
}
