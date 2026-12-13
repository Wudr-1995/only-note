import XCTest
@testable import only_stickies

final class StorageMigratorTests: XCTestCase {
    private var sourceRoot: URL!
    private var targetRoot: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("only-stickies-migration-\(UUID().uuidString)")
        sourceRoot = base.appendingPathComponent("source")
        targetRoot = base.appendingPathComponent("target")
        try FileManager.default.createDirectory(at: sourceRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: targetRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let sourceRoot {
            try? FileManager.default.removeItem(at: sourceRoot.deletingLastPathComponent())
        }
        try super.tearDownWithError()
    }

    func testMigratesDatabaseNotesAndAssetsWithoutDeletingSource() throws {
        let noteID = UUID()
        try writeValidStorage(root: sourceRoot, noteID: noteID, body: "# Migrated")
        let assetURL = sourceRoot
            .appendingPathComponent("assets")
            .appendingPathComponent(noteID.uuidString)
        try FileManager.default.createDirectory(at: assetURL, withIntermediateDirectories: true)
        try Data("image".utf8).write(to: assetURL.appendingPathComponent("photo.png"))

        try StorageMigrator.migrate(from: sourceRoot, to: targetRoot)

        XCTAssertTrue(FileManager.default.fileExists(atPath: sourceRoot.appendingPathComponent("db.json").path))
        XCTAssertEqual(
            try String(contentsOf: targetRoot.appendingPathComponent("notes/\(noteID.uuidString).md")),
            "# Migrated"
        )
        XCTAssertEqual(
            try Data(contentsOf: targetRoot.appendingPathComponent("assets/\(noteID.uuidString)/photo.png")),
            Data("image".utf8)
        )
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: targetRoot.appendingPathComponent(".only-stickies-migration-staging").path
        ))
    }

    func testMigrationDoesNotRemoveAnExistingStagingFolder() throws {
        let existing = targetRoot.appendingPathComponent(".only-stickies-migration-staging")
        try FileManager.default.createDirectory(at: existing, withIntermediateDirectories: false)
        let file = existing.appendingPathComponent("keep.md")
        try Data("keep".utf8).write(to: file)
        try StorageMigrator.migrate(from: sourceRoot, to: targetRoot)
        XCTAssertEqual(try Data(contentsOf: file), Data("keep".utf8))
    }

    func testMigrationRejectsDestinationsInsideCopiedFolders() throws {
        try writeValidStorage(root: sourceRoot, noteID: UUID(), body: "source")
        for folder in ["notes", "assets"] {
            let target = sourceRoot.appendingPathComponent(folder).appendingPathComponent("nested")
            XCTAssertThrowsError(try StorageMigrator.migrate(from: sourceRoot, to: target)) { error in
                XCTAssertEqual(error as? StorageMigrationError, .targetInsideSourceData)
            }
            XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
        }
    }

    func testRefusesToOverwriteExistingTargetStorage() throws {
        let noteID = UUID()
        try writeValidStorage(root: sourceRoot, noteID: noteID, body: "source")
        try "{}".write(
            to: targetRoot.appendingPathComponent("db.json"),
            atomically: true,
            encoding: .utf8
        )

        XCTAssertThrowsError(try StorageMigrator.migrate(from: sourceRoot, to: targetRoot)) { error in
            XCTAssertEqual(error as? StorageMigrationError, .targetContainsStorage)
        }
    }

    func testFailsValidationWhenDatabaseReferencesMissingNoteFile() throws {
        let noteID = UUID()
        let note = Note(
            id: noteID,
            color: .yellow,
            frame: .default,
            pinned: false,
            createdAt: Date(timeIntervalSince1970: 100),
            modifiedAt: Date(timeIntervalSince1970: 100)
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(Database(notes: [noteID.uuidString: note]))
        try data.write(to: sourceRoot.appendingPathComponent("db.json"), options: .atomic)
        try FileManager.default.createDirectory(
            at: sourceRoot.appendingPathComponent("notes"),
            withIntermediateDirectories: true
        )

        XCTAssertThrowsError(try StorageMigrator.migrate(from: sourceRoot, to: targetRoot)) { error in
            XCTAssertEqual(error as? StorageMigrationError, .missingNoteFile(noteID))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: targetRoot.appendingPathComponent("db.json").path))
    }

    private func writeValidStorage(root: URL, noteID: UUID, body: String) throws {
        let store = try NoteStore(rootURL: root)
        try store.writeNote(id: noteID, body: body)
        let note = Note(
            id: noteID,
            color: .yellow,
            frame: .default,
            pinned: false,
            createdAt: Date(timeIntervalSince1970: 100),
            modifiedAt: Date(timeIntervalSince1970: 100)
        )
        try store.saveDatabase(Database(notes: [noteID.uuidString: note]))
    }
}
