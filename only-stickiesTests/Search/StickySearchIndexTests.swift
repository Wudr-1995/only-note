import XCTest
@testable import only_stickies

final class StickySearchIndexTests: XCTestCase {
    var storage: TestStorage!
    var store: NoteStore!

    override func setUpWithError() throws {
        try super.setUpWithError()
        storage = try TestStorage()
        try storage.bootstrap()
        store = try NoteStore(rootURL: storage.url)
    }

    func testEmptyQueryReturnsAllNotesSortedByModifiedAtDescending() throws {
        let olderID = UUID()
        let newerID = UUID()
        let oldDate = Date(timeIntervalSince1970: 100)
        let newDate = Date(timeIntervalSince1970: 200)
        try store.writeNote(id: olderID, body: "# Older\nold body")
        try store.writeNote(id: newerID, body: "# Newer\nnew body")
        try store.saveDatabase(Database(notes: [
            olderID.uuidString: Note(id: olderID, color: .yellow, frame: .default, pinned: false,
                                     createdAt: oldDate, modifiedAt: oldDate),
            newerID.uuidString: Note(id: newerID, color: .blue, frame: .default, pinned: false,
                                     createdAt: newDate, modifiedAt: newDate),
        ]))

        let results = try StickySearchIndex.search(store: store, query: "")

        XCTAssertEqual(results.map(\.id), [newerID, olderID])
        XCTAssertEqual(results.map(\.title), ["Newer", "Older"])
    }

    func testQueryMatchesTitleAndBodyCaseInsensitively() throws {
        let titleID = UUID()
        let bodyID = UUID()
        let missID = UUID()
        let date = Date(timeIntervalSince1970: 100)
        try store.writeNote(id: titleID, body: "Project Alpha\nnotes")
        try store.writeNote(id: bodyID, body: "Meeting\nmentions ALPHA in body")
        try store.writeNote(id: missID, body: "Shopping\nmilk")
        try store.saveDatabase(Database(notes: [
            titleID.uuidString: Note(id: titleID, color: .yellow, frame: .default, pinned: false,
                                     createdAt: date, modifiedAt: date),
            bodyID.uuidString: Note(id: bodyID, color: .blue, frame: .default, pinned: false,
                                    createdAt: date, modifiedAt: date.addingTimeInterval(1)),
            missID.uuidString: Note(id: missID, color: .pink, frame: .default, pinned: false,
                                    createdAt: date, modifiedAt: date.addingTimeInterval(2)),
        ]))

        let results = try StickySearchIndex.search(store: store, query: " alpha ")

        XCTAssertEqual(results.map(\.id), [bodyID, titleID])
        XCTAssertEqual(results.map(\.title), ["Meeting", "Project Alpha"])
        XCTAssertEqual(results.first?.preview, "mentions ALPHA in body")
    }

    func testBodyMatchPreviewShowsCompactContextAroundQuery() throws {
        let id = UUID()
        let date = Date(timeIntervalSince1970: 100)
        try store.writeNote(
            id: id,
            body: """
            Research
            This is a long planning sentence before the search target and the alpha decision appears near the middle with more trailing context afterward.
            """
        )
        try store.saveDatabase(Database(notes: [
            id.uuidString: Note(id: id, color: .yellow, frame: .default, pinned: false,
                                createdAt: date, modifiedAt: date),
        ]))

        let result = try XCTUnwrap(StickySearchIndex.search(store: store, query: "alpha").first)

        XCTAssertEqual(result.preview, "...target and the alpha decision appears near the...")
    }
}
