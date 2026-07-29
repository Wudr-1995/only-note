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
}
