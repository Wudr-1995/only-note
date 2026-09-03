#!/usr/bin/env swift

import AppKit
import Foundation

struct IconSlot {
    let size: Int
    let scale: Int
    let filename: String

    var pixels: Int { size * scale }
}

let slots: [IconSlot] = [
    IconSlot(size: 16, scale: 1, filename: "icon_16x16.png"),
    IconSlot(size: 16, scale: 2, filename: "icon_16x16@2x.png"),
    IconSlot(size: 32, scale: 1, filename: "icon_32x32.png"),
    IconSlot(size: 32, scale: 2, filename: "icon_32x32@2x.png"),
    IconSlot(size: 128, scale: 1, filename: "icon_128x128.png"),
    IconSlot(size: 128, scale: 2, filename: "icon_128x128@2x.png"),
    IconSlot(size: 256, scale: 1, filename: "icon_256x256.png"),
    IconSlot(size: 256, scale: 2, filename: "icon_256x256@2x.png"),
    IconSlot(size: 512, scale: 1, filename: "icon_512x512.png"),
    IconSlot(size: 512, scale: 2, filename: "icon_512x512@2x.png")
]

let fileManager = FileManager.default
let root = URL(fileURLWithPath: fileManager.currentDirectoryPath)
let assetsRoot = root.appendingPathComponent("only-stickies/Assets.xcassets", isDirectory: true)
let appIconSet = assetsRoot.appendingPathComponent("AppIcon.appiconset", isDirectory: true)
let sourcePath = assetsRoot.appendingPathComponent("app-icon-source-1024.png")

try fileManager.createDirectory(at: appIconSet, withIntermediateDirectories: true)

func renderPNG(size: NSSize, to url: URL, draw: () -> Void) throws {
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: Int(size.width),
        pixelsHigh: Int(size.height),
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        throw NSError(
            domain: "GenerateAppIcon",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Unable to create bitmap for \(url.path)"]
        )
    }

    bitmap.size = size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    draw()
    NSGraphicsContext.restoreGraphicsState()

    guard let data = bitmap.representation(using: .png, properties: [:]) else {
        throw NSError(
            domain: "GenerateAppIcon",
            code: 2,
            userInfo: [NSLocalizedDescriptionKey: "Unable to create PNG data for \(url.path)"]
        )
    }
    try data.write(to: url)
}

func drawSourceIcon() throws {
    let size = NSSize(width: 1024, height: 1024)
    try renderPNG(size: size, to: sourcePath) {
        NSColor.clear.setFill()
        NSRect(origin: .zero, size: size).fill()

        let noteRect = NSRect(x: 112, y: 112, width: 800, height: 800)
        let topBarHeight: CGFloat = 44
        let cornerRadius: CGFloat = 8

        let shadow = NSShadow()
        shadow.shadowOffset = NSSize(width: 0, height: -10)
        shadow.shadowBlurRadius = 22
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.18)
        shadow.set()

        let notePath = NSBezierPath(roundedRect: noteRect, xRadius: cornerRadius, yRadius: cornerRadius)
        NSColor(calibratedRed: 1.0, green: 0.86, blue: 0.36, alpha: 1.0).setFill()
        notePath.fill()

        NSShadow().set()

        let bodyRect = NSRect(
            x: noteRect.minX,
            y: noteRect.minY,
            width: noteRect.width,
            height: noteRect.height - topBarHeight
        )
        NSColor(calibratedRed: 1.0, green: 0.86, blue: 0.38, alpha: 1.0).setFill()
        bodyRect.fill()

        let bodyGradient = NSGradient(colors: [
            NSColor.white.withAlphaComponent(0.16),
            NSColor.clear,
            NSColor.black.withAlphaComponent(0.025)
        ])
        bodyGradient?.draw(in: bodyRect, angle: 90)

        let topBarRect = NSRect(
            x: noteRect.minX,
            y: noteRect.maxY - topBarHeight,
            width: noteRect.width,
            height: topBarHeight
        )
        NSColor(calibratedRed: 0.87, green: 0.70, blue: 0.22, alpha: 1.0).setFill()
        topBarRect.fill()

        NSColor.black.withAlphaComponent(0.06).setFill()
        NSRect(x: noteRect.minX, y: topBarRect.minY - 2, width: noteRect.width, height: 2).fill()

        NSColor.white.withAlphaComponent(0.22).setFill()
        NSRect(x: noteRect.minX + 2, y: noteRect.minY + 5, width: noteRect.width - 4, height: 2).fill()

        NSColor.black.withAlphaComponent(0.07).setStroke()
        notePath.lineWidth = 1
        notePath.stroke()

        var seed: UInt64 = 0x5eed_51a7
        func nextUnit() -> CGFloat {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat((seed >> 32) & 0xffff) / CGFloat(UInt16.max)
        }

        for _ in 0..<150 {
            let x = noteRect.minX + 28 + nextUnit() * (noteRect.width - 56)
            let y = noteRect.minY + 32 + nextUnit() * (noteRect.height - topBarHeight - 76)
            let width = 4 + nextUnit() * 14
            let alpha = 0.025 + nextUnit() * 0.035

            NSColor(calibratedWhite: 0.58, alpha: alpha).setFill()
            NSBezierPath(roundedRect: NSRect(x: x, y: y, width: width, height: 1), xRadius: 0.5, yRadius: 0.5).fill()
        }

        let lines = [
            NSRect(x: noteRect.minX + 92, y: noteRect.minY + 570, width: 510, height: 14),
            NSRect(x: noteRect.minX + 92, y: noteRect.minY + 486, width: 660, height: 14),
            NSRect(x: noteRect.minX + 92, y: noteRect.minY + 402, width: 398, height: 14)
        ]

        for line in lines {
            NSColor(calibratedRed: 0.45, green: 0.42, blue: 0.24, alpha: 0.36).setFill()
            NSBezierPath(roundedRect: line, xRadius: 1.5, yRadius: 1.5).fill()
        }
    }
}

func resizeSource(to slot: IconSlot) throws {
    guard let source = NSImage(contentsOf: sourcePath) else {
        throw NSError(
            domain: "GenerateAppIcon",
            code: 2,
            userInfo: [NSLocalizedDescriptionKey: "Unable to read source icon at \(sourcePath.path)"]
        )
    }

    let pixelSize = NSSize(width: slot.pixels, height: slot.pixels)
    try renderPNG(size: pixelSize, to: appIconSet.appendingPathComponent(slot.filename)) {
        NSGraphicsContext.current?.imageInterpolation = .high
        source.draw(in: NSRect(origin: .zero, size: pixelSize), from: .zero, operation: .sourceOver, fraction: 1.0)
    }
}

func writeCatalogMetadata() throws {
    let rootJSON = #"{"info":{"author":"xcode","version":1}}"#
    try rootJSON.write(to: assetsRoot.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)

    let images = slots.map { slot -> [String: String] in
        [
            "filename": slot.filename,
            "idiom": "mac",
            "scale": "\(slot.scale)x",
            "size": "\(slot.size)x\(slot.size)"
        ]
    }
    let contents: [String: Any] = [
        "images": images,
        "info": [
            "author": "xcode",
            "version": 1
        ]
    ]
    let data = try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    try data.write(to: appIconSet.appendingPathComponent("Contents.json"))
}

try drawSourceIcon()
for slot in slots {
    try resizeSource(to: slot)
}
try writeCatalogMetadata()

print("Generated AppIcon assets in \(appIconSet.path)")
