import AppKit
import Carbon.HIToolbox
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    var windowManager: WindowManager?
    var hotkey: HotkeyManager?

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

        // Build menu
        let mainMenu = NSMenu()

        // App menu
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        // action = nil routes Cmd+, through the responder chain to the
        // SwiftUI Settings scene's standard showSettingsWindow: handler.
        let settingsItem = NSMenuItem(title: "Settings…", action: nil, keyEquivalent: ",")
        appMenu.addItem(settingsItem)
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(NSMenuItem(title: "Quit only-stickies",
                                   action: #selector(NSApplication.terminate(_:)),
                                   keyEquivalent: "q"))
        appMenuItem.submenu = appMenu

        // File menu
        let fileMenuItem = NSMenuItem()
        mainMenu.addItem(fileMenuItem)
        let fileMenu = NSMenu(title: "File")
        let newItem = NSMenuItem(title: "New Sticky",
                                 action: #selector(WindowManager.createNewStickyFromMenu),
                                 keyEquivalent: "n")
        fileMenu.addItem(newItem)
        newItem.target = wm
        let closeItem = NSMenuItem(title: "Close Sticky",
                                   action: #selector(NSWindow.performClose(_:)),
                                   keyEquivalent: "w")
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

        NSApp.mainMenu = mainMenu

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

    func application(_ sender: NSApplication, openFile filename: String) -> Bool {
        // Spotlight / "Open With" → route to existing window if any
        guard let wm = windowManager else { return false }
        let url = URL(fileURLWithPath: filename)
        return wm.openNote(at: url)
    }
}
