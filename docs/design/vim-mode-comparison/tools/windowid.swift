#!/usr/bin/env swift

// List on-screen windows for a given app and print the frontmost one's
// window id + bounds. Used to capture a single app's window with
// `screencapture -l<id>` without needing Accessibility permission.
//
// Usage: swift windowid.swift <bundle-or-process-name>

import Foundation
import CoreGraphics
import AppKit

guard CommandLine.arguments.count > 1 else {
    FileHandle.standardError.write("usage: windowid.swift <app-name>\n".data(using: .utf8)!)
    exit(2)
}

let wanted = CommandLine.arguments[1].lowercased()

guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
    exit(1)
}

struct Hit {
    let id: Int
    let name: String
    let layer: Int
    let bounds: CGRect
    let owner: String
}

var hits: [Hit] = []

for info in list {
    let owner = (info[kCGWindowOwnerName as String] as? String) ?? ""
    guard owner.lowercased().contains(wanted) else { continue }

    let layer = (info[kCGWindowLayer as String] as? Int) ?? 0
    guard layer == 0 else { continue }

    let id = (info[kCGWindowNumber as String] as? Int) ?? 0
    let name = (info[kCGWindowName as String] as? String) ?? ""
    let rect = (info[kCGWindowBounds as String] as? [String: Any]) ?? [:]
    let x = (rect["X"] as? Double) ?? 0
    let y = (rect["Y"] as? Double) ?? 0
    let w = (rect["Width"] as? Double) ?? 0
    let h = (rect["Height"] as? Double) ?? 0

    hits.append(Hit(id: id, name: name, layer: layer, bounds: CGRect(x: x, y: y, width: w, height: h), owner: owner))
}

// Prefer the largest visible window of the app.
hits.sort { $0.bounds.width * $0.bounds.height > $1.bounds.width * $1.bounds.height }

for hit in hits {
    print("id=\(hit.id) layer=\(hit.layer) owner=\(hit.owner) name=\(hit.name) bounds=\(Int(hit.bounds.width))x\(Int(hit.bounds.height))@\(Int(hit.bounds.minX)),\(Int(hit.bounds.minY))")
}
