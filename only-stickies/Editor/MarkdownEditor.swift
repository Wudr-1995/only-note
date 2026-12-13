import AppKit
import WebKit
import os.log

protocol MarkdownEditorDelegate: AnyObject {
    func editor(_ editor: MarkdownEditor, didChangeContent content: String)
    func editorDidBecomeReady(_ editor: MarkdownEditor)
    func editor(_ editor: MarkdownEditor, didReceiveDroppedFiles urls: [URL])
    func editor(_ editor: MarkdownEditor, didReceivePastedImageAssets assets: [MarkdownEditorImageAsset])
    func editor(_ editor: MarkdownEditor, didChangeVimMode mode: StickyVimMode?)
    func editor(_ editor: MarkdownEditor, didChangeHistoryState canUndo: Bool, canRedo: Bool)
}

extension MarkdownEditorDelegate {
    /// Optional: conformers that don't care about Vim mode can ignore it.
    func editor(_ editor: MarkdownEditor, didChangeVimMode mode: StickyVimMode?) {}
    /// Optional: conformers that don't drive an undo menu can ignore it.
    func editor(_ editor: MarkdownEditor, didChangeHistoryState canUndo: Bool, canRedo: Bool) {}
}

enum MarkdownEditorImageAsset: Equatable {
    case file(URL)
    case data(Data, preferredFileName: String)
}

enum MarkdownEditorPasteboardReader {
    static func imageAssets(from pasteboard: NSPasteboard) -> [MarkdownEditorImageAsset] {
        let fileAssets = imageFileURLs(from: pasteboard).map(MarkdownEditorImageAsset.file)
        if !fileAssets.isEmpty { return fileAssets }

        if let pngData = pasteboard.data(forType: .png) {
            return [.data(pngData, preferredFileName: "Pasted Image.png")]
        }

        if let tiffData = pasteboard.data(forType: .tiff),
           let pngData = NSBitmapImageRep(data: tiffData)?
                .representation(using: .png, properties: [:]) {
            return [.data(pngData, preferredFileName: "Pasted Image.png")]
        }

        return []
    }

    private static func imageFileURLs(from pasteboard: NSPasteboard) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true
        ]
        let objects = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: options
        ) ?? []
        return objects.compactMap { object in
            let url: URL?
            if let value = object as? URL {
                url = value
            } else if let value = object as? NSURL {
                url = value as URL
            } else {
                url = nil
            }
            guard let url,
                  supportedImageExtensions.contains(url.pathExtension.lowercased()) else {
                return nil
            }
            return url
        }
    }

    private static let supportedImageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "webp", "heic"
    ]
}

private struct PastedImageAssetPayload: Decodable {
    let name: String
    let mimeType: String
    let dataURL: String
}

private let editorLogger = Logger(subsystem: "com.example.onlystickies",
                                   category: "MarkdownEditor")

// WKWebView-backed markdown editor. CodeMirror 6 lives in the web view
// and posts {type: "ready"} once it has booted, then {type: "change",
// text} on every doc change. setContent injects window.__editorSetText
// once the editor is ready. The public API surface matches the
// pre-Phase-2 NSTextView version so StickyWindowController and
// WindowManager don't change.
final class MarkdownEditor: NSView {
    weak var delegate: MarkdownEditorDelegate?

