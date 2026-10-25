// 离线渲染设置页，出图目视验收。
//
// 用法：
//   mkdir -p /tmp/setprobe && cp docs/design/motion-review/tools/settings-layout-probe.swift /tmp/setprobe/main.swift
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
//     only-stickies/Settings/SettingsView.swift \
//     /tmp/setprobe/main.swift -o /tmp/settings-probe
//   /tmp/settings-probe
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)

func say(_ s: String) { FileHandle.standardError.write(Data((s + "\n").utf8)) }

/// 把视图画到一张不透明底色的图上。
///
/// `cacheDisplay` 只抓视图自己，窗口底色不在里面 —— 暗色下会变成
/// 白字压透明底，出图看着像"文字全没了"。
private func capture(_ hosting: NSView, dark: Bool) -> Data? {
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
    return bitmap.representation(using: .png, properties: [:])
}

/// 渲染一个 SwiftUI view 并落盘。
func snapshot<V: View>(_ name: String, _ view: V, size: NSSize, dark: Bool = false) {
    let hosting = NSHostingView(rootView: view.frame(width: size.width, height: size.height)
        .environmentObject(LanguageModel.shared))
    hosting.frame = NSRect(origin: .zero, size: size)
    hosting.layoutSubtreeIfNeeded()

    let window = NSWindow(contentRect: hosting.frame,
                          styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = hosting
    window.setFrameOrigin(NSPoint(x: 10000, y: 10000))
    if dark {
        // 视图和窗口都要设 —— 只设窗口的话，contentView 的 effectiveAppearance
        // 不会跟着变，文字会变成白字压浅底。
        let appearance = NSAppearance(named: .darkAqua)
        window.appearance = appearance
        hosting.appearance = appearance
    }
    window.orderFront(nil)
    hosting.layoutSubtreeIfNeeded()
    window.displayIfNeeded()
    // 等 SwiftUI 把内容提交完
    RunLoop.current.run(until: Date().addingTimeInterval(0.6))

    guard let png = capture(hosting, dark: dark) else { return }
    let out = URL(fileURLWithPath: "/tmp/settings-shot-\(name).png")
    try? png.write(to: out)
    say("已落盘: \(out.path)")
    window.orderOut(nil)
}

/// 量内容顶端离视口顶端多远 —— 用来证明「顶对齐」这件事。
func topGap<V: View>(_ view: V, size: NSSize) -> CGFloat {
    let hosting = NSHostingView(rootView: view.frame(width: size.width, height: size.height)
        .environmentObject(LanguageModel.shared))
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

    guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds),
          let bitmap = NSBitmapImageRep(data: rep.representation(using: .png, properties: [:])!) else {
        return -1
    }
    let width = Int(size.width * 2)
    let height = Int(size.height * 2)
    // 从上往下找第一行不是背景色的像素
    for y in stride(from: height - 1, through: 0, by: -1) {
        for x in 0..<width {
            guard let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
            let luminance = 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent
            if luminance < 0.9 {
                window.orderOut(nil)
                return CGFloat(height - y) / 2
            }
        }
    }
    window.orderOut(nil)
    return -1
}

let size = NSSize(width: 560, height: 380)
say("== 视口 \(Int(size.width))×\(Int(size.height)) pt ==")

snapshot("general-new", SettingsView(initialTab: .general), size: size)
snapshot("appearance-new", SettingsView(initialTab: .appearance), size: size)
snapshot("general-dark", SettingsView(initialTab: .general), size: size, dark: true)
snapshot("appearance-dark", SettingsView(initialTab: .appearance), size: size, dark: true)

// 中文版：把 Resources/*.lproj 放到探针二进制旁边，
// 切一下语言就能渲染中文（用户看到的就是中文界面）。
if FileManager.default.fileExists(
    atPath: Bundle.main.path(forResource: "zh-Hans", ofType: "lproj") ?? ""
) {
    LanguageModel.shared.set(.zhHans)
    snapshot("general-zh", SettingsView(initialTab: .general), size: size)
    snapshot("appearance-zh", SettingsView(initialTab: .appearance), size: size)
    LanguageModel.shared.set(.system)
}

say(String(format: "General 内容顶端 %.1f pt", topGap(SettingsView(initialTab: .general), size: size)))
say(String(format: "Appearance 内容顶端 %.1f pt", topGap(SettingsView(initialTab: .appearance), size: size)))
