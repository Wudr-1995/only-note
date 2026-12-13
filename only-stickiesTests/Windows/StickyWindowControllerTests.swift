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
    func testVimTogglePersistsPerNoteAndRestoresOnReopen() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let note = makeNote()
        var db = try store.loadDatabase()
        db.notes[note.id.uuidString] = note
        try store.saveDatabase(db)
        let controller = StickyWindowController(note: note, store: store)
        defer { controller.window?.close() }
        XCTAssertFalse(controller.vimEnabled)
        controller.modeChipButton?.performClick(nil)
        XCTAssertTrue(controller.vimEnabled)
        XCTAssertEqual(controller.modeChipButton?.chipLetter, "N")
        XCTAssertTrue(try XCTUnwrap(controller.editor).vimEnabled)
        XCTAssertLessThan(try XCTUnwrap(controller.modeChipButton).frame.maxX,
                          try XCTUnwrap(controller.pinButton).frame.minX)
        let saved = try XCTUnwrap(store.loadDatabase().notes[note.id.uuidString])
        XCTAssertTrue(saved.vimEnabled)
        let reopened = StickyWindowController(note: saved, store: store)
        defer { reopened.window?.close() }
        XCTAssertTrue(reopened.vimEnabled)
        reopened.toggleVim()
        XCTAssertFalse(try XCTUnwrap(store.loadDatabase().notes[note.id.uuidString]).vimEnabled)
    }

    // MARK: - Vim mode chip

    func testModeChipIsGhostWhileVimIsOff() throws {
        let controller = try makeController()
        defer { controller.window?.close() }
        let chip = try XCTUnwrap(controller.modeChipButton)

        XCTAssertNil(chip.chipLetter)
        XCTAssertEqual(chip.layer?.cornerRadius, 3)
        XCTAssertEqual(chip.layer?.borderWidth, 1)
        XCTAssertEqual(chip.accessibilityValue() as? String, "Off")
    }

    func testModeChipFillsWithModeLetterWhenVimIsOn() throws {
        let controller = try makeController()
        defer { controller.window?.close() }
        let chip = try XCTUnwrap(controller.modeChipButton)

        controller.toggleVim()

        XCTAssertEqual(chip.chipLetter, "N")
        XCTAssertEqual(chip.layer?.borderWidth, 0)
        XCTAssertNotNil(chip.layer?.backgroundColor)
        XCTAssertEqual(chip.accessibilityValue() as? String, "N")
    }

    func testModeChipFollowsReportedVimMode() throws {
        let controller = try makeController()
        defer { controller.window?.close() }
        let chip = try XCTUnwrap(controller.modeChipButton)
        let editor = try XCTUnwrap(controller.editor)

        controller.toggleVim()
        controller.editor(editor, didChangeVimMode: .insert)
        XCTAssertEqual(chip.chipLetter, "I")

        controller.editor(editor, didChangeVimMode: .visual)
        XCTAssertEqual(chip.chipLetter, "V")

        controller.editor(editor, didChangeVimMode: .normal)
        XCTAssertEqual(chip.chipLetter, "N")
    }

    func testModeChipClearsWhenVimIsTurnedOff() throws {
        let controller = try makeController()
        defer { controller.window?.close() }
        let chip = try XCTUnwrap(controller.modeChipButton)
        let editor = try XCTUnwrap(controller.editor)

        controller.toggleVim()
        controller.editor(editor, didChangeVimMode: .insert)
        XCTAssertEqual(chip.chipLetter, "I")

        controller.toggleVim()
        XCTAssertNil(chip.chipLetter)
        XCTAssertNil(controller.vimMode)
    }

    func testModeChipKeepsTheOldVimButtonSlotAndClearsThePinIcon() throws {
        let controller = try makeController()
        defer { controller.window?.close() }
        let chip = try XCTUnwrap(controller.modeChipButton)
        let pin = try XCTUnwrap(controller.pinButton)

        XCTAssertEqual(chip.frame.width, StickyModeChipButton.chipSize.width)
        XCTAssertEqual(chip.frame.height, StickyModeChipButton.chipSize.height)
        XCTAssertLessThan(chip.frame.maxX, pin.frame.minX)
        // The chip is a status badge, not another icon — it keeps a wider
        // gap to the icon group than the 4pt icon rhythm.
        XCTAssertGreaterThanOrEqual(pin.frame.minX - chip.frame.maxX, 8)
    }

    func testModeChipOffStateKeepsAVisibleOutline() throws {
        let controller = try makeController()
        defer { controller.window?.close() }
        let chip = try XCTUnwrap(controller.modeChipButton)

        XCTAssertEqual(chip.layer?.borderWidth, 1)
        // separatorColor is black at 9.8%, which is 1.24:1 on every pastel
        // note — the chip's shape disappears. The hairline has to hold.
        let alpha = try XCTUnwrap(chip.layer?.borderColor).alpha
        XCTAssertGreaterThanOrEqual(alpha, 0.3)
    }

    func testModeChipLetterStaysReadableWhateverAccentIsUsed() throws {
        let accent = StickyModeChipButton.accent
        let foreground = StickyModeChipButton.readableForeground(on: accent)
        let ratio = try contrastRatio(foreground, on: accent)
        XCTAssertGreaterThanOrEqual(ratio, 4.5)
    }

    func testReadableForegroundFlipsToInkOnALightAccent() throws {
        let yellow = NSColor(srgbRed: 0.96, green: 0.70, blue: 0.14, alpha: 1)
        let ratio = try contrastRatio(StickyModeChipButton.readableForeground(on: yellow), on: yellow)
        XCTAssertGreaterThanOrEqual(ratio, 4.5)
    }

    private func contrastRatio(_ foreground: NSColor, on background: NSColor) throws -> Double {
        let fg = try XCTUnwrap(foreground.usingColorSpace(.sRGB))
        let bg = try XCTUnwrap(background.usingColorSpace(.sRGB))
        func linear(_ c: CGFloat) -> Double {
            c <= 0.03928 ? Double(c) / 12.92 : pow((Double(c) + 0.055) / 1.055, 2.4)
        }
        func luminance(_ c: NSColor) -> Double {
            0.2126 * linear(c.redComponent)
                + 0.7152 * linear(c.greenComponent)
                + 0.0722 * linear(c.blueComponent)
        }
        let values = [luminance(fg), luminance(bg)].sorted { $0 > $1 }
        return (values[0] + 0.05) / (values[1] + 0.05)
    }

    // MARK: - Motion

    func testToolbarIconButtonsGivePressFeedback() throws {
        let controller = try makeController()
        defer { controller.window?.close() }

        for button in [controller.pinButton, controller.colorButton,
                       controller.fontButton, controller.moreButton].compactMap({ $0 }) {
            XCTAssertTrue(
                button is StickyPressableButton,
                "\(type(of: button)) 应该带按压反馈"
            )
        }

        let pin = try XCTUnwrap(controller.pinButton as? StickyPressableButton)
        XCTAssertNotNil(pin.layer)

        pin.applyPressState(true)
        XCTAssertEqual(pin.layer?.opacity, StickyPressableButton.pressedOpacity)
        XCTAssertEqual(
            pin.layer?.transform.m11 ?? 1,
            StickyPressableButton.pressedScale,
            accuracy: 0.0001
        )

        pin.applyPressState(false)
        XCTAssertEqual(pin.layer?.opacity, 1)
        XCTAssertEqual(pin.layer?.transform.m11 ?? 0, 1, accuracy: 0.0001)
    }

    /// 记录 action 被调用那一刻按钮的透明度。
    private final class PressProbe: NSObject {
        weak var button: StickyPressableButton?
        private(set) var opacityWhenActionRan: Float?

        @objc func fire(_ sender: Any?) {
            opacityWhenActionRan = button?.layer?.opacity
        }
    }

    /// 回归：按钮点完不能一直半透明。
    ///
    /// NSButton 的跟踪循环把 mouse-up 吃掉了，不会转给按钮自己，
    /// `performClick` 也一次都不来（AppKit 直接发 action）。
    /// 把恢复挂在 `mouseUp` 上 = 按钮永久停在 0.45。
    /// 实测见 `docs/design/motion-review/tools/press-click-trace.swift`。
    func testPressableButtonRestoresOpacityWhenTheClickIsConfirmed() throws {
        let button = StickyPressableButton(frame: .zero)
        let probe = PressProbe()
        probe.button = button
        button.target = probe
        button.action = #selector(PressProbe.fire(_:))

        button.applyPressState(true)
        XCTAssertEqual(button.layer?.opacity, StickyPressableButton.pressedOpacity)

        // AppKit 确认点击时走的就是这条：sendAction。
        button.sendAction(button.action, to: button.target)

        XCTAssertEqual(
            probe.opacityWhenActionRan,
            1,
            "action 跑的时候按钮必须已经弹回 —— 菜单不能带着半透明按钮弹出"
        )
        XCTAssertEqual(button.layer?.opacity, 1)
        XCTAssertEqual(button.layer?.transform.m11 ?? 0, 1, accuracy: 0.0001)
        XCTAssertFalse(button.isPressActive)
    }

    /// 按下之后、点击确认之前，按压反馈必须还在（不然按下去没感觉）。
    func testPressableButtonKeepsThePressStateUntilTheClickIsConfirmed() {
        let button = StickyPressableButton(frame: .zero)
        button.applyPressState(true)

        XCTAssertTrue(button.isPressActive)
        XCTAssertEqual(button.layer?.opacity, StickyPressableButton.pressedOpacity)
        XCTAssertEqual(
            button.layer?.transform.m11 ?? 1,
            StickyPressableButton.pressedScale,
            accuracy: 0.0001
        )
    }

    /// 兜底：按住拖出按钮外松手，点击不成立，AppKit 不会发 action。
    func testPressableButtonRestoresOpacityWhenTheMouseLeavesIt() throws {
        let button = StickyPressableButton(frame: .zero)
        button.applyPressState(true)
        XCTAssertEqual(button.layer?.opacity, StickyPressableButton.pressedOpacity)

        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: .mouseMoved,
            location: .zero,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: 0,
            context: nil,
            eventNumber: 0,
            clickCount: 0,
            pressure: 0
        ))
        button.mouseExited(with: event)

        XCTAssertEqual(button.layer?.opacity, 1)
        XCTAssertEqual(button.layer?.transform.m11 ?? 0, 1, accuracy: 0.0001)
    }

    /// 真按钮也要能恢复：点一下 pin，按钮不能停在半透明。
    func testToolbarPinButtonRecoversItsOpacityAfterAClick() throws {
        let controller = try makeController()
        defer { controller.window?.close() }
        let pin = try XCTUnwrap(controller.pinButton as? StickyPressableButton)

        pin.applyPressState(true)
        XCTAssertEqual(pin.layer?.opacity, StickyPressableButton.pressedOpacity)

        pin.sendAction(pin.action, to: pin.target)

        XCTAssertEqual(pin.layer?.opacity, 1, "点完 pin 之后按钮必须回到不透明")
        XCTAssertEqual(pin.layer?.transform.m11 ?? 0, 1, accuracy: 0.0001)
    }

    /// 重复点击不该叠出多余的回弹动画。
    func testPressableButtonDoesNotReplayTheReleaseWhenItIsAlreadyRestored() {
        let button = StickyPressableButton(frame: .zero)
        button.applyPressState(true)
        button.applyPressState(false)
        XCTAssertEqual(button.layer?.opacity, 1)

        // 再来一次同样的"松开"，不该重新播一遍回弹。
        button.applyPressState(false)
        XCTAssertEqual(button.layer?.opacity, 1)
        XCTAssertFalse(button.isPressActive)
    }

    func testModeChipPulsesWhenTheModeChanges() throws {
        let controller = try makeController()
        defer { controller.window?.close() }
        let chip = try XCTUnwrap(controller.modeChipButton)
        let editor = try XCTUnwrap(controller.editor)

        controller.toggleVim()
        controller.editor(editor, didChangeVimMode: .insert)

        // 旧字母先淡出 90ms，再换字并弹回 180ms。
        let popped = waitUntil(1.5) {
            chip.letterView.layer?.animation(forKey: StickyModeChipButton.letterPopKey) != nil
        }
        XCTAssertTrue(popped, "模式切换后字母应该有一次弹回")
        XCTAssertEqual(chip.letterView.text, "I")
    }

    func testModeChipLetterCrossfadesInsteadOfJumping() throws {
        let controller = try makeController()
        defer { controller.window?.close() }
        let chip = try XCTUnwrap(controller.modeChipButton)
        let editor = try XCTUnwrap(controller.editor)

        controller.toggleVim()
        controller.editor(editor, didChangeVimMode: .visual)

        // 淡出阶段字母应该先消失，而不是直接换成新字母。
        let faded = waitUntil(1.5) {
            (chip.letterView.layer?.opacity ?? 1) < 0.99
        }
        XCTAssertTrue(faded, "模式切换时旧字母应该先淡出")
    }

    private func makeController() throws -> StickyWindowController {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let note = makeNote()
        return StickyWindowController(note: note, store: store)
    }

    func testAppliesTheNoteFontSizeToTheEditor() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let note = Note(
            id: UUID(),
            color: .yellow,
            frame: Frame(origin: .zero, size: CGSize(width: 320, height: 240)),
            pinned: false,
            fontSize: 18,
            createdAt: Date(),
            modifiedAt: Date()
        )
        let controller = StickyWindowController(note: note, store: store)
        defer { controller.window?.close() }

        let editor = try XCTUnwrap(controller.editor)
        XCTAssertEqual(editor.fontSize, 18)
        XCTAssertEqual(controller.currentFontSize, 18)
    }

    /// 字号是 per-note 的：改一张不能把别的也顶大。
    ///
    /// 以前 ⌘+ 改的是全局默认值，于是任何一张便签上按一下，所有便签一起变。
    func testAdjustingTheFontSizeOnlyAffectsThisSticky() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let date = Date(timeIntervalSince1970: 0)
        let first = Note(id: UUID(), color: .yellow, frame: .default, pinned: false,
                         fontSize: 13, createdAt: date, modifiedAt: date)
        let second = Note(id: UUID(), color: .blue, frame: .default, pinned: false,
                          fontSize: 13, createdAt: date, modifiedAt: date)
        var db = try store.loadDatabase()
        db.notes[first.id.uuidString] = first
        db.notes[second.id.uuidString] = second
        try store.saveDatabase(db)

        let controller = StickyWindowController(note: first, store: store)
        defer { controller.window?.close() }
        let other = StickyWindowController(note: second, store: store)
        defer { other.window?.close() }

        controller.adjustFontSize(by: 3)

        XCTAssertEqual(controller.currentFontSize, 16)
        XCTAssertEqual(other.currentFontSize, 13, "别的便签不该被这张的字号带着走")

        let reloaded = try store.loadDatabase()
        XCTAssertEqual(reloaded.notes[first.id.uuidString]?.fontSize, 16, "字号要落在这张便签上")
        XCTAssertEqual(reloaded.notes[second.id.uuidString]?.fontSize, 13)
    }

    /// 调字号不能去动"新便签初始字号"那份全局值。
    func testAdjustingTheFontSizeLeavesTheNewStickyDefaultAlone() throws {
        let original = SettingsStore.shared.newStickyFontSize
        defer { SettingsStore.shared.newStickyFontSize = original }

        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let note = Note(id: UUID(), color: .yellow, frame: .default, pinned: false,
                        fontSize: 13, createdAt: Date(timeIntervalSince1970: 0),
                        modifiedAt: Date(timeIntervalSince1970: 0))
        let controller = StickyWindowController(note: note, store: store)
        defer { controller.window?.close() }

        controller.adjustFontSize(by: 2)

        XCTAssertEqual(SettingsStore.shared.newStickyFontSize, original)
    }

    /// 字号不能越界。
    func testAdjustingTheFontSizeStaysInsideTheSupportedRange() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let note = Note(id: UUID(), color: .yellow, frame: .default, pinned: false,
                        fontSize: 19, createdAt: Date(timeIntervalSince1970: 0),
                        modifiedAt: Date(timeIntervalSince1970: 0))
        let controller = StickyWindowController(note: note, store: store)
        defer { controller.window?.close() }

        controller.adjustFontSize(by: 5)
        XCTAssertEqual(controller.currentFontSize, 20)

        controller.adjustFontSize(by: -50)
        XCTAssertEqual(controller.currentFontSize, 10)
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
        XCTAssertEqual(webView.menu?.items.first?.title, L10n.string("Cut"))
        XCTAssertEqual(webView.menu(for: NSEvent())?.items.first?.title, L10n.string("Cut"))
        XCTAssertNotNil(webView.menu?.item(withTitle: L10n.string("Color")))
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
        let cut = try XCTUnwrap(menu.item(withTitle: L10n.string("Cut")))
        XCTAssertEqual(cut.action, #selector(NSText.cut(_:)))
        XCTAssertNil(cut.target)

        let copy = try XCTUnwrap(menu.item(withTitle: L10n.string("Copy")))
        XCTAssertEqual(copy.action, #selector(NSText.copy(_:)))
        XCTAssertNil(copy.target)

        let paste = try XCTUnwrap(menu.item(withTitle: L10n.string("Paste")))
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
        let colorMenu = try XCTUnwrap(menu.item(withTitle: L10n.string("Color"))?.submenu)
        let blueItem = try XCTUnwrap(colorMenu.item(withTitle: L10n.string("Blue")))
        let yellowItem = try XCTUnwrap(colorMenu.item(withTitle: L10n.string("Yellow")))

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
        let colorMenu = try XCTUnwrap(menu.item(withTitle: L10n.string("Color"))?.submenu)
        let blueItem = try XCTUnwrap(colorMenu.item(withTitle: L10n.string("Blue")))
        let pinkItem = try XCTUnwrap(colorMenu.item(withTitle: L10n.string("Pink")))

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

    /// ⌘+ / ⌘- 只改**这张**便签。
    ///
    /// 以前这两个快捷键改的是全局默认值，于是在任何一张便签上按一下，
    /// 所有便签一起变大变小。字号现在是 per-note 的。
    func testFontSizeShortcutUpdatesOnlyThisSticky() throws {
        let originalDefaultFontSize = SettingsStore.shared.newStickyFontSize
        SettingsStore.shared.newStickyFontSize = 13
        defer { SettingsStore.shared.newStickyFontSize = originalDefaultFontSize }

        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let note = Note(
            id: UUID(),
            color: .yellow,
            frame: Frame(origin: .zero, size: CGSize(width: 320, height: 240)),
            pinned: false,
            fontSize: 13,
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
        XCTAssertEqual(controller.currentFontSize, 14)
        XCTAssertEqual(SettingsStore.shared.newStickyFontSize, 13, "不该动「新便签初始字号」那份全局值")

        let decrease = try makeKeyEvent(characters: "-", keyCode: 27, modifierFlags: [.command])
        XCTAssertTrue(panel.performKeyEquivalent(with: decrease))
        XCTAssertEqual(editor.fontSize, 13)
        XCTAssertEqual(SettingsStore.shared.newStickyFontSize, 13)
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
        // 折叠现在是一个过程：窗口高度在动画里连续变化，不是瞬间到位。
        XCTAssertGreaterThan(
            window.frame.height,
            (controller.toolbarView?.frame.height ?? 0) + 0.5,
            "折叠应该有过渡，不该瞬间到位"
        )
        waitForCollapseAnimation()
        XCTAssertEqual(window.frame.height, controller.toolbarView?.frame.height ?? 0, accuracy: 0.5)
        XCTAssertEqual(try store.loadDatabase().notes[note.id.uuidString]?.collapsed, true)

        controller.toggleCollapsed()

        XCTAssertFalse(controller.isCollapsed)
        waitForCollapseAnimation()
        XCTAssertEqual(window.frame.height, expandedFrame.height, accuracy: 0.5)
        XCTAssertEqual(try store.loadDatabase().notes[note.id.uuidString]?.collapsed, false)
    }

    func testCollapsedTransitionPassesThroughIntermediateHeights() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let note = makeNote()
        try store.saveDatabase(Database(notes: [note.id.uuidString: note]))
        let controller = StickyWindowController(note: note, store: store)
        defer { controller.window?.close() }
        let window = try XCTUnwrap(controller.window)
        let startHeight = window.frame.height

        controller.toggleCollapsed()

        // 采样动画过程中的高度：应该出现过中间值，而不是只有起点和终点。
        var samples: [CGFloat] = []
        for _ in 0..<8 {
            RunLoop.current.run(until: Date().addingTimeInterval(0.03))
            samples.append(window.frame.height)
        }
        let intermediates = samples.filter { $0 < startHeight - 0.5 && $0 > 28 + 0.5 }
        XCTAssertFalse(
            intermediates.isEmpty,
            "折叠过程里应该出现中间高度，实际采样：\(samples)"
        )

        waitForCollapseAnimation()
        XCTAssertEqual(window.frame.height, 28, accuracy: 0.5)
    }

    func testCollapsedPreviewTitleFitsBetweenTheTrafficLightsAndTheChip() throws {
        let controller = try makeController()
        defer { controller.window?.close() }

        controller.toggleCollapsed()
        waitForCollapseAnimation()

        let label = try XCTUnwrap(controller.collapsedPreviewLabel)
        let chip = try XCTUnwrap(controller.modeChipButton)
        XCTAssertGreaterThan(label.frame.width, 0, "折叠标题应该有一段可见宽度")
        XCTAssertLessThanOrEqual(
            label.frame.maxX,
            chip.frame.minX,
            "折叠标题不能压到芯片上"
        )
        XCTAssertGreaterThan(label.frame.minX, 42, "折叠标题应该排在黄点之后")
    }

    func testCollapsedPreviewTitleIsVisibleOnANarrowNote() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let note = Note(
            id: UUID(),
            color: .yellow,
            frame: Frame(origin: .zero, size: CGSize(width: 220, height: 160)),
            pinned: false,
            createdAt: Date(),
            modifiedAt: Date()
        )
        let controller = StickyWindowController(note: note, store: store)
        defer { controller.window?.close() }

        controller.toggleCollapsed()
        waitForCollapseAnimation()

        let label = try XCTUnwrap(controller.collapsedPreviewLabel)
        // 220pt 是便笺的默认宽度 —— 之前的布局算法在这里算出宽度 0，
        // 折叠后标题一个字都看不见。
        XCTAssertGreaterThan(label.frame.width, 0)
    }

    func testToolbarExistsWithBuiltInControls() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let note = makeNote()
        let controller = StickyWindowController(note: note, store: store)
        defer { controller.window?.close() }

        XCTAssertNotNil(controller.toolbarView)
        XCTAssertEqual(controller.toolbarView?.frame.height, 28)
        XCTAssertEqual(controller.closeButton?.toolTip, L10n.string("Close"))
        XCTAssertEqual(controller.minimizeButton?.toolTip, L10n.string("Minimize"))
        XCTAssertEqual(controller.pinButton?.toolTip, L10n.string("Pin on Top"))
        XCTAssertEqual(controller.colorButton?.toolTip, L10n.string("Color"))
        XCTAssertEqual(controller.fontButton?.toolTip, L10n.string("Font"))
        XCTAssertEqual(controller.moreButton?.toolTip, L10n.string("More"))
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
        // 正文先落盘：编辑器的初始加载是异步的，它会把 currentBody 覆盖成
        // 磁盘上的内容。直接 applyLoadedBody 的话会被随后的加载抹掉。
        try store.writeNote(id: note.id, body: "# Folded title\nbody")
        try store.saveDatabase(Database(notes: [note.id.uuidString: note]))
        let controller = StickyWindowController(note: note, store: store)
        defer { controller.window?.close() }

        controller.toggleCollapsed()

        // 折叠动画期间编辑区是跟着纸一起裁切的，还没到隐藏那一步。
        XCTAssertEqual(controller.editor?.isHidden, false)
        waitForCollapseAnimation()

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

    /// 折叠 180ms、展开 260ms，留足余量。
    private func waitForCollapseAnimation() {
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
    }

    /// 轮询等待某个条件成立（动画是异步的，固定 sleep 容易 flaky）。
    private func waitUntil(_ timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        return condition()
    }

    // MARK: - Content write throttling

    /// 正文不该每敲一个字就重写一次 .md。
    ///
    /// 以前一次按键 = 写 .md + 读整个 db.json + 重写整个 db.json。
    /// 在 iCloud Drive 上等于每秒三次文件系统写入。
    func testContentIsNotWrittenToDiskOnEveryKeystroke() throws {
        let (controller, store, note) = try makeThrottleHarness()
        defer { controller.window?.close() }

        controller.editor(controller.editor!, didChangeContent: "h")
        controller.editor(controller.editor!, didChangeContent: "he")

        XCTAssertEqual(try store.readNote(id: note.id), "",
                       "刚敲完还没到落盘时间，磁盘上不该有内容")
    }

    /// 停手之后内容要落盘。
    func testContentIsWrittenToDiskAfterTheIdleDelay() throws {
        let (controller, store, note) = try makeThrottleHarness()
        defer { controller.window?.close() }

        controller.editor(controller.editor!, didChangeContent: "hello")
        XCTAssertTrue(waitUntil(2.0) { (try? store.readNote(id: note.id)) == "hello" })

        XCTAssertEqual(try store.readNote(id: note.id), "hello")
    }

    /// 一直不停打字的时候，也得每隔一阵就落一次盘。
    ///
    /// 不然用户一口气打完一段话，中间崩了 App，整段都没了。
    func testContentIsWrittenEvenWhileTypingContinuously() throws {
        let (controller, store, note) = try makeThrottleHarness()
        defer { controller.window?.close() }

        // 模拟"一直在打字"：每 40ms 改一次内容，改 12 次。
        for index in 1...12 {
            controller.editor(controller.editor!, didChangeContent: String(repeating: "x", count: index))
            RunLoop.current.run(until: Date().addingTimeInterval(0.04))
        }

        XCTAssertTrue(waitUntil(2.0) { (try? store.readNote(id: note.id))?.isEmpty == false },
                      "一直打字的过程中也得落盘，不能等停下来才写")
    }

    /// 正文改动不该去动 db.json。
    ///
    /// db.json 是元数据索引，正文在 .md 里。打字时重写整个 db.json
    /// 是最费的那种做法。
    func testTypingDoesNotRewriteTheDatabase() throws {
        let (controller, store, note) = try makeThrottleHarness()
        defer { controller.window?.close() }
        let before = try store.loadDatabase().notes[note.id.uuidString]?.modifiedAt

        controller.editor(controller.editor!, didChangeContent: "hello")
        XCTAssertTrue(waitUntil(2.0) { (try? store.readNote(id: note.id)) == "hello" })

        let after = try store.loadDatabase().notes[note.id.uuidString]?.modifiedAt
        XCTAssertEqual(after, before, "打字不该重写 db.json")
    }

    /// 收尾的时候要把内存里还没落盘的内容写下去。
    func testFlushingWritesPendingContentToDisk() throws {
        let (controller, store, note) = try makeThrottleHarness()
        defer { controller.window?.close() }

        controller.editor(controller.editor!, didChangeContent: "pending")
        controller.flushContentToDisk()

        XCTAssertEqual(try store.readNote(id: note.id), "pending")
    }

    /// 关掉便签之前要把内容落盘 —— 别让最后几个字只存在于内存里。
    func testClosingAStickyFlushesPendingContent() throws {
        let (controller, store, note) = try makeThrottleHarness()
        defer { controller.window?.close() }

        controller.editor(controller.editor!, didChangeContent: "pending")
        controller.closeSticky()

        XCTAssertEqual(try store.readNote(id: note.id), "pending")
    }

    /// **编辑器还没加载完的时候，绝不能把空内容写进用户的便签。**
    ///
    /// 刚打开便签时网页还在加载，`currentBody` 是空的。以前 flush 拿它
    /// 直接写盘 —— 结果就是**把用户的便签清空**。
    ///
    /// 2026-10-23 出过一次真实事故：`xcodebuild test` 的宿主就是那个 App，
    /// 它按用户设置打开了真实的 notes 库，测试跑完宿主退出时 flush 了一遍，
    /// 用户所有便签被清成 0 字节。
    func testFlushingBeforeTheEditorLoadsNeverEmptiesTheNote() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let note = makeNote()
        try store.writeNote(id: note.id, body: "用户的原始内容")
        try store.saveDatabase(Database(notes: [note.id.uuidString: note]))
        let controller = StickyWindowController(note: note, store: store)
        defer { controller.window?.close() }

        // 编辑器还没 ready（网页没加载完），currentBody 还是空的。
        controller.flushContentToDisk()

        XCTAssertEqual(try store.readNote(id: note.id), "用户的原始内容",
                       "编辑器没加载完就 flush，会把便签清空")
    }

    // MARK: - Own writes vs. external writes

    /// 自己刚写出去的那一版被读回来，不算外部改动。
    ///
    /// 以前靠一个 0.5 秒的时间窗来分辨 —— 那半秒里真·外部的改动
    /// 会被静默吞掉，用户根本不知道自己的便签跟外面不一致了。
    func testOurOwnWriteComingBackIsNotTreatedAsAnExternalChange() throws {
        let (controller, _, _) = try makeThrottleHarness(body: "original")
        defer { controller.window?.close() }

        controller.editor(controller.editor!, didChangeContent: "ours")
        controller.flushContentToDisk()

        XCTAssertEqual(controller.reconcileExternalBody("ours"), .synced)
        XCTAssertEqual(controller.currentBody, "ours")
    }

    /// 自己写完之后的外部改动，必须被看见。
    ///
    /// 这是那个 0.5 秒时间窗最要命的地方：自写之后的半秒内，
    /// 外部改动会被静默忽略。
    func testExternalChangeRightAfterOurOwnWriteIsStillDetected() throws {
        let (controller, _, _) = try makeThrottleHarness(body: "original")
        defer { controller.window?.close() }

        controller.editor(controller.editor!, didChangeContent: "ours")
        controller.flushContentToDisk()

        // 磁盘上被别人改了 —— 哪怕就发生在我们刚写完的下一秒。
        XCTAssertEqual(controller.reconcileExternalBody("theirs"), .acceptedDisk)
        XCTAssertEqual(controller.currentBody, "theirs")
    }

    /// 磁盘内容没变的时候，不要去动编辑器。
    ///
    /// 动了就会把光标弹回文档开头 —— 打字打到一半被弹回去是最烦的。
    func testUnchangedDiskContentDoesNotDisturbTheEditor() throws {
        let (controller, _, _) = try makeThrottleHarness(body: "original")
        defer { controller.window?.close() }
        controller.editor(controller.editor!, didChangeContent: "ours")
        controller.flushContentToDisk()

        XCTAssertEqual(controller.reconcileExternalBody("ours"), .synced)
        XCTAssertEqual(controller.currentBody, "ours")
        XCTAssertEqual(controller.lastLoadedBody, "ours")
    }

    /// 造一个节流测试用的环境：把三个间隔调短，方便测试等。
    private func makeThrottleHarness(body: String = "") throws -> (StickyWindowController, NoteStore, Note) {
        let storage = try TestStorage()
        // 保持临时目录存活到测试结束，确保读回的基线与编辑器一致。
        addTeardownBlock { _ = storage }
        let store = try NoteStore(rootURL: storage.url)
        let note = makeNote()
        try store.writeNote(id: note.id, body: body)
        try store.saveDatabase(Database(notes: [note.id.uuidString: note]))
        let controller = StickyWindowController(note: note, store: store)
        // 模拟"编辑器已经把磁盘上的内容读进来了"。
        // 没读进来之前是不许写盘的 —— 那时候 currentBody 是空的，
        // 写下去就是把用户的便签清空。
        controller.applyLoadedBody(body)
        return (controller, store, note)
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