    private var webView: WKWebView!
    private let messageBridge = MessageBridge()
    private let assetSchemeHandler = AssetURLSchemeHandler()
    private var isSourceMode = false
    private(set) var vimEnabled = false
    private var didLoad = false
    /// 页面是不是已经起来（收到过 {type:"ready"}）。
    ///
    /// 页面没起来时 `window.__editorSetText` 还不存在，调用等于空转。
    /// 但去重标记不能在那时候记上 —— 否则 ready 之后真正的那次
    /// setContent 会被当成"跟上次一样"跳过，正文就永远显示不出来了。
    private(set) var isReady = false
    private var backgroundCSSColor = "transparent"
    private var contextMenu: NSMenu?
    private(set) var fontSize: Double = 13.0
    private(set) var fontFamily: NoteFontFamily = .sans
    private var assetsRootURL: URL?
    /// 编辑器自己的撤销栈里还有没有东西可撤。
    ///
    /// 由网页里的 CodeMirror 上报 —— NSUndoManager 那边什么都不知道。
    private(set) var canUndo = false
    private(set) var canRedo = false
    // Latest body sent to or reported by the editor. Used to dedupe
    // identical calls (the file watcher can fire many events for one
    // save, and iCloud's `bird` re-touches the file after we write it
    // — both paths eventually call setContent with the same string).
    // Skipping the JS dispatch here is the fix for the setContent
    // feedback loop that was clobbering in-flight typing.
    private var lastSetContentBody: String?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupWebView()
    }

    convenience init() {
        self.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupWebView() {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.setURLSchemeHandler(assetSchemeHandler, forURLScheme: "only-stickies-asset")

        // The bridge is held strongly on `self`; we also pass it to the
        // user content controller, which is supposed to retain it too.
        // The strong property dodges the well-known WKUserContentController
        // weak-reference deallocation bug.
        config.userContentController.add(messageBridge, name: "editor")
        messageBridge.onMessage = { [weak self] type, text, payload in
            self?.handleMessage(type: type, text: text, payload: payload)
        }

        let droppingWebView = AssetDroppingWebView(frame: .zero, configuration: config)
        droppingWebView.assetDropDelegate = self
        droppingWebView.registerForDraggedTypes([.fileURL])
        webView = droppingWebView
        webView.autoresizingMask = [.width, .height]
        addSubview(webView)
    }

    override var acceptsFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool {
        return window?.makeFirstResponder(webView) ?? false
    }

    override func layout() {
        super.layout()
        webView.frame = bounds
    }

    // MARK: - Public API

    // Triggers the page load. The editor signals readiness via the
    // {type: "ready"} message, at which point we forward
    // editorDidBecomeReady to the delegate — StickyWindowController
    // then pushes the stored content via setContent.
    func loadInitial() {
        guard !didLoad else { return }
        didLoad = true
        loadEditor()
    }

    func setContent(_ body: String) {
        // Dedupe. The file watcher + iCloud's `bird` re-touch can
        // fire many events for the same on-disk body; calling
        // setContent on every one resets the editor and clobbers
        // the user's in-flight typing. Comparing the incoming
        // body to the last one we sent skips the no-op dispatch.
        if body == lastSetContentBody {
            editorLogger.log("setContent: deduped (same as last, len=\(body.count, privacy: .public))")
            return
        }
        // 页面还没起来 —— 这次调用等于空转。
        //
        // 别把去重标记记上：ready 之后真正的那次 setContent 会被
        // 当成"跟上次一样"跳过，正文就再也推不进编辑器了。
        guard isReady else {
            editorLogger.log("setContent: skipped (editor not ready, len=\(body.count, privacy: .public))")
            return
        }
        lastSetContentBody = body
        editorLogger.log("setContent: len=\(body.count, privacy: .public) preview=\(body.prefix(40).description, privacy: .public)")
        // JSON-encode the body so any quotes, backslashes, newlines, or
        // unicode end up as a syntactically valid JS string literal.
        let json: String
        do {
            let data = try JSONSerialization.data(withJSONObject: body,
                                                   options: [.fragmentsAllowed])
            guard let str = String(data: data, encoding: .utf8) else {
                editorLogger.error("Failed to decode JSON for setContent")
                return
            }
            json = str
        } catch {
            editorLogger.error("Failed to JSON-encode setContent body: \(error.localizedDescription, privacy: .public)")
            return
        }
        webView.evaluateJavaScript("window.__editorSetText(\(json))",
                                   completionHandler: nil)
    }

    // Toggle between source and preview. In source mode the editor
    // would show raw markdown (no decorations); in preview mode the
    // @lezer/markdown live preview decorations hide the syntax and
    // style the visible text.
    //
    // The JS side reconfigures CodeMirror so source mode disables
    // live-preview decorations while preserving the same document.
    func setSourceMode(_ source: Bool) {
        isSourceMode = source
        webView.evaluateJavaScript("window.__editorSetSourceMode(\(source ? "true" : "false"))",
                                   completionHandler: nil)
    }

    func setVimEnabled(_ enabled: Bool) {
        vimEnabled = enabled
        webView.evaluateJavaScript("window.__editorSetVimEnabled(\(enabled ? "true" : "false"))",
                                   completionHandler: nil)
    }

    func setBackgroundColor(_ cssColor: String) {
        backgroundCSSColor = cssColor
        applyBackgroundColor()
    }

    func setFontSize(_ size: Double) {
        fontSize = size
        applyFontSize()
    }

    func setFontFamily(_ family: NoteFontFamily) {
        fontFamily = family
        applyFontFamily()
    }

    func setAssetsRootURL(_ url: URL) {
        assetsRootURL = url
        assetSchemeHandler.assetsRootURL = url
        applyAssetsRootURL()
    }

    func insertMarkdown(_ markdown: String) {
        let json: String
        do {
            let data = try JSONSerialization.data(withJSONObject: markdown,
                                                   options: [.fragmentsAllowed])
            guard let str = String(data: data, encoding: .utf8) else {
                editorLogger.error("Failed to decode JSON for insertMarkdown")
                return
            }
            json = str
        } catch {
            editorLogger.error("Failed to JSON-encode insertMarkdown: \(error.localizedDescription, privacy: .public)")
            return
        }
        webView.evaluateJavaScript("window.__editorInsertMarkdown?.(\(json))",
                                   completionHandler: nil)
    }

    func installContextMenu(_ menu: NSMenu) {
        contextMenu = menu
        self.menu = menu
        webView.menu = menu
    }

    static func openableURL(from text: String?) -> URL? {
        guard
            let text = text?.trimmingCharacters(in: .whitespacesAndNewlines),
            let url = URL(string: text),
            let scheme = url.scheme?.lowercased(),
            ["http", "https", "mailto"].contains(scheme)
        else {
            return nil
        }
        return url
    }

    /// Maps the `mode` field of a `vimMode` message onto a sticky mode.
    /// Anything that isn't a known mode (including a null, which the editor
    /// sends when Vim is switched off) means "no mode".
    static func vimMode(from raw: Any?) -> StickyVimMode? {
        guard let text = raw as? String else { return nil }
        return StickyVimMode(rawValue: text)
    }

    /// Reads a `historyState` message: does the editor have anything to
    /// undo / redo?
    ///
    /// The native Edit menu greys its Undo/Redo items out based on this —
    /// NSUndoManager has no idea the editor keeps its own history.
    static func historyState(from payload: [String: Any]) -> (canUndo: Bool, canRedo: Bool)? {
        guard let canUndo = payload["canUndo"] as? Bool,
              let canRedo = payload["canRedo"] as? Bool else {
            return nil
        }
        return (canUndo, canRedo)
    }

    static func pastedImageAsset(from text: String?) -> MarkdownEditorImageAsset? {
        guard
            let text,
            let payloadData = text.data(using: .utf8),
            let payload = try? JSONDecoder().decode(PastedImageAssetPayload.self, from: payloadData),
            payload.mimeType.lowercased().hasPrefix("image/"),
            let commaIndex = payload.dataURL.firstIndex(of: ",")
        else {
            return nil
        }

        let header = payload.dataURL[..<commaIndex].lowercased()
        guard header.hasPrefix("data:image/"), header.contains(";base64") else {
            return nil
        }

        let base64 = String(payload.dataURL[payload.dataURL.index(after: commaIndex)...])
        guard let decodedData = Data(base64Encoded: base64),
              let imageData = normalizedImageData(decodedData, mimeType: payload.mimeType) else {
            return nil
        }

        return .data(imageData, preferredFileName: imageFileName(
            payload.name,
            mimeType: payload.mimeType
        ))
    }

    private static func normalizedImageData(_ data: Data, mimeType: String) -> Data? {
        if mimeType.lowercased() == "image/tiff" {
            return NSBitmapImageRep(data: data)?
                .representation(using: .png, properties: [:])
        }
        return data
    }

    private static func imageFileName(_ name: String, mimeType: String) -> String {
        let fallbackStem = "Pasted Image"
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let safeName = URL(fileURLWithPath: trimmed.isEmpty ? fallbackStem : trimmed).lastPathComponent
        let existingExtension = URL(fileURLWithPath: safeName).pathExtension
        if !existingExtension.isEmpty {
            return safeName
        }

        let ext = imageFileExtension(for: mimeType) ?? "png"
        return "\(safeName).\(ext)"
    }

    private static func imageFileExtension(for mimeType: String) -> String? {
        switch mimeType.lowercased() {
        case "image/png":
            return "png"
        case "image/jpeg", "image/jpg":
            return "jpg"
        case "image/gif":
            return "gif"
        case "image/webp":
            return "webp"
        case "image/heic":
            return "heic"
        case "image/tiff":
            return "png"
        default:
            return nil
        }
    }

    func focus() {
        // Hand focus to the WKWebView, then explicitly focus the
        // contentEditable inside it. WKWebView's first-responder
        // status does not auto-propagate to inner elements, so the
        // caret would otherwise be invisible (CM6 keeps a valid
        // selection, but contentDOM is not the active element).
        window?.makeFirstResponder(webView)
        webView.evaluateJavaScript("window.__editorView?.contentDOM?.focus()",
                                   completionHandler: nil)
    }

    // MARK: - Undo / redo

    /// 撤一步 —— 走的是编辑器自己的历史。
    ///
    /// CodeMirror 6 的 history 活在网页里，NSUndoManager 看不到它。
    /// Edit 菜单的 Undo 以前打的是 NSUndoManager，结果按下去编辑器里的
    /// 字一点没变 —— 两套历史彻底脱节。
    func undo() {
        webView.evaluateJavaScript("window.__editorUndo?.()", completionHandler: nil)
    }

    func redo() {
        webView.evaluateJavaScript("window.__editorRedo?.()", completionHandler: nil)
    }

    // MARK: - Private

    private func handleMessage(type: String, text: String?, payload: [String: Any]) {
        switch type {
        case "ready":
            lastSetContentBody = nil
            isReady = true
            applyBackgroundColor()
            applyFontSize()
            applyFontFamily()
            applyAssetsRootURL()
            delegate?.editorDidBecomeReady(self)
            webView.evaluateJavaScript("window.__editorSetSourceMode(\(isSourceMode ? "true" : "false")); window.__editorSetVimEnabled(\(vimEnabled ? "true" : "false"))",
                                       completionHandler: nil)
        case "change":
            if let text = text {
                // 用户改过后，外部恢复到上一次加载的内容也必须刷新编辑器。
                lastSetContentBody = text
                delegate?.editor(self, didChangeContent: text)
            }
        case "log":
            // JS console messages from the editor — surfaced to the
            // os.Logger so they show up in Console.app / `log stream`.
            // Helpful for debugging the ViewPlugin on real devices.
            editorLogger.log("JS: \(text ?? "", privacy: .public)")
        case "error":
            editorLogger.error("JS error: \(text ?? "", privacy: .public)")
        case "contextMenu":
            showContextMenu(requestJSON: text)
        case "vimMode":
            // The editor reports the current Vim mode so the sticky can
            // show it in the toolbar chip. A null mode means Vim is off.
            delegate?.editor(self, didChangeVimMode: Self.vimMode(from: payload["mode"]))
        case "historyState":
            // 编辑器自己的撤销栈深度。Edit 菜单靠它决定 Undo/Redo 灰不灰。
            guard let (canUndo, canRedo) = Self.historyState(from: payload) else { break }
            guard canUndo != self.canUndo || canRedo != self.canRedo else { break }
            self.canUndo = canUndo
            self.canRedo = canRedo
            delegate?.editor(self, didChangeHistoryState: canUndo, canRedo: canRedo)
        case "openURL":
            if let url = Self.openableURL(from: text) {
                NSWorkspace.shared.open(url)
            } else {
                editorLogger.warning("Blocked unsupported link URL: \(text ?? "", privacy: .public)")
            }
        case "pasteImageAsset":
            if let asset = Self.pastedImageAsset(from: text) {
                delegate?.editor(self, didReceivePastedImageAssets: [asset])
            } else {
                editorLogger.warning("Ignored invalid pasted image asset payload")
            }
        default:
            editorLogger.warning("Unknown editor message type: \(type, privacy: .public)")
        }
    }

    private func loadEditor() {
        let bundle = Bundle.main
        // Try the subdirectory path first; in practice the bundle is
        // flattened and the fallback wins.
        let htmlURL = bundle.url(forResource: "editor",
                                 withExtension: "html",
                                 subdirectory: "Editor/Resources")
            ?? bundle.url(forResource: "editor", withExtension: "html")

        guard let htmlURL else {
            editorLogger.error("editor.html not found in main bundle")
            return
        }

        let resourcesDir = htmlURL.deletingLastPathComponent()
        webView.loadFileURL(htmlURL, allowingReadAccessTo: resourcesDir)
    }

    private func applyBackgroundColor() {
        guard didLoad else { return }
        let json: String
        do {
            let data = try JSONSerialization.data(withJSONObject: backgroundCSSColor,
                                                   options: [.fragmentsAllowed])
            guard let str = String(data: data, encoding: .utf8) else {
                editorLogger.error("Failed to decode JSON for background color")
                return
            }
            json = str
        } catch {
            editorLogger.error("Failed to JSON-encode background color: \(error.localizedDescription, privacy: .public)")
            return
        }
        webView.evaluateJavaScript("window.__editorSetBackgroundColor?.(\(json))",
                                   completionHandler: nil)
    }

    private func applyFontSize() {
        guard didLoad else { return }
        webView.evaluateJavaScript("window.__editorSetFontSize?.(\(fontSize))",
                                   completionHandler: nil)
    }

    private func applyFontFamily() {
        guard didLoad else { return }
        let json: String
        do {
            let data = try JSONSerialization.data(withJSONObject: fontFamily.rawValue,
                                                   options: [.fragmentsAllowed])
            guard let str = String(data: data, encoding: .utf8) else {
                editorLogger.error("Failed to decode JSON for font family")
                return
            }
            json = str
        } catch {
            editorLogger.error("Failed to JSON-encode font family: \(error.localizedDescription, privacy: .public)")
            return
        }
        webView.evaluateJavaScript("window.__editorSetFontFamily?.(\(json))",
                                   completionHandler: nil)
    }

    private func applyAssetsRootURL() {
        guard didLoad, let assetsRootURL else { return }
        assetSchemeHandler.assetsRootURL = assetsRootURL
        let text = "only-stickies-asset://assets/"
        let json: String
        do {
            let data = try JSONSerialization.data(withJSONObject: text,
                                                   options: [.fragmentsAllowed])
            guard let str = String(data: data, encoding: .utf8) else {
                editorLogger.error("Failed to decode JSON for assets root")
                return
            }
            json = str
        } catch {
            editorLogger.error("Failed to JSON-encode assets root: \(error.localizedDescription, privacy: .public)")
            return
        }
        webView.evaluateJavaScript("window.__editorSetAssetsRootURL?.(\(json))",
                                   completionHandler: nil)
    }

    private func showContextMenu(requestJSON: String?) {
        guard let contextMenu else { return }
        let point = contextMenuPoint(from: requestJSON)
        contextMenu.popUp(positioning: nil, at: point, in: webView)
    }

    private func contextMenuPoint(from requestJSON: String?) -> NSPoint {
        guard
            let requestJSON,
            let data = requestJSON.data(using: .utf8),
            let request = try? JSONDecoder().decode(ContextMenuRequest.self, from: data)
        else {
            return NSPoint(x: webView.bounds.midX, y: webView.bounds.midY)
        }
        return NSPoint(x: request.x, y: webView.bounds.height - request.y)
    }

    private struct ContextMenuRequest: Decodable {
        let x: CGFloat
        let y: CGFloat
    }
}

