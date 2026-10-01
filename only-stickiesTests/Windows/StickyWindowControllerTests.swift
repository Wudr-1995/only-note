import AppKit
import XCTest
@testable import only_stickies

private final class EditCommandRecordingView: NSView {
    private(set) var actions: [String] = []

    override var acceptsFirstResponder: Bool { true }

    @objc func copy(_ sender: Any?) { actions.append("copy") }
    @objc func cut(_ sender: Any?) { actions.append("cut") }
    @objc func paste(_ sender: Any?) { actions.append("paste") }
    @objc override func selectAll(_ sender: Any?) { actions.append("selectAll") }
}

private final class IncapableFirstResponderView: NSView {
    override var acceptsFirstResponder: Bool { true }
}

final class StickyWindowControllerTests: XCTestCase {
    func testAppliesDefaultFontSizeToEditor() throws {
        let originalDefaultFontSize = SettingsStore.shared.defaultFontSize
        SettingsStore.shared.defaultFontSize = 18
        defer { SettingsStore.shared.defaultFontSize = originalDefaultFontSize }

        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let note = Note(
            id: UUID(),
            color: .yellow,
            frame: Frame(origin: .zero, size: CGSize(width: 320, height: 240)),
            pinned: false,
            createdAt: Date(),
            modifiedAt: Date()
        )
        let controller = StickyWindowController(note: note, store: store)
        defer { controller.window?.close() }

        let editor = try XCTUnwrap(controller.editor)
        XCTAssertEqual(editor.fontSize, 18)
    }

    func testInstallsStickyContextMenuOnEditorWebView() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let note = Note(
            id: UUID(),
            color: .yellow,
            frame: Frame(origin: .zero, size: CGSize(width: 320, height: 240)),
            pinned: false,
            createdAt: Date(),
            modifiedAt: Date()
        )
        let controller = StickyWindowController(note: note, store: store)
        defer { controller.window?.close() }

        let editor = try XCTUnwrap(controller.editor)
        let webView = try XCTUnwrap(editor.subviews.first)

