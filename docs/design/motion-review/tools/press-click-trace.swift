// 复现并验证：按下工具栏图标按钮后，颜色一直变淡不恢复。
//
// ## 要回答的问题
//
// 1. 真实的点击流程里，mouseUp 到底会不会被调用？
//    不会 —— NSButton 的跟踪循环把 mouse-up 吃掉了，不转给按钮自己。
//    对照组：普通 NSView 的 mouseUp 一定会被调用。
// 2. `performClick` 会不会被调用？也不会 —— AppKit 直接发 action。
// 3. 那"点击成立"最稳的信号是什么？是 `sendAction(_:to:)`。
// 4. 点击之后 layer.opacity 必须回到 1，拖出按钮外松手也一样。
//
// 用法：
//   swiftc -O only-stickies/Windows/StickyPressableButton.swift \
//          docs/design/motion-review/tools/press-click-trace.swift -o /tmp/click-trace
//   /tmp/click-trace
import AppKit

setvbuf(stdout, nil, _IONBF, 0)

let app = NSApplication.shared
app.setActivationPolicy(.regular)

var log: [String] = []

/// 走 stderr，stdout 重定向时也不怕缓冲。
func say(_ s: String) {
    FileHandle.standardError.write(Data((s + "\n").utf8))
}

func trace(_ s: String) {
    log.append(s)
    say("   · \(s)")
}

final class TracingButton: NSButton {
    override func mouseDown(with event: NSEvent) {
        trace("mouseDown")
        super.mouseDown(with: event)
        trace("mouseDown 返回（跟踪循环结束）")
    }
    override func mouseUp(with event: NSEvent) {
        trace("mouseUp")
        super.mouseUp(with: event)
    }
    override func mouseExited(with event: NSEvent) {
        trace("mouseExited")
        super.mouseExited(with: event)
    }
    override func performClick(_ sender: Any?) {
        trace("performClick")
        super.performClick(sender)
    }
    override func sendAction(_ action: Selector?, to target: Any?) -> Bool {
        trace("sendAction")
        return super.sendAction(action, to: target)
    }
}

final class TracingView: NSView {
    override func mouseDown(with event: NSEvent) {
        trace("view.mouseDown")
        super.mouseDown(with: event)
        trace("view.mouseDown 返回")
    }
    override func mouseUp(with event: NSEvent) {
        trace("view.mouseUp")
        super.mouseUp(with: event)
    }
}

/// 记录 action 被调用时按钮的透明度。
final class OpacityProbe: NSObject {
    weak var button: StickyPressableButton?
    @objc func fire(_ sender: Any?) {
        let opacity = button?.layer?.opacity ?? -1
        say(String(format: "   · action 触发时 layer.opacity = %.3f （期望 1.000 —— 菜单不能带着半透明按钮弹出）", opacity))
    }
}

// 窗口放到屏幕可见区域里，别让事件落在屏幕外。
let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
let window = NSWindow(contentRect: NSRect(x: visible.minX + 200, y: visible.minY + 200, width: 320, height: 120),
                      styleMask: [.titled], backing: .buffered, defer: false)
window.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps: true)

/// 手动跑事件循环。
///
/// 不用 `app.run()` + Timer：那套依赖 app 能拿到前台激活，后台跑的时候
/// timer 根本不触发，探针会挂在第一轮 pump 里出不来。
func pump(_ seconds: TimeInterval) {
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
        if let event = NSApp.nextEvent(matching: .any,
                                       until: Date().addingTimeInterval(0.02),
                                       inMode: .default,
                                       dequeue: true) {
            NSApp.sendEvent(event)
        }
    }
}

// 先让 app 真正跑起来一轮，激活状态要 run 之后才作数。
say("启动")
pump(0.3)
say("app active? \(app.isActive)   窗口 key? \(window.isKeyWindow)")

let button = TracingButton(frame: NSRect(x: 20, y: 40, width: 22, height: 22))
button.bezelStyle = .texturedRounded
button.isBordered = false
button.image = NSImage(systemSymbolName: "pin", accessibilityDescription: "pin")
button.imagePosition = .imageOnly
button.setButtonType(.momentaryPushIn)

let plainView = TracingView(frame: NSRect(x: 100, y: 40, width: 60, height: 22))

// 真实实现：带按压反馈的工具栏按钮
let pressable = StickyPressableButton(frame: NSRect(x: 220, y: 40, width: 22, height: 22))
pressable.isBordered = false
pressable.image = NSImage(systemSymbolName: "paintpalette", accessibilityDescription: "palette")
pressable.imagePosition = .imageOnly
pressable.setButtonType(.momentaryPushIn)

window.contentView?.addSubview(button)
window.contentView?.addSubview(plainView)
window.contentView?.addSubview(pressable)
window.contentView?.layoutSubtreeIfNeeded()
window.displayIfNeeded()

func center(of view: NSView) -> NSPoint {
    view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
}

