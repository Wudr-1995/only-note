// 离线渲染欢迎页，出图目视验收。
//
// 用法：
//   mkdir -p /tmp/onbprobe && cp docs/design/motion-review/tools/onboarding-layout-probe.swift /tmp/onbprobe/main.swift
//   swiftc -O \
//     only-stickies/Models/Note.swift \
//     only-stickies/Models/NoteColor.swift \
//     only-stickies/Models/Frame.swift \
//     only-stickies/Models/ScreenInfo.swift \
//     only-stickies/Models/Database.swift \
//     only-stickies/Storage/NoteStore.swift \
//     only-stickies/Storage/StorageMigrator.swift \
//     only-stickies/Windows/NoteColorBridge.swift \
//     only-stickies/Settings/StorageLocation.swift \
//     only-stickies/Settings/SettingsStore.swift \
//     only-stickies/Onboarding/OnboardingView.swift \
//     /tmp/onbprobe/main.swift -o /tmp/onboarding-probe
//   /tmp/onboarding-probe
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

func say(_ s: String) { FileHandle.standardError.write(Data((s + "\n").utf8)) }

/// 把视图画到一张不透明底色的图上。
///
/// `cacheDisplay` 只抓视图自己，窗口底色不在里面 —— 透明像素量亮度
/// 是 0，量"内容在哪"的时候会被当成内容，所以必须先合成到不透明底色上。
private func captureBitmap(_ hosting: NSView, dark: Bool) -> NSBitmapImageRep? {
    guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return nil }
    hosting.cacheDisplay(in: hosting.bounds, to: rep)

    let size = hosting.bounds.size
    let image = NSImage(size: size)
    image.lockFocus()
    let background = dark
        ? NSColor(calibratedWhite: 0.12, alpha: 1)
        : NSColor(calibratedWhite: 0.98, alpha: 1)
    background.setFill()
    NSRect(origin: .zero, size: size).fill()
    if let cgImage = rep.cgImage {
        NSGraphicsContext.current?.cgContext.draw(cgImage, in: NSRect(origin: .zero, size: size))
    }
    image.unlockFocus()

    guard let tiff = image.tiffRepresentation,
          let bitmap = NSBitmapImageRep(data: tiff) else { return nil }
    return bitmap
}

private func capture(_ hosting: NSView, dark: Bool) -> Data? {
    guard let bitmap = captureBitmap(hosting, dark: dark) else { return nil }
    return bitmap.representation(using: .png, properties: [:])
}

/// 渲染一个 SwiftUI view 并落盘。
func snapshot<V: View>(_ name: String, _ view: V, size: NSSize, dark: Bool = false) {
    let hosting = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
    hosting.frame = NSRect(origin: .zero, size: size)
    hosting.layoutSubtreeIfNeeded()

    let window = NSWindow(contentRect: hosting.frame,
                          styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = hosting
    window.setFrameOrigin(NSPoint(x: 10000, y: 10000))
    if dark {
        let appearance = NSAppearance(named: .darkAqua)
        window.appearance = appearance
        hosting.appearance = appearance
    }
    window.orderFront(nil)
    hosting.layoutSubtreeIfNeeded()
    window.displayIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.6))

    guard let png = capture(hosting, dark: dark) else { return }
    let out = URL(fileURLWithPath: "/tmp/onboarding-shot-\(name).png")
    try? png.write(to: out)
    say("已落盘: \(out.path)")
    window.orderOut(nil)
}

/// 量内容顶端 / 底端离视口边缘多远。
///
/// 顶端 = 24pt（padding）。底端如果也是 0，说明内容被裁了 ——
/// 欢迎页比原来高（260 → 340），窗口必须跟着长高。
func gaps<V: View>(_ view: V, size: NSSize) -> (top: CGFloat, bottom: CGFloat) {
    let hosting = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
    hosting.frame = NSRect(origin: .zero, size: size)
    hosting.layoutSubtreeIfNeeded()
    let window = NSWindow(contentRect: hosting.frame,
                          styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = hosting
    window.setFrameOrigin(NSPoint(x: 10000, y: 10000))
    window.orderFront(nil)
    hosting.layoutSubtreeIfNeeded()
    window.displayIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.6))

    guard let bitmap = captureBitmap(hosting, dark: false) else {
        window.orderOut(nil)
        return (-1, -1)
    }
    let width = Int(size.width * 2)
    let height = Int(size.height * 2)
    var top: CGFloat = -1
    var bottom: CGFloat = -1
    for y in stride(from: height - 1, through: 0, by: -1) {
        var hasContent = false
        for x in 0..<width {
            guard let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
            let luminance = 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent
            if luminance < 0.9 {
                hasContent = true
                break
            }
        }
        if hasContent {
            // 从上往下扫：第一次命中是最上面一行，最后一次命中是最下面一行。
            if top < 0 { top = CGFloat(height - y) / 2 }
            bottom = CGFloat(height - y) / 2
        }
    }
    window.orderOut(nil)
    return (top, bottom)
}

let size = NSSize(width: OnboardingView.windowWidth, height: OnboardingView.windowHeight)
say("== 视口 \(Int(size.width))×\(Int(size.height)) pt ==")

let view = OnboardingView()
snapshot("new", view, size: size)
snapshot("dark", view, size: size, dark: true)

let (top, bottom) = gaps(view, size: size)
say(String(format: "内容顶端 %.1f pt（padding 24）", top))
say(String(format: "内容底端 %.1f pt（0 = 被裁到边缘）", bottom))
say("快捷键提示: \(OnboardingView.shortcutHints.map(\.keys).joined(separator: " / "))")
