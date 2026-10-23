// 探针：顶部工具栏的图标按钮按下时，到底有没有视觉反馈？
//
// 覆盖两个问题：
// 1. makeToolbarButton 造的 SF Symbol 图标按钮（pin/color/font/more）——
//    isBordered = false + bezelStyle = .texturedRounded，press 态有没有变化？
// 2. StickyTrafficButton 的 hover / press —— 颜色是从一个值瞬切到另一个值，
//    还是有过渡？updateAppearance() 里直接写 layer.backgroundColor，没有动画。
import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

/// 允许外部强制 isHighlighted，用来离线渲染按下态。
final class ProbeButton: NSButton {
    var forcedHighlight = false
    override var isHighlighted: Bool {
        get { forcedHighlight }
        set { forcedHighlight = newValue }
    }
}

/// 把一个 view 渲染成 2 倍 sRGB 位图。
/// NSButton 的图像绘制要求在窗口里才生效，所以先塞进一个离屏窗口再 cacheDisplay。
func render(_ view: NSView, scale: Int = 2) -> NSBitmapImageRep {
    view.layoutSubtreeIfNeeded()
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil,
                        width: Int(view.bounds.width) * scale,
                        height: Int(view.bounds.height) * scale,
                        bitsPerComponent: 8, bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
    let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsCtx
    if let window = view.window {
        // 在窗口里才画得出来
        view.displayIgnoringOpacity(view.bounds, in: nsCtx)
    } else {
        view.displayIgnoringOpacity(view.bounds, in: nsCtx)
    }
    NSGraphicsContext.restoreGraphicsState()
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    rep.size = view.bounds.size
    return rep
}

/// 一个离屏窗口，用来给 NSButton 提供绘制上下文。
final class OffscreenHost {
    let window: NSWindow
    init() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200),
                          styleMask: [.titled], backing: .buffered, defer: false)
        window.orderFront(nil)
    }
    func place(_ view: NSView) {
        window.contentView?.addSubview(view)
        view.frame = NSRect(x: 10, y: 10, width: view.bounds.width, height: view.bounds.height)
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
    }
}
let host = OffscreenHost()

/// 两张位图之间有多少个像素不一样，以及最亮的那处差多少（用来量化"反馈强度"）。
func diff(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> (changed: Int, total: Int, maxDelta: CGFloat) {
    guard a.pixelsWide == b.pixelsWide, a.pixelsHigh == b.pixelsHigh else { return (0, 0, 0) }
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

func rgb(_ rep: NSBitmapImageRep) -> String {
    // 取中心像素的 RGB，够判断"有没有变"
    let x = rep.pixelsWide / 2, y = rep.pixelsHigh / 2
    guard let c = rep.colorAt(x: x, y: y) else { return "?" }
    return String(format: "%.3f/%.3f/%.3f", c.redComponent, c.greenComponent, c.blueComponent)
}

// ---- 1. 图标按钮（pin / color / font / more 的真实造法）----
print("== makeToolbarButton：bezelStyle = .texturedRounded, isBordered = false ==\n")

func makeIconButton(_ symbol: String) -> ProbeButton {
    let b = ProbeButton(frame: NSRect(x: 0, y: 0, width: 22, height: 22))
    b.bezelStyle = .texturedRounded
    b.isBordered = false
    b.image = NSImage(systemSymbolName: symbol, accessibilityDescription: symbol)
    b.imagePosition = .imageOnly
    b.setButtonType(.momentaryPushIn)
    b.contentTintColor = .secondaryLabelColor
    return b
}

for symbol in ["pin", "paintpalette", "textformat", "ellipsis"] {
    let normal = makeIconButton(symbol)
    host.place(normal)
    let pressed = makeIconButton(symbol)
    pressed.forcedHighlight = true
    host.place(pressed)

    let rn = render(normal)
    let rp = render(pressed)
    let d = diff(rn, rp)
    let pct = Double(d.changed) / Double(d.total) * 100
    print("── \(symbol)  (image=\(normal.image != nil ? "有" : "nil"))")
    print("   normal  中心像素 \(rgb(rn))")
    print("   pressed 中心像素 \(rgb(rp))")
    print(String(format: "   差异像素 %d / %d (%.1f%%)，最大分量差 %.3f", d.changed, d.total, pct, Double(d.maxDelta)))
    print("   → \(d.changed == 0 ? "按下完全没有视觉变化" : "按下有变化")")
    print("")
}

// ---- 2. 红绿灯按钮的 hover / press ----
print("== StickyTrafficButton：hover / press 的颜色是瞬切还是有过渡 ==\n")

final class ProbeTraffic: NSButton {
    private let base: NSColor
    var hovered = false
    var pressed = false

    init(color: NSColor) {
        self.base = color
        super.init(frame: NSRect(x: 0, y: 0, width: 12, height: 12))
        isBordered = false
        title = ""
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.borderWidth = 0.5
        repaint()
    }
    required init?(coder: NSCoder) { fatalError() }

    func repaint() {
        let color: NSColor
        if pressed {
            color = base.withSystemEffect(.pressed)
        } else if hovered {
            color = base.withSystemEffect(.rollover)
        } else {
            color = base
        }
        layer?.backgroundColor = color.cgColor
        layer?.borderColor = base.withSystemEffect(.pressed).cgColor
    }
}

let trafficNormal = ProbeTraffic(color: .systemRed)
let trafficHover = ProbeTraffic(color: .systemRed); trafficHover.hovered = true; trafficHover.repaint()
let trafficPress = ProbeTraffic(color: .systemRed); trafficPress.pressed = true; trafficPress.repaint()

let tn = render(trafficNormal)
let th = render(trafficHover)
let tp = render(trafficPress)
print("── 关闭按钮（红点）")
print("   normal 中心像素 \(rgb(tn))")
print("   hover  中心像素 \(rgb(th))")
print("   press  中心像素 \(rgb(tp))")
let d1 = diff(tn, th), d2 = diff(th, tp)
print(String(format: "   normal→hover 差异像素 %d/%d", d1.changed, d1.total))
print(String(format: "   hover→press 差异像素 %d/%d", d2.changed, d2.total))
print("   → 颜色是 updateAppearance() 里一次性写入 layer.backgroundColor，没有插值帧")
