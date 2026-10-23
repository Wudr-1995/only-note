import AppKit

final class WindowManager: NSObject, NSMenuDelegate {
    static private(set) weak var shared: WindowManager?

    private struct ShowStickyMenuEntry {
        let note: Note
        let baseTitle: String
    }

    private static let showStickyMenuDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Taipei")
        formatter.dateFormat = "M/d HH:mm"
        return formatter
    }()

    private(set) var store: NoteStore
    var conflictResolutionProvider: ((StickyWindowController, String, String) -> StickyConflictResolution?)?
    private var controllers: [UUID: StickyWindowController] = [:]
    private var stickyOffsetIndex: Int = 0
    private var fileWatcher: FileWatcher?
    private var lastExternalCheck: Date = .distantPast
    private var stickySearchController: StickySearchWindowController?

    init(store: NoteStore) {
        self.store = store
        super.init()
        WindowManager.shared = self
        let watcher = try? FileWatcher(url: store.notesURL) { [weak self] _ in
            self?.handleExternalChange()
        }
        self.fileWatcher = watcher
    }

    // MARK: - Create

    @objc func createNewStickyFromMenu() {
        _ = createNewSticky()
    }

    @discardableResult
    func createNewSticky() -> StickyWindowController? {
        let screen = ScreenHelper.activeScreen()
        var frame = Frame.defaultCentered(on: screen)
        // Cascade new stickies by 20px to avoid stacking
        frame.origin.x += CGFloat(stickyOffsetIndex) * 20
        frame.origin.y -= CGFloat(stickyOffsetIndex) * 20
        stickyOffsetIndex += 1

        let id = UUID()
        let now = Date()
        let note = Note(
            id: id, color: SettingsStore.shared.defaultColor, frame: frame, pinned: false,
            // 新便签拿全局那份「新便签初始字号」开局，之后就是它自己的了。
            fontSize: SettingsStore.shared.newStickyFontSize,
            createdAt: now, modifiedAt: now
        )
        do {
            try store.writeNote(id: id, body: "")
            // Also register the note in db.json so restoreAllNotes picks it up.
            var db = try store.loadDatabase()
            db.notes[id.uuidString] = note
            try store.saveDatabase(db)
        } catch {
            NSLog("Failed to create note: \(error)")
            return nil
        }

        let controller = StickyWindowController(note: note, store: store, focusOnReady: true)
        wireCallbacks(controller, note: note)
        controllers[id] = controller
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        return controller
    }

    // MARK: - Restore

    /// 换存储位置后重新装载。
    ///
    /// 关掉现在开着的便签，换 store，重挂 FileWatcher，再把新位置里的
    /// 便签全部打开。以前这里只能让用户重启 App —— 换个目录就重启一次，
    /// 太重了，而且开着的那几张便签会直接消失。
    func reload(store newStore: NoteStore) {
        for controller in controllers.values {
            // 编辑器里可能还有没落盘的最后几个字，先写进旧位置。
            controller.flushContentToDisk()
            controller.closeSticky()
        }
        controllers.removeAll()
        store = newStore
        fileWatcher?.stop()
        fileWatcher = try? FileWatcher(url: newStore.notesURL) { [weak self] _ in
            self?.handleExternalChange()
        }
        restoreAllNotes()
    }

    func restoreAllNotes() {
        let db: Database
        do {
            db = try store.loadDatabase()
        } catch {
            NSLog("Failed to load db.json: \(error)")
            return
        }
        for note in db.notes.values {
            let controller = StickyWindowController(note: note, store: store)
            wireCallbacks(controller, note: note)
            controllers[note.id] = controller
            controller.showWindow(nil)
        }
    }

    // MARK: - Open from file (Spotlight)

    @discardableResult
    func openNote(at url: URL) -> Bool {
        let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent)
        guard let noteID = id else { return false }
        return showSticky(id: noteID)
    }

    // MARK: - Search

    @objc func openStickySearchFromMenu() {
        if stickySearchController == nil {
            stickySearchController = StickySearchWindowController(store: store) { [weak self] id in
                _ = self?.showSticky(id: id)
            }
        }
        stickySearchController?.showSearch()
    }

    // MARK: - Show from menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        populateShowStickyMenu(menu)
    }

    func populateShowStickyMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        do {
            let db = try store.loadDatabase()
            let notes = db.notes.values.sorted {
                if $0.modifiedAt == $1.modifiedAt {
                    return $0.createdAt > $1.createdAt
                }
                return $0.modifiedAt > $1.modifiedAt
            }

            guard !notes.isEmpty else {
                let item = NSMenuItem(title: "No Stickies", action: nil, keyEquivalent: "")
                item.isEnabled = false
                menu.addItem(item)
                return
            }

            let entries = notes.map { note -> ShowStickyMenuEntry in
                let body = (try? store.readNote(id: note.id)) ?? ""
                return ShowStickyMenuEntry(note: note, baseTitle: TitleExtractor.extract(from: body))
            }
            let duplicateTitles = Set(Dictionary(grouping: entries, by: \.baseTitle)
                .filter { $0.value.count > 1 }
                .map(\.key))

            for entry in entries {
                let note = entry.note
                let item = NSMenuItem(
                    title: title(for: entry, duplicateTitles: duplicateTitles),
                    action: #selector(openStickyFromMenu(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = note.id.uuidString
                item.state = isStickyVisible(id: note.id) ? .on : .off
                menu.addItem(item)
            }
        } catch {
            let item = NSMenuItem(title: "Unable to Load Stickies", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
    }

    private func title(for entry: ShowStickyMenuEntry, duplicateTitles: Set<String>) -> String {
        guard duplicateTitles.contains(entry.baseTitle) else {
            return entry.baseTitle
        }
        let timestamp = Self.showStickyMenuDateFormatter.string(from: entry.note.modifiedAt)
        return "\(entry.baseTitle)  \(timestamp)"
    }

    private func isStickyVisible(id: UUID) -> Bool {
        controllers[id]?.window?.isVisible == true
    }

    @objc func openStickyFromMenu(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? String,
              let id = UUID(uuidString: value) else {
            return
        }
        _ = showSticky(id: id)
    }

    @discardableResult
    func showSticky(id noteID: UUID) -> Bool {
        if let existing = controllers[noteID] {
            existing.window?.makeKeyAndOrderFront(nil)
            return true
        }
        do {
            let db = try store.loadDatabase()
            guard let note = db.notes[noteID.uuidString] else { return false }
            let controller = StickyWindowController(note: note, store: store)
            wireCallbacks(controller, note: note)
            controllers[note.id] = controller
            controller.showWindow(nil)
            controller.window?.makeKeyAndOrderFront(nil)
            return true
        } catch {
            return false
        }
    }

    func closeFrontmostSticky() {
        if let controller = (NSApp.keyWindow as? StickyPanel)?.stickyController
            ?? (NSApp.mainWindow as? StickyPanel)?.stickyController {
            controller.closeSticky()
            return
        }

        let frontmostController = NSApp.orderedWindows
            .compactMap { ($0 as? StickyPanel)?.stickyController }
            .first { $0.window?.isVisible == true }
        frontmostController?.closeSticky()
    }

    @discardableResult
    func cycleSticky(from current: NSWindow, backward: Bool) -> Bool {
        // Window numbers keep a stable order as focus changes, unlike the
        // application's front-to-back orderedWindows array.
        let windows = controllers.values.compactMap(\.window)
            .filter { $0.isVisible && !$0.isMiniaturized }
            .sorted { $0.windowNumber < $1.windowNumber }
        guard let index = windows.firstIndex(where: { $0 === current }) else { return false }
        let next = (index + (backward ? windows.count - 1 : 1)) % windows.count
        windows[next].makeKeyAndOrderFront(nil)
        return true
    }

    // MARK: - Delete

    func deleteNote(id: UUID) {
        // Move .md to trash; fall back to permanent delete if Trash is
        // unavailable (e.g. external volume).
        if let url = try? store.noteURL(for: id) {
            do {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
            } catch {
                do {
                    try FileManager.default.removeItem(at: url)
                } catch let deleteError {
                    NSLog("Failed to delete note file: \(deleteError)")
                }
            }
        }
        // Remove from db even if file deletion failed — otherwise the
        // user can never delete this note. The worst case is a single
        // orphan .md file, which is better than a stuck note.
        do {
            var db = try store.loadDatabase()
            db.notes.removeValue(forKey: id.uuidString)
            try store.saveDatabase(db)
        } catch {
            NSLog("Failed to remove from db: \(error)")
        }
        controllers[id] = nil
    }

    // MARK: - Callbacks

    private func wireCallbacks(_ controller: StickyWindowController, note: Note) {
        if let panel = controller.window as? StickyPanel {
            panel.onCycleWindow = { [weak self, weak panel] backward in
                guard let self, let panel else { return false }
                return self.cycleSticky(from: panel, backward: backward)
            }
        }
        controller.onFrameChange = { [weak self] frame in
            guard let self = self else { return }
            do {
                var db = try self.store.loadDatabase()
                guard var existing = db.notes[note.id.uuidString] else { return }
                existing.frame = frame
                existing.modifiedAt = Date()
                db.notes[note.id.uuidString] = existing
                try self.store.saveDatabase(db)
            } catch {
                NSLog("Failed to persist frame: \(error)")
            }
        }
        // Close behavior is handled in StickyWindowController.windowShouldClose
        // (hides the window instead of deallocating it; right-click → Delete
        // is the only path that actually tears the window/controller down).
    }

    // MARK: - External Reload

    private func handleExternalChange() {
        // Skip events that fire as a direct result of our own
        // writeNote / saveDatabase. Without this, every keystroke
        // round-trips through the file watcher and gets pushed back
        // into the editor via setContent, which resets the caret to
        // the start of the document.
        if NoteStore.isWithinSelfWriteSuppressionWindow() {
            return
        }

        // Debounce: events can fire multiple times for one save
        let now = Date()
        guard now.timeIntervalSince(lastExternalCheck) > 0.3 else { return }
        lastExternalCheck = now

        DispatchQueue.main.async { [weak self] in
            self?.refreshAllOpenNotes()
        }
    }

    func refreshAllOpenNotes() {
        for (id, controller) in controllers {
            guard controller.editor != nil else { continue }
            do {
                let body = try store.readNote(id: id)
                switch controller.reconcileExternalBody(body) {
                case .synced, .acceptedDisk:
                    break
                case let .conflict(current, disk):
                    resolveExternalConflict(
                        for: controller,
                        currentBody: current,
                        diskBody: disk
                    )
                }
            } catch {
                NSLog("Failed to refresh note: \(error)")
            }
        }
    }

    private func resolveExternalConflict(
        for controller: StickyWindowController,
        currentBody: String,
        diskBody: String
    ) {
        let resolution = conflictResolutionProvider?(controller, currentBody, diskBody)
            ?? askUserToResolveConflict(for: controller)
        guard let resolution else { return }
        do {
            if let duplicate = try controller.resolveConflict(resolution, diskBody: diskBody) {
                showDuplicate(duplicate)
            }
        } catch {
            NSLog("Failed to resolve external note conflict: \(error)")
        }
    }

    private func askUserToResolveConflict(for controller: StickyWindowController) -> StickyConflictResolution? {
        let alert = NSAlert()
        alert.messageText = "This sticky changed in two places"
        alert.informativeText = "The open sticky and the file on disk both changed. Choose which version to keep."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Keep Mine")
        alert.addButton(withTitle: "Use Disk Version")
        alert.addButton(withTitle: "Save Copy")
        controller.window?.makeKeyAndOrderFront(nil)
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            return .keepMine
        case .alertSecondButtonReturn:
            return .useDiskVersion
        case .alertThirdButtonReturn:
            return .saveCopy
        default:
            return nil
        }
    }

    private func showDuplicate(_ note: Note) {
        let controller = StickyWindowController(note: note, store: store)
        wireCallbacks(controller, note: note)
        controllers[note.id] = controller
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }
}
