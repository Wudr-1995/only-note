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

    func testNewStickyFontSizeReturnsThirteenWhenUnset() {
        XCTAssertEqual(store.newStickyFontSize, 13.0)
    }

    func testNewStickyFontSizeRoundTrips() {
        store.newStickyFontSize = 16
        XCTAssertEqual(store.newStickyFontSize, 16.0)
    }

    func testNewStickyFontSizeIsClampedToSupportedRange() {
        store.newStickyFontSize = 4
        XCTAssertEqual(store.newStickyFontSize, 10.0)

        store.newStickyFontSize = 42
        XCTAssertEqual(store.newStickyFontSize, 20.0)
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

    /// 书签坏了**不能**直接删掉。
    ///
    /// 以前是"解析不了就清掉"，用户设置当场丢失，App 悄悄退回默认位置，
    /// 看起来就像"便签全没了"。现在留着，用户还能在设置里重新选一次。
    func testInvalidStorageBookmarkIsNotSilentlyCleared() {
        let bookmark = Data([0, 1, 2, 3])
        defaults.set(bookmark, forKey: "storagePathBookmark")

        XCTAssertNil(store.resolveStorageBookmark())
        XCTAssertEqual(defaults.data(forKey: "storagePathBookmark"), bookmark,
                       "解析失败不能把书签删掉")
        XCTAssertNotNil(store.lastStorageError, "打不开要说出来")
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

    // MARK: - Storage bookmark

    /// 书签解析失败**不能**把用户的存储设置删掉。
    ///
    /// 以前这里直接 `removeObject` —— App 换了签名（重新构建 = 新的
    /// ad-hoc 签名）之后旧书签就解析不出来，用户设置当场"丢失"，
    /// App 悄悄退回默认位置，看起来就像"便签全没了"。
    func testAFailedBookmarkResolutionDoesNotDeleteTheSetting() throws {
        let folder = try makeTempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        store.saveStorageBookmark(folder)
        let bookmark = try XCTUnwrap(defaults.data(forKey: "storagePathBookmark"))

        // 模拟"签名变了，书签解析不出来"。
        store.bookmarkResolver = { _ in
            throw NSError(domain: NSCocoaErrorDomain, code: 257)
        }

        // 路径还在 → 兜底成功，书签也重新生成了一份。
        let recovered = try XCTUnwrap(store.resolveStorageBookmark())
        XCTAssertEqual(recovered.standardizedFileURL.path, folder.standardizedFileURL.path)
        XCTAssertNotNil(defaults.data(forKey: "storagePathBookmark"),
                        "兜底之后书签应该还在")
        XCTAssertTrue(store.hasConfiguredStorageLocation)

        // 兜底之后，用真的解析器应该能正常打开（兜底重新生成了一份
        // 属于当前签名的书签）。
        store.bookmarkResolver = nil
        XCTAssertEqual(try XCTUnwrap(store.resolveStorageBookmark()).standardizedFileURL.path,
                       folder.standardizedFileURL.path)
    }

    /// 书签失效时用存下来的纯路径兜底，App 自己就修好了。
    func testAFailedBookmarkResolutionFallsBackToTheSavedPath() throws {
        let folder = try makeTempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        store.saveStorageBookmark(folder)

        store.bookmarkResolver = { _ in
            throw NSError(domain: NSCocoaErrorDomain, code: 257)
        }

        let recovered = try XCTUnwrap(store.resolveStorageBookmark())

        XCTAssertEqual(recovered.standardizedFileURL.path, folder.standardizedFileURL.path)
        XCTAssertNil(store.lastStorageError, "兜底成功了就不该再报错")
    }

    /// 路径也没了才真的没办法 —— 这时要留个错误信息给设置页。
    func testAFailedResolutionReportsAnErrorWhenThePathIsGoneToo() throws {
        let folder = try makeTempFolder()
        store.saveStorageBookmark(folder)
        try FileManager.default.removeItem(at: folder)

        store.bookmarkResolver = { _ in
            throw NSError(domain: NSCocoaErrorDomain, code: 257)
        }

        XCTAssertNil(store.resolveStorageBookmark())
        XCTAssertNotNil(store.lastStorageError)
    }

    /// 存书签的时候要一起存纯路径 —— 兜底靠的就是它。
    func testSavingTheBookmarkAlsoStoresThePlainPath() throws {
        let folder = try makeTempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }

        store.saveStorageBookmark(folder)

        XCTAssertEqual(defaults.string(forKey: "storagePath"),
                       folder.standardizedFileURL.path)
    }

    /// 清掉书签也要把纯路径一起清掉。
    func testClearingTheBookmarkAlsoClearsThePlainPath() throws {
        let folder = try makeTempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        store.saveStorageBookmark(folder)

        store.clearStorageBookmark()

        XCTAssertNil(defaults.string(forKey: "storagePath"))
        XCTAssertFalse(store.hasConfiguredStorageLocation)
    }

    private func makeTempFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("only-stickies-storage-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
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

    func testExportBackupProducesASingleZipWithDatabaseAndNotes() throws {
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

        // 导出应该给**一个文件**，不是一个散落的文件夹。
        XCTAssertEqual(backupURL.lastPathComponent, "only-stickies-backup-20260503-110937.zip")
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupURL.path))

        // 展开看看里面有没有 db.json 和 notes/note.md。
        let expanded = exportRoot.appendingPathComponent("expanded")
        try FileManager.default.createDirectory(at: expanded, withIntermediateDirectories: true)
        try expandZip(backupURL, into: expanded)

        let files = try allFiles(under: expanded)
        XCTAssertTrue(files.contains { $0.hasSuffix("db.json") }, "备份里应该有 db.json，实际：\(files)")
        XCTAssertTrue(files.contains { $0.hasSuffix("notes/note.md") }, "备份里应该有 notes/note.md，实际：\(files)")
    }

    func testExportBackupAvoidsOverwritingExistingBackup() throws {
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
        try FileManager.default.createDirectory(at: exportRoot, withIntermediateDirectories: true)
        try "existing".write(
            to: exportRoot.appendingPathComponent("only-stickies-backup-20260503-110937.zip"),
            atomically: true,
            encoding: .utf8
        )
        store.saveStorageBookmark(sourceRoot)

        let backupURL = try SettingsActions.exportBackup(
            to: exportRoot,
            settings: store,
            date: Date(timeIntervalSince1970: 1_777_777_777)
        )

        XCTAssertEqual(backupURL.lastPathComponent, "only-stickies-backup-20260503-110937-1.zip")
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupURL.path))
    }

    // MARK: - Helpers

    /// 解开 zip（用系统的 ditto，测试里不引第三方依赖）。
    private func expandZip(_ zipURL: URL, into directory: URL) throws {
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", zipURL.path, directory.path]
        try ditto.run()
        ditto.waitUntilExit()
        XCTAssertEqual(ditto.terminationStatus, 0, "ditto 解压失败")
    }

    /// 目录下的所有文件（相对路径）。
    private func allFiles(under directory: URL) throws -> [String] {
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey]
        ) else { return [] }
        var result: [String] = []
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey])
            guard values?.isRegularFile == true else { continue }
            let relative = url.path.replacingOccurrences(of: directory.path + "/", with: "")
            result.append(relative)
        }
        return result
    }
}
