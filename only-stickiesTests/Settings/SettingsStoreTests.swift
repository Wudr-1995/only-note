import XCTest
@testable import only_stickies

final class SettingsStoreTests: XCTestCase {
    var defaults: UserDefaults!
    var store: SettingsStore!
    var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "test.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        store = SettingsStore(defaults: defaults)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testDefaultColorReturnsYellowWhenUnset() {
        XCTAssertEqual(store.defaultColor, .yellow)
    }

    func testDefaultColorRoundTrips() {
        store.defaultColor = .blue
        XCTAssertEqual(store.defaultColor, .blue)
    }

    func testDefaultColorFallsBackToYellowForUnknownRaw() {
        defaults.set("nonexistent", forKey: "defaultColor")
        XCTAssertEqual(store.defaultColor, .yellow)
    }

    func testDefaultFontSizeReturnsThirteenWhenUnset() {
        XCTAssertEqual(store.defaultFontSize, 13.0)
    }

    func testDefaultFontSizeRoundTrips() {
        store.defaultFontSize = 16
        XCTAssertEqual(store.defaultFontSize, 16.0)
    }

    func testDefaultFontSizeIsClampedToSupportedRange() {
        store.defaultFontSize = 4
        XCTAssertEqual(store.defaultFontSize, 10.0)

        store.defaultFontSize = 42
        XCTAssertEqual(store.defaultFontSize, 20.0)
    }

    func testHasOnboardedRoundTrips() {
        XCTAssertFalse(store.hasOnboarded)
        store.hasOnboarded = true
        XCTAssertTrue(store.hasOnboarded)
    }

    func testCurrentStorageURLDefaultsToNotesRootURL() {
        XCTAssertEqual(store.currentStorageURL, store.notesRootURL)
        XCTAssertTrue(store.usesDefaultStorageURL)
    }

    func testDocumentsFolderSelectionUsesOnlyStickiesSubfolder() {
        let documentsURL = FileManager.default.urls(
            for: .documentDirectory, in: .userDomainMask).first!

        let normalized = store.normalizedStorageURL(for: documentsURL)

        XCTAssertEqual(normalized, documentsURL.appendingPathComponent("only-stickies"))
    }

    func testDedicatedFolderSelectionIsUnchanged() {
        let dedicatedURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("only-stickies-custom-\(UUID().uuidString)")

        XCTAssertEqual(store.normalizedStorageURL(for: dedicatedURL), dedicatedURL)
    }

    func testInvalidStorageBookmarkIsCleared() {
        defaults.set(Data([0, 1, 2, 3]), forKey: "storagePathBookmark")

        XCTAssertNil(store.resolveStorageBookmark())
        XCTAssertNil(defaults.data(forKey: "storagePathBookmark"))
    }

    func testClearStorageBookmarkReturnsToDefaultStorage() {
        defaults.set(Data([0, 1, 2, 3]), forKey: "storagePathBookmark")

        store.clearStorageBookmark()

        XCTAssertNil(defaults.data(forKey: "storagePathBookmark"))
        XCTAssertNil(store.resolveStorageBookmark())
    }

    func testOnboardingUseDefaultLocationClearsCustomStorageAndCompletesOnboarding() {
        defaults.set(Data([0, 1, 2, 3]), forKey: "storagePathBookmark")

        OnboardingActions.useDefaultLocation(settings: store)

        XCTAssertTrue(store.hasOnboarded)
        XCTAssertNil(defaults.data(forKey: "storagePathBookmark"))
    }

    func testChangingStorageLocationDoesNotDeletePreviousStorageContents() throws {
        let oldRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("only-stickies-old-\(UUID().uuidString)")
        let oldNotes = oldRoot.appendingPathComponent("notes")
        let oldNote = oldNotes.appendingPathComponent("keep.md")
        let newRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("only-stickies-new-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: oldRoot)
            try? FileManager.default.removeItem(at: newRoot)
        }
        try FileManager.default.createDirectory(at: oldNotes, withIntermediateDirectories: true)
        try "# Keep me".write(to: oldNote, atomically: true, encoding: .utf8)

        SettingsActions.changeStorage(to: newRoot, settings: store)

        XCTAssertTrue(FileManager.default.fileExists(atPath: oldNote.path))
        XCTAssertEqual(store.currentStorageURL.standardizedFileURL, newRoot.standardizedFileURL)
    }

    func testMoveStorageMigratesBeforeSwitchingBookmark() throws {
        let sourceRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("only-stickies-move-source-\(UUID().uuidString)")
        let targetRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("only-stickies-move-target-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: sourceRoot)
            try? FileManager.default.removeItem(at: targetRoot)
        }
        let noteID = UUID()
        let sourceStore = try NoteStore(rootURL: sourceRoot)
        try sourceStore.writeNote(id: noteID, body: "move me")
        let note = Note(
            id: noteID,
            color: .yellow,
            frame: .default,
            pinned: false,
            createdAt: Date(timeIntervalSince1970: 100),
            modifiedAt: Date(timeIntervalSince1970: 100)
        )
        try sourceStore.saveDatabase(Database(notes: [noteID.uuidString: note]))
        store.saveStorageBookmark(sourceRoot)

        try SettingsActions.moveStorage(to: targetRoot, settings: store)

        XCTAssertEqual(store.currentStorageURL.standardizedFileURL, targetRoot.standardizedFileURL)
        XCTAssertEqual(
            try String(contentsOf: targetRoot.appendingPathComponent("notes/\(noteID.uuidString).md")),
            "move me"
        )
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: sourceRoot.appendingPathComponent("notes/\(noteID.uuidString).md").path
        ))
    }

    func testMoveStorageDoesNotSwitchBookmarkWhenMigrationFails() throws {
        let sourceRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("only-stickies-move-source-\(UUID().uuidString)")
        let targetRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("only-stickies-move-target-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: sourceRoot)
            try? FileManager.default.removeItem(at: targetRoot)
        }
        try FileManager.default.createDirectory(at: targetRoot, withIntermediateDirectories: true)
        try "{}".write(
            to: targetRoot.appendingPathComponent("db.json"),
            atomically: true,
            encoding: .utf8
        )
        store.saveStorageBookmark(sourceRoot)

        XCTAssertThrowsError(try SettingsActions.moveStorage(to: targetRoot, settings: store))

        XCTAssertEqual(store.currentStorageURL.standardizedFileURL, sourceRoot.standardizedFileURL)
    }

    func testExportBackupCopiesDatabaseAndNotesDirectory() throws {
        let sourceRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("only-stickies-source-\(UUID().uuidString)")
        let sourceNotes = sourceRoot.appendingPathComponent("notes")
        let exportRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("only-stickies-export-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: sourceRoot)
            try? FileManager.default.removeItem(at: exportRoot)
        }
        try FileManager.default.createDirectory(at: sourceNotes, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: exportRoot, withIntermediateDirectories: true)
        try "{\"schemaVersion\":1,\"notes\":{}}".write(
            to: sourceRoot.appendingPathComponent("db.json"),
            atomically: true,
            encoding: .utf8
        )
        try "# Backup me".write(
            to: sourceNotes.appendingPathComponent("note.md"),
            atomically: true,
            encoding: .utf8
        )
        store.saveStorageBookmark(sourceRoot)

        let backupURL = try SettingsActions.exportBackup(
            to: exportRoot,
            settings: store,
            date: Date(timeIntervalSince1970: 1_777_777_777)
        )

        XCTAssertEqual(backupURL.lastPathComponent, "only-stickies-backup-20260503-110937")
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupURL.appendingPathComponent("db.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupURL.appendingPathComponent("notes/note.md").path))
    }

    func testExportBackupAvoidsOverwritingExistingBackupFolder() throws {
        let sourceRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("only-stickies-source-\(UUID().uuidString)")
        let exportRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("only-stickies-export-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: sourceRoot)
            try? FileManager.default.removeItem(at: exportRoot)
        }
        try FileManager.default.createDirectory(
            at: sourceRoot.appendingPathComponent("notes"),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: exportRoot.appendingPathComponent("only-stickies-backup-20260503-110937"),
            withIntermediateDirectories: true
        )
        store.saveStorageBookmark(sourceRoot)

        let backupURL = try SettingsActions.exportBackup(
            to: exportRoot,
            settings: store,
            date: Date(timeIntervalSince1970: 1_777_777_777)
        )

        XCTAssertEqual(backupURL.lastPathComponent, "only-stickies-backup-20260503-110937-1")
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupURL.appendingPathComponent("db.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupURL.appendingPathComponent("notes").path))
    }
}
