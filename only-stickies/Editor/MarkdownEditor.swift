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

    // Toggle between source and preview. Phase 2 doesn't differentiate
    // the two — the editor always shows the raw markdown source. We
    // remember the flag so the Cmd+E handler in StickyWindowController
    // keeps working and Phase 3 can build on it.
    func setSourceMode(_ source: Bool) {
        isSourceMode = source
    }

    func focus() {
        window?.makeFirstResponder(webView)
    }

    // MARK: - Private

    private func handleMessage(type: String, text: String?) {
        switch type {
        case "ready":
            delegate?.editorDidBecomeReady(self)
        case "change":
            if let text = text {
                delegate?.editor(self, didChangeContent: text)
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
