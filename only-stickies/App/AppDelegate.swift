import AppKit
import Carbon.HIToolbox
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var windowManager: WindowManager?
    var hotkey: HotkeyManager?
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    /// 本地 socket 服务端 —— 给 `onlystick` CLI 用。
    private let cliServer = CLIServer()
    private var cliRouter: CLICommandRouter?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 先装诊断日志 —— 后面任何一步出错都希望留下记录。
        Diagnostics.install()

        // 语言要在建菜单之前定下来 —— 菜单标题是建的时候定死的。
        LanguageModel.shared.set(LanguageModel.shared.option)

        // Build window manager
        let store: NoteStore
        if Self.isRunningUnderTests {
            // 测试宿主就是那个 App —— 它会按用户设置打开**真实的** notes 库。
            // 测试跑完宿主退出时会 flush 一遍，于是测试期间在真实库里产生的
            // 一切副作用都会落到用户的文件上。
            // （2026-10-23 就这么把用户所有便签清空了。）
            // 测试期间一律用临时目录，真实库一根手指都不碰。
            let testRoot = FileManager.default.temporaryDirectory
                .appendingPathComponent("only-stickies-tests-\(UUID().uuidString)")
            do {
                store = try NoteStore(
                    rootURL: testRoot,
                    legacyFontSize: SettingsStore.shared.newStickyFontSize
                )
            } catch {
                NSLog("Failed to init NoteStore for tests: \(error)")
                return
            }
        } else {
            let resolved = SettingsStore.shared.resolveStorageBookmark()
            let storageURL = resolved ?? SettingsStore.shared.notesRootURL
            if resolved != nil {
                _ = storageURL.startAccessingSecurityScopedResource()
            }
            do {
                // 老库没有 fontSize 字段，解码时用当时那份全局值顶上，
                // 已有便签的字号才不会在升级后跳掉。
                store = try NoteStore(
                    rootURL: storageURL,
                    legacyFontSize: SettingsStore.shared.newStickyFontSize
                )
            } catch {
                NSLog("Failed to init NoteStore: \(error)")
            Diagnostics.log("NoteStore init failed: \(error)")
                return
            }
        }
        let wm = WindowManager(store: store)
        self.windowManager = wm

        warnAboutUnreachableStorage()

        NSApp.mainMenu = Self.buildMainMenu(windowManager: wm, appDelegate: self)
        observeLanguageChanges()
        startCLIServer(for: wm)

        wm.restoreAllNotes()

        Diagnostics.log("storage: \(store.rootURL.path)")
        Diagnostics.log("notes restored: \(wm.openNoteCount)")

        // 上一次崩了？告诉用户 —— 崩溃报告是给开发者看的格式，
        // 用户得知道"上次它炸了"，才有机会把日志发出来。
        //
        // **测试宿主里绝对不能弹模态框**：模态会话会把整个进程的
        // action 派发挡掉（`sendAction` 一律返回 false），
        // 后面所有跟按钮 / 菜单有关的测试会全挂。
        if Diagnostics.hasCrashReport(), !Self.isRunningUnderTests {
            presentCrashNotice()
        }

        // db.json 读不出来要说出来。静默地从空库开始的话，
        // 用户看到的是"便签全没了" —— 实际上只是索引坏了，
        // notes/ 里的正文可能都还在。
        if let problem = store.lastDatabaseProblem, !Self.isRunningUnderTests {
            presentDatabaseProblem(problem)
        }

        hotkey = HotkeyManager(
            keyCode: UInt32(kVK_ANSI_N),
            modifiers: UInt32(cmdKey | shiftKey),
            handler: { [weak self] in
                self?.windowManager?.createNewStickyFromMenu()
            }
        )
        _ = hotkey?.register()

        if !SettingsStore.shared.hasOnboarded {
            showOnboardingWindow()
        }
    }

    /// 欢迎页。
    ///
    /// 挑完目录立刻生效（存书签 + 重载存储），窗口一关就算 onboarding 完。
    private func showOnboardingWindow() {
        let win = NSWindow(
            contentRect: NSRect(
                x: 0, y: 0,
                width: OnboardingView.windowWidth,
                height: OnboardingView.windowHeight
            ),
            styleMask: [.titled, .closable],
            backing: .buffered, defer: false
        )
        win.title = "only-stickies"
        weak let weakWindow = win
        let content = OnboardingView(
            onStorageLocationChosen: { [weak self] url in
                self?.applyOnboardingStorageLocation(url)
            },
            onFinish: { [weak self] createsSticky in
                OnboardingActions.finish()
                if createsSticky {
                    self?.windowManager?.createNewSticky()
                }
                weakWindow?.close()
            }
        )
        win.contentView = NSHostingView(rootView: content
            .environmentObject(LanguageModel.shared))
        win.center()
        win.makeKeyAndOrderFront(nil)
        onboardingWindow = win
    }

    /// 欢迎页里选了存储位置。
    ///
    /// 存书签之后**立刻重载** —— 以前只存书签，用户挑的目录要等到下次
    /// 启动才真的用上，中途写进去的便签还落在旧目录里。
    func applyOnboardingStorageLocation(_ url: URL?) {
        guard windowManager?.flushAllPendingContent() != false else {
            showUnsavedChanges()
            return
        }
        OnboardingActions.applyStorageLocation(url)
        reloadStorage()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false   // keep app running when all windows close
    }

    /// 现在是不是跑在 XCTest 里。
    ///
    /// 单元测试的宿主就是这个 App，本体（不是 mock）—— 它会按用户设置
    /// 打开真实的 notes 库。测试期间必须把真实库隔开。
    static var isRunningUnderTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || NSClassFromString("XCTestCase") != nil
    }

    private func showUnsavedChanges() {
        let alert = NSAlert()
        alert.messageText = L10n.string("Some stickies could not be saved. Check the storage location and try again.")
        alert.alertStyle = .warning
        alert.runModal()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard windowManager?.flushAllPendingContent() == false else { return .terminateNow }
        showUnsavedChanges()
        return .terminateCancel
    }

    /// 退出前把还没落盘的内容写下去。
    ///
    /// 正文是节流写盘的（停手 0.4 秒才落盘），所以退出的那一刻
    /// 可能还有最后几个字只在内存里。
    func applicationWillTerminate(_ notification: Notification) {
        windowManager?.flushAllPendingContent()
        cliServer.stop()
    }

    /// 上一次崩了 —— 告诉用户。
    ///
    /// macOS 的 .ips 崩溃报告是给开发者看的格式，用户不会去翻。
    /// 这里给一句人话 + 一个"看日志"的入口，用户报问题时能把日志发出来。
    private func presentCrashNotice() {
        let alert = NSAlert()
        alert.messageText = L10n.string("only-stickies crashed last time")
        alert.informativeText = L10n.string(
            "The crash log has been saved. You can open it and attach it when reporting the problem — it helps a lot."
        )
        alert.alertStyle = .warning
        alert.addButton(withTitle: L10n.string("Open Logs"))
        alert.addButton(withTitle: L10n.string("OK"))
        if alert.runModal() == .alertFirstButtonReturn {
            Diagnostics.revealLogs()
        }
        Diagnostics.clearCrashReport()
    }

    /// 起本地 socket 服务端，让 CLI 能控制这个 App。
    ///
    /// **测试宿主里不起** —— 免得测试跟别的进程抢同一个 socket。
    private func startCLIServer(for windowManager: WindowManager) {
        guard !Self.isRunningUnderTests else { return }
        let router = CLICommandRouter(windowManager: windowManager)
        cliRouter = router
        cliServer.handler = { [weak self] request in
            self?.cliRouter?.handle(request) ?? .failure("App 还没准备好")
        }
        cliServer.start()
    }

    /// App 内语言变了 → 重建主菜单。
    ///
    /// 菜单标题是建菜单的时候定死的，不重建的话切了语言菜单还是旧的。
    /// 顺便把便签的 tooltip / 右键菜单也刷一遍（那是 AppKit 的部分，
    /// 收不到 SwiftUI 的 `@Published`）。
    private func observeLanguageChanges() {
        // 用 selector 而不是 block —— block 是 Sendable 的，
        // 闭包里碰主线程隔离的属性会告警。
        // 通知是在主线程发的（`LanguageModel.set` 是 @MainActor）。
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(languageDidChange),
            name: .appLanguageDidChange,
            object: nil
        )
    }

    @objc private func languageDidChange() {
        guard let wm = windowManager else { return }
        NSApp.mainMenu = Self.buildMainMenu(windowManager: wm, appDelegate: self)
        wm.refreshLocalizedStrings()
    }

    /// db.json 读不出来时提醒用户。
    ///
    /// 正文文件没动，只是索引读不了 —— 这两件事必须说清楚，
    /// 不然用户会以为便签全没了。
    private func presentDatabaseProblem(_ problem: String) {
        let alert = NSAlert()
        alert.messageText = L10n.string("The note index could not be read")
        alert.informativeText = L10n.string(
            "The note files themselves (the .md files in notes/) were not touched — only the index is unreadable, so the list is currently empty."
        ) + "\n\n" + problem
        alert.alertStyle = .warning
        alert.addButton(withTitle: L10n.string("OK"))
        alert.runModal()
    }

    /// 存储位置打不开时提醒用户。
    ///
    /// 以前这里是**静默**换库：书签一解析失败，App 悄悄退回默认位置，
    /// 用户看到的是"便签全没了"，却不知道为什么。书签失效多半是
    /// App 换了签名（重新构建 = 新的 ad-hoc 签名）导致的，跟用户没关系，
    /// 重新选一次目录就好 —— 得说出来。
    private func warnAboutUnreachableStorage() {
        let settings = SettingsStore.shared
        guard settings.hasConfiguredStorageLocation,
              let reason = settings.lastStorageError,
              !Self.isRunningUnderTests else { return }
        let alert = NSAlert()
        alert.messageText = L10n.string("Cannot open the storage location you chose")
        alert.informativeText = L10n.string(
            "Your stickies are not lost — this app just cannot get into that folder right now. Pick the storage folder again in Settings and it will work."
        ) + "\n\n" + reason
        alert.alertStyle = .warning
        alert.addButton(withTitle: "打开设置…")
        alert.addButton(withTitle: "稍后")
        if alert.runModal() == .alertFirstButtonReturn {
            openSettingsWindowFromMenu(nil)
        }
    }

    /// 存储位置变了之后重新装载 —— 不用重启 App。
    ///
    /// 以前换目录只能让用户重启，重启前开着的那几张便签会直接消失，
    /// 而且重启后从新位置重新打开，路径一变就断一次。
    func reloadStorage() {
        guard !Self.isRunningUnderTests else { return }
        let resolved = SettingsStore.shared.resolveStorageBookmark()
        let storageURL = resolved ?? SettingsStore.shared.notesRootURL
        if resolved != nil {
            _ = storageURL.startAccessingSecurityScopedResource()
        }
        do {
            let store = try NoteStore(
                rootURL: storageURL,
                legacyFontSize: SettingsStore.shared.newStickyFontSize
            )
            windowManager?.reload(store: store)
            if let problem = store.lastDatabaseProblem {
                presentDatabaseProblem(problem)
            }
        } catch {
            NSLog("Failed to reload storage: \(error)")
            Diagnostics.log("reload storage failed: \(error)")
        }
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
            title: L10n.string("Settings…"),
            action: #selector(openSettingsWindowFromMenu(_:)),
            keyEquivalent: ","
        )
        settingsItem.target = appDelegate
        appMenu.addItem(settingsItem)
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(NSMenuItem(title: L10n.string("Quit only-stickies"),
                                   action: #selector(NSApplication.terminate(_:)),
                                   keyEquivalent: "q"))
        appMenuItem.submenu = appMenu

        let fileMenuItem = NSMenuItem(title: L10n.string("File"), action: nil, keyEquivalent: "")
        mainMenu.addItem(fileMenuItem)
        let fileMenu = NSMenu(title: L10n.string("File"))
        let newItem = NSMenuItem(title: L10n.string("New Sticky"),
                                 action: #selector(WindowManager.createNewStickyFromMenu),
                                 keyEquivalent: "n")
        fileMenu.addItem(newItem)
        newItem.target = wm
        let closeItem = NSMenuItem(title: L10n.string("Close Sticky"),
                                   action: #selector(closeStickyFromMenu(_:)),
                                   keyEquivalent: "w")
        closeItem.target = appDelegate
        fileMenu.addItem(closeItem)
        let openStickyItem = NSMenuItem(title: L10n.string("Open Sticky…"),
                                        action: #selector(WindowManager.openStickySearchFromMenu),
                                        keyEquivalent: "o")
        openStickyItem.keyEquivalentModifierMask = [.command, .shift]
        openStickyItem.target = wm
        fileMenu.addItem(openStickyItem)
        let showStickyItem = NSMenuItem(title: L10n.string("Show Sticky"), action: nil, keyEquivalent: "")
        let showStickyMenu = NSMenu(title: L10n.string("Show Sticky"))
        showStickyMenu.delegate = wm
        showStickyItem.submenu = showStickyMenu
        fileMenu.addItem(showStickyItem)
        fileMenuItem.submenu = fileMenu

        let editMenuItem = NSMenuItem(title: L10n.string("Edit"), action: nil, keyEquivalent: "")
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: L10n.string("Edit"))
        // Undo / Redo 必须打到编辑器自己的历史上。
        //
        // 以前这两个菜单项用的是 `undo:` / `redo:` —— 那是 NSUndoManager 的。
        // 编辑器的历史在 CodeMirror 6 的网页里，两边完全不通，菜单里的
        // Undo 按下去编辑器里的字一点没变。
        //
        // 而且菜单快捷键比窗口先拿到按键，⌘Z 根本到不了 CodeMirror ——
        // 只能由菜单自己转过去。
        if let appDelegate {
            let undoItem = NSMenuItem(title: L10n.string("Undo"),
                                      action: #selector(AppDelegate.editUndo(_:)),
                                      keyEquivalent: "z")
            undoItem.target = appDelegate
            editMenu.addItem(undoItem)
            let redoItem = NSMenuItem(title: L10n.string("Redo"),
                                      action: #selector(AppDelegate.editRedo(_:)),
                                      keyEquivalent: "Z")
            redoItem.target = appDelegate
            editMenu.addItem(redoItem)
        } else {
            editMenu.addItem(NSMenuItem(title: L10n.string("Undo"),
                                        action: Selector(("undo:")),
                                        keyEquivalent: "z"))
            editMenu.addItem(NSMenuItem(title: L10n.string("Redo"),
                                        action: Selector(("redo:")),
                                        keyEquivalent: "Z"))
        }
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(NSMenuItem(title: L10n.string("Cut"),
                                    action: #selector(NSText.cut(_:)),
                                    keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: L10n.string("Copy"),
                                    action: #selector(NSText.copy(_:)),
                                    keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: L10n.string("Paste"),
                                    action: #selector(NSText.paste(_:)),
                                    keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(NSMenuItem(title: L10n.string("Select All"),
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
            // 尺寸必须跟 SettingsView 的 .frame 一致 —— 窗口不可缩放，
            // 矮一点底部会被裁掉。
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 560),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Settings"
        window.contentView = NSHostingView(rootView: SettingsView { [weak self] in
            self?.reloadStorage()
        }
        .environmentObject(LanguageModel.shared))
        window.delegate = self
        window.center()
        window.makeKeyAndOrderFront(nil)
        settingsWindow = window
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func closeStickyFromMenu(_ sender: Any?) {
        WindowManager.shared?.closeFrontmostSticky()
    }

    // MARK: - Undo / Redo

    /// 当前该响应撤销的编辑器。
    ///
    /// 就是 key window 对应的那张便签 —— 用户正在编辑的那张。
    /// key window 不是便签（搜索框、设置页）的时候返回 nil，
    /// 让撤销落到普通响应链上去。
    func activeStickyEditor() -> MarkdownEditor? {
        guard let panel = NSApp.keyWindow as? StickyPanel else { return nil }
        return panel.stickyController?.editor
    }

    @objc private func editUndo(_ sender: Any?) {
        if let editor = activeStickyEditor() {
            editor.undo()
            return
        }
        performResponderUndo()
    }

    @objc private func editRedo(_ sender: Any?) {
        if let editor = activeStickyEditor() {
            editor.redo()
            return
        }
        performResponderRedo()
    }

    /// 当前该响应的撤销栈。
    ///
    /// 便签不在前台的时候（比如用户在搜索框里打字），撤销要落到
    /// 那个控件自己的 undo manager 上。
    private func responderUndoManager() -> UndoManager? {
        NSApp.keyWindow?.firstResponder?.undoManager
            ?? NSApp.keyWindow?.undoManager
            ?? NSApp.undoManager
    }

    private func performResponderUndo() {
        guard let manager = responderUndoManager(), manager.canUndo else { return }
        manager.undo()
    }

    private func performResponderRedo() {
        guard let manager = responderUndoManager(), manager.canRedo else { return }
        manager.redo()
    }

    /// 菜单项该不该亮。
    ///
    /// 便签在前台的时候看编辑器自己的历史深度；不在的话看响应链。
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(editUndo(_:)) {
            if let editor = activeStickyEditor() {
                return editor.canUndo
            }
            return responderUndoManager()?.canUndo ?? false
        }
        if menuItem.action == #selector(editRedo(_:)) {
            if let editor = activeStickyEditor() {
                return editor.canRedo
            }
            return responderUndoManager()?.canRedo ?? false
        }
        return true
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
        if window === onboardingWindow {
            onboardingWindow = nil
            // 欢迎页只要露过面就算 onboarding 完了。
            // 以前要等点按钮才置位 —— 关掉窗口重开，欢迎页又来一遍。
            SettingsStore.shared.hasOnboarded = true
        }
    }
}
