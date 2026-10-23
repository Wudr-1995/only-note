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

    /// 升级兼容：老库里没有 fontSize 字段。
    ///
    /// 老版本把字号存在全局，老便签自己没有。解码时要沿用当时那份全局值，
    /// 否则升级之后已有便签的字号会跳回默认。
    func testLoadsLegacyDatabaseUsingTheFontSizeFallback() throws {
        let noteID = UUID()
        let json = """
        {
          "schemaVersion": 1,
          "notes": {
            "\(noteID.uuidString)": {
              "id": "\(noteID.uuidString)",
              "color": "yellow",
              "frame": { "origin": [0, 0], "size": [220, 160] },
              "pinned": false,
              "createdAt": "1970-01-01T00:00:00Z",
              "modifiedAt": "1970-01-01T00:00:00Z"
            }
          }
        }
        """
        try json.write(to: store.dbURL, atomically: true, encoding: .utf8)

        let legacyStore = try NoteStore(rootURL: storage.url, legacyFontSize: 19)
        let db = try legacyStore.loadDatabase()

        XCTAssertEqual(db.notes[noteID.uuidString]?.fontSize, 19)
    }

    /// 存储规模：几条便签 + 占多少磁盘。
    func testStorageStatsCountsNotesAndBytes() throws {
        let id = UUID()
        try store.writeNote(id: id, body: "hello")
        var db = try store.loadDatabase()
        db.notes[id.uuidString] = Note(
            id: id, color: .yellow, frame: .default, pinned: false,
            createdAt: Date(timeIntervalSince1970: 0), modifiedAt: Date(timeIntervalSince1970: 0)
        )
        try store.saveDatabase(db)

        let stats = store.storageStats()

        XCTAssertEqual(stats.noteCount, 1)
        XCTAssertGreaterThan(stats.byteCount, 0)
        XCTAssertTrue(stats.summary.contains("1 sticky"))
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

        let db = Database()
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

    func testImportImageAssetCopiesIntoNoteAssetsAndReturnsMarkdown() throws {
        let noteID = UUID()
        let source = storage.url.appendingPathComponent("photo.png")
        try Data("image".utf8).write(to: source)

        let markdown = try store.importImageAsset(for: noteID, from: source)
        let copied = store.rootURL
            .appendingPathComponent("assets")
            .appendingPathComponent(noteID.uuidString)
            .appendingPathComponent("photo.png")

        XCTAssertEqual(markdown, "![photo](../assets/\(noteID.uuidString)/photo.png)")
        XCTAssertEqual(try Data(contentsOf: copied), Data("image".utf8))
    }

    func testImportImageAssetDoesNotOverwriteExistingAsset() throws {
        let noteID = UUID()
        let first = storage.url.appendingPathComponent("photo.png")
        let second = storage.url.appendingPathComponent("incoming.png")
        try Data("first".utf8).write(to: first)
        try Data("second".utf8).write(to: second)

        _ = try store.importImageAsset(for: noteID, from: first)
        let markdown = try store.importImageAsset(for: noteID, from: second, preferredFileName: "photo.png")

        let copied = store.rootURL
            .appendingPathComponent("assets")
            .appendingPathComponent(noteID.uuidString)
            .appendingPathComponent("photo-1.png")

        XCTAssertEqual(markdown, "![photo-1](../assets/\(noteID.uuidString)/photo-1.png)")
        XCTAssertEqual(try Data(contentsOf: copied), Data("second".utf8))
    }

    func testImportImageAssetEncodesMarkdownPathSpaces() throws {
        let noteID = UUID()
        let source = storage.url.appendingPathComponent("photo space.png")
        try Data("image".utf8).write(to: source)

        let markdown = try store.importImageAsset(for: noteID, from: source)

        XCTAssertEqual(markdown, "![photo space](../assets/\(noteID.uuidString)/photo%20space.png)")
    }

    func testImportImageAssetDataWritesIntoNoteAssetsAndReturnsMarkdown() throws {
        let noteID = UUID()
        let imageData = Data("clipboard image".utf8)

        let markdown = try store.importImageAssetData(
            imageData,
            for: noteID,
            preferredFileName: "Pasted Image.png"
        )
        let copied = store.rootURL
            .appendingPathComponent("assets")
            .appendingPathComponent(noteID.uuidString)
            .appendingPathComponent("Pasted Image.png")

        XCTAssertEqual(markdown, "![Pasted Image](../assets/\(noteID.uuidString)/Pasted%20Image.png)")
        XCTAssertEqual(try Data(contentsOf: copied), imageData)
    }

    func testImportImageAssetRejectsNonImageFiles() throws {
        let source = storage.url.appendingPathComponent("note.txt")
        try Data("text".utf8).write(to: source)

        XCTAssertThrowsError(try store.importImageAsset(for: UUID(), from: source))
    }

    func testDuplicateNoteCreatesNewDatabaseEntryAndMarkdownFile() throws {
        let sourceID = UUID()
        let createdAt = Date(timeIntervalSince1970: 1_722_311_400)
        let source = Note(
            id: sourceID,
            color: .blue,
            frame: .default,
            pinned: true,
            createdAt: Date(timeIntervalSince1970: 100),
            modifiedAt: Date(timeIntervalSince1970: 200)
        )
        try store.saveDatabase(Database(notes: [sourceID.uuidString: source]))

        let duplicate = try store.duplicateNote(from: source, body: "disk version", createdAt: createdAt)

        XCTAssertNotEqual(duplicate.id, sourceID)
        XCTAssertEqual(duplicate.color, .blue)
        XCTAssertEqual(duplicate.frame, .default)
        XCTAssertEqual(duplicate.pinned, true)
        XCTAssertEqual(duplicate.createdAt, createdAt)
        XCTAssertEqual(duplicate.modifiedAt, createdAt)
        XCTAssertEqual(try store.readNote(id: duplicate.id), "disk version")
        let db = try store.loadDatabase()
        XCTAssertEqual(db.notes[sourceID.uuidString], source)
        XCTAssertEqual(db.notes[duplicate.id.uuidString], duplicate)
    }
}
