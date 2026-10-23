// 渲染 StickyModeChipButton 的四个状态到 PNG，并量出关键对比度。
//
// 编译时带上真实实现文件（StickyVimMode.swift / StickyModeChipButton.swift /
// StickyPressableButton.swift），所以预览里看到的就是 App 里跑的同一个控件。
//
// 渲染方式：CALayer.render(in:)。芯片的蓝底和边框是 CALayer 自己的绘制
// （不是 view 的 draw(_:)），所以 displayIgnoringOpacity / cacheDisplay 都抓不全；
// 只有 layer.render(in:) 会把背景色、边框和子层一起画出来。
import AppKit

setvbuf(stdout, nil, _IONBF, 0)

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

/// 芯片必须在一个真实窗口里，AppKit 才会给子视图建 layer 子树并绘制它们。
let host = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200),
                    styleMask: [.titled], backing: .buffered, defer: false)
host.orderFront(nil)
RunLoop.current.run(until: Date().addingTimeInterval(0.2))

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
    ("Vim 关", nil),
    ("NORMAL", .normal),
    ("INSERT", .insert),
    ("VISUAL", .visual),
]

/// 把一个 24×16 的控件渲染成位图。
///
/// 关键在于**按 Retina 的 2 倍分辨率渲染**：SF Symbol 是细描边图形，1 倍光栅里
/// 没有任何一个像素达到满覆盖，按原始 RGB 量会得出偏低的对比度（键盘符号 2.1:1，
/// 而 2 倍下真值是 3.9:1）。位图用 sRGB 色彩空间，量到的颜色就是规格里的颜色。
func render(_ chip: StickyModeChipButton, scale: Int = 2) -> NSBitmapImageRep {
    host.contentView?.addSubview(chip)
    chip.frame = NSRect(x: 0, y: 0, width: StickyModeChipButton.chipSize.width,
                         height: StickyModeChipButton.chipSize.height)
    host.contentView?.layoutSubtreeIfNeeded()
    host.displayIfNeeded()

    let size = StickyModeChipButton.chipSize
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: Int(size.width) * scale, height: Int(size.height) * scale,
                        bitsPerComponent: 8, bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
    let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsCtx
    // 不填底色：字形是半透明的，压到白底上再拿去和纸色比就失真了。
    // 保持透明，合成时再叠到纸色上。
    NSGraphicsContext.restoreGraphicsState()
    chip.layer?.render(in: ctx)
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    rep.size = size
    chip.removeFromSuperview()
    return rep
}

/// 整数倍最近邻放大：每个源像素原样复制成 scale×scale 的方块。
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

func image(from rep: NSBitmapImageRep) -> NSImage {
    let image = NSImage(size: NSSize(width: rep.pixelsWide, height: rep.pixelsHigh))
    image.addRepresentation(rep)
    return image
}

/// 承载一张位图的视图。直接往画布上画会被 cacheDisplay 的重绘冲掉，
/// 所以放大图和 7 底色网格都走子视图。
final class ImageBox: NSView {
    var image: NSImage?
    var paper: NSColor?
    var cornerRadius: CGFloat = 3

    init(image: NSImage? = nil, paper: NSColor? = nil) {
        self.image = image
        self.paper = paper
        super.init(frame: .zero)
        wantsLayer = false
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        if let paper {
            paper.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: cornerRadius, yRadius: cornerRadius).fill()
        }
        image?.draw(in: bounds)
    }
}

func label(_ text: String, at point: NSPoint, size: CGFloat = 11, bold: Bool = false) {
    NSAttributedString(
        string: text,
        attributes: [
            .font: bold ? NSFont.systemFont(ofSize: size, weight: .semibold) : NSFont.systemFont(ofSize: size),
            .foregroundColor: NSColor.black.withAlphaComponent(0.55)
        ]
    ).draw(at: point)
}

// ---- 先把所有状态的芯片渲染出来 ----
var chipReps: [NSBitmapImageRep] = []
for (_, mode) in modes {
    let chip = StickyModeChipButton(frame: .zero)
    chip.vimMode = mode
    chipReps.append(render(chip, scale: 2))
}

/// 把芯片位图叠到纸色上，模拟真实合成结果。
func compose(_ chipRep: NSBitmapImageRep, over paper: NSColor) -> NSBitmapImageRep {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: chipRep.pixelsWide, height: chipRep.pixelsHigh,
                        bitsPerComponent: 8, bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: 2, y: 2)
    let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsCtx
    paper.setFill()
    NSRect(origin: .zero, size: chipRep.size).fill()
    chipRep.draw(in: NSRect(origin: .zero, size: chipRep.size))
    NSGraphicsContext.restoreGraphicsState()
    let out = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    out.size = chipRep.size
    return out
}

print("== 芯片对比度（2× sRGB 渲染后按合成像素量）==\n")

