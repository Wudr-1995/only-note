// 离线渲染编辑器，量暗色模式下的正文颜色。
//
// 纸面永远是浅色粉彩（7 色固定），正文颜色用的是 -apple-system-label
// —— 系统暗色下它解析成白色，也就是白字压浅色纸。
//
// 用法：
//   mkdir -p /tmp/darkprobe && cp docs/design/motion-review/tools/editor-dark-probe.swift /tmp/darkprobe/main.swift
//   swiftc -O /tmp/darkprobe/main.swift -o /tmp/editor-dark-probe
//   /tmp/editor-dark-probe
import AppKit
import WebKit

setvbuf(stdout, nil, _IONBF, 0)
func say(_ s: String) { FileHandle.standardError.write(Data((s + "\n").utf8)) }

let resources = URL(fileURLWithPath: "only-stickies/Editor/Resources")
let htmlURL = resources.appendingPathComponent("editor.html")

let config = WKWebViewConfiguration()
config.defaultWebpagePreferences.allowsContentJavaScript = true
let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 454, height: 500), configuration: config)

let window = NSWindow(contentRect: webView.frame,
                      styleMask: [.borderless], backing: .buffered, defer: false)
let appearance = NSAppearance(named: .darkAqua)
window.appearance = appearance
webView.appearance = appearance
window.contentView = webView
window.setFrameOrigin(NSPoint(x: 10000, y: 10000))
window.orderFront(nil)

final class Delegate: NSObject, WKNavigationDelegate {
    var onFinish: () -> Void = {}
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { onFinish() }
}
let delegate = Delegate()
webView.navigationDelegate = delegate

func evaluate(_ script: String, timeout: TimeInterval = 10) -> String {
    var out = ""
    let sem = DispatchSemaphore(value: 0)
    webView.evaluateJavaScript(script) { value, error in
        if let error {
            out = "ERROR: \(error)"
        } else {
            out = value as? String ?? "nil"
        }
        sem.signal()
    }
    let deadline = Date().addingTimeInterval(timeout)
    while sem.wait(timeout: .now() + 0.1) == .timedOut && Date() < deadline {
        RunLoop.current.run(until: Date().addingTimeInterval(0.02))
    }
    return out
}

let loaded = DispatchSemaphore(value: 0)
delegate.onFinish = { loaded.signal() }
webView.loadFileURL(htmlURL, allowingReadAccessTo: resources)
let deadline = Date().addingTimeInterval(15)
while loaded.wait(timeout: .now() + 0.2) == .timedOut && Date() < deadline {
    RunLoop.current.run(until: Date().addingTimeInterval(0.02))
}
RunLoop.current.run(until: Date().addingTimeInterval(1.0))

// 填正文 + 设纸色（跟 App 里 setBackgroundColor / setText 是同一条路）。
_ = evaluate("""
window.__editorSetBackgroundColor('#C2E0FF');
window.__editorSetText('# Hello\\n\\nbody text here');
'ok'
""")
RunLoop.current.run(until: Date().addingTimeInterval(0.8))

let colors = evaluate("""
(() => {
  const content = document.querySelector('.cm-content');
  const cc = content ? getComputedStyle(content) : null;
  return JSON.stringify({
    prefersDark: matchMedia('(prefers-color-scheme: dark)').matches,
    bodyColor: getComputedStyle(document.body).color,
    contentColor: cc ? cc.color : null,
    paperVar: getComputedStyle(document.documentElement).getPropertyValue('--sticky-background'),
    text: content ? content.innerText.slice(0, 40) : null
  });
})()
""")
say("暗色实测：")
say(colors)

if let rep = webView.bitmapImageRepForCachingDisplay(in: webView.bounds) {
    webView.cacheDisplay(in: webView.bounds, to: rep)
    let out = URL(fileURLWithPath: "/tmp/editor-dark.png")
    try? rep.representation(using: .png, properties: [:])?.write(to: out)
    say("已落盘: \(out.path)")
}
