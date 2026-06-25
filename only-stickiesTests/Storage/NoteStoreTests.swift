import XCTest
@testable import only_stickies

final class NoteStoreTests: XCTestCase {
    var storage: TestStorage!
    var store: NoteStore!

    override func setUpWithError() throws {
        try super.setUpWithError()
        storage = try TestStorage()
        try storage.bootstrap()
        store = try NoteStore(rootURL: storage.url)
    }

    func testLoadReturnsEmptyDatabaseWhenFileMissing() throws {
        let db = try store.loadDatabase()
        XCTAssertTrue(db.notes.isEmpty)
    }

    func testSaveAndLoadRoundTrip() throws {
        var db = Database()
        let id = UUID()
        let note = Note(id: id, color: .pink, frame: .default, pinned: true,
                        createdAt: Date(timeIntervalSince1970: 0),
                        modifiedAt: Date(timeIntervalSince1970: 0))
        db.notes[id.uuidString] = note

        try store.saveDatabase(db)
        let loaded = try store.loadDatabase()

        XCTAssertEqual(loaded.notes[id.uuidString], note)
    }

    func testSaveCreatesDirectoryIfMissing() throws {
        // remove the notes dir created in setUp
        try FileManager.default.removeItem(at: storage.notesURL)

        var db = Database()
        try store.saveDatabase(db)

        XCTAssertTrue(FileManager.default.fileExists(atPath: storage.dbURL.path))
    }

    func testInitCreatesStorageDirectories() throws {
        let freshRoot = storage.url.appendingPathComponent("fresh-root")

        XCTAssertFalse(FileManager.default.fileExists(atPath: freshRoot.path))

        let freshStore = try NoteStore(rootURL: freshRoot)

        XCTAssertTrue(FileManager.default.fileExists(atPath: freshStore.rootURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: freshStore.notesURL.path))
    }

    func testNoteURLForUUID() throws {
        let id = UUID()
        let url = try store.noteURL(for: id)
        XCTAssertEqual(url.lastPathComponent, "\(id.uuidString).md")
        XCTAssertEqual(url.deletingLastPathComponent(), storage.notesURL)
    }

    func testReadNoteReturnsEmptyForMissingFile() throws {
        let id = UUID()
        let content = try store.readNote(id: id)
        XCTAssertEqual(content, "")
    }

    func testWriteAndReadNote() throws {
        let id = UUID()
        let body = "# Hello\n\n- [ ] one\n- [x] two"
        try store.writeNote(id: id, body: body)
        let read = try store.readNote(id: id)
        XCTAssertEqual(read, body)
    }

    func testWriteNoteCreatesDirectory() throws {
        try FileManager.default.removeItem(at: storage.notesURL)
        try store.writeNote(id: UUID(), body: "hi")
        XCTAssertTrue(FileManager.default.fileExists(atPath: storage.notesURL.path))
    }
}
