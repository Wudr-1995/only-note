import AppKit

enum StickyContextMenu {
    static func install(on window: NSWindow, controller: StickyWindowController) {
        let menu = NSMenu()

        // Color submenu
        let colorItem = NSMenuItem(title: "Color", action: nil, keyEquivalent: "")
        let colorMenu = NSMenu()
        for color in NoteColor.allCases {
            let item = NSMenuItem(title: color.rawValue.capitalized,
                                  action: #selector(StickyContextMenuActions.setColor(_:)),
                                  keyEquivalent: "")
            item.target = StickyContextMenuActions.shared
            item.representedObject = ["controller": controller, "color": color.rawValue]
            colorMenu.addItem(item)
        }
        colorItem.submenu = colorMenu
        menu.addItem(colorItem)

        // Pin toggle
        let pinItem = NSMenuItem(title: "Pin on Top",
                                 action: #selector(StickyContextMenuActions.togglePin(_:)),
                                 keyEquivalent: "")
        pinItem.target = StickyContextMenuActions.shared
        pinItem.representedObject = ["controller": controller]
        menu.addItem(pinItem)

        // Reveal in Finder
        let revealItem = NSMenuItem(title: "Reveal in Finder",
                                    action: #selector(StickyContextMenuActions.revealInFinder(_:)),
                                    keyEquivalent: "")
        revealItem.target = StickyContextMenuActions.shared
        revealItem.representedObject = ["controller": controller]
        menu.addItem(revealItem)

        menu.addItem(NSMenuItem.separator())

        // Delete
        let deleteItem = NSMenuItem(title: "Delete",
                                    action: #selector(StickyContextMenuActions.delete(_:)),
                                    keyEquivalent: "")
        deleteItem.target = StickyContextMenuActions.shared
        deleteItem.representedObject = ["controller": controller]
        menu.addItem(deleteItem)

        window.contentView?.menu = menu
        controller.editor?.installContextMenu(menu)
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
