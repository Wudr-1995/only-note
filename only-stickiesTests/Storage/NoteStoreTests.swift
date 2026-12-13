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
        // 摘要是本地化的，不能按英文硬找 —— 只确认它带上了便签数。
        XCTAssertTrue(stats.summary.contains("1"))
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

    // MARK: - Corrupted database

    func testFailedCopyDoesNotLeaveAnUnindexedFile() throws {
        let source = Note(id: UUID(), color: .yellow, frame: .default, pinned: false,
                          createdAt: Date(), modifiedAt: Date())
        _ = try store.loadDatabase()
        try FileManager.default.createDirectory(at: storage.dbURL, withIntermediateDirectories: false)
        XCTAssertThrowsError(try store.duplicateNote(from: source, body: "external"))
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: storage.notesURL.path).isEmpty)
    }

    /// db.json 是空文件 —— 当成空库，不能抛错。
    ///
    /// 以前这里直接抛错，后果是：便签一个都不恢复、**新建便签也静默失败**
    /// —— 只在目录里留一个孤零零的 .md，窗口不出现。
    func testAnEmptyDatabaseFileIsTreatedAsAnEmptyDatabase() throws {
        try Data().write(to: store.dbURL, options: .atomic)

        let db = try store.loadDatabase()

        XCTAssertTrue(db.notes.isEmpty)
        XCTAssertNotNil(store.lastDatabaseProblem, "读不出来要说出来")
        let backups = try FileManager.default.contentsOfDirectory(atPath: storage.url.path)
            .filter { $0.hasPrefix("db.json.broken-") }
        XCTAssertEqual(backups.count, 1)
    }

    func testDifferentBrokenIndexesNeverShareABackup() throws {
        for content in ["broken one", "broken two"] {
            try Data(content.utf8).write(to: storage.dbURL, options: .atomic)
            let reader = try NoteStore(rootURL: storage.url)
            XCTAssertTrue(try reader.loadDatabase().notes.isEmpty)
        }
        let backups = try FileManager.default.contentsOfDirectory(atPath: storage.url.path)
            .filter { $0.hasPrefix("db.json.broken-") }
        let contents = try backups.map { try String(contentsOf: storage.url.appendingPathComponent($0)) }
        XCTAssertEqual(Set(contents), ["broken one", "broken two"])
    }

    /// db.json 解不开 —— 备份一份，然后按空库继续。
    ///
    /// 用户的索引文件可能还有救（手动改），别直接扔了。
    func testACorruptedDatabaseFileIsBackedUpAndTreatedAsEmpty() throws {
        let garbage = Data("{ this is not json".utf8)
        try garbage.write(to: store.dbURL, options: .atomic)

        let db = try store.loadDatabase()

        XCTAssertTrue(db.notes.isEmpty)
        XCTAssertNotNil(store.lastDatabaseProblem)
        let backups = try FileManager.default.contentsOfDirectory(atPath: storage.url.path)
            .filter { $0.hasPrefix("db.json.broken-") }
        XCTAssertEqual(backups.count, 1, "坏掉的索引要留一份备份")
    }

    /// 好的 db.json 不能被当成坏的。
    func testAValidDatabaseFileIsNotFlaggedAsBroken() throws {
        var db = try store.loadDatabase()
        db.notes[UUID().uuidString] = Note(
            id: UUID(), color: .yellow, frame: .default, pinned: false,
            createdAt: Date(timeIntervalSince1970: 0), modifiedAt: Date(timeIntervalSince1970: 0)
        )
        try store.saveDatabase(db)

        XCTAssertNil(store.lastDatabaseProblem)
        XCTAssertFalse(try store.loadDatabase().notes.isEmpty)
    }

    // MARK: - Database cache

    /// db.json 读回来之后要缓存住。
    ///
    /// 以前每改一次元数据都要把整个 db.json 从磁盘读回来一遍 ——
    /// 打字的时候每敲一个字就走一遍，在 iCloud Drive 上极慢。
    func testLoadDatabaseIsServedFromTheCache() throws {
        let id = UUID()
        var db = try store.loadDatabase()
        db.notes[id.uuidString] = Note(
            id: id, color: .yellow, frame: .default, pinned: false,
            createdAt: Date(timeIntervalSince1970: 0), modifiedAt: Date(timeIntervalSince1970: 0)
        )
        try store.saveDatabase(db)

        // 绕过 store 直接改磁盘上的 db.json。
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var onDisk = try decoder.decode(Database.self, from: Data(contentsOf: store.dbURL))
        onDisk.notes.removeAll()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(onDisk).write(to: store.dbURL, options: .atomic)

        XCTAssertEqual(try store.loadDatabase().notes.count, 1,
                       "缓存还在的时候不该每次都回磁盘读")
    }

    /// 改了元数据之后缓存要跟着更新。
    func testUpdateNoteMutatesTheCachedDatabaseAndWritesItOut() throws {
        let id = UUID()
        var db = try store.loadDatabase()
        db.notes[id.uuidString] = Note(
            id: id, color: .yellow, frame: .default, pinned: false,
            createdAt: Date(timeIntervalSince1970: 0), modifiedAt: Date(timeIntervalSince1970: 0)
        )
        try store.saveDatabase(db)

        try store.updateNote(id: id) { $0.pinned = true }

        XCTAssertEqual(try store.loadDatabase().notes[id.uuidString]?.pinned, true)

        // 落到磁盘上的那份也得是真的改了。
        let freshStore = try NoteStore(rootURL: storage.url)
        XCTAssertEqual(try freshStore.loadDatabase().notes[id.uuidString]?.pinned, true)
    }

    /// 改一张便签不能把别的也带走。
    func testUpdateNoteOnlyTouchesTheGivenNote() throws {
        let first = UUID()
        let second = UUID()
        var db = try store.loadDatabase()
        db.notes[first.uuidString] = Note(
            id: first, color: .yellow, frame: .default, pinned: false,
            createdAt: Date(timeIntervalSince1970: 0), modifiedAt: Date(timeIntervalSince1970: 0)
        )
        db.notes[second.uuidString] = Note(
            id: second, color: .blue, frame: .default, pinned: false,
            createdAt: Date(timeIntervalSince1970: 0), modifiedAt: Date(timeIntervalSince1970: 0)
        )
        try store.saveDatabase(db)

        try store.updateNote(id: first) { $0.color = .pink }

        let reloaded = try store.loadDatabase()
        XCTAssertEqual(reloaded.notes[first.uuidString]?.color, .pink)
        XCTAssertEqual(reloaded.notes[second.uuidString]?.color, .blue)
    }
}
