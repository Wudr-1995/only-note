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

    func testFlushChecksForExternalEditsBeforeWatcherFires() throws {
        let manager = WindowManager(store: store)
        let controller = try XCTUnwrap(manager.createNewSticky())
        defer { controller.window?.close() }
        controller.applyLoadedBody("")
        controller.editor(try XCTUnwrap(controller.editor), didChangeContent: "draft")
        try store.writeNote(id: controller.noteID, body: "external")
        var prompts = 0
        manager.conflictResolutionProvider = { controller, current, disk in
            prompts += 1
            XCTAssertEqual(current, "draft")
            XCTAssertEqual(disk, "external")
            // 弹窗导致便签失焦时会再次 flush。
            if prompts == 1 { controller.flushContentToDisk() }
            return .useDiskVersion
        }

        controller.flushContentToDisk()
        XCTAssertEqual(prompts, 1)
        XCTAssertEqual(controller.currentBody, "external")
        XCTAssertEqual(try store.readNote(id: controller.noteID), "external")
    }

    func testFlushingCleanNotePreservesModificationDate() throws {
        let manager = WindowManager(store: store)
        let controller = try XCTUnwrap(manager.createNewSticky())
        defer { controller.window?.close() }
        controller.applyLoadedBody("")
        let key = controller.noteID.uuidString
        let before = try store.loadDatabase().notes[key]?.modifiedAt
        controller.flushContentToDisk()
        XCTAssertEqual(try store.loadDatabase().notes[key]?.modifiedAt, before)
    }

    func testEditorReloadCannotTurnAConflictIntoAnUnconditionalWrite() throws {
        let manager = WindowManager(store: store)
        let controller = try XCTUnwrap(manager.createSticky(text: "original"))
        defer { controller.window?.close() }
        let editor = try XCTUnwrap(controller.editor)
        controller.editor(editor, didChangeContent: "draft")
        try store.writeNote(id: controller.noteID, body: "external")
        manager.conflictResolutionProvider = { _, _, _ in nil }
        controller.editorDidBecomeReady(editor)
        XCTAssertFalse(manager.flushAllPendingContent())
        XCTAssertEqual(try store.readNote(id: controller.noteID), "external")
        XCTAssertEqual(controller.currentBody, "draft")
        controller.applyLoadedBody("external")
    }

    func testDeletionKeepsTheNoteWhenTheIndexCannotBeWritten() throws {
        let manager = WindowManager(store: store)
        let controller = try XCTUnwrap(manager.createSticky(text: "keep"))
        defer { controller.window?.close() }
        try FileManager.default.moveItem(at: storage.dbURL, to: storage.url.appendingPathComponent("old.json"))
        try FileManager.default.createDirectory(at: storage.dbURL, withIntermediateDirectories: false)
        XCTAssertFalse(manager.deleteNote(id: controller.noteID))
        XCTAssertTrue(manager.isOpen(id: controller.noteID))
        XCTAssertEqual(try store.readNote(id: controller.noteID), "keep")
        XCTAssertNotNil(try store.loadDatabase().notes[controller.noteID.uuidString])
    }

    /// 新便签拿"新便签初始字号"开局。
    func testNewStickyStartsWithTheConfiguredFontSize() throws {
        let original = SettingsStore.shared.newStickyFontSize
        SettingsStore.shared.newStickyFontSize = 17
        defer { SettingsStore.shared.newStickyFontSize = original }

        let manager = WindowManager(store: store)
        let controller = try XCTUnwrap(manager.createNewSticky())
        defer { controller.window?.close() }

        XCTAssertEqual(controller.currentFontSize, 17)
        let db = try store.loadDatabase()
        XCTAssertEqual(db.notes[controller.noteID.uuidString]?.fontSize, 17)
    }

    /// 换存储位置后要重新装载 —— 不用重启 App。
    func testReloadSwitchesToTheNewStorageAndOpensItsStickies() throws {
        let manager = WindowManager(store: store)
        let original = try XCTUnwrap(manager.createNewSticky())
        defer { original.window?.close() }
        XCTAssertTrue(original.window?.isVisible ?? false)

        let newRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("only-stickies-reload-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: newRoot) }
        let newStore = try NoteStore(rootURL: newRoot)
        let moved = Note(id: UUID(), color: .blue, frame: .default, pinned: false,
                         createdAt: Date(timeIntervalSince1970: 0),
                         modifiedAt: Date(timeIntervalSince1970: 0))
        try newStore.writeNote(id: moved.id, body: "from the new folder")
        var db = try newStore.loadDatabase()
        db.notes[moved.id.uuidString] = moved
        try newStore.saveDatabase(db)

        manager.reload(store: newStore)

        XCTAssertFalse(original.window?.isVisible ?? true, "换位置后旧位置的便签应该关掉")
        XCTAssertTrue(manager.showSticky(id: moved.id), "新位置的便签应该已经打开")
    }

    func testCommandBacktickCyclesVisibleStickiesInBothDirections() throws {
        let manager = WindowManager(store: store)
        let first = try XCTUnwrap(manager.createNewSticky())
        let second = try XCTUnwrap(manager.createNewSticky())
        let third = try XCTUnwrap(manager.createNewSticky())
        defer {
            first.window?.close()
            second.window?.close()
            third.window?.close()
        }
        let panels = try [first, second, third].map { try XCTUnwrap($0.window as? StickyPanel) }
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [.command], timestamp: 0,
            windowNumber: panels[0].windowNumber, context: nil, characters: "`",
            charactersIgnoringModifiers: "`", isARepeat: false, keyCode: 50
        ))
        panels[0].makeKeyAndOrderFront(nil)
        XCTAssertTrue(panels[0].performKeyEquivalent(with: event))
        XCTAssertTrue(panels[1].isKeyWindow)
        XCTAssertTrue(panels[1].performKeyEquivalent(with: event))
        XCTAssertTrue(panels[2].isKeyWindow)
        XCTAssertTrue(panels[2].performKeyEquivalent(with: event))
        XCTAssertTrue(panels[0].isKeyWindow)
        panels[1].orderOut(nil)
        XCTAssertTrue(panels[0].performKeyEquivalent(with: event))
        XCTAssertTrue(panels[2].isKeyWindow)
        let reverse = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [.command, .shift], timestamp: 0,
            windowNumber: panels[2].windowNumber, context: nil, characters: "~",
            charactersIgnoringModifiers: "`", isARepeat: false, keyCode: 50
        ))
        XCTAssertTrue(panels[2].performKeyEquivalent(with: reverse))
        XCTAssertTrue(panels[0].isKeyWindow)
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

    func testCreateNewStickyUsesDefaultColor() throws {
        let originalDefaultColor = SettingsStore.shared.defaultColor
        SettingsStore.shared.defaultColor = .green
        defer { SettingsStore.shared.defaultColor = originalDefaultColor }

        let manager = WindowManager(store: store)
        let controller = try XCTUnwrap(manager.createNewSticky())
        defer { controller.window?.close() }

        let db = try store.loadDatabase()
        let note = try XCTUnwrap(db.notes[controller.noteID.uuidString])
        XCTAssertEqual(note.color, .green)
        XCTAssertEqual(controller.currentColor, .green)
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

    func testDeleteNoteRemovesFileDatabaseEntryAndPreventsReopen() throws {
        let manager = WindowManager(store: store)
        let controller = try XCTUnwrap(manager.createNewSticky())
        defer { controller.window?.close() }
        let noteURL = try store.noteURL(for: controller.noteID)
        XCTAssertTrue(FileManager.default.fileExists(atPath: noteURL.path))

        manager.deleteNote(id: controller.noteID)

        XCTAssertFalse(FileManager.default.fileExists(atPath: noteURL.path))
        let db = try store.loadDatabase()
        XCTAssertNil(db.notes[controller.noteID.uuidString])
        XCTAssertFalse(manager.showSticky(id: controller.noteID))
    }

    func testExternalRefreshKeepsMineWhenConflictResolutionRequestsIt() throws {
        let manager = WindowManager(store: store)
        let controller = try XCTUnwrap(manager.createNewSticky())
        defer { controller.window?.close() }
        controller.applyLoadedBody("original")
        controller.editor(controller.editor!, didChangeContent: "local")
        let noteURL = try store.noteURL(for: controller.noteID)
        try Data("external".utf8).write(to: noteURL, options: .atomic)
        var promptedConflict: (current: String, disk: String)?
        manager.conflictResolutionProvider = { _, current, disk in
            promptedConflict = (current, disk)
            return .keepMine
        }

        manager.refreshAllOpenNotes()

        XCTAssertEqual(promptedConflict?.current, "local")
        XCTAssertEqual(promptedConflict?.disk, "external")
        XCTAssertEqual(try store.readNote(id: controller.noteID), "local")
        XCTAssertEqual(controller.lastLoadedBody, "local")
    }

    /// 新建便签失败时不能留下一个孤儿 .md。
    ///
    /// 用户按了 ⌘⇧N，目录里冒出个 .md，却没有任何便签打开 ——
    /// 这是最让人摸不着头脑的一种失败。失败就把文件清掉，
    /// 并且把原因说出来。
    func testAFailedCreationLeavesNoOrphanNoteFileAndReportsWhy() throws {
        let storage = try TestStorage()
        let brokenStore = try NoteStore(rootURL: storage.url)
        // 让 notes/ 变成只读 —— 写 .md 会失败。
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o500], ofItemAtPath: brokenStore.notesURL.path)
        defer {
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o700], ofItemAtPath: brokenStore.notesURL.path)
        }
        let manager = WindowManager(store: brokenStore)
        var reported: Error?
        manager.creationFailurePresenter = { reported = $0 }

        let controller = manager.createNewSticky()

        XCTAssertNil(controller, "写不进去就不该返回控制器")
        XCTAssertNotNil(reported, "失败要说出来，不能只有一行日志")
        let leftovers = (try? FileManager.default
            .contentsOfDirectory(atPath: brokenStore.notesURL.path))?
            .filter { $0.hasSuffix(".md") } ?? []
        XCTAssertTrue(leftovers.isEmpty, "不该留下孤儿 .md：\(leftovers)")
    }
}
