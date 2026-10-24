import AppKit
import XCTest
@testable import only_stickies

final class only_stickiesTests: XCTestCase {
    func testSmoke() {
        XCTAssertTrue(true)
    }

    func testSettingsWindowCloseHidesWindowInsteadOfReleasingIt() throws {
        let delegate = AppDelegate()
        let existingWindows = Set(NSApp.windows.map(ObjectIdentifier.init))

        _ = delegate.perform(NSSelectorFromString("openSettingsWindowFromMenu:"), with: nil)
        let settingsWindow = try XCTUnwrap(NSApp.windows.first {
            !existingWindows.contains(ObjectIdentifier($0)) && $0.title == "Settings"
        })
        defer { settingsWindow.orderOut(nil) }

        let shouldClose = settingsWindow.delegate?.windowShouldClose?(settingsWindow)

        XCTAssertEqual(shouldClose, false)
        XCTAssertFalse(settingsWindow.isVisible)
    }

    func testMainMenuIncludesStandardEditCommandsForWebViewEditing() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let windowManager = WindowManager(store: store)

        let menu = AppDelegate.buildMainMenu(windowManager: windowManager)
        let editMenu = try XCTUnwrap(menu.item(withTitle: L10n.string("Edit"))?.submenu)

        let cut = try XCTUnwrap(editMenu.item(withTitle: L10n.string("Cut")))
        XCTAssertEqual(cut.action, #selector(NSText.cut(_:)))
        XCTAssertEqual(cut.keyEquivalent, "x")
        XCTAssertNil(cut.target)

        let copy = try XCTUnwrap(editMenu.item(withTitle: L10n.string("Copy")))
        XCTAssertEqual(copy.action, #selector(NSText.copy(_:)))
        XCTAssertEqual(copy.keyEquivalent, "c")
        XCTAssertNil(copy.target)

        let paste = try XCTUnwrap(editMenu.item(withTitle: L10n.string("Paste")))
        XCTAssertEqual(paste.action, #selector(NSText.paste(_:)))
        XCTAssertEqual(paste.keyEquivalent, "v")
        XCTAssertNil(paste.target)

        let selectAll = try XCTUnwrap(editMenu.item(withTitle: L10n.string("Select All")))
        XCTAssertEqual(selectAll.action, #selector(NSText.selectAll(_:)))
        XCTAssertEqual(selectAll.keyEquivalent, "a")
        XCTAssertNil(selectAll.target)
    }

    func testCloseStickyMenuRoutesThroughAppDelegate() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let windowManager = WindowManager(store: store)
        let appDelegate = AppDelegate()

        let menu = AppDelegate.buildMainMenu(windowManager: windowManager, appDelegate: appDelegate)
        let fileMenu = try XCTUnwrap(menu.item(withTitle: L10n.string("File"))?.submenu)
        let closeItem = try XCTUnwrap(fileMenu.item(withTitle: L10n.string("Close Sticky")))

        XCTAssertEqual(closeItem.keyEquivalent, "w")
        XCTAssertEqual(closeItem.target as? AppDelegate, appDelegate)
        XCTAssertEqual(closeItem.action, NSSelectorFromString("closeStickyFromMenu:"))
    }

    // MARK: - Undo / Redo

    /// Undo / Redo 必须打到编辑器自己的历史上。
    ///
    /// 以前这两个菜单项用的是 `undo:` / `redo:` —— NSUndoManager 的。
    /// 编辑器的历史在 CodeMirror 6 的网页里，两边完全不通，菜单里的
    /// Undo 按下去编辑器里的字一点没变。
    func testEditMenuUndoAndRedoRouteThroughTheAppDelegate() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let windowManager = WindowManager(store: store)
        let appDelegate = AppDelegate()

        let menu = AppDelegate.buildMainMenu(windowManager: windowManager, appDelegate: appDelegate)
        let editMenu = try XCTUnwrap(menu.item(withTitle: L10n.string("Edit"))?.submenu)

        let undo = try XCTUnwrap(editMenu.item(withTitle: L10n.string("Undo")))
        XCTAssertEqual(undo.keyEquivalent, "z")
        XCTAssertEqual(undo.target as? AppDelegate, appDelegate)
        XCTAssertEqual(undo.action, NSSelectorFromString("editUndo:"))

        let redo = try XCTUnwrap(editMenu.item(withTitle: L10n.string("Redo")))
        XCTAssertEqual(redo.keyEquivalent, "Z")
        XCTAssertEqual(redo.target as? AppDelegate, appDelegate)
        XCTAssertEqual(redo.action, NSSelectorFromString("editRedo:"))
    }

    /// 没有 appDelegate 的时候退回响应链。
    func testEditMenuFallsBackToTheResponderChainWithoutAnAppDelegate() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let windowManager = WindowManager(store: store)

        let menu = AppDelegate.buildMainMenu(windowManager: windowManager)
        let editMenu = try XCTUnwrap(menu.item(withTitle: L10n.string("Edit"))?.submenu)

        let undo = try XCTUnwrap(editMenu.item(withTitle: L10n.string("Undo")))
        XCTAssertEqual(undo.action, NSSelectorFromString("undo:"))
        XCTAssertNil(undo.target)
    }

