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
        let editMenu = try XCTUnwrap(menu.item(withTitle: "Edit")?.submenu)

        let cut = try XCTUnwrap(editMenu.item(withTitle: "Cut"))
        XCTAssertEqual(cut.action, #selector(NSText.cut(_:)))
        XCTAssertEqual(cut.keyEquivalent, "x")
        XCTAssertNil(cut.target)

        let copy = try XCTUnwrap(editMenu.item(withTitle: "Copy"))
        XCTAssertEqual(copy.action, #selector(NSText.copy(_:)))
        XCTAssertEqual(copy.keyEquivalent, "c")
        XCTAssertNil(copy.target)

        let paste = try XCTUnwrap(editMenu.item(withTitle: "Paste"))
        XCTAssertEqual(paste.action, #selector(NSText.paste(_:)))
        XCTAssertEqual(paste.keyEquivalent, "v")
        XCTAssertNil(paste.target)

        let selectAll = try XCTUnwrap(editMenu.item(withTitle: "Select All"))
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
        let fileMenu = try XCTUnwrap(menu.item(withTitle: "File")?.submenu)
        let closeItem = try XCTUnwrap(fileMenu.item(withTitle: "Close Sticky"))

        XCTAssertEqual(closeItem.keyEquivalent, "w")
        XCTAssertEqual(closeItem.target as? AppDelegate, appDelegate)
        XCTAssertEqual(closeItem.action, NSSelectorFromString("closeStickyFromMenu:"))
    }

    func testEditorFontSizeVariableAlsoAppliesToCursorLayer() throws {
        let css = try String(contentsOfFile: editorResourcePath("editor.css"), encoding: .utf8)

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
