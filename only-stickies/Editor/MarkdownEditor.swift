import WebKit
import AppKit

protocol MarkdownEditorDelegate: AnyObject {
    func editor(_ editor: MarkdownEditor, didChangeContent content: String)
    func editorDidBecomeReady(_ editor: MarkdownEditor)
}

final class MarkdownEditor: NSView, WKScriptMessageHandler, WKNavigationDelegate {
    weak var delegate: MarkdownEditorDelegate?
    let webView: WKWebView

    init() {
        let config = WKWebViewConfiguration()
        let userContent = WKUserContentController()
        config.userContentController = userContent
        self.webView = WKWebView(frame: .zero, configuration: config)
        super.init(frame: .zero)
        userContent.add(self, name: "editor")
        webView.navigationDelegate = self
        addSubview(webView)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }

    // Make the WKWebView the actual first responder (not just this container
    // NSView). Otherwise keyDown events arrive here and never reach the
    // web process where the contenteditable lives.
    override func becomeFirstResponder() -> Bool {
        NSLog("[MarkdownEditor] becomeFirstResponder -> forwarding to webView")
        let ok = window?.makeFirstResponder(webView) ?? false
        NSLog("[MarkdownEditor] makeFirstResponder(webView) = \(ok), webView.acceptsFirstResponder = \(webView.acceptsFirstResponder)")
        return ok
    }

    override func layout() {
        super.layout()
        webView.frame = bounds
    }

    // MARK: - Load

    func loadInitial() {
        if let url = Bundle.main.url(forResource: "editor", withExtension: "html") {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
    }

    // MARK: - Commands

    func setContent(_ body: String) {
        let msg: [String: Any] = ["type": "setContent", "body": body]
        webView.evaluateJavaScript("window.postMessage(\(asJSON(msg)), '*');")
    }

    func setSourceMode(_ source: Bool) {
        let msg: [String: Any] = ["type": "setSourceMode", "source": source]
        webView.evaluateJavaScript("window.postMessage(\(asJSON(msg)), '*');")
    }

    func focus() {
        webView.evaluateJavaScript("window.postMessage(\(asJSON(["type": "focus"])), '*');")
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        NSLog("[MarkdownEditor] WKWebView didFinish navigation")
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        NSLog("[MarkdownEditor] WKWebView didFail: \(error)")
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        NSLog("[MarkdownEditor] WKWebView didFailProvisionalNavigation: \(error)")
    }

    // MARK: - WKScriptMessageHandler

    func userContentController(_ controller: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard message.name == "editor",
              let dict = message.body as? [String: Any],
              let type = dict["type"] as? String else { return }

        switch type {
        case "contentChanged":
            if let body = dict["body"] as? String {
                delegate?.editor(self, didChangeContent: body)
            }
        case "ready":
            delegate?.editorDidBecomeReady(self)
        default:
            break
        }
    }

    // MARK: - Helpers

    private func asJSON(_ obj: Any) -> String {
        let data = try! JSONSerialization.data(withJSONObject: obj)
        return String(data: data, encoding: .utf8)!
    }

    deinit {
        // WKUserContentController.add(_:name:) retains self, but its teardown
        // runs after the WKWebView deallocates. Removing the handler here
        // explicitly prevents a dangling reference if the webview's content
        // process sends a message after our dealloc begins.
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "editor")
    }
}
