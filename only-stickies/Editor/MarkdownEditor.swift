import AppKit
import WebKit
import os.log

protocol MarkdownEditorDelegate: AnyObject {
    func editor(_ editor: MarkdownEditor, didChangeContent content: String)
    func editorDidBecomeReady(_ editor: MarkdownEditor)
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
    private var isSourceMode = false
    private var didLoad = false
    private var backgroundCSSColor = "transparent"
    private var contextMenu: NSMenu?
    // Last body pushed to the editor via setContent. Used to dedupe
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

        // The bridge is held strongly on `self`; we also pass it to the
        // user content controller, which is supposed to retain it too.
        // The strong property dodges the well-known WKUserContentController
        // weak-reference deallocation bug.
        config.userContentController.add(messageBridge, name: "editor")
        messageBridge.onMessage = { [weak self] type, text in
            self?.handleMessage(type: type, text: text)
        }

        webView = WKWebView(frame: .zero, configuration: config)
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

    func setBackgroundColor(_ cssColor: String) {
        backgroundCSSColor = cssColor
        applyBackgroundColor()
    }

    func installContextMenu(_ menu: NSMenu) {
        contextMenu = menu
        self.menu = menu
        webView.menu = menu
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

    // MARK: - Private

    private func handleMessage(type: String, text: String?) {
        switch type {
        case "ready":
            applyBackgroundColor()
            delegate?.editorDidBecomeReady(self)
        case "change":
            if let text = text {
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

// WKScriptMessageHandler is its own class (not MarkdownEditor) so the
// web view doesn't keep a strong reference to the editor through the
// handler chain. We additionally keep `messageBridge` as a strong
// property on the editor to dodge the well-known WKUserContentController
// weak-reference deallocation bug.
private final class MessageBridge: NSObject, WKScriptMessageHandler {
    var onMessage: ((_ type: String, _ text: String?) -> Void)?

    func userContentController(_ userContentController: WKUserContentController,
                                didReceive message: WKScriptMessage) {
        guard message.name == "editor" else { return }
        guard let body = message.body as? [String: Any] else { return }
        let type = (body["type"] as? String) ?? ""
        let text = body["text"] as? String
        onMessage?(type, text)
    }
}
