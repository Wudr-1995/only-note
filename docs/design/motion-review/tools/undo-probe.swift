// 探针：菜单栏的 Undo/Redo 对 WKWebView 里的内容到底有没有用？
//
// 背景：AppDelegate 的 Edit 菜单里 Undo 的 action 是 `undo:`，
// 走的是 NSUndoManager 响应链。CodeMirror 6 的历史是它自己的 history() 扩展，
// 跟原生 undo manager 没有桥。WKWebView 会不会把网页的撤销栈桥到 NSUndoManager，
// 决定了这条菜单是不是摆设。
//
// 用法：swiftc -O tools/undo-probe.swift -o /tmp/undo-probe && /tmp/undo-probe
import AppKit
import WebKit

setvbuf(stdout, nil, _IONBF, 0)
func say(_ s: String) { FileHandle.standardError.write(Data((s + "\n").utf8)) }

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

final class Delegate: NSObject, WKNavigationDelegate {
    var onReady: (() -> Void)?

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        onReady?()
    }
}

let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 500, height: 300))
let delegate = Delegate()
webView.navigationDelegate = delegate

let window = NSWindow(contentRect: webView.frame, styleMask: [.borderless],
                      backing: .buffered, defer: false)
window.contentView = webView
window.setFrameOrigin(NSPoint(x: 10000, y: 10000))
window.orderFront(nil)

let html = """
<html><body>
<div id="ed" contenteditable="true" style="font:14px system-ui">hello</div>
</body></html>
"""

delegate.onReady = {
    // 模拟一次输入：改内容并派发 input 事件（等效于用户打字）。
    // 用 execCommand('insertText') —— 这是真正走浏览器编辑命令的插入，
    // 才会进浏览器的撤销栈。直接改 textContent 不会记撤销。
    webView.evaluateJavaScript("""
    (function () {
        const el = document.getElementById('ed');
        el.focus();
        document.execCommand('selectAll', false, null);
        document.execCommand('insertText', false, 'hello world');
        return el.textContent;
    })()
    """) { value, error in
        say("输入后 DOM 内容: \(String(describing: value))  error: \(error.map { "\($0)" } ?? "无")")

        // 原生 undo manager 有东西吗？
        let canUndo = webView.undoManager?.canUndo ?? false
        let canRedo = webView.undoManager?.canRedo ?? false
        say("webView.undoManager.canUndo = \(canUndo)")
        say("webView.undoManager.canRedo = \(canRedo)")

        // 响应链上的 undo: 会走到谁？
        let target = webView.responds(to: Selector(("undo:")))
        say("webView 响应 undo: = \(target)")

        // 直接试一次原生 undo，看内容会不会变回去。
        webView.undoManager?.undo()
        webView.evaluateJavaScript("document.getElementById('ed').textContent") { after, _ in
            let text = String(describing: after)
            say("原生 undo 之后 DOM 内容: \(text)")
            say(text == "hello" ? "→ 原生 undo 有效（网页撤销栈桥到了 NSUndoManager）"
                                : "→ 原生 undo 无效（NSUndoManager 是空的）")
            exit(0)
        }
    }
}

webView.loadHTMLString(html, baseURL: nil)

RunLoop.current.run(until: Date().addingTimeInterval(12))
say("探针超时")
exit(1)