extension MarkdownEditor: AssetDroppingWebViewDelegate {
    fileprivate func webView(_ webView: AssetDroppingWebView, didDropFileURLs urls: [URL]) {
        delegate?.editor(self, didReceiveDroppedFiles: urls)
    }

    fileprivate func webView(_ webView: AssetDroppingWebView, didPasteImageAssets assets: [MarkdownEditorImageAsset]) {
        delegate?.editor(self, didReceivePastedImageAssets: assets)
    }
}

fileprivate protocol AssetDroppingWebViewDelegate: AnyObject {
    func webView(_ webView: AssetDroppingWebView, didDropFileURLs urls: [URL])
    func webView(_ webView: AssetDroppingWebView, didPasteImageAssets assets: [MarkdownEditorImageAsset])
}

fileprivate final class AssetDroppingWebView: WKWebView {
    weak var assetDropDelegate: AssetDroppingWebViewDelegate?

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        droppedFileURLs(from: sender).isEmpty ? [] : .copy
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        !droppedFileURLs(from: sender).isEmpty
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = droppedFileURLs(from: sender)
        guard !urls.isEmpty else { return false }
        assetDropDelegate?.webView(self, didDropFileURLs: urls)
        return true
    }

    private func droppedFileURLs(from sender: NSDraggingInfo) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true
        ]
        let objects = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: options
        ) ?? []
        return objects.compactMap { object in
            if let url = object as? URL { return url }
            if let url = object as? NSURL { return url as URL }
            return nil
        }
    }
}