        XCTAssertNotNil(webView.menu)
        XCTAssertNotNil(webView.menu(for: NSEvent()))
        XCTAssertEqual(webView.menu?.items.first?.title, "Cut")
        XCTAssertEqual(webView.menu(for: NSEvent())?.items.first?.title, "Cut")
        XCTAssertNotNil(webView.menu?.item(withTitle: "Color"))
    }

    func testStickyContextMenuIncludesStandardEditCommands() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let note = Note(
            id: UUID(),
            color: .yellow,
            frame: Frame(origin: .zero, size: CGSize(width: 320, height: 240)),
            pinned: false,
            createdAt: Date(),
            modifiedAt: Date()
        )
        let controller = StickyWindowController(note: note, store: store)
        defer { controller.window?.close() }

        let menu = try XCTUnwrap(controller.window?.contentView?.menu)
        let cut = try XCTUnwrap(menu.item(withTitle: "Cut"))
        XCTAssertEqual(cut.action, #selector(NSText.cut(_:)))
        XCTAssertNil(cut.target)

        let copy = try XCTUnwrap(menu.item(withTitle: "Copy"))
        XCTAssertEqual(copy.action, #selector(NSText.copy(_:)))
        XCTAssertNil(copy.target)

        let paste = try XCTUnwrap(menu.item(withTitle: "Paste"))
        XCTAssertEqual(paste.action, #selector(NSText.paste(_:)))
        XCTAssertNil(paste.target)
    }

    func testColorMenuShowsSwatchesAndChecksCurrentColor() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let note = Note(
            id: UUID(),
            color: .blue,
            frame: Frame(origin: .zero, size: CGSize(width: 320, height: 240)),
            pinned: false,
            createdAt: Date(),
            modifiedAt: Date()
        )
        let controller = StickyWindowController(note: note, store: store)
        defer { controller.window?.close() }

        let menu = try XCTUnwrap(controller.window?.contentView?.menu)
        let colorMenu = try XCTUnwrap(menu.item(withTitle: "Color")?.submenu)
        let blueItem = try XCTUnwrap(colorMenu.item(withTitle: "Blue"))
        let yellowItem = try XCTUnwrap(colorMenu.item(withTitle: "Yellow"))

        XCTAssertNotNil(blueItem.image)
        XCTAssertNotNil(yellowItem.image)
        XCTAssertEqual(blueItem.state, .on)
        XCTAssertEqual(yellowItem.state, .off)
    }

    func testColorMenuUpdatesCheckedColorAfterColorChange() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let note = Note(
            id: UUID(),
            color: .blue,
            frame: Frame(origin: .zero, size: CGSize(width: 320, height: 240)),
            pinned: false,
            createdAt: Date(),
            modifiedAt: Date()
        )
        let controller = StickyWindowController(note: note, store: store)
        defer { controller.window?.close() }

        let menu = try XCTUnwrap(controller.window?.contentView?.menu)
        let colorMenu = try XCTUnwrap(menu.item(withTitle: "Color")?.submenu)
        let blueItem = try XCTUnwrap(colorMenu.item(withTitle: "Blue"))
        let pinkItem = try XCTUnwrap(colorMenu.item(withTitle: "Pink"))

        controller.setColor(.pink)
        StickyContextMenu.updateColorItems(in: menu, for: controller)

        XCTAssertEqual(blueItem.state, .off)
        XCTAssertEqual(pinkItem.state, .on)
    }

    func testSourceModeShortcutMatchesCommandEKeyDown() throws {
        let event = try makeKeyEvent(modifierFlags: [.command])

        XCTAssertTrue(StickyWindowController.isSourceModeShortcut(event))
    }

    func testSourceModeShortcutDoesNotMatchShiftCommandE() throws {
        let event = try makeKeyEvent(modifierFlags: [.command, .shift])

        XCTAssertFalse(StickyWindowController.isSourceModeShortcut(event))
    }

    func testSourceModeShortcutDoesNotMatchKeyUp() throws {
        let event = try makeKeyEvent(type: .keyUp, modifierFlags: [.command])

        XCTAssertFalse(StickyWindowController.isSourceModeShortcut(event))
    }

    func testCloseStickyShortcutMatchesCommandWKeyDown() throws {
        let event = try makeKeyEvent(characters: "w", keyCode: 13, modifierFlags: [.command])

        XCTAssertTrue(StickyWindowController.isCloseStickyShortcut(event))
    }

    func testCloseStickyShortcutDoesNotMatchShiftCommandW() throws {
        let event = try makeKeyEvent(characters: "w", keyCode: 13, modifierFlags: [.command, .shift])

        XCTAssertFalse(StickyWindowController.isCloseStickyShortcut(event))
    }

    func testCommandWUsesCustomCloseForBorderlessWindow() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let note = makeNote()
        let controller = StickyWindowController(note: note, store: store)
        let panel = try XCTUnwrap(controller.window as? StickyPanel)
        panel.orderFront(nil)

        let event = try makeKeyEvent(characters: "w", keyCode: 13, modifierFlags: [.command])
        XCTAssertTrue(panel.performKeyEquivalent(with: event))
        XCTAssertFalse(panel.isVisible)
    }

    func testStandardEditShortcutsReachPanelFirstResponder() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let controller = StickyWindowController(note: makeNote(), store: store)
        defer { controller.window?.close() }
        let panel = try XCTUnwrap(controller.window as? StickyPanel)
        let responder = EditCommandRecordingView()
        panel.contentView?.addSubview(responder)
        XCTAssertTrue(panel.makeFirstResponder(responder))

        let shortcuts: [(characters: String, keyCode: UInt16, action: String)] = [
            ("c", 8, "copy"),
            ("x", 7, "cut"),
            ("v", 9, "paste"),
            ("a", 0, "selectAll"),
        ]

        for shortcut in shortcuts {
            let event = try makeKeyEvent(
                characters: shortcut.characters,
                keyCode: shortcut.keyCode,
                modifierFlags: [.command]
            )
            XCTAssertTrue(panel.performKeyEquivalent(with: event))
        }

        XCTAssertEqual(responder.actions, ["copy", "cut", "paste", "selectAll"])
    }

    func testStandardEditRoutingIgnoresKeyUp() throws {
        let (panel, responder, controller) = try makePanelWithEditResponder()
        defer { controller.window?.close() }
        let event = try makeKeyEvent(
            type: .keyUp,
            characters: "c",
            keyCode: 8,
            modifierFlags: [.command]
        )

        XCTAssertFalse(panel.performKeyEquivalent(with: event))
        XCTAssertTrue(responder.actions.isEmpty)
    }

    func testStandardEditRoutingIgnoresAdditionalModifiers() throws {
        let (panel, responder, controller) = try makePanelWithEditResponder()
        defer { controller.window?.close() }
        let event = try makeKeyEvent(
            characters: "V",
            charactersIgnoringModifiers: "v",
            keyCode: 9,
            modifierFlags: [.command, .shift]
        )

        XCTAssertFalse(panel.performKeyEquivalent(with: event))
        XCTAssertTrue(responder.actions.isEmpty)
    }

    func testUnknownCommandShortcutFallsThrough() throws {
        let (panel, responder, controller) = try makePanelWithEditResponder()
        defer { controller.window?.close() }
        let event = try makeKeyEvent(characters: "b", keyCode: 11, modifierFlags: [.command])

        XCTAssertFalse(panel.performKeyEquivalent(with: event))
        XCTAssertTrue(responder.actions.isEmpty)
    }

    func testStandardEditShortcutFallsThroughWhenFirstResponderCannotHandleIt() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let controller = StickyWindowController(note: makeNote(), store: store)
        defer { controller.window?.close() }
        let panel = try XCTUnwrap(controller.window as? StickyPanel)
        let responder = IncapableFirstResponderView()
        panel.contentView?.addSubview(responder)
        XCTAssertTrue(panel.makeFirstResponder(responder))
        let event = try makeKeyEvent(characters: "c", keyCode: 8, modifierFlags: [.command])

        XCTAssertFalse(panel.performKeyEquivalent(with: event))
    }

    func testIncreaseFontSizeShortcutMatchesCommandEqual() throws {
        let event = try makeKeyEvent(characters: "=", keyCode: 24, modifierFlags: [.command])

        XCTAssertTrue(StickyWindowController.isIncreaseFontSizeShortcut(event))
    }

    func testIncreaseFontSizeShortcutMatchesCommandPlus() throws {
        let event = try makeKeyEvent(
            characters: "+",
            charactersIgnoringModifiers: "=",
            keyCode: 24,
            modifierFlags: [.command, .shift]
        )

        XCTAssertTrue(StickyWindowController.isIncreaseFontSizeShortcut(event))
    }

    func testDecreaseFontSizeShortcutMatchesCommandMinus() throws {
        let event = try makeKeyEvent(characters: "-", keyCode: 27, modifierFlags: [.command])

        XCTAssertTrue(StickyWindowController.isDecreaseFontSizeShortcut(event))
    }

    func testFontSizeShortcutUpdatesEditorAndDefaultFontSize() throws {
        let originalDefaultFontSize = SettingsStore.shared.defaultFontSize
        SettingsStore.shared.defaultFontSize = 13
        defer { SettingsStore.shared.defaultFontSize = originalDefaultFontSize }

        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let note = Note(
            id: UUID(),
            color: .yellow,
            frame: Frame(origin: .zero, size: CGSize(width: 320, height: 240)),
            pinned: false,
            createdAt: Date(),
            modifiedAt: Date()
        )
        let controller = StickyWindowController(note: note, store: store)
        defer { controller.window?.close() }
        let panel = try XCTUnwrap(controller.window as? StickyPanel)
        let editor = try XCTUnwrap(controller.editor)

        let increase = try makeKeyEvent(characters: "=", keyCode: 24, modifierFlags: [.command])
        XCTAssertTrue(panel.performKeyEquivalent(with: increase))
        XCTAssertEqual(editor.fontSize, 14)
        XCTAssertEqual(SettingsStore.shared.defaultFontSize, 14)

        let decrease = try makeKeyEvent(characters: "-", keyCode: 27, modifierFlags: [.command])
        XCTAssertTrue(panel.performKeyEquivalent(with: decrease))
        XCTAssertEqual(editor.fontSize, 13)
        XCTAssertEqual(SettingsStore.shared.defaultFontSize, 13)
    }

    func testToggleCollapsedShrinksAndRestoresWindowHeight() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let note = makeNote()
        try store.saveDatabase(Database(notes: [note.id.uuidString: note]))
        let controller = StickyWindowController(note: note, store: store)
        defer { controller.window?.close() }
        let window = try XCTUnwrap(controller.window)
        let expandedFrame = window.frame

        controller.toggleCollapsed()

        XCTAssertTrue(controller.isCollapsed)
        XCTAssertEqual(window.frame.height, controller.toolbarView?.frame.height ?? 0, accuracy: 0.5)
        XCTAssertEqual(try store.loadDatabase().notes[note.id.uuidString]?.collapsed, true)

        controller.toggleCollapsed()

        XCTAssertFalse(controller.isCollapsed)
        XCTAssertEqual(window.frame.height, expandedFrame.height, accuracy: 0.5)
        XCTAssertEqual(try store.loadDatabase().notes[note.id.uuidString]?.collapsed, false)
    }

    func testToolbarExistsWithBuiltInControls() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let note = makeNote()
        let controller = StickyWindowController(note: note, store: store)
        defer { controller.window?.close() }

        XCTAssertNotNil(controller.toolbarView)
        XCTAssertEqual(controller.toolbarView?.frame.height, 28)
        XCTAssertEqual(controller.closeButton?.toolTip, "Close")
        XCTAssertEqual(controller.minimizeButton?.toolTip, "Minimize")
        XCTAssertEqual(controller.pinButton?.toolTip, "Pin on Top")
        XCTAssertEqual(controller.colorButton?.toolTip, "Color")
        XCTAssertEqual(controller.fontButton?.toolTip, "Font")
        XCTAssertEqual(controller.moreButton?.toolTip, "More")
    }

    func testTrafficButtonsExposeHoverAndPressedFeedback() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let note = makeNote()
        let controller = StickyWindowController(note: note, store: store)
        defer { controller.window?.close() }
        let closeButton = try XCTUnwrap(controller.closeButton as? StickyTrafficButton)

        let normalColor = closeButton.layer?.backgroundColor
        closeButton.isHovered = true
        let hoverColor = closeButton.layer?.backgroundColor
        closeButton.isPressed = true
        let pressedColor = closeButton.layer?.backgroundColor

        XCTAssertNotEqual(normalColor, hoverColor)
        XCTAssertNotEqual(hoverColor, pressedColor)
    }

    func testResizeIndicatorSitsInBottomTrailingCorner() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let note = makeNote()
        let controller = StickyWindowController(note: note, store: store)
        defer { controller.window?.close() }
        let window = try XCTUnwrap(controller.window)
        let indicator = try XCTUnwrap(controller.resizeIndicatorView)

        XCTAssertEqual(indicator.frame.width, 18)
        XCTAssertEqual(indicator.frame.height, 18)
        XCTAssertEqual(indicator.frame.maxX, window.contentView?.bounds.maxX ?? 0, accuracy: 0.5)
        XCTAssertEqual(indicator.frame.minY, window.contentView?.bounds.minY ?? 0, accuracy: 0.5)
    }

    func testStickyWindowUsesBorderlessCustomChrome() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let note = makeNote()
        let controller = StickyWindowController(note: note, store: store)
        defer { controller.window?.close() }
        let window = try XCTUnwrap(controller.window)

        XCTAssertFalse(window.styleMask.contains(.titled))
        XCTAssertTrue(window.styleMask.contains(.closable))
        XCTAssertTrue(window.styleMask.contains(.miniaturizable))
        XCTAssertTrue(window.styleMask.contains(.resizable))
        XCTAssertEqual(window.contentView?.layer?.cornerRadius, 0)
    }

    func testBorderlessStickyPanelCanBecomeKeyForEditing() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let note = makeNote()
        let controller = StickyWindowController(note: note, store: store)
        defer { controller.window?.close() }
        let panel = try XCTUnwrap(controller.window as? StickyPanel)

        XCTAssertTrue(panel.canBecomeKey)
        XCTAssertTrue(panel.canBecomeMain)
    }

    func testCollapsedWindowHidesEditorAndShowsPreview() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let note = makeNote()
        let controller = StickyWindowController(note: note, store: store)
        defer { controller.window?.close() }

        controller.applyLoadedBody("# Folded title\nbody")
        controller.toggleCollapsed()

        XCTAssertEqual(controller.editor?.isHidden, true)
        XCTAssertEqual(controller.collapsedPreviewLabel?.isHidden, false)
        XCTAssertEqual(controller.collapsedPreviewLabel?.stringValue, "Folded title")
    }

    func testCollapsedPreviewUsesFirstNonBlankLine() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let note = makeNote()
        let controller = StickyWindowController(note: note, store: store)
        defer { controller.window?.close() }

        controller.applyLoadedBody("\n# Title\nbody")

        XCTAssertEqual(controller.collapsedPreviewText, "Title")
    }

    func testSetFontFamilyPersistsAndAppliesToEditor() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let note = makeNote()
        try store.saveDatabase(Database(notes: [note.id.uuidString: note]))
        let controller = StickyWindowController(note: note, store: store)
        defer { controller.window?.close() }

        controller.setFontFamily(.mono)

        XCTAssertEqual(controller.currentFontFamily, .mono)
        XCTAssertEqual(controller.editor?.fontFamily, .mono)
        XCTAssertEqual(try store.loadDatabase().notes[note.id.uuidString]?.fontFamily, .mono)
    }

    func testTogglePinPersistsAndUpdatesWindowLevel() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let note = makeNote()
        try store.saveDatabase(Database(notes: [note.id.uuidString: note]))
        let controller = StickyWindowController(note: note, store: store)
        defer { controller.window?.close() }

        controller.togglePin()

        XCTAssertTrue(controller.isPinned)
        XCTAssertEqual(controller.window?.level, .floating)
        XCTAssertEqual(try store.loadDatabase().notes[note.id.uuidString]?.pinned, true)
    }

    func testReconcileExternalBodyAcceptsDiskWhenEditorHasNoLocalDivergence() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let note = makeNote()
        let controller = StickyWindowController(note: note, store: store)
        defer { controller.window?.close() }
        controller.applyLoadedBody("original")

        let result = controller.reconcileExternalBody("external")

        XCTAssertEqual(result, .acceptedDisk)
        XCTAssertEqual(controller.currentBody, "external")
        XCTAssertEqual(controller.lastLoadedBody, "external")
    }

    func testReconcileExternalBodyReportsConflictWhenEditorAndDiskDiverge() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let note = makeNote()
        let controller = StickyWindowController(note: note, store: store)
        defer { controller.window?.close() }
        controller.applyLoadedBody("original")
        controller.editor(controller.editor!, didChangeContent: "local")

        let result = controller.reconcileExternalBody("external")

        XCTAssertEqual(result, .conflict(current: "local", disk: "external"))
        XCTAssertEqual(controller.currentBody, "local")
        XCTAssertEqual(controller.lastLoadedBody, "original")
    }

    func testSaveCopyConflictResolutionDuplicatesDiskAndKeepsCurrentBody() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let note = makeNote()
        try store.saveDatabase(Database(notes: [note.id.uuidString: note]))
        let controller = StickyWindowController(note: note, store: store)
        defer { controller.window?.close() }
        controller.applyLoadedBody("original")
        controller.editor(controller.editor!, didChangeContent: "local")

        let duplicate = try XCTUnwrap(
            controller.resolveConflict(.saveCopy, diskBody: "external")
        )

        XCTAssertEqual(try store.readNote(id: note.id), "local")
        XCTAssertEqual(try store.readNote(id: duplicate.id), "external")
        XCTAssertEqual(controller.currentBody, "local")
        XCTAssertEqual(controller.lastLoadedBody, "local")
    }

    private func makeNote() -> Note {
        Note(
            id: UUID(),
            color: .yellow,
            frame: Frame(origin: .zero, size: CGSize(width: 320, height: 240)),
            pinned: false,
            createdAt: Date(),
            modifiedAt: Date()
        )
    }

    private func makePanelWithEditResponder() throws
        -> (StickyPanel, EditCommandRecordingView, StickyWindowController)
    {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let controller = StickyWindowController(note: makeNote(), store: store)
        let panel = try XCTUnwrap(controller.window as? StickyPanel)
        let responder = EditCommandRecordingView()
        panel.contentView?.addSubview(responder)
        XCTAssertTrue(panel.makeFirstResponder(responder))
        return (panel, responder, controller)
    }

    private func makeKeyEvent(
        type: NSEvent.EventType = .keyDown,
        characters: String = "e",
        charactersIgnoringModifiers: String? = nil,
        keyCode: UInt16 = 14,
        modifierFlags: NSEvent.ModifierFlags
    ) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(
            with: type,
            location: .zero,
            modifierFlags: modifierFlags,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: charactersIgnoringModifiers ?? characters,
            isARepeat: false,
            keyCode: keyCode
        ))
    }
}
