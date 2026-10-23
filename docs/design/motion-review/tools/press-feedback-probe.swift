// 验证：StickyPressableButton 的按压反馈真的产生了像素变化。
//
// 上一轮实测：isBordered = false 的 SF Symbol 按钮按住时 0 个像素变化。
// 这一轮换成 StickyPressableButton，按下应该有可见的变暗 + 缩小。
import AppKit

setvbuf(stdout, nil, _IONBF, 0)

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

let host = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 120),
                    styleMask: [.titled], backing: .buffered, defer: false)
host.orderFront(nil)
RunLoop.current.run(until: Date().addingTimeInterval(0.25))

func makeButton() -> StickyPressableButton {
    let button = StickyPressableButton(frame: NSRect(x: 0, y: 0, width: 22, height: 22))
    button.bezelStyle = .texturedRounded
    button.isBordered = false
    button.image = NSImage(systemSymbolName: "pin", accessibilityDescription: "Pin on Top")
    button.imagePosition = .imageOnly
    button.toolTip = "Pin on Top"
    button.setButtonType(.momentaryPushIn)
    button.contentTintColor = .secondaryLabelColor
    return button
}

func render(_ view: NSView, scale: Int = 3) -> NSBitmapImageRep {
    host.contentView?.addSubview(view)
    host.contentView?.layoutSubtreeIfNeeded()
    host.displayIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.08))
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: Int(view.bounds.width) * scale,
                        height: Int(view.bounds.height) * scale,
                        bitsPerComponent: 8, bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
    let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsCtx
    NSColor.white.setFill()
    NSRect(origin: .zero, size: view.bounds.size).fill()
    view.displayIgnoringOpacity(view.bounds, in: nsCtx)
    NSGraphicsContext.restoreGraphicsState()
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    rep.size = view.bounds.size
    view.removeFromSuperview()
    return rep
}

func diffCount(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> (changed: Int, total: Int, maxDelta: Double) {
    var changed = 0
    var maxDelta = 0.0
    let total = a.pixelsWide * a.pixelsHigh
    for y in 0..<a.pixelsHigh {
        for x in 0..<a.pixelsWide {
            guard let c1 = a.colorAt(x: x, y: y), let c2 = b.colorAt(x: x, y: y) else { continue }
            let d = max(abs(c1.redComponent - c2.redComponent),
                        max(abs(c1.greenComponent - c2.greenComponent),
                            abs(c1.blueComponent - c2.blueComponent)))
            if d > 0.02 { changed += 1 }
            maxDelta = max(maxDelta, Double(d))
        }
    }
    return (changed, total, maxDelta)
}

print("== StickyPressableButton 按压反馈 ==\n")

let idle = makeButton()
let idleRep = render(idle)

let pressed = makeButton()
pressed.applyPressState(true)
let pressedRep = render(pressed)

let d = diffCount(idleRep, pressedRep)
print(String(format: "常态 → 按下：差异像素 %d / %d (%.1f%%)，最大分量差 %.3f",
             d.changed, d.total, Double(d.changed) / Double(d.total) * 100, d.maxDelta))
print("   → \(d.changed == 0 ? "还是没有变化 ✗" : "按压有可见变化 ✓")")
print("   model opacity=\(pressed.layer?.opacity ?? -1)  scale=\(pressed.layer?.transform.m11 ?? -1)")

let released = makeButton()
released.applyPressState(true)
released.applyPressState(false)
let releasedRep = render(released)
let d2 = diffCount(idleRep, releasedRep)
print(String(format: "常态 → 按下再松开：差异像素 %d / %d", d2.changed, d2.total))
print("   → \(d2.changed == 0 ? "完全回到常态 ✓" : "没有回到常态 ✗")")

// ---- 拼一张对照图 ----
func magnified(_ rep: NSBitmapImageRep, scale: Int) -> NSBitmapImageRep {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: rep.pixelsWide * scale, height: rep.pixelsHigh * scale,
                        bitsPerComponent: 8, bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .none
    ctx.draw(rep.cgImage!, in: CGRect(x: 0, y: 0, width: rep.pixelsWide * scale, height: rep.pixelsHigh * scale))
    let out = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    out.size = NSSize(width: rep.size.width * CGFloat(scale), height: rep.size.height * CGFloat(scale))
    return out
}

let space = CGColorSpace(name: CGColorSpace.sRGB)!
let W = 22 * 3 * 3
let ctx = CGContext(data: nil, width: W * 3, height: 22 * 3, bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.scaleBy(x: 3, y: 3)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
NSColor(srgbRed: 1.00, green: 0.95, blue: 0.76, alpha: 1).setFill()
NSRect(x: 0, y: 0, width: 66, height: 22).fill()
ctx.draw(idleRep.cgImage!, in: CGRect(x: 0, y: 0, width: 22, height: 22))
ctx.draw(pressedRep.cgImage!, in: CGRect(x: 22, y: 0, width: 22, height: 22))
ctx.draw(releasedRep.cgImage!, in: CGRect(x: 44, y: 0, width: 22, height: 22))
NSGraphicsContext.restoreGraphicsState()
let out = NSBitmapImageRep(cgImage: ctx.makeImage()!)
out.size = NSSize(width: 66, height: 22)
let big = magnified(out, scale: 3)
let path = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/tmp/press-states.png"
try! big.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
print("\n写出 \(path)  （左=常态  中=按下  右=松开）")
