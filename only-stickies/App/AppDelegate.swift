import AppKit
import Carbon.HIToolbox
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var windowManager: WindowManager?
    var hotkey: HotkeyManager?
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Build window manager
        let resolved = SettingsStore.shared.resolveStorageBookmark()
        let storageURL = resolved ?? SettingsStore.shared.notesRootURL
        if resolved != nil {
            _ = storageURL.startAccessingSecurityScopedResource()
        }
        let store: NoteStore
        do {
            store = try NoteStore(rootURL: storageURL)
        } catch {
            NSLog("Failed to init NoteStore: \(error)")
            return
        }
        let wm = WindowManager(store: store)
        self.windowManager = wm

        NSApp.mainMenu = Self.buildMainMenu(windowManager: wm, appDelegate: self)

        wm.restoreAllNotes()

        hotkey = HotkeyManager(
            keyCode: UInt32(kVK_ANSI_N),
            modifiers: UInt32(cmdKey | shiftKey),
            handler: { [weak self] in
                self?.windowManager?.createNewStickyFromMenu()
            }
        )
        _ = hotkey?.register()

        if !SettingsStore.shared.hasOnboarded {
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 480, height: 260),
                styleMask: [.titled, .closable],
                backing: .buffered, defer: false
            )
            win.title = "only-stickies"
            win.contentView = NSHostingView(rootView: OnboardingView())
            win.center()
            win.makeKeyAndOrderFront(nil)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false   // keep app running when all windows close
    }

    static func buildMainMenu(
        windowManager wm: WindowManager,
        appDelegate: AppDelegate? = nil
    ) -> NSMenu {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        let settingsItem = NSMenuItem(
            title: "Settings…",
            action: #selector(openSettingsWindowFromMenu(_:)),
            keyEquivalent: ","
        )
        settingsItem.target = appDelegate
        appMenu.addItem(settingsItem)
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(NSMenuItem(title: "Quit only-stickies",
                                   action: #selector(NSApplication.terminate(_:)),
                                   keyEquivalent: "q"))
        appMenuItem.submenu = appMenu

        let fileMenuItem = NSMenuItem(title: "File", action: nil, keyEquivalent: "")
        mainMenu.addItem(fileMenuItem)
        let fileMenu = NSMenu(title: "File")
        let newItem = NSMenuItem(title: "New Sticky",
                                 action: #selector(WindowManager.createNewStickyFromMenu),
                                 keyEquivalent: "n")
        fileMenu.addItem(newItem)
        newItem.target = wm
        let closeItem = NSMenuItem(title: "Close Sticky",
                                   action: #selector(closeStickyFromMenu(_:)),
                                   keyEquivalent: "w")
        closeItem.target = appDelegate
        fileMenu.addItem(closeItem)
        let openStickyItem = NSMenuItem(title: "Open Sticky…",
                                        action: #selector(WindowManager.openStickySearchFromMenu),
                                        keyEquivalent: "o")
        openStickyItem.keyEquivalentModifierMask = [.command, .shift]
        openStickyItem.target = wm
        fileMenu.addItem(openStickyItem)
        let showStickyItem = NSMenuItem(title: "Show Sticky", action: nil, keyEquivalent: "")
        let showStickyMenu = NSMenu(title: "Show Sticky")
        showStickyMenu.delegate = wm
        showStickyItem.submenu = showStickyMenu
        fileMenu.addItem(showStickyItem)
        fileMenuItem.submenu = fileMenu

        let editMenuItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(NSMenuItem(title: "Undo",
                                    action: Selector(("undo:")),
                                    keyEquivalent: "z"))
        editMenu.addItem(NSMenuItem(title: "Redo",
                                    action: Selector(("redo:")),
                                    keyEquivalent: "Z"))
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(NSMenuItem(title: "Cut",
                                    action: #selector(NSText.cut(_:)),
                                    keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "Copy",
                                    action: #selector(NSText.copy(_:)),
                                    keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "Paste",
                                    action: #selector(NSText.paste(_:)),
                                    keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(NSMenuItem(title: "Select All",
                                    action: #selector(NSText.selectAll(_:)),
                                    keyEquivalent: "a"))
        editMenuItem.submenu = editMenu

        return mainMenu
    }

    func application(_ sender: NSApplication, openFile filename: String) -> Bool {
        // Spotlight / "Open With" → route to existing window if any
        guard let wm = windowManager else { return false }
        let url = URL(fileURLWithPath: filename)
        return wm.openNote(at: url)
    }

    @objc private func openSettingsWindowFromMenu(_ sender: Any?) {
        if let settingsWindow {
            settingsWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 320),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Settings"
        window.contentView = NSHostingView(rootView: SettingsView())
        window.delegate = self
        window.center()
        window.makeKeyAndOrderFront(nil)
        settingsWindow = window
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func closeStickyFromMenu(_ sender: Any?) {
        WindowManager.shared?.closeFrontmostSticky()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if sender === settingsWindow {
            sender.orderOut(nil)
            return false
        }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === settingsWindow {
            settingsWindow = nil
        }
    }
}
