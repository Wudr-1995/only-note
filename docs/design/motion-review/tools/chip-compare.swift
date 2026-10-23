// A/B 对比：上一轮的旧芯片实现 vs 这一轮重构后的新芯片。
//
// 目的：重构把字母和字形从 button 的 image/title 拆成了子视图。要确认
// 渲染出来的像素没有跑偏 —— 字形尺寸、字母位置、颜色一旦变了，上一轮量过的
// 对比度数字就不再成立。
//
// 两版都用同一套渲染路径（真实窗口 + CALayer.render(in:) + 叠到纸色上），
// 所以差异只可能来自实现本身。
import AppKit

setvbuf(stdout, nil, _IONBF, 0)

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

// ---------------------------------------------------------------- 旧实现
/// 上一轮的芯片：字母走 attributedTitle，字形走 button 的 image。
final class LegacyModeChipButton: NSButton {
    var vimMode: StickyVimMode? {
        didSet { updateAppearance() }
    }
    var chipLetter: String? { vimMode?.chipLetter }
    static let chipSize = NSSize(width: 24, height: 16)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        title = ""
        wantsLayer = true
        layer?.cornerRadius = 3
        setButtonType(.momentaryPushIn)
        updateAppearance()
    }

    required init?(coder: NSCoder) { fatalError() }

    static let accent = NSColor(srgbRed: 10 / 255, green: 96 / 255, blue: 255 / 255, alpha: 1)

    private func updateAppearance() {
        if let mode = vimMode {
            image = nil
            imagePosition = .noImage
            let foreground = Self.readableForeground(on: Self.accent)
            attributedTitle = NSAttributedString(
                string: mode.chipLetter,
                attributes: [
                    .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .bold),
                    .foregroundColor: foreground
                ]
            )
            contentTintColor = foreground
            layer?.borderWidth = 0
            layer?.backgroundColor = Self.accent.cgColor
            toolTip = "Vim editing — \(mode.chipLetter). Click to turn off."
            setAccessibilityLabel("Vim editing")
            setAccessibilityValue(mode.chipLetter)
        } else {
            attributedTitle = NSAttributedString(string: "")
            title = ""
            image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: "Vim editing")
            imagePosition = .imageOnly
            contentTintColor = .secondaryLabelColor
            layer?.borderWidth = 1
            layer?.backgroundColor = NSColor.clear.cgColor
            layer?.borderColor = NSColor(srgbRed: 24 / 255, green: 22 / 255, blue: 18 / 255, alpha: 0.50).cgColor
            toolTip = "Toggle Vim editing (i: insert, Esc: normal)"
            setAccessibilityLabel("Vim editing")
            setAccessibilityValue("Off")
        }
    }

    static func readableForeground(on background: NSColor) -> NSColor {
        guard let rgb = background.usingColorSpace(.sRGB) else { return .white }
        func linear(_ c: CGFloat) -> CGFloat {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear(rgb.redComponent)
            + 0.7152 * linear(rgb.greenComponent)
            + 0.0722 * linear(rgb.blueComponent)
        let whiteOnAccent = 1.05 / (luminance + 0.05)
        let inkOnAccent = (luminance + 0.05) / (0.011 + 0.05)
        return whiteOnAccent >= inkOnAccent ? .white : NSColor(calibratedWhite: 0.12, alpha: 1)
    }
}

// ---------------------------------------------------------------- 渲染
let host = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200),
                    styleMask: [.titled], backing: .buffered, defer: false)
host.orderFront(nil)
RunLoop.current.run(until: Date().addingTimeInterval(0.25))

func render(_ view: NSView, scale: Int = 2) -> NSBitmapImageRep {
    host.contentView?.addSubview(view)
    view.frame = NSRect(origin: .zero, size: view.bounds.size)
    host.contentView?.layoutSubtreeIfNeeded()
    host.displayIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.06))

    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: Int(view.bounds.width) * scale,
                        height: Int(view.bounds.height) * scale,
                        bitsPerComponent: 8, bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
    view.layer?.render(in: ctx)
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    rep.size = view.bounds.size
    view.removeFromSuperview()
    return rep
}

func compose(_ rep: NSBitmapImageRep, over paper: NSColor) -> NSBitmapImageRep {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: rep.pixelsWide, height: rep.pixelsHigh,
                        bitsPerComponent: 8, bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: 2, y: 2)
    let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsCtx
    paper.setFill()
    NSRect(origin: .zero, size: rep.size).fill()
    rep.draw(in: NSRect(origin: .zero, size: rep.size))
    NSGraphicsContext.restoreGraphicsState()
    let out = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    out.size = rep.size
    return out
}

func rgb(_ rep: NSBitmapImageRep, at x: Int, y: Int) -> (r: Double, g: Double, b: Double, a: Double)? {
    guard let c = rep.colorAt(x: x, y: y) else { return nil }
    return (Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent), Double(c.alphaComponent))
}