func makeEvent(_ type: NSEvent.EventType, at loc: NSPoint) -> NSEvent? {
    NSEvent.mouseEvent(with: type, location: loc, modifierFlags: [],
                       timestamp: ProcessInfo.processInfo.systemUptime,
                       windowNumber: window.windowNumber, context: nil,
                       eventNumber: 0, clickCount: type == .leftMouseUp ? 1 : 0,
                       pressure: type == .leftMouseUp ? 0 : 1)
}

/// 合成一次点击。
///
/// 两个事件必须 **一起投递再进 run loop**：只投递 mouseDown 的话，
/// 跟踪循环会卡在 app.run() 里面出不来（跟踪循环自己带一层 run loop，
/// 嵌套的 app.run() 停不掉）。
func click(at loc: NSPoint, upAt: NSPoint? = nil) {
    if let down = makeEvent(.leftMouseDown, at: loc) { NSApp.postEvent(down, atStart: false) }
    if let up = makeEvent(.leftMouseUp, at: upAt ?? loc) { NSApp.postEvent(up, atStart: false) }
    pump(0.4)
}

// ---- 第一轮：NSButton 回调路径 ----
say("\n== 第 1 轮 · NSButton 回调路径 ==")
log = []
click(at: center(of: button))
say("走过的回调: " + (log.isEmpty ? "（一个都没有！）" : log.joined(separator: " → ")))
let buttonLog = log

// ---- 第二轮：普通 NSView（对照组）----
say("\n== 第 2 轮 · 普通 NSView（对照组）==")
log = []
click(at: center(of: plainView))
say("走过的回调: " + (log.isEmpty ? "（一个都没有！）" : log.joined(separator: " → ")))
let viewLog = log

// ---- 第三轮：真实 StickyPressableButton 的透明度 ----
say("\n== 第 3 轮 · 真实 StickyPressableButton ==")
pressable.layer?.opacity = 1
pressable.layer?.transform = CATransform3DIdentity
log = []
click(at: center(of: pressable))
let opacityAfter = pressable.layer?.opacity ?? -1
let scaleAfter = pressable.layer?.transform.m11 ?? -1
say("走过的回调: " + (log.isEmpty ? "（一个都没有！）" : log.joined(separator: " → ")))
say(String(format: "点击后 layer.opacity = %.3f （期望 1.000）", opacityAfter))
say(String(format: "点击后 layer.scale   = %.3f （期望 1.000）", scaleAfter))
say(opacityAfter > 0.99 ? "→ ✅ 已恢复" : "→ ❌ 复现成功：透明度卡在按下值，不会恢复")

// ---- 第四轮：action 被调用时，按钮必须已经弹回 ----
say("\n== 第 4 轮 · action 看到的透明度 ==")
let probe = OpacityProbe()
probe.button = pressable
pressable.target = probe
pressable.action = #selector(OpacityProbe.fire(_:))
pressable.layer?.opacity = 1
pressable.layer?.transform = CATransform3DIdentity
click(at: center(of: pressable))
say("action 跑完后 layer.opacity = \(pressable.layer?.opacity ?? -1)")

// ---- 第五轮：兜底路径（点击没成立）----
//
// 合成事件没法模拟"按住拖出按钮外"：AppKit 判断鼠标在不在按钮上读的是
// 全局光标位置，合成事件不会移动它。所以这一轮直接验两条兜底路径：
// mouseExited（拖出）和 mouseDown 直接返回（跟踪循环结束但点击没成立）。
say("\n== 第 5 轮 · 兜底路径 ==")
pressable.layer?.opacity = 1
pressable.layer?.transform = CATransform3DIdentity
pressable.applyPressState(true)
say(String(format: "按下后 layer.opacity = %.3f （期望 0.450）", pressable.layer?.opacity ?? -1))
// mouseExited 不是 NSEvent 的合法鼠标事件类型，合成不出来；
// 这里只是把一个事件喂给 mouseExited(with:)，用 mouseMoved 顶上。
if let exited = makeEvent(.mouseMoved, at: center(of: pressable)) {
    pressable.mouseExited(with: exited)
}
say(String(format: "mouseExited 后 layer.opacity = %.3f （期望 1.000）", pressable.layer?.opacity ?? -1))
say(String(format: "mouseExited 后 layer.scale   = %.3f （期望 1.000）", pressable.layer?.transform.m11 ?? -1))

say("\n== 结论 ==")
say("NSButton  : " + buttonLog.joined(separator: " → "))
say("NSView    : " + viewLog.joined(separator: " → "))
if buttonLog.contains("mouseUp") {
    say("→ mouseUp 会被调用。")
} else {
    say("→ ❗ NSButton 的 mouseUp 不会被调用；对照组 NSView 会。")
    say("   把恢复逻辑只挂在 mouseUp 上 = 按钮永久停在按下态。")
}
if buttonLog.contains("performClick") {
    say("→ performClick 会被调用。")
} else {
    say("→ ❗ performClick 也不会被调用（AppKit 直接发 action，不走 performClick）。")
}
if buttonLog.contains("sendAction") {
    say("→ ✅ sendAction(_:to:) 是「点击成立」唯一稳定的信号。")
}