    /// 编辑器上报的历史状态要能读出来 —— Edit 菜单靠它决定灰不灰。
    func testMarkdownEditorReadsTheHistoryStatePayload() throws {
        let state = try XCTUnwrap(MarkdownEditor.historyState(from: ["canUndo": true, "canRedo": false]))
        XCTAssertTrue(state.canUndo)
        XCTAssertFalse(state.canRedo)

        XCTAssertNil(MarkdownEditor.historyState(from: ["canUndo": true]))
        XCTAssertNil(MarkdownEditor.historyState(from: [:]))
    }

    // MARK: - Onboarding

    /// 欢迎页要教怎么建便签。
    ///
    /// 这一页以前只教选目录 —— 用户看完还是不知道怎么用这个 App。
    func testOnboardingTeachesTheNewStickyShortcut() {
        let keys = OnboardingView.shortcutHints.map(\.keys)
        XCTAssertTrue(keys.contains("⌘⇧N"), "欢迎页必须告诉用户 ⌘⇧N 能建便签")
        XCTAssertTrue(
            OnboardingView.shortcutHints.contains { $0.action == "New sticky" }
        )
    }

    /// 挑完目录要立刻记住 —— 以前只存书签但不重载，用户挑的目录要等到
    /// 下次启动才真的用上。
    func testPickingAFolderStoresTheBookmarkRightAway() throws {
        let (defaults, suite) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = SettingsStore(defaults: defaults)
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("only-stickies-onboarding-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }

        OnboardingActions.applyStorageLocation(folder, settings: settings)

        XCTAssertEqual(settings.resolveStorageBookmark()?.standardizedFileURL.path,
                       folder.standardizedFileURL.path)
    }

    /// 选"用默认位置"要把书签清掉。
    func testChoosingTheDefaultLocationClearsTheBookmark() throws {
        let (defaults, suite) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = SettingsStore(defaults: defaults)
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("only-stickies-onboarding-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        OnboardingActions.applyStorageLocation(folder, settings: settings)

        OnboardingActions.applyStorageLocation(nil, settings: settings)

        XCTAssertNil(settings.resolveStorageBookmark())
    }

    /// 引导结束就要标记完成 —— 以前要等点按钮才置位，
    /// 关掉窗口重开，欢迎页又来一遍。
    func testFinishingOnboardingMarksItAsDone() throws {
        let (defaults, suite) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = SettingsStore(defaults: defaults)

        XCTAssertFalse(settings.hasOnboarded)
        OnboardingActions.finish(settings: settings)
        XCTAssertTrue(settings.hasOnboarded)
    }

    private func makeIsolatedDefaults() throws -> (UserDefaults, String) {
        let suite = "only-stickies-tests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        return (defaults, suite)
    }

    func testEditorFontSizeVariableAlsoAppliesToCursorLayer() throws {
        let css = try String(contentsOf: try editorResourceURL(), encoding: .utf8)

        XCTAssertTrue(css.contains(".sticky-editor .cm-editor {"))
        XCTAssertTrue(css.contains(".sticky-editor .cm-cursorLayer,\n.sticky-editor .cm-cursor {"))
        XCTAssertTrue(css.contains("  font-size: var(--sticky-font-size);"))
    }

    func testMarkdownEditorOnlyOpensExpectedLinkSchemes() throws {
        XCTAssertEqual(MarkdownEditor.openableURL(from: "https://example.com")?.absoluteString,
                       "https://example.com")
        XCTAssertEqual(MarkdownEditor.openableURL(from: "http://example.com")?.absoluteString,
                       "http://example.com")
        XCTAssertEqual(MarkdownEditor.openableURL(from: "mailto:name@example.com")?.absoluteString,
                       "mailto:name@example.com")
        XCTAssertNil(MarkdownEditor.openableURL(from: "file:///Users/wudiru/test.md"))
        XCTAssertNil(MarkdownEditor.openableURL(from: "javascript:alert(1)"))
        XCTAssertNil(MarkdownEditor.openableURL(from: "not a url"))
    }

    func testPasteboardReaderFindsCopiedImageFiles() throws {
        let storage = try TestStorage()
        let imageURL = storage.url.appendingPathComponent("Copied Photo.png")
        try Data("image".utf8).write(to: imageURL)
        let pasteboard = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))
        pasteboard.clearContents()
        pasteboard.writeObjects([imageURL as NSURL])

        let assets = MarkdownEditorPasteboardReader.imageAssets(from: pasteboard)

        XCTAssertEqual(assets, [.file(imageURL)])
    }

