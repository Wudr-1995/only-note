// 探针：borderless 图标按钮（pin/color/font/more）按下去到底有没有视觉反馈？
//
// 两条独立测法，任何一条有效就能定性：
//   测法 A —— NSCell.highlight(_:withFrame:in:)：AppKit 按下时走的就是这条绘制路径。
//   测法 B —— NSApp.postEvent + 真实事件循环：在鼠标按下的那一帧抓像素。
//
// 背景：makeToolbarButton 设的是 bezelStyle = .texturedRounded + isBordered = false，
// 没有 tracking area、没有 hover 处理、没有自己画任何按压态。
import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.regular)

let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 120),
                      styleMask: [.titled], backing: .buffered, defer: false)
window.title = ""
window.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps: true)

func makeIconButton(_ symbol: String) -> NSButton {
    let b = NSButton(frame: NSRect(x: 0, y: 0, width: 22, height: 22))
    b.bezelStyle = .texturedRounded
    b.isBordered = false
    b.image = NSImage(systemSymbolName: symbol, accessibilityDescription: symbol)
    b.imagePosition = .imageOnly
    b.setButtonType(.momentaryPushIn)
    b.contentTintColor = .labelColor
    return b
}

let symbols = ["pin", "paintpalette", "textformat", "ellipsis"]
var buttons: [NSButton] = []
for (i, s) in symbols.enumerated() {
    let b = makeIconButton(s)
    b.frame = NSRect(x: 20 + i * 40, y: 40, width: 22, height: 22)
    window.contentView?.addSubview(b)
    buttons.append(b)
}
window.contentView?.layoutSubtreeIfNeeded()
window.displayIfNeeded()

/// 抓 contentView 实际像素（2 倍像素密度，逻辑尺寸不变）。
func snapshot(_ view: NSView) -> NSBitmapImageRep {
    let scale = 2
    let w = Int(view.bounds.width), h = Int(view.bounds.height)
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w * scale,
                                     pixelsHigh: h * scale, bitsPerSample: 8, samplesPerPixel: 4,
                                     hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
    else { return NSBitmapImageRep() }
    rep.size = view.bounds.size
    view.cacheDisplay(in: view.bounds, to: rep)
    return rep
}

