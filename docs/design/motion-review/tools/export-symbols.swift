// 导出 SF Symbol 为 PNG，供动效对比页使用。
// 网页里不能可靠地拿到 SF Symbol 字形，所以在这里用系统真实字形渲染成位图，
// 保证对比页上的图标和 App 里逐像素一致。
import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

let outDir = URL(fileURLWithPath: CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "assets")
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

/// 把一个 SF Symbol 渲染成透明底 PNG。
/// template image 在绘制时会用当前填充色，所以这里先设颜色再 draw。
func export(symbol: String, color: NSColor, size: CGFloat = 22, scale: Int = 3, to name: String) {
    guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: symbol) else {
        print("缺少符号 \(symbol)")
        return
    }
    let px = Int(size * CGFloat(scale))
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8,
                             bytesPerRow: 0, space: space,
                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
    ctx.scaleBy(x: CGFloat(scale), y: CGFloat(scale))

    let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsCtx
    color.setFill()
    // template image 用当前填充色绘制
    image.draw(in: NSRect(x: 0, y: 0, width: size, height: size),
               from: .zero,
               operation: .sourceOver,
               fraction: 1.0)
    NSGraphicsContext.restoreGraphicsState()

    guard let cg = ctx.makeImage() else { return }
    let rep = NSBitmapImageRep(cgImage: cg)
    rep.size = NSSize(width: size, height: size)
    let data = rep.representation(using: .png, properties: [:])!
    let url = outDir.appendingPathComponent("\(name).png")
    try! data.write(to: url)
    print("写出 \(url.lastPathComponent)  (\(symbol), \(size)pt @\(scale)x)")
}

let ink = NSColor(srgbRed: 24 / 255, green: 22 / 255, blue: 18 / 255, alpha: 0.55)
let accent = NSColor(srgbRed: 10 / 255, green: 96 / 255, blue: 255 / 255, alpha: 1)

export(symbol: "pin", color: ink, to: "pin-ink")
export(symbol: "pin", color: accent, to: "pin-accent")
export(symbol: "paintpalette", color: ink, to: "palette-ink")
export(symbol: "textformat", color: ink, to: "font-ink")
export(symbol: "ellipsis", color: ink, to: "more-ink")
export(symbol: "keyboard", color: ink, to: "keyboard-ink")
export(symbol: "checkmark", color: .white, to: "check-white")