private final class AssetURLSchemeHandler: NSObject, WKURLSchemeHandler {
    var assetsRootURL: URL?

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard
            let url = urlSchemeTask.request.url,
            let fileURL = fileURL(for: url)
        else {
            urlSchemeTask.didFailWithError(AssetURLSchemeError.invalidURL)
            return
        }

        do {
            let data = try Data(contentsOf: fileURL)
            let response = URLResponse(
                url: url,
                mimeType: mimeType(for: fileURL.pathExtension),
                expectedContentLength: data.count,
                textEncodingName: nil
            )
            urlSchemeTask.didReceive(response)
            urlSchemeTask.didReceive(data)
            urlSchemeTask.didFinish()
        } catch {
            urlSchemeTask.didFailWithError(error)
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}

    private func fileURL(for url: URL) -> URL? {
        guard let assetsRootURL else { return nil }
        let components = url.pathComponents.filter { component in
            component != "/" && component != "." && component != ".."
        }
        guard !components.isEmpty else { return nil }
        return components.reduce(assetsRootURL) { partial, component in
            partial.appendingPathComponent(component)
        }
    }

    private func mimeType(for ext: String) -> String {
        switch ext.lowercased() {
        case "png":
            return "image/png"
        case "jpg", "jpeg":
            return "image/jpeg"
        case "gif":
            return "image/gif"
        case "webp":
            return "image/webp"
        case "heic":
            return "image/heic"
        default:
            return "application/octet-stream"
        }
    }
}

private enum AssetURLSchemeError: Error {
    case invalidURL
}

// WKScriptMessageHandler is its own class (not MarkdownEditor) so the
// web view doesn't keep a strong reference to the editor through the
// handler chain. We additionally keep `messageBridge` as a strong
// property on the editor to dodge the well-known WKUserContentController
// weak-reference deallocation bug.
private final class MessageBridge: NSObject, WKScriptMessageHandler {
    var onMessage: ((_ type: String, _ text: String?, _ payload: [String: Any]) -> Void)?

    func userContentController(_ userContentController: WKUserContentController,
                                didReceive message: WKScriptMessage) {
        guard message.name == "editor" else { return }
        guard let body = message.body as? [String: Any] else { return }
        let type = (body["type"] as? String) ?? ""
        let text = body["text"] as? String
        onMessage?(type, text, body)
    }
}
