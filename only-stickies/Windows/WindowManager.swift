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
    /// 现在开着几张便签。
    var openNoteCount: Int { controllers.count }
    var conflictResolutionProvider: ((StickyWindowController, String, String) -> StickyConflictResolution?)?
    private var controllers: [UUID: StickyWindowController] = [:]
    private var stickyOffsetIndex: Int = 0
    private var fileWatcher: FileWatcher?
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

    /// 某个 id 的便签现在开着吗。
    func isOpen(id: UUID) -> Bool {
        controllers[id] != nil
    }

    /// 拿到某个 id 的控制器（没开窗就是 nil）。
    func controller(for id: UUID) -> StickyWindowController? {
        controllers[id]
    }

    /// 跳到下一张便签。返回有没有跳。
    @discardableResult
    func focusNextSticky() -> Bool {
        let visible = controllers.values
            .compactMap { $0.window }
            .filter { $0.isVisible && !$0.isMiniaturized }
            .sorted { $0.windowNumber < $1.windowNumber }
        guard !visible.isEmpty else { return false }
        if let front = NSApp.keyWindow ?? NSApp.mainWindow, visible.contains(front) {
            return cycleSticky(from: front, backward: false)
        }
        visible[0].makeKeyAndOrderFront(nil)
        return true
    }

    @discardableResult
    func createNewSticky() -> StickyWindowController? {
        createSticky()
    }

    /// 正文和外观在开窗前一起保存，任一步失败都走同一套清理流程。
    @discardableResult
    func createSticky(
        text: String = "",
        color: NoteColor? = nil,
        fontSize: Double? = nil,
        fontFamily: NoteFontFamily? = nil,
        pinned: Bool = false
    ) -> StickyWindowController? {
        let screen = ScreenHelper.activeScreen()
        var frame = Frame.defaultCentered(on: screen)
        // Cascade new stickies by 20px to avoid stacking
        frame.origin.x += CGFloat(stickyOffsetIndex) * 20
        frame.origin.y -= CGFloat(stickyOffsetIndex) * 20
        stickyOffsetIndex += 1

        let id = UUID()
        let now = Date()
        let note = Note(
            id: id, color: color ?? SettingsStore.shared.defaultColor, frame: frame, pinned: pinned,
            fontFamily: fontFamily ?? .sans,
            // 新便签拿全局那份「新便签初始字号」开局，之后就是它自己的了。
            fontSize: fontSize ?? SettingsStore.shared.newStickyFontSize,
            createdAt: now, modifiedAt: now
        )
        do {
            try store.writeNote(id: id, body: text)
            // Also register the note in db.json so restoreAllNotes picks it up.
            var db = try store.loadDatabase()
            db.notes[id.uuidString] = note
            try store.saveDatabase(db)
        } catch {
            NSLog("Failed to create note: \(error)")
            Diagnostics.log("create note failed: \(error)")
            // 别在目录里留一个孤零零的 .md —— 用户看到的是"文件出来了，
            // 却没有便签打开"。清掉，再把原因说出来。
            try? store.removeNoteFile(id: id)
            presentCreationFailure(error)
            return nil
        }

        let controller = StickyWindowController(note: note, store: store, focusOnReady: true)
        controller.applyLoadedBody(text)
        wireCallbacks(controller, note: note)
        controllers[id] = controller
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        return controller
    }

    /// 新建便签失败时的提示。
    ///
    /// 做成可注入的：默认弹窗，测试里换成空实现（弹窗会卡住测试）。
    var creationFailurePresenter: ((Error) -> Void) = { error in
        let alert = NSAlert()
        alert.messageText = L10n.string("Could not create the sticky")
        alert.informativeText = L10n.string(
            "The storage location may be temporarily unavailable (iCloud Drive disconnected, permission expired, and so on). Try again in a moment, or check the storage location in Settings."
        )
        alert.alertStyle = .warning
        alert.addButton(withTitle: "好")
        alert.runModal()
    }

    /// 新建便签失败时把原因说出来。
    ///
    /// 以前只有一行 NSLog —— 用户按了 ⌘⇧N，什么都没发生，
    /// 也没人知道为什么。存储位置临时不可用（iCloud 断连、权限失效）
    /// 是会自己好的，值得重试一次。
    private func presentCreationFailure(_ error: Error) {
        creationFailurePresenter(error)
    }

    // MARK: - Restore

    /// 换存储位置后重新装载。
    ///
    /// 关掉现在开着的便签，换 store，重挂 FileWatcher，再把新位置里的
    /// 便签全部打开。以前这里只能让用户重启 App —— 换个目录就重启一次，
    /// 太重了，而且开着的那几张便签会直接消失。
    func reload(store newStore: NoteStore) {
        stickySearchController?.close()
        stickySearchController = nil
        for controller in controllers.values {
            // closeSticky 会先把内容落盘 —— 编辑器里可能还有
            // 没落盘的最后几个字，直接把控制器丢掉就丢了。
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
                let item = NSMenuItem(title: L10n.string("No Stickies"), action: nil, keyEquivalent: "")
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
            let item = NSMenuItem(title: L10n.string("Unable to Load Stickies"), action: nil, keyEquivalent: "")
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

    @discardableResult
    func deleteNote(id: UUID) -> Bool {
        // 索引写失败时，保留原文件和窗口，避免下次启动只剩空便签。
        do {
            var db = try store.loadDatabase()
            guard db.notes.removeValue(forKey: id.uuidString) != nil else { return false }
            try store.saveDatabase(db)
        } catch {
            NSLog("Failed to remove from db: \(error)")
            return false
        }
        controllers.removeValue(forKey: id)?.discardForDeletion()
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
        return true
    }

    // MARK: - Callbacks

    private func wireCallbacks(_ controller: StickyWindowController, note: Note) {
        controller.onContentConflict = { [weak self, weak controller] current, disk in
            guard let self, let controller else { return }
            self.resolveExternalConflict(for: controller, currentBody: current, diskBody: disk)
        }
        if let panel = controller.window as? StickyPanel {
            panel.onCycleWindow = { [weak self, weak panel] backward in
                guard let self, let panel else { return false }
                return self.cycleSticky(from: panel, backward: backward)
            }
        }
        controller.onFrameChange = { [weak self] frame in
            guard let self = self else { return }
            do {
                try self.store.updateNote(id: note.id) { $0.frame = frame }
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
        // 外部改动：合并成一次刷新。
        //
        // 一次保存可能连着发好几个文件事件（还有 iCloud 同步下来那一串）。
        // 这里不是"丢掉后来的事件"，而是把后面的事件合并进同一次刷新 ——
        // 刷新时读的是磁盘上最新的那份，所以最后一次改动一定看得到。
        DispatchQueue.main.async { [weak self] in
            self?.scheduleExternalRefresh()
        }
    }

    private func scheduleExternalRefresh() {
        guard !isExternalRefreshScheduled else { return }
        isExternalRefreshScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.externalRefreshDelay) { [weak self] in
            guard let self else { return }
            self.isExternalRefreshScheduled = false
            self.refreshAllOpenNotes()
        }
    }

    /// 外部改动的合并窗口。
    private static let externalRefreshDelay: TimeInterval = 0.25
    private var isExternalRefreshScheduled = false

    /// App 内语言变了 → 让每张便签重刷 tooltip 和右键菜单。
    func refreshLocalizedStrings() {
        for controller in controllers.values {
            controller.refreshLocalizedStrings()
        }
    }

    /// 把所有开着便签里还没落盘的内容写下去。
    ///
    /// App 退出前要走一趟 —— 不然最后几个字只存在于内存里。
    @discardableResult
    func flushAllPendingContent() -> Bool {
        for controller in controllers.values {
            controller.flushContentToDisk()
        }
        return !controllers.values.contains(where: \.hasPendingEdits)
    }

    /// 复制前必须把当前库的编辑写完，失败时不能继续导出旧内容或切库。
    func savedStorageURL() throws -> URL {
        guard flushAllPendingContent() else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSURLErrorKey: store.rootURL])
        }
        return store.rootURL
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

    private var resolvingConflicts = Set<UUID>()

    private func resolveExternalConflict(
        for controller: StickyWindowController,
        currentBody: String,
        diskBody: String
    ) {
        // 模态框会令原窗口失焦并再次 flush，不能重复弹窗或覆盖冲突版本。
        guard resolvingConflicts.insert(controller.noteID).inserted else { return }
        defer { resolvingConflicts.remove(controller.noteID) }
        let resolution: StickyConflictResolution?
        if let conflictResolutionProvider {
            resolution = conflictResolutionProvider(controller, currentBody, diskBody)
        } else {
            resolution = askUserToResolveConflict(for: controller)
        }
        guard let resolution, controllers[controller.noteID] === controller else { return }
        do {
            guard try store.readNote(id: controller.noteID) == diskBody,
                  controller.currentBody == currentBody else {
                scheduleExternalRefresh()
                return
            }
            if let duplicate = try controller.resolveConflict(resolution, diskBody: diskBody) {
                showDuplicate(duplicate)
            }
        } catch {
            NSLog("Failed to resolve external note conflict: \(error)")
        }
    }

    private func askUserToResolveConflict(for controller: StickyWindowController) -> StickyConflictResolution? {
        let alert = NSAlert()
        alert.messageText = L10n.string("This sticky changed in two places")
        alert.informativeText = L10n.string("The open sticky and the file on disk both changed. Choose which version to keep.")
        alert.alertStyle = .warning
        alert.addButton(withTitle: L10n.string("Keep Mine"))
        alert.addButton(withTitle: L10n.string("Use Disk Version"))
        alert.addButton(withTitle: L10n.string("Save Copy"))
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