    func testPasteboardReaderFindsCopiedPNGData() throws {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))
        pasteboard.clearContents()
        let pngData = Data("png".utf8)
        pasteboard.setData(pngData, forType: .png)

        let assets = MarkdownEditorPasteboardReader.imageAssets(from: pasteboard)

        XCTAssertEqual(assets, [.data(pngData, preferredFileName: "Pasted Image.png")])
    }

    func testMarkdownEditorDecodesPastedImageAssetPayload() throws {
        let data = Data([1, 2, 3])
        let payload = """
        {"name":"Clipboard Photo.png","mimeType":"image/png","dataURL":"data:image/png;base64,\(data.base64EncodedString())"}
        """

        let asset = MarkdownEditor.pastedImageAsset(from: payload)

        XCTAssertEqual(asset, .data(data, preferredFileName: "Clipboard Photo.png"))
    }

    func testMarkdownEditorRejectsNonImagePastePayload() throws {
        let payload = """
        {"name":"note.txt","mimeType":"text/plain","dataURL":"data:text/plain;base64,dGV4dA=="}
        """

        XCTAssertNil(MarkdownEditor.pastedImageAsset(from: payload))
    }

    func testMarkdownEditorConvertsPastedTIFFPayloadToPNGAsset() throws {
        let image = NSImage(size: NSSize(width: 1, height: 1))
        image.lockFocus()
        NSColor.black.setFill()
        NSRect(x: 0, y: 0, width: 1, height: 1).fill()
        image.unlockFocus()
        let tiffData = try XCTUnwrap(image.tiffRepresentation)
        let payload = """
        {"name":"Screenshot","mimeType":"image/tiff","dataURL":"data:image/tiff;base64,\(tiffData.base64EncodedString())"}
        """

        let asset = MarkdownEditor.pastedImageAsset(from: payload)

        guard case .data(let data, let preferredFileName) = asset else {
            return XCTFail("Expected decoded image data")
        }
        XCTAssertEqual(preferredFileName, "Screenshot.png")
        XCTAssertEqual(Array(data.prefix(8)), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    }

    /// 找到编辑器样式表。
    ///
    /// 优先读 **app bundle 里的那份**。测试宿主就是那个 App，bundle 里的
    /// editor.css 跟源码树里的是同一个文件。
    ///
    /// 以前直接读源码树的路径 —— 仓库正好在 `~/Documents` 下面，而
    /// Release 的测试宿主是**未签名**的（跑测试要关掉签名，不然注入的
    /// 测试 bundle 跟主程序 Team ID 不一致）。macOS 的 TCC 对没有签名的
    /// 进程算不出 designated requirement，于是直接拒绝读 Documents 文件夹，
    /// 测试挂在 "Operation not permitted" 上。
    private func editorResourceURL() throws -> URL {
        if let bundled = Bundle.main.url(forResource: "editor", withExtension: "css") {
            return bundled
        }
        return URL(fileURLWithPath: editorResourcePath("editor.css"))
    }

    private func editorResourcePath(_ fileName: String) -> String {
        let testFileURL = URL(fileURLWithPath: #filePath)
        return testFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("only-stickies")
            .appendingPathComponent("Editor")
            .appendingPathComponent("Resources")
            .appendingPathComponent(fileName)
            .path
    }
}