func luminance(_ c: (r: Double, g: Double, b: Double, a: Double)) -> Double {
    func linear(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
    return 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b)
}

/// 不透明像素里的最亮 / 最暗，用来量字母与底色的对比。
func extremes(_ rep: NSBitmapImageRep) -> (max: Double, min: Double, maxRGB: (r: Double, g: Double, b: Double), minRGB: (r: Double, g: Double, b: Double))? {
    var hi = -1.0, lo = 2.0
    var hiRGB = (r: 0.0, g: 0.0, b: 0.0), loRGB = (r: 0.0, g: 0.0, b: 0.0)
    for y in 0..<rep.pixelsHigh {
        for x in 0..<rep.pixelsWide {
            guard let c = rgb(rep, at: x, y: y), c.a > 0.9 else { continue }
            let l = luminance(c)
            if l > hi { hi = l; hiRGB = (c.r, c.g, c.b) }
            if l < lo { lo = l; loRGB = (c.r, c.g, c.b) }
        }
    }
    guard hi > 0 else { return nil }
    return (hi, lo, hiRGB, loRGB)
}

func contrast(_ a: Double, _ b: Double) -> Double {
    (max(a, b) + 0.05) / (min(a, b) + 0.05)
}

let papers: [(String, NSColor)] = [
    ("黄 #FFF2C2", NSColor(srgbRed: 1.00, green: 0.95, blue: 0.76, alpha: 1)),
    ("蓝 #C2E0FF", NSColor(srgbRed: 0.76, green: 0.88, blue: 1.00, alpha: 1)),
    ("粉 #FFD9E0", NSColor(srgbRed: 1.00, green: 0.85, blue: 0.88, alpha: 1)),
    ("绿 #CFF5C9", NSColor(srgbRed: 0.81, green: 0.96, blue: 0.79, alpha: 1)),
    ("紫 #DED1FF", NSColor(srgbRed: 0.87, green: 0.82, blue: 1.00, alpha: 1)),
    ("橙 #FFD4B0", NSColor(srgbRed: 1.00, green: 0.83, blue: 0.69, alpha: 1)),
    ("灰 #DBDBDB", NSColor(srgbRed: 0.86, green: 0.86, blue: 0.86, alpha: 1)),
]
let modes: [(String, StickyVimMode?)] = [
    ("Vim 关", nil), ("NORMAL", .normal), ("INSERT", .insert), ("VISUAL", .visual),
]

print("== 新旧芯片 A/B ==\n")

for (modeName, mode) in modes {
    let legacy = LegacyModeChipButton(frame: NSRect(x: 0, y: 0, width: 24, height: 16))
    legacy.vimMode = mode
    let legacyRep = render(legacy)

    let modern = StickyModeChipButton(frame: NSRect(x: 0, y: 0, width: 24, height: 16))
    modern.vimMode = mode
    let modernRep = render(modern)

    // 逐像素差异（比较透明底的原始渲染）
    var changed = 0
    var maxDelta = 0.0
    var sumDelta = 0.0
    for y in 0..<legacyRep.pixelsHigh {
        for x in 0..<legacyRep.pixelsWide {
            guard let a = rgb(legacyRep, at: x, y: y), let b = rgb(modernRep, at: x, y: y) else { continue }
            let d = max(abs(a.r - b.r), max(abs(a.g - b.g), max(abs(a.b - b.b), abs(a.a - b.a))))
            sumDelta += d
            if d > 0.02 { changed += 1 }
            maxDelta = max(maxDelta, d)
        }
    }
    let total = legacyRep.pixelsWide * legacyRep.pixelsHigh
    print("── \(modeName)")
    print(String(format: "   差异像素 %d / %d (%.1f%%)，平均分量差 %.4f，最大 %.3f",
                 changed, total, Double(changed) / Double(total) * 100, sumDelta / Double(total), maxDelta))

    if mode != nil {
        for (paperName, paper) in papers {
            let composed = compose(modernRep, over: paper)
            guard let e = extremes(composed) else { continue }
            _ = paperName
        }
        // 字母 vs 蓝底：用最亮（白字芯）与最暗（蓝底芯）
        let composed = compose(modernRep, over: NSColor.white)
        if let e = extremes(composed) {
            print(String(format: "   新版：字母最亮 L=%.3f 蓝底最暗 L=%.3f → %.2f:1",
                         e.max, e.min, contrast(e.max, e.min)))
        }
        let legacyComposed = compose(legacyRep, over: NSColor.white)
        if let e = extremes(legacyComposed) {
            print(String(format: "   旧版：字母最亮 L=%.3f 蓝底最暗 L=%.3f → %.2f:1",
                         e.max, e.min, contrast(e.max, e.min)))
        }
    }
    print("")
}
