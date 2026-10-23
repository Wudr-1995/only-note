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

// The selected artwork is stored in app-icon-source-1024.png.
// Regenerate the size variants from it without replacing the design.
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

for slot in slots {
    try resizeSource(to: slot)
}
try writeCatalogMetadata()

print("Generated AppIcon assets in \(appIconSet.path)")
