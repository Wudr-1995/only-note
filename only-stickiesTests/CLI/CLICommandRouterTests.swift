import AppKit
import XCTest
@testable import only_stickies

/// 命令路由的测试。
///
/// 这一层是 CLI 的全部写能力所在 —— 每条命令都要真的改到磁盘上，
/// 而不是只改内存。
final class CLICommandRouterTests: XCTestCase {
    var storage: TestStorage!
    var store: NoteStore!
    var manager: WindowManager!
    var router: CLICommandRouter!
    /// 测试里开过的窗口 —— tearDown 关掉，别把窗口漏到别的测试里。
    private var openedIDs: [UUID] = []

    override func setUpWithError() throws {
        try super.setUpWithError()
        storage = try TestStorage()
        try storage.bootstrap()
        store = try NoteStore(rootURL: storage.url)
        manager = WindowManager(store: store)
        router = CLICommandRouter(windowManager: manager)
    }

    override func tearDown() {
        for id in openedIDs {
            manager?.controller(for: id)?.window?.close()
        }
        openedIDs = []
        manager = nil
        router = nil
        super.tearDown()
    }

    // MARK: - 改正文

    func testReadAndAppendIncludePendingEditorChanges() throws {
        let id = UUID()
        try seed([id], bodies: ["old"])
        open(id)
        let controller = try XCTUnwrap(manager.controller(for: id))
        controller.applyLoadedBody("old")
        controller.editor(try XCTUnwrap(controller.editor), didChangeContent: "draft")

        let read = router.handle(CLIRequest(cmd: CLICommand.read, id: id.uuidString))
        XCTAssertEqual(read.result, .string("draft"))
        let append = router.handle(CLIRequest(cmd: CLICommand.append, id: id.uuidString, body: "end"))
        XCTAssertTrue(append.ok)
        XCTAssertEqual(controller.currentBody, "draft\nend")
        XCTAssertEqual(try store.readNote(id: id), "draft\nend")
        let note = try XCTUnwrap(store.loadDatabase().notes[id.uuidString])
        XCTAssertGreaterThan(note.modifiedAt, note.createdAt)
    }

    func testAppendRejectsConflictingEditsWithoutLosingEitherVersion() throws {
        let id = UUID()
        try seed([id], bodies: ["original"])
        open(id)
        let controller = try XCTUnwrap(manager.controller(for: id))
        controller.applyLoadedBody("original")
        controller.editor(try XCTUnwrap(controller.editor), didChangeContent: "draft")
        try store.writeNote(id: id, body: "external")

        let result = router.handle(CLIRequest(cmd: CLICommand.append, id: id.uuidString, body: "end"))
        XCTAssertFalse(result.ok)
        XCTAssertEqual(try store.readNote(id: id), "external")
        XCTAssertEqual(controller.currentBody, "draft")
        controller.applyLoadedBody("external")
    }

    func testBatchReadReturnsEachBodyInRequestOrder() throws {
        let first = UUID(), second = UUID()
        try seed([first, second], bodies: ["one", "two"])
        let request = try CLIParser.parse(["read", second.uuidString, first.uuidString]).request
        let result = router.handle(request).result
        let items = try XCTUnwrap(result?.arrayValue)
        XCTAssertEqual(items.compactMap { $0.objectValue?["body"]?.stringValue }, ["two", "one"])
        XCTAssertTrue(CLIFormatter.human(result, command: CLICommand.read).contains("two"))
    }

    /// CLI 改正文必须真的落盘。
    ///
    /// 这里踩过一个坑：复用 `applyLoadedBody` 会先设 `lastKnownDiskBody`，
    /// 编辑器回传的 change 于是被 `guard content != lastKnownDiskBody` 拦掉，
    /// 新正文永远不落盘 —— 命令返回成功，文件却还是旧的。
    func testSetTextWritesTheBodyToDisk() throws {
        let id = UUID()
        try seed([id], bodies: ["old"])
        open(id)

        let response = router.handle(CLIRequest(
            cmd: CLICommand.setText, id: id.uuidString, body: "new"))
        let payload = try XCTUnwrap(response.result?.objectValue)

        XCTAssertTrue(response.ok)
        XCTAssertEqual(payload["count"]?.numberValue, 1)
        XCTAssertEqual(try store.readNote(id: id), "new")
    }

