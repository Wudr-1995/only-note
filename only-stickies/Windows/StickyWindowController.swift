import AppKit

final class StickyPanel: NSPanel {
    weak var stickyController: StickyWindowController?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if StickyWindowController.isSourceModeShortcut(event) {
            stickyController?.toggleSourceMode()
            return true
        }
        if StickyWindowController.isCloseStickyShortcut(event) {
            performClose(nil)
            return true
        }
        if StickyWindowController.isIncreaseFontSizeShortcut(event) {
            stickyController?.adjustFontSize(by: 1)
            return true
        }
        if StickyWindowController.isDecreaseFontSizeShortcut(event) {
            stickyController?.adjustFontSize(by: -1)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

final class StickyWindowController: NSWindowController, NSWindowDelegate {
    let noteID: UUID
    let store: NoteStore
    weak var editor: MarkdownEditor?
    var onFrameChange: ((Frame) -> Void)?
    private(set) var currentColor: NoteColor
    private(set) var currentBody = ""
    private(set) var lastLoadedBody = ""

    private var isSourceMode = false
    // When true, take first responder as soon as the WKWebView reports ready.
    // Set only for stickies the user just created — restored/reopened stickies
    // leave focus alone so we don't steal it from whichever window is active.
    private var focusOnReady = false

    init(note: Note, store: NoteStore, focusOnReady: Bool = false) {
        self.noteID = note.id
        self.store = store
        self.focusOnReady = focusOnReady
        self.currentColor = note.color

        // NSPanel (not NSWindow) — .nonactivatingPanel is a NSPanel style
        // mask, not NSWindow. AppKit warns if you put it on NSWindow and
        // silently drops it, which broke our "show sticky without stealing
        // app focus" intent. The other flags (titled/closable/etc.) are
        // available on NSPanel.StyleMask too.
        let style: NSWindow.StyleMask = [
            .titled, .closable, .resizable, .miniaturizable, .nonactivatingPanel
        ]
        let rect = NSRect(origin: note.frame.origin, size: note.frame.size)
        let window = StickyPanel(
            contentRect: rect,
            styleMask: style,
            backing: .buffered,
            defer: false
        )
        window.title = ""
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.backgroundColor = NoteColorBridge.nsColor(for: note.color)
        window.level = note.pinned ? .floating : .normal
        window.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        window.delegate = nil   // set after super.init

        super.init(window: window)
        window.delegate = self
        window.stickyController = self

        window.setFrameAutosaveName("")   // we persist manually

        let editor = MarkdownEditor()
        editor.autoresizingMask = [.width, .height]
        editor.frame = window.contentView!.bounds
        window.contentView!.addSubview(editor)
        self.editor = editor
        self.editor?.delegate = self
        applyColor(note.color)
        editor.setAssetsRootURL(store.assetsURL)
        editor.setFontSize(SettingsStore.shared.defaultFontSize)
        editor.loadInitial()

        StickyContextMenu.install(on: window, controller: self)
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Frame persistence

    func windowDidMove(_ notification: Notification) { reportFrame() }
    func windowDidResize(_ notification: Notification) { reportFrame() }

    private func reportFrame() {
        guard let w = window else { return }
        let f = Frame(origin: w.frame.origin, size: w.frame.size)
        onFrameChange?(f)
    }

    // MARK: - Pin toggle

    func setPinned(_ pinned: Bool) {
        window?.level = pinned ? .floating : .normal
    }

    // MARK: - Color

    func setColor(_ color: NoteColor) {
        applyColor(color)
    }

    private func applyColor(_ color: NoteColor) {
        currentColor = color
        let backgroundColor = NoteColorBridge.nsColor(for: color)
        window?.backgroundColor = backgroundColor
        window?.contentView?.wantsLayer = true
        window?.contentView?.layer?.backgroundColor = backgroundColor.cgColor
        editor?.setBackgroundColor(NoteColorBridge.cssColor(for: color))
    }

    // MARK: - Font size

    func adjustFontSize(by delta: Double) {
        let current = editor?.fontSize ?? SettingsStore.shared.defaultFontSize
        SettingsStore.shared.defaultFontSize = current + delta
        editor?.setFontSize(SettingsStore.shared.defaultFontSize)
    }

    // MARK: - Source mode toggle

    static func isSourceModeShortcut(_ event: NSEvent) -> Bool {
        isCommandShortcut(event, charactersIgnoringModifiers: "e")
    }

    static func isCloseStickyShortcut(_ event: NSEvent) -> Bool {
        isCommandShortcut(event, charactersIgnoringModifiers: "w")
    }

    static func isIncreaseFontSizeShortcut(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags == .command || flags == [.command, .shift] else { return false }
        return event.charactersIgnoringModifiers == "=" || event.characters == "+"
    }

    static func isDecreaseFontSizeShortcut(_ event: NSEvent) -> Bool {
        isCommandShortcut(event, charactersIgnoringModifiers: "-")
    }

    private static func isCommandShortcut(
        _ event: NSEvent,
        charactersIgnoringModifiers: String
    ) -> Bool {
        guard event.type == .keyDown else { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        return flags == .command
            && event.charactersIgnoringModifiers?.lowercased() == charactersIgnoringModifiers
    }

    @objc func toggleSourceMode() {
        isSourceMode.toggle()
        editor?.setSourceMode(isSourceMode)
    }

    // MARK: - External content reconciliation

    func applyLoadedBody(_ body: String) {
        currentBody = body
        lastLoadedBody = body
        editor?.setContent(body)
    }

    func reconcileExternalBody(_ diskBody: String) -> StickyExternalChangeResult {
        let decision = NoteConflictResolver.decide(
            lastLoaded: lastLoadedBody,
            current: currentBody,
            disk: diskBody
        )
        switch decision {
        case .acceptDisk:
            applyLoadedBody(diskBody)
            return .acceptedDisk
        case .ignore:
            if diskBody == currentBody {
                lastLoadedBody = currentBody
            }
            return .synced
        case .conflict:
            return .conflict(current: currentBody, disk: diskBody)
        }
    }

    @discardableResult
    func resolveConflict(_ resolution: StickyConflictResolution, diskBody: String) throws -> Note? {
        switch resolution {
        case .keepMine:
            try store.writeNote(id: noteID, body: currentBody)
            lastLoadedBody = currentBody
            return nil
        case .useDiskVersion:
            applyLoadedBody(diskBody)
            return nil
        case .saveCopy:
            let db = try store.loadDatabase()
            guard let note = db.notes[noteID.uuidString] else {
                throw StickyConflictError.missingNote
            }
            let duplicate = try store.duplicateNote(from: note, body: diskBody)
            try store.writeNote(id: noteID, body: currentBody)
            lastLoadedBody = currentBody
            return duplicate
        }
    }

    // MARK: - Close behavior

    // Hide instead of close so the controller (and its WKWebView / editor)
    // stays alive. The user can re-show the sticky from Spotlight or by
    // double-clicking the .md file; permanent deletion is via right-click
    // → Delete (which actually tears everything down).
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        return false
    }

    // MARK: - Context menu helpers

    func persistColor(_ color: NoteColor) {
        do {
            var db = try store.loadDatabase()
            if var note = db.notes[noteID.uuidString] {
                note.color = color
                note.modifiedAt = Date()
                db.notes[noteID.uuidString] = note
                try store.saveDatabase(db)
            }
        } catch {
            NSLog("Failed to persist color: \(error)")
        }
    }

    func togglePin() {
        do {
            var db = try store.loadDatabase()
            if var note = db.notes[noteID.uuidString] {
                note.pinned.toggle()
                setPinned(note.pinned)
                note.modifiedAt = Date()
                db.notes[noteID.uuidString] = note
                try store.saveDatabase(db)
            }
        } catch {
            NSLog("Failed to toggle pin: \(error)")
        }
    }

    func revealInFinder() {
        let url = (try? store.noteURL(for: noteID)) ?? URL(fileURLWithPath: "/")
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func requestDelete() {
        let alert = NSAlert()
        alert.messageText = "Delete this sticky?"
        alert.informativeText = "The .md file will be moved to the Trash. This cannot be undone."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        WindowManager.shared?.deleteNote(id: noteID)
        window?.orderOut(nil)
        window?.close()
    }
}

extension StickyWindowController: MarkdownEditorDelegate {
    func editor(_ editor: MarkdownEditor, didChangeContent content: String) {
        currentBody = content
        do {
            try store.writeNote(id: noteID, body: content)
            var db = try store.loadDatabase()
            if db.notes[noteID.uuidString] == nil {
                // Defensive: note wasn't in the db yet (e.g. opened from
                // file directly). Register it now so future restarts work.
                let frame: Frame = (window?.frame).map {
                    Frame(origin: $0.origin, size: $0.size)
                } ?? Frame.defaultCentered(on: ScreenHelper.activeScreen())
                db.notes[noteID.uuidString] = Note(
                    id: noteID,
                    color: SettingsStore.shared.defaultColor,
                    frame: frame,
                    pinned: false,
                    createdAt: Date(),
                    modifiedAt: Date()
                )
            } else {
                db.notes[noteID.uuidString]?.modifiedAt = Date()
            }
            try store.saveDatabase(db)
        } catch {
            NSLog("Failed to write note: \(error)")
        }
    }

    func editorDidBecomeReady(_ editor: MarkdownEditor) {
        do {
            let body = try store.readNote(id: noteID)
            applyLoadedBody(body)
        } catch {
            NSLog("Failed to read note: \(error)")
        }
        if focusOnReady {
            focusOnReady = false
            editor.focus()
        }
    }

    func editor(_ editor: MarkdownEditor, didReceiveDroppedFiles urls: [URL]) {
        let markdowns = urls.compactMap { url -> String? in
            do {
                return try store.importImageAsset(for: noteID, from: url)
            } catch {
                NSLog("Failed to import dropped image asset: \(error)")
                return nil
            }
        }
        guard !markdowns.isEmpty else { return }
        editor.insertMarkdown(markdowns.joined(separator: "\n"))
    }

    func editor(_ editor: MarkdownEditor, didReceivePastedImageAssets assets: [MarkdownEditorImageAsset]) {
        let markdowns = assets.compactMap { asset -> String? in
            do {
                switch asset {
                case .file(let url):
                    return try store.importImageAsset(for: noteID, from: url)
                case .data(let data, let preferredFileName):
                    return try store.importImageAssetData(
                        data,
                        for: noteID,
                        preferredFileName: preferredFileName
                    )
                }
            } catch {
                NSLog("Failed to import pasted image asset: \(error)")
                return nil
            }
        }
        guard !markdowns.isEmpty else { return }
        editor.insertMarkdown(markdowns.joined(separator: "\n"))
    }
}

enum StickyExternalChangeResult: Equatable {
    case synced
    case acceptedDisk
    case conflict(current: String, disk: String)
}

enum StickyConflictResolution {
    case keepMine
    case useDiskVersion
    case saveCopy
}

enum StickyConflictError: Error {
    case missingNote
}
