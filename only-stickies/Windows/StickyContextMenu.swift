import AppKit

enum StickyContextMenu {
    static func install(on window: NSWindow, controller: StickyWindowController) {
        let menu = NSMenu()

        menu.addItem(NSMenuItem(title: L10n.string("Cut"),
                                action: #selector(NSText.cut(_:)),
                                keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: L10n.string("Copy"),
                                action: #selector(NSText.copy(_:)),
                                keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: L10n.string("Paste"),
                                action: #selector(NSText.paste(_:)),
                                keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())

        // Color submenu
        let colorItem = NSMenuItem(title: L10n.string("Color"), action: nil, keyEquivalent: "")
        let colorMenu = NSMenu()
        for color in NoteColor.allCases {
            let item = NSMenuItem(title: color.displayName(),
                                  action: #selector(StickyContextMenuActions.setColor(_:)),
                                  keyEquivalent: "")
            item.target = StickyContextMenuActions.shared
            item.image = swatchImage(for: color)
            item.representedObject = ["controller": controller, "color": color.rawValue]
            item.state = color == controller.currentColor ? .on : .off
            colorMenu.addItem(item)
        }
        colorItem.submenu = colorMenu
        menu.addItem(colorItem)

        // Pin toggle
        let pinItem = NSMenuItem(title: L10n.string("Pin on Top"),
                                 action: #selector(StickyContextMenuActions.togglePin(_:)),
                                 keyEquivalent: "")
        pinItem.target = StickyContextMenuActions.shared
        pinItem.representedObject = ["controller": controller]
        menu.addItem(pinItem)

        // Reveal in Finder
        let revealItem = NSMenuItem(title: L10n.string("Reveal in Finder"),
                                    action: #selector(StickyContextMenuActions.revealInFinder(_:)),
                                    keyEquivalent: "")
        revealItem.target = StickyContextMenuActions.shared
        revealItem.representedObject = ["controller": controller]
        menu.addItem(revealItem)

        menu.addItem(NSMenuItem.separator())

        // Delete
        let deleteItem = NSMenuItem(title: L10n.string("Delete"),
                                    action: #selector(StickyContextMenuActions.delete(_:)),
                                    keyEquivalent: "")
        deleteItem.target = StickyContextMenuActions.shared
        deleteItem.representedObject = ["controller": controller]
        menu.addItem(deleteItem)

        window.contentView?.menu = menu
        controller.editor?.installContextMenu(menu)
    }

    static func updateColorItems(in menu: NSMenu, for controller: StickyWindowController) {
        guard let colorMenu = menu.item(withTitle: L10n.string("Color"))?.submenu else { return }

        for item in colorMenu.items {
            guard let dict = item.representedObject as? [String: Any],
                  let raw = dict["color"] as? String,
                  let color = NoteColor(rawValue: raw) else { continue }
            item.state = color == controller.currentColor ? .on : .off
        }
    }

    static func swatchImage(for color: NoteColor) -> NSImage {
        let size = NSSize(width: 14, height: 14)
        let image = NSImage(size: size)
        image.lockFocus()

        let rect = NSRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)
        let path = NSBezierPath(roundedRect: rect, xRadius: 3, yRadius: 3)
        NoteColorBridge.nsColor(for: color).setFill()
        path.fill()
        NSColor.separatorColor.setStroke()
        path.lineWidth = 1
        path.stroke()

        image.unlockFocus()
        image.isTemplate = false
        return image
    }
}

final class StickyContextMenuActions: NSObject {
    static let shared = StickyContextMenuActions()

    @objc func setColor(_ sender: NSMenuItem) {
        guard let dict = sender.representedObject as? [String: Any],
              let controller = dict["controller"] as? StickyWindowController,
              let raw = dict["color"] as? String,
              let color = NoteColor(rawValue: raw) else { return }
        controller.setColor(color)
        controller.persistColor(color)
        if let menu = controller.window?.contentView?.menu {
            StickyContextMenu.updateColorItems(in: menu, for: controller)
        }
    }

    @objc func togglePin(_ sender: NSMenuItem) {
        guard let dict = sender.representedObject as? [String: Any],
              let controller = dict["controller"] as? StickyWindowController else { return }
        controller.togglePin()
    }

    @objc func revealInFinder(_ sender: NSMenuItem) {
        guard let dict = sender.representedObject as? [String: Any],
              let controller = dict["controller"] as? StickyWindowController else { return }
        controller.revealInFinder()
    }

    @objc func delete(_ sender: NSMenuItem) {
        guard let dict = sender.representedObject as? [String: Any],
              let controller = dict["controller"] as? StickyWindowController else { return }
        controller.requestDelete()
    }
}