    /// 没开着的便签也要能改（App 在跑但窗口关着）。
    func testSetTextWorksOnAClosedSticky() throws {
        let id = UUID()
        try seed([id], bodies: ["old"])

        let response = router.handle(CLIRequest(
            cmd: CLICommand.setText, id: id.uuidString, body: "new"))

        XCTAssertTrue(response.ok)
        XCTAssertEqual(try store.readNote(id: id), "new")
    }

    /// append 接着写，不吞掉原来的内容。
    func testAppendAddsToTheExistingBody() throws {
        let id = UUID()
        try seed([id], bodies: ["第一行"])

        let response = router.handle(CLIRequest(
            cmd: CLICommand.append, id: id.uuidString, body: "第二行"))

        XCTAssertTrue(response.ok)
        XCTAssertEqual(try store.readNote(id: id), "第一行\n第二行")
    }

    /// 正文一模一样时不用重写 —— 但结果要如实说「改了 0 张」。
    func testSetTextWithTheSameBodyChangesNothing() throws {
        let id = UUID()
        try seed([id], bodies: ["same"])
        open(id)

        let response = router.handle(CLIRequest(
            cmd: CLICommand.setText, id: id.uuidString, body: "same"))
        let payload = try XCTUnwrap(response.result?.objectValue)

        XCTAssertTrue(response.ok)
        XCTAssertEqual(payload["count"]?.numberValue, 0)
    }

    // MARK: - 目标解析