func diffCount(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> (changed: Int, total: Int, maxDelta: CGFloat) {
    var changed = 0
    var maxDelta: CGFloat = 0
    let total = a.pixelsWide * a.pixelsHigh
    for y in 0..<a.pixelsHigh {
        for x in 0..<a.pixelsWide {
            if let c1 = a.colorAt(x: x, y: y), let c2 = b.colorAt(x: x, y: y) {
                let d = max(abs(c1.redComponent - c2.redComponent),
                            max(abs(c1.greenComponent - c2.greenComponent),
                                abs(c1.blueComponent - c2.blueComponent)))
                if d > 0.004 { changed += 1 }
                if d > maxDelta { maxDelta = d }
            }
        }
    }
    return (changed, total, maxDelta)
}

guard let content = window.contentView, let pin = buttons.first else { exit(1) }

// ---------- 测法 A ----------
print("== 测法 A：NSCell.highlight(_:withFrame:in:) ==\n")
let idle = snapshot(content)
if let cell = pin.cell as? NSButtonCell {
    cell.highlight(true, withFrame: pin.bounds, in: pin)
    pin.needsDisplay = true
    pin.displayIfNeeded()
    window.displayIfNeeded()
    let pressed = snapshot(content)
    let d = diffCount(idle, pressed)
    print("idle → cell.highlight(true) 差异像素 \(d.changed)/\(d.total)，最大分量差 \(String(format: "%.3f", Double(d.maxDelta)))")
    print("→ \(d.changed == 0 ? "没有任何按压表现" : "有按压表现")")
    cell.highlight(false, withFrame: pin.bounds, in: pin)
    pin.needsDisplay = true
    pin.displayIfNeeded()
} else {
    print("拿不到 NSButtonCell")
}
print("")

// ---------- 对照组：同样的图标，但 isBordered = true ----------
// 没有对照组就无法区分"这个按钮没有按压反馈"和"我的测法测不出来"。
print("== 对照组：同样的 SF Symbol，但 isBordered = true ==\n")
do {
    let bordered = NSButton(frame: NSRect(x: 0, y: 0, width: 22, height: 22))
    bordered.bezelStyle = .texturedRounded
    bordered.isBordered = true
    bordered.image = NSImage(systemSymbolName: "pin", accessibilityDescription: "pin")
    bordered.imagePosition = .imageOnly
    bordered.setButtonType(.momentaryPushIn)
    bordered.contentTintColor = .labelColor
    bordered.frame = NSRect(x: 200, y: 40, width: 22, height: 22)
    content.addSubview(bordered)
    content.layoutSubtreeIfNeeded()
    window.displayIfNeeded()

    let before = snapshot(content)
    if let cell = bordered.cell as? NSButtonCell {
        cell.highlight(true, withFrame: bordered.bounds, in: bordered)
        bordered.needsDisplay = true
        bordered.displayIfNeeded()
        window.displayIfNeeded()
        let after = snapshot(content)
        let d = diffCount(before, after)
        print("对照组 idle → cell.highlight(true) 差异像素 \(d.changed)/\(d.total)，最大分量差 \(String(format: "%.3f", Double(d.maxDelta)))")
        print("→ \(d.changed == 0 ? "对照组也没有变化：说明测法本身不灵敏 ⚠️" : "对照组有变化：测法灵敏，所以 borderless 那个 0 差异是真的没有反馈 ✅")")
        cell.highlight(false, withFrame: bordered.bounds, in: bordered)
    }
}
print("")

// ---------- 测法 B ----------
print("== 测法 B：NSApp.postEvent 真实事件循环 ==\n")
let loc = pin.convert(NSPoint(x: pin.bounds.midX, y: pin.bounds.midY), to: nil)
print("pin 中心（窗口坐标）\(loc)")

var pressedShot: NSBitmapImageRep?
var idleShot2 = snapshot(content)

func makeEvent(_ type: NSEvent.EventType) -> NSEvent? {
    NSEvent.mouseEvent(with: type, location: loc, modifierFlags: [],
                       timestamp: ProcessInfo.processInfo.systemUptime,
                       windowNumber: window.windowNumber, context: nil,
                       eventNumber: 0, clickCount: type == .leftMouseUp ? 1 : 0,
                       pressure: type == .leftMouseUp ? 0 : 1)
}

// 鼠标移过去
if let move = makeEvent(.mouseMoved) { NSApp.postEvent(move, atStart: false) }
RunLoop.current.run(until: Date().addingTimeInterval(0.15))
window.displayIfNeeded()

// 按下，并在按住期间抓一帧
var timer: Timer?
timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: false) { _ in
    window.displayIfNeeded()
    pressedShot = snapshot(content)
}
if let down = makeEvent(.leftMouseDown) { NSApp.postEvent(down, atStart: false) }
RunLoop.current.run(until: Date().addingTimeInterval(0.25))
timer?.invalidate()

if let up = makeEvent(.leftMouseUp) { NSApp.postEvent(up, atStart: false) }
RunLoop.current.run(until: Date().addingTimeInterval(0.15))
window.displayIfNeeded()

if let pressedShot {
    let d = diffCount(idleShot2, pressedShot)
    print("idle → 按住中 差异像素 \(d.changed)/\(d.total)，最大分量差 \(String(format: "%.3f", Double(d.maxDelta)))")
    print("→ \(d.changed == 0 ? "按住期间没有任何像素变化" : "按住期间有像素变化")")
    let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/tmp"
    try? pressedShot.representation(using: .png, properties: [:])!
        .write(to: URL(fileURLWithPath: "\(out)/btn-pressed-real.png"))
    try? idleShot2.representation(using: .png, properties: [:])!
        .write(to: URL(fileURLWithPath: "\(out)/btn-idle-real.png"))
} else {
    print("没抓到按住中的帧")
}