func srgb(_ rep: NSBitmapImageRep, at x: Int, y: Int) -> (r: Double, g: Double, b: Double)? {
    guard let c = rep.colorAt(x: x, y: y) else { return nil }
    return (Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent))
}
func relativeLuminance(_ rgb: (r: Double, g: Double, b: Double)) -> Double {
    func linear(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    return 0.2126 * linear(rgb.r) + 0.7152 * linear(rgb.g) + 0.0722 * linear(rgb.b)
}
func contrast(_ a: (r: Double, g: Double, b: Double), _ b: (r: Double, g: Double, b: Double)) -> Double {
    let l1 = relativeLuminance(a), l2 = relativeLuminance(b)
    let hi = max(l1, l2), lo = min(l1, l2)
    return (hi + 0.05) / (lo + 0.05)
}

// 字母：取最亮像素（白字芯）和最暗像素（蓝底芯）
let normalComposed = compose(chipReps[1], over: NSColor.white)
var lightest = (r: 0.0, g: 0.0, b: 0.0)
var lightestL = -1.0
var darkest = (r: 1.0, g: 1.0, b: 1.0)
var darkestL = 2.0
for y in 0..<normalComposed.pixelsHigh {
    for x in 0..<normalComposed.pixelsWide {
        guard let c = srgb(normalComposed, at: x, y: y) else { continue }
        let l = relativeLuminance(c)
        if l > lightestL { lightestL = l; lightest = c }
        if l < darkestL { darkestL = l; darkest = c }
    }
}
print(String(format: "NORMAL 字母(最亮) vs 蓝底(最暗)：%.2f:1  (阈值 4.5)", contrast(lightest, darkest)))

// 键盘符号：取关闭态在纸色上的「笔画芯」亮度 —— 用最深的一批像素的中位数
// （最深的像素是抗锯齿的尾巴，不代表符号本身的颜色）
for (name, paperColor) in papers {
    let composed = compose(chipReps[0], over: paperColor)
    let paperL = relativeLuminance((Double(paperColor.redComponent), Double(paperColor.greenComponent), Double(paperColor.blueComponent)))
    var core: [Double] = []
    for y in 0..<composed.pixelsHigh {
        for x in 0..<composed.pixelsWide {
            guard let c = srgb(composed, at: x, y: y) else { continue }
            let l = relativeLuminance(c)
            if l < paperL * 0.6 { core.append(l) }
        }
    }
    guard !core.isEmpty else { print("   \(name)：没取到笔画像素"); continue }
    core.sort()
    let median = core[core.count / 2]
    print(String(format: "   %@ 键盘符号 vs 纸色：%.2f:1", name, (paperL + 0.05) / (median + 0.05)))
}
print("")

// ---- 拼图 ----
let blue = papers[1].1
let canvas = NSView(frame: NSRect(x: 0, y: 0, width: 940, height: 660))
canvas.wantsLayer = true
canvas.layer?.backgroundColor = NSColor(srgbRed: 0.94, green: 0.94, blue: 0.93, alpha: 1).cgColor

func renderCanvas(_ view: NSView) -> NSBitmapImageRep {
    let scale = 2
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: Int(view.bounds.width) * scale, height: Int(view.bounds.height) * scale,
                        bitsPerComponent: 8, bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
    let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsCtx
    view.displayIgnoringOpacity(view.bounds, in: nsCtx)
    NSGraphicsContext.restoreGraphicsState()
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    rep.size = view.bounds.size
    return rep
}

// 上半：1:1 的便笺条 + 3 倍最近邻放大
label("1:1（真实尺寸，芯片在便笺条 x=78）", at: NSPoint(x: 20, y: 630), size: 12, bold: true)
for (index, row) in modes.enumerated() {
    let strip = ImageBox(paper: blue)
    strip.frame = NSRect(x: 20, y: 580 - index * 30, width: 220, height: 28)
    strip.cornerRadius = 5
    canvas.addSubview(strip)
    let chipBox = ImageBox(image: image(from: chipReps[index]), paper: blue)
    chipBox.frame = NSRect(x: 20 + 78, y: 580 - index * 30 + 6, width: 24, height: 16)
    canvas.addSubview(chipBox)
    label(row.0, at: NSPoint(x: 250, y: 585 - index * 30))
}

label("3× 放大（2 倍背衬 + 3 倍最近邻，与 1:1 那排同源同像素）", at: NSPoint(x: 400, y: 630), size: 12, bold: true)
for (index, row) in modes.enumerated() {
    let big = image(from: magnified(chipReps[index], scale: 3))
    let x = 400 + CGFloat(index) * 150
    let rect = NSRect(x: x, y: 580 - CGFloat(index) * 30 - 32, width: 72, height: 48)
    let box = ImageBox(image: big, paper: blue)
    box.frame = rect
    canvas.addSubview(box)
    label(row.0, at: NSPoint(x: x, y: rect.minY - 16))
}

// 下半：7 种底色 × 4 个状态
label("7 种便笺底色 × 4 个状态（1:1）", at: NSPoint(x: 20, y: 400), size: 12, bold: true)
for (rowIndex, paper) in papers.enumerated() {
    let y = 360 - CGFloat(rowIndex) * 44
    let swatch = ImageBox(paper: paper.1)
    swatch.frame = NSRect(x: 20, y: y, width: 56, height: 28)
    swatch.cornerRadius = 4
    canvas.addSubview(swatch)
    label(paper.0, at: NSPoint(x: 84, y: y + 8))
    for (colIndex, _) in modes.enumerated() {
        let cell = NSRect(x: 220 + CGFloat(colIndex) * 90, y: y + 6, width: 24, height: 16)
        let box = ImageBox(image: image(from: chipReps[colIndex]), paper: paper.1)
        box.frame = cell
        canvas.addSubview(box)
    }
}

let rep = renderCanvas(canvas)
let data = rep.representation(using: .png, properties: [:])!

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "chip-preview.png")
try data.write(to: out)
print("wrote \(out.path)")