    func testUnknownUUIDAndEmptyPrefixCannotWrite() throws {
        let known = UUID(), missing = UUID()
        try seed([known], bodies: ["original"])
        for target in [missing.uuidString, ""] {
            let response = router.handle(CLIRequest(cmd: CLICommand.setText, id: target, body: "wrong"))
            XCTAssertFalse(response.ok)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: try store.noteURL(for: missing).path))
        XCTAssertEqual(try store.readNote(id: known), "original")
    }

    func testAppendDeduplicatesFullAndShortIDs() throws {
        let id = UUID()
        try seed([id], bodies: ["start"])
        let response = router.handle(CLIRequest(cmd: CLICommand.append,
            ids: [id.uuidString, String(id.uuidString.prefix(8))], body: "once"))
        XCTAssertEqual(response.result?.objectValue?["count"], .number(1))
        XCTAssertEqual(try store.readNote(id: id), "start\nonce")
    }

    /// `ids` 里已经含第一个 id —— 再单独加一遍 `id` 会让同一张便签被改两次。
    ///
    /// 这个 bug 的后果是 `delete` 把一张便签删了两遍、计数翻倍。
    func testTheSameStickyIsNotProcessedTwice() throws {
        let id = UUID()
        try seed([id], bodies: ["body"])

        let response = router.handle(CLIRequest(
            cmd: CLICommand.setText, id: id.uuidString, ids: [id.uuidString], body: "x"))
        let payload = try XCTUnwrap(response.result?.objectValue)

        XCTAssertEqual(payload["count"]?.numberValue, 1)
        let updated = try XCTUnwrap(payload["updated"]?.arrayValue)
        XCTAssertEqual(updated.count, 1)
    }

    /// `--all` 一次改全部，每张只改一次。
    func testAllTargetsEveryStickyExactlyOnce() throws {
        let first = UUID()
        let second = UUID()
        try seed([first, second], bodies: ["a", "b"])

        let response = router.handle(CLIRequest(
            cmd: CLICommand.setText, body: "x", args: ["all": "true"]))
        let payload = try XCTUnwrap(response.result?.objectValue)

        XCTAssertEqual(payload["count"]?.numberValue, 2)
        XCTAssertEqual(try store.readNote(id: first), "x")
        XCTAssertEqual(try store.readNote(id: second), "x")
    }

    /// 短 id 也能当目标用。
    func testShortIDsAreAcceptedAsTargets() throws {
        let id = UUID()
        try seed([id], bodies: ["a"])
        let prefix = String(id.uuidString.prefix(8))

        let response = router.handle(CLIRequest(cmd: CLICommand.setText, ids: [prefix], body: "x"))

        XCTAssertTrue(response.ok)
        XCTAssertEqual(try store.readNote(id: id), "x")
    }

    /// 找不到的 id 要报错，不能静默什么都不做。
    func testAnUnknownIDIsReported() throws {
        let response = router.handle(CLIRequest(cmd: CLICommand.setText, ids: ["nope"], body: "x"))
        XCTAssertFalse(response.ok)
        XCTAssertNotNil(response.error)
    }

    // MARK: - 外观

    func testSetColorUpdatesBothTheDatabaseAndTheWindow() throws {
        let id = UUID()
        try seed([id], bodies: ["a"])
        open(id)

        let response = router.handle(CLIRequest(
            cmd: CLICommand.setColor, ids: [id.uuidString], args: ["color": "blue"]))

        XCTAssertTrue(response.ok)
        let db = try store.loadDatabase()
        XCTAssertEqual(db.notes[id.uuidString]?.color, .blue)
        XCTAssertEqual(manager.controller(for: id)?.currentColor, .blue)
    }

    /// 字号超出范围要夹回合法区间。
    func testSetSizeClampsToTheAllowedRange() throws {
        let id = UUID()
        try seed([id], bodies: ["a"])

        let response = router.handle(CLIRequest(
            cmd: CLICommand.setSize, ids: [id.uuidString], args: ["size": "99"]))

        XCTAssertTrue(response.ok)
        let db = try store.loadDatabase()
        XCTAssertEqual(db.notes[id.uuidString]?.fontSize, 20)
    }

    func testSetFamilyUpdatesTheDatabase() throws {
        let id = UUID()
        try seed([id], bodies: ["a"])

        let response = router.handle(CLIRequest(
            cmd: CLICommand.setFamily, ids: [id.uuidString], args: ["family": "mono"]))

        XCTAssertTrue(response.ok)
        let db = try store.loadDatabase()
        XCTAssertEqual(db.notes[id.uuidString]?.fontFamily, .mono)
    }

    func testPinAndCollapseToggleTheStoredFlags() throws {
        let id = UUID()
        try seed([id], bodies: ["a"])

        router.handle(CLIRequest(
            cmd: CLICommand.pin, ids: [id.uuidString], args: ["pinned": "true"]))
        router.handle(CLIRequest(
            cmd: CLICommand.collapse, ids: [id.uuidString], args: ["collapsed": "true"]))

        var db = try store.loadDatabase()
        XCTAssertEqual(db.notes[id.uuidString]?.pinned, true)
        XCTAssertEqual(db.notes[id.uuidString]?.collapsed, true)

        router.handle(CLIRequest(
            cmd: CLICommand.pin, ids: [id.uuidString], args: ["pinned": "false"]))
        db = try store.loadDatabase()
        XCTAssertEqual(db.notes[id.uuidString]?.pinned, false)
    }

    // MARK: - 增删

    func testDeletingAnOpenNoteClosesItAndStopsPendingWrites() throws {
        let id = UUID()
        try seed([id], bodies: ["original"])
        open(id)
        let controller = try XCTUnwrap(manager.controller(for: id))
        defer { controller.window?.close() }
        controller.applyLoadedBody("original")
        controller.editor(try XCTUnwrap(controller.editor), didChangeContent: "draft")
        let response = router.handle(CLIRequest(cmd: CLICommand.delete, id: id.uuidString))
        XCTAssertTrue(response.ok)
        XCTAssertFalse(controller.window?.isVisible ?? false)
        controller.flushContentToDisk()
        XCTAssertFalse(FileManager.default.fileExists(atPath: try store.noteURL(for: id).path))
    }

    func testCreateMakesANewStickyWithTheGivenOptions() throws {
        let response = router.handle(CLIRequest(
            cmd: CLICommand.create, body: "# 新便签",
            args: ["color": "green", "size": "16", "family": "serif", "pinned": "true"]))

        XCTAssertTrue(response.ok)
        let object = try XCTUnwrap(response.result?.objectValue)
        let rawID = try XCTUnwrap(object["id"]?.stringValue)
        let id = try XCTUnwrap(UUID(uuidString: rawID))
        let db = try store.loadDatabase()
        let note = try XCTUnwrap(db.notes[id.uuidString])
        XCTAssertEqual(note.color, .green)
        XCTAssertEqual(note.fontSize, 16)
        XCTAssertEqual(note.fontFamily, .serif)
        XCTAssertTrue(note.pinned)
        XCTAssertEqual(try store.readNote(id: id), "# 新便签")
    }

    /// 删除要同时干掉文件和索引条目 —— 只删一个的话下次启动它又回来了。
    func testDeleteRemovesTheFileAndTheIndexEntry() throws {
        let id = UUID()
        try seed([id], bodies: ["a"])
        let noteURL = try store.noteURL(for: id)

        let response = router.handle(CLIRequest(cmd: CLICommand.delete, ids: [id.uuidString]))

        XCTAssertTrue(response.ok)
        XCTAssertFalse(FileManager.default.fileExists(atPath: noteURL.path))
        let db = try store.loadDatabase()
        XCTAssertNil(db.notes[id.uuidString])
    }

    // MARK: - 读

    func testExportIncludesTheActiveLibraryAndPendingEdits() throws {
        let id = UUID()
        try seed([id], bodies: ["old"])
        open(id)
        let controller = try XCTUnwrap(manager.controller(for: id))
        controller.applyLoadedBody("old")
        controller.editor(try XCTUnwrap(controller.editor), didChangeContent: "latest")

        let response = router.handle(CLIRequest(cmd: CLICommand.export, outputPath: storage.url.path))
        let path = try XCTUnwrap(response.result?.objectValue?["path"]?.stringValue)
        let expanded = storage.url.appendingPathComponent("expanded")
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", path, expanded.path]
        try ditto.run()
        ditto.waitUntilExit()
        XCTAssertEqual(ditto.terminationStatus, 0)
        let files = try XCTUnwrap(FileManager.default.enumerator(at: expanded, includingPropertiesForKeys: nil))
        let saved = try XCTUnwrap((files.allObjects as? [URL])?.first { $0.lastPathComponent == "\(id).md" })
        XCTAssertEqual(try String(contentsOf: saved, encoding: .utf8), "latest")
    }

    func testExportStopsWhenTheDraftCannotBeSaved() throws {
        let id = UUID()
        try seed([id], bodies: ["old"])
        open(id)
        let controller = try XCTUnwrap(manager.controller(for: id))
        controller.applyLoadedBody("old")
        controller.editor(try XCTUnwrap(controller.editor), didChangeContent: "draft")
        try store.writeNote(id: id, body: "external")
        manager.conflictResolutionProvider = { _, _, _ in nil }

        let response = router.handle(CLIRequest(cmd: CLICommand.export, outputPath: storage.url.path))
        XCTAssertFalse(response.ok)
        XCTAssertEqual(try store.readNote(id: id), "external")
        XCTAssertEqual(controller.currentBody, "draft")
        controller.applyLoadedBody("external")
    }

    func testReadReturnsTheBody() throws {
        let id = UUID()
        try seed([id], bodies: ["正文"])
        let response = router.handle(CLIRequest(cmd: CLICommand.read, id: id.uuidString))
        XCTAssertEqual(response.result?.stringValue, "正文")
    }

    func testSearchAndListAndStatsAllAnswer() throws {
        try seed([UUID()], bodies: ["needle"])
        XCTAssertTrue(router.handle(CLIRequest(cmd: CLICommand.list)).ok)
        XCTAssertTrue(router.handle(CLIRequest(cmd: CLICommand.search, query: "needle")).ok)
        let stats = router.handle(CLIRequest(cmd: CLICommand.stats))
        let object = try XCTUnwrap(stats.result?.objectValue)
        XCTAssertEqual(object["stickies"]?.numberValue, 1)
    }

    // MARK: - 窗口

    /// `hide` 是**收起**，不是关掉 —— 控制器还在，窗口只是不可见。
    func testShowAndHideOpenAndCollapseTheWindow() throws {
        let id = UUID()
        try seed([id], bodies: ["a"])

        router.handle(CLIRequest(cmd: CLICommand.show, ids: [id.uuidString]))
        XCTAssertTrue(manager.isOpen(id: id))
        XCTAssertEqual(manager.controller(for: id)?.window?.isVisible, true)

        router.handle(CLIRequest(cmd: CLICommand.hide, ids: [id.uuidString]))
        XCTAssertEqual(manager.controller(for: id)?.window?.isVisible, false)
    }

    // MARK: - 辅助

    /// 开一张便签，并记下来（tearDown 要关）。
    private func open(_ id: UUID) {
        if manager.showSticky(id: id) {
            openedIDs.append(id)
        }
    }

    private func seed(_ ids: [UUID], bodies: [String]) throws {
        var db = Database(notes: [:])
        for (index, id) in ids.enumerated() {
            let stamp = Date(timeIntervalSince1970: TimeInterval(index))
            try store.writeNote(id: id, body: bodies[index])
            db.notes[id.uuidString] = Note(
                id: id, color: .yellow, frame: .default, pinned: false,
                createdAt: stamp, modifiedAt: stamp)
        }
        try store.saveDatabase(db)
    }
}
