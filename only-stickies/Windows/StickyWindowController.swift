import AppKit

final class StickyPanel: NSPanel {
    weak var stickyController: StickyWindowController?
    var onCycleWindow: ((Bool) -> Bool)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.type == .keyDown,
           modifiers == .command || modifiers == [.command, .shift],
           event.charactersIgnoringModifiers == "`" || event.keyCode == 50,
           onCycleWindow?(modifiers.contains(.shift)) == true {
            return true
        }
        if StickyWindowController.isSourceModeShortcut(event) {
            stickyController?.toggleSourceMode()
            return true
        }
        if StickyWindowController.isCloseStickyShortcut(event) {
            stickyController?.closeSticky()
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
        if performStandardEditShortcut(with: event) {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    private func performStandardEditShortcut(with event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return false }
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard modifiers == .command else { return false }

        let action: Selector
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "c": action = #selector(NSText.copy(_:))
        case "x": action = #selector(NSText.cut(_:))
        case "v": action = #selector(NSText.paste(_:))
        case "a": action = #selector(NSText.selectAll(_:))
        default: return false
        }

        return firstResponder?.tryToPerform(action, with: nil) ?? false
    }
}

final class StickyToolbarView: NSView {
    weak var stickyController: StickyWindowController?

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            stickyController?.toggleCollapsed()
            return
        }
        window?.performDrag(with: event)
    }
}

final class StickyTrafficButton: NSButton {
    private let baseColor: NSColor
    var isHovered = false {
        didSet { updateAppearance() }
    }
    var isPressed = false {
        didSet { updateAppearance() }
    }

    init(color: NSColor, accessibilityLabel: String) {
        self.baseColor = color
        super.init(frame: .zero)
        isBordered = false
        title = ""
        toolTip = accessibilityLabel
        setButtonType(.momentaryPushIn)
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.borderWidth = 0.5
        updateAppearance()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        isPressed = false
    }

    override func mouseDown(with event: NSEvent) {
        isPressed = true
        super.mouseDown(with: event)
        isPressed = false
    }

    private func updateAppearance() {
        let color: NSColor
        if isPressed {
            color = baseColor.withSystemEffect(.pressed)
        } else if isHovered {
            color = baseColor.withSystemEffect(.rollover)
        } else {
            color = baseColor
        }
        layer?.backgroundColor = color.cgColor
        layer?.borderColor = baseColor.withSystemEffect(.pressed).cgColor
    }
}

final class StickyResizeIndicatorView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.secondaryLabelColor.withAlphaComponent(0.45).setStroke()
        let path = NSBezierPath()
        path.lineWidth = 3
        path.lineCapStyle = .round

        path.move(to: NSPoint(x: bounds.maxX - 13, y: bounds.minY + 5))
        path.line(to: NSPoint(x: bounds.maxX - 5, y: bounds.minY + 13))
        path.move(to: NSPoint(x: bounds.maxX - 8, y: bounds.minY + 5))
        path.line(to: NSPoint(x: bounds.maxX - 5, y: bounds.minY + 8))
        path.stroke()
    }
}

final class StickyWindowController: NSWindowController, NSWindowDelegate {
    let noteID: UUID
    let store: NoteStore
    weak var editor: MarkdownEditor?
    var onFrameChange: ((Frame) -> Void)?
    private(set) var currentColor: NoteColor
    private(set) var currentFontFamily: NoteFontFamily
    private(set) var isPinned: Bool
    private(set) var vimEnabled: Bool
    /// The Vim mode the editor last reported. `nil` while Vim is off.
    private(set) var vimMode: StickyVimMode?
    private(set) var isCollapsed: Bool
    private(set) var currentBody = ""
    private(set) var lastLoadedBody = ""
    /// 最后一次已知的磁盘内容。
    ///
    /// 用来分辨"磁盘变了"和"这是我们自己写出去的那一版"。以前靠一个
    /// 0.5 秒的时间窗来判断 —— 那半秒里真正的外部改动会被静默吞掉。
    /// 现在比内容：写出去的那一版被读回来，内容一样，就不是外部改动。
    private var lastKnownDiskBody: String?
    var hasPendingEdits: Bool { currentBody != lastLoadedBody }
    var onContentConflict: ((String, String) -> Void)?
    private var needsModifiedAtUpdate = false
    /// 待落盘的正文写入任务。
    private var pendingContentWrite: DispatchWorkItem?
    /// 上一次正文真正写盘的时间。
    private var lastContentWriteAt: Date = .distantPast
    /// 待写回 db.json 的元数据任务。
    private var pendingMetadataWrite: DispatchWorkItem?
    private var expandedFrameBeforeCollapse: NSRect?
    private(set) var toolbarView: StickyToolbarView?
    private(set) var collapsedPreviewLabel: NSTextField?
    private(set) var closeButton: NSButton?
    private(set) var minimizeButton: NSButton?
    private(set) var pinButton: NSButton?
    private(set) var modeChipButton: StickyModeChipButton?
    private(set) var colorButton: NSButton?
    private(set) var fontButton: NSButton?
    private(set) var moreButton: NSButton?
    private(set) var resizeIndicatorView: StickyResizeIndicatorView?

    private var isSourceMode = false
    /// 折叠 / 展开动画进行中。
    ///
    /// 期间编辑区按窗口的实际高度裁切 —— 跟着纸一起缩，而不是先消失。
    /// 折叠标题也要等动画结束再出现，不然它会在纸还没收完时从底部冒出来。
    private var isCollapseTransitioning = false
    /// 是否已经真正折叠到位。
    private var isFullyCollapsed: Bool { isCollapsed && !isCollapseTransitioning }
    // When true, take first responder as soon as the WKWebView reports ready.
    // Set only for stickies the user just created — restored/reopened stickies
    // leave focus alone so we don't steal it from whichever window is active.
    private var focusOnReady = false

    init(note: Note, store: NoteStore, focusOnReady: Bool = false) {
        self.noteID = note.id
        self.store = store
        self.focusOnReady = focusOnReady
        self.currentColor = note.color
        self.currentFontFamily = note.fontFamily
        self.isPinned = note.pinned
        self.vimEnabled = note.vimEnabled
        self.isCollapsed = note.collapsed

        // NSPanel (not NSWindow) — .nonactivatingPanel is a NSPanel style
        // mask, not NSWindow. AppKit warns if you put it on NSWindow and
        // silently drops it, which broke our "show sticky without stealing
        // app focus" intent. The other flags (titled/closable/etc.) are
        // available on NSPanel.StyleMask too.
        let style: NSWindow.StyleMask = [.closable, .miniaturizable, .resizable, .nonactivatingPanel]
        let rect = NSRect(origin: note.frame.origin, size: note.frame.size)
        let window = StickyPanel(
            contentRect: rect,
            styleMask: style,
            backing: .buffered,
            defer: false
        )
        window.title = ""
        window.isOpaque = true
        window.hasShadow = true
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
        editor.autoresizingMask = []
        let toolbar = makeToolbar()
        let resizeIndicator = StickyResizeIndicatorView(frame: .zero)
        window.contentView!.addSubview(editor)
        window.contentView!.addSubview(toolbar)
        window.contentView!.addSubview(resizeIndicator)
        self.toolbarView = toolbar
        self.resizeIndicatorView = resizeIndicator
        self.editor = editor
        self.editor?.delegate = self
        editor.setVimEnabled(note.vimEnabled)
        applyColor(note.color)
        editor.setAssetsRootURL(store.assetsURL)
        // 字号是这张便签自己的，不是全局那份。
        currentFontSize = note.fontSize
        editor.setFontSize(note.fontSize)
        editor.setFontFamily(note.fontFamily)
        editor.loadInitial()
        if note.collapsed {
            collapseWindow(animated: false)
        }
        layoutContent()

        StickyContextMenu.install(on: window, controller: self)
        registerNoteInDatabaseIfMissing()
    }

    /// 兜底：这张便签不在 db.json 里（比如直接从文件打开的）。
    ///
    /// 以前是每次打字都检查一遍 —— 那次检查顺带把整个 db.json 重写一遍。
    /// 现在只在开窗时检查一次。
    private func registerNoteInDatabaseIfMissing() {
        guard let db = try? store.loadDatabase() else { return }
        guard db.notes[noteID.uuidString] == nil else { return }
        let frame: Frame = (window?.frame).map {
            Frame(origin: $0.origin, size: $0.size)
        } ?? Frame.defaultCentered(on: ScreenHelper.activeScreen())
        var updated = db
        updated.notes[noteID.uuidString] = Note(
            id: noteID,
            color: SettingsStore.shared.defaultColor,
            frame: frame,
            pinned: false,
            createdAt: Date(),
            modifiedAt: Date()
        )
        try? store.saveDatabase(updated)
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Frame persistence

    func windowDidMove(_ notification: Notification) { reportFrame() }
    func windowDidResize(_ notification: Notification) {
        layoutContent()
        reportFrame()
    }

    /// 焦点离开这张便签了。
    ///
    /// 这时候把内容落盘 —— 别让内存里的字悬着，用户可能直接 Cmd-Q。
    func windowDidResignKey(_ notification: Notification) {
        flushContentToDisk()
    }

    private func reportFrame() {
        guard !isCollapsed else { return }
        // 展开动画期间窗口每帧都在变。onFrameChange 会整份重写 db.json，
        // 逐帧落盘既慢又会把中间尺寸写进数据库 —— 只在动画结束时报一次。
        guard !isCollapseTransitioning else { return }
        guard let w = window else { return }
        let f = Frame(origin: w.frame.origin, size: w.frame.size)
        onFrameChange?(f)
    }

    // MARK: - Pin toggle

    func setPinned(_ pinned: Bool) {
        isPinned = pinned
        window?.level = pinned ? .floating : .normal
        updateToolbarState()
    }

    func toggleCollapsed() {
        if isCollapsed {
            isCollapsed = false
            restoreExpandedWindow()
        } else {
            isCollapsed = true
            collapseWindow(animated: true)
        }
        persistPresentation { note in
            note.collapsed = isCollapsed
        }
        updateToolbarState()
    }

    var collapsedPreviewText: String {
        let line = currentBody
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty } ?? "Untitled"
        return TitleExtractor.extract(from: line)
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
        toolbarView?.layer?.backgroundColor = backgroundColor.cgColor
        collapsedPreviewLabel?.backgroundColor = backgroundColor
        updateToolbarState()
    }

    // MARK: - Font size

    /// 改**这张便签**的字号。
    ///
    /// 以前这里改的是全局默认值，于是在一张便签上按 ⌘+ 会把别的便签也
    /// 一起顶大。字号现在是 per-note 的，改完只落在这张便签上。
    func adjustFontSize(by delta: Double) {
        setFontSize(currentFontSize + delta)
    }

    /// 这张便签当前的字号。
    var currentFontSize: Double = NoteFontSize.defaultValue

    func setFontFamily(_ family: NoteFontFamily) {
        currentFontFamily = family
        editor?.setFontFamily(family)
        persistPresentation { note in
            note.fontFamily = family
        }
        updateToolbarState()
    }

    /// App 内语言变了 → 重刷 tooltip 和右键菜单。
    ///
    /// 这些是 AppKit 的部分，收不到 SwiftUI 的 `@Published`。
    func refreshLocalizedStrings() {
        closeButton?.toolTip = L10n.string("Close")
        closeButton?.setAccessibilityLabel(L10n.string("Close"))
        minimizeButton?.toolTip = L10n.string("Minimize")
        minimizeButton?.setAccessibilityLabel(L10n.string("Minimize"))
        pinButton?.toolTip = L10n.string("Pin on Top")
        pinButton?.setAccessibilityLabel(L10n.string("Pin on Top"))
        colorButton?.toolTip = L10n.string("Color")
        colorButton?.setAccessibilityLabel(L10n.string("Color"))
        fontButton?.toolTip = L10n.string("Font")
        fontButton?.setAccessibilityLabel(L10n.string("Font"))
        moreButton?.toolTip = L10n.string("More")
        moreButton?.setAccessibilityLabel(L10n.string("More"))
        modeChipButton?.applyChrome()
        if let window { StickyContextMenu.install(on: window, controller: self) }
        updateToolbarState()
    }

    // MARK: - Toolbar

    func toggleVim() {
        vimEnabled.toggle()
        if !vimEnabled { vimMode = nil }
        editor?.setVimEnabled(vimEnabled)
        persistPresentation { $0.vimEnabled = vimEnabled }
        updateToolbarState()
        editor?.focus()
    }

    private func makeToolbar() -> StickyToolbarView {
        let toolbar = StickyToolbarView(frame: .zero)
        toolbar.stickyController = self
        toolbar.wantsLayer = true

        let previewLabel = NSTextField(labelWithString: "")
        previewLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        previewLabel.textColor = .labelColor
        previewLabel.lineBreakMode = .byTruncatingTail
        previewLabel.isHidden = true
        toolbar.addSubview(previewLabel)
        self.collapsedPreviewLabel = previewLabel

        let closeButton = makeTrafficButton(color: .systemRed, accessibilityLabel: L10n.string("Close"))
        closeButton.target = self
        closeButton.action = #selector(toolbarClose(_:))
        toolbar.addSubview(closeButton)
        self.closeButton = closeButton

        let minimizeButton = makeTrafficButton(color: .systemYellow, accessibilityLabel: L10n.string("Minimize"))
        minimizeButton.target = self
        minimizeButton.action = #selector(toolbarMinimize(_:))
        toolbar.addSubview(minimizeButton)
        self.minimizeButton = minimizeButton

        let pinButton = makeToolbarButton(symbolName: "pin", accessibilityLabel: L10n.string("Pin on Top"))
        pinButton.target = self
        pinButton.action = #selector(toolbarTogglePin(_:))
        toolbar.addSubview(pinButton)
        self.pinButton = pinButton

        let modeChip = StickyModeChipButton(frame: .zero)
        modeChip.target = self
        modeChip.action = #selector(toolbarToggleVim(_:))
        toolbar.addSubview(modeChip)
        self.modeChipButton = modeChip

        let colorButton = makeToolbarButton(symbolName: "paintpalette", accessibilityLabel: L10n.string("Color"))
        colorButton.target = self
        colorButton.action = #selector(toolbarShowColorMenu(_:))
        toolbar.addSubview(colorButton)
        self.colorButton = colorButton

        let fontButton = makeToolbarButton(symbolName: "textformat", accessibilityLabel: L10n.string("Font"))
        fontButton.target = self
        fontButton.action = #selector(toolbarShowFontMenu(_:))
        toolbar.addSubview(fontButton)
        self.fontButton = fontButton

        let moreButton = makeToolbarButton(symbolName: "ellipsis", accessibilityLabel: L10n.string("More"))
        moreButton.target = self
        moreButton.action = #selector(toolbarShowMoreMenu(_:))
        toolbar.addSubview(moreButton)
        self.moreButton = moreButton

        return toolbar
    }

    private func makeToolbarButton(symbolName: String, accessibilityLabel: String) -> NSButton {
        let button = StickyPressableButton(frame: .zero)
        button.bezelStyle = .texturedRounded
        button.isBordered = false
        button.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: accessibilityLabel)
        button.imagePosition = .imageOnly
        button.toolTip = accessibilityLabel
        button.setButtonType(.momentaryPushIn)
        return button
    }

    private func makeTrafficButton(color: NSColor, accessibilityLabel: String) -> NSButton {
        StickyTrafficButton(color: color, accessibilityLabel: accessibilityLabel)
    }

    private func layoutContent() {
        guard let contentView = window?.contentView else { return }
        contentView.wantsLayer = true
        contentView.layer?.cornerRadius = 0
        contentView.layer?.masksToBounds = true

        let bounds = contentView.bounds
        let toolbarHeight = Self.toolbarHeight
        toolbarView?.frame = NSRect(
            x: 0,
            y: max(0, bounds.height - toolbarHeight),
            width: bounds.width,
            height: toolbarHeight
        )
        editor?.frame = NSRect(
            x: 0,
            y: 0,
            width: bounds.width,
            height: isFullyCollapsed ? 0 : max(0, bounds.height - toolbarHeight)
        )
        editor?.isHidden = isFullyCollapsed
        resizeIndicatorView?.isHidden = isCollapsed

        let buttonSize: CGFloat = 22
        let buttonY = (toolbarHeight - buttonSize) / 2
        let trafficSize: CGFloat = 12
        let trafficY = (toolbarHeight - trafficSize) / 2
        closeButton?.frame = NSRect(x: 10, y: trafficY, width: trafficSize, height: trafficSize)
        minimizeButton?.frame = NSRect(x: 30, y: trafficY, width: trafficSize, height: trafficSize)

        var trailingX = bounds.width - 8 - buttonSize
        for button in [moreButton, fontButton, colorButton, pinButton].compactMap({ $0 }) {
            button.frame = NSRect(x: trailingX, y: buttonY, width: buttonSize, height: buttonSize)
            trailingX -= buttonSize + 4
        }
        // The mode chip keeps the slot the old "VIM" text button used. It
        // sits 10pt clear of the pin icon so it reads as a status badge
        // rather than another toolbar icon.
        let chipSize = StickyModeChipButton.chipSize
        let chipX = trailingX - 8
        modeChipButton?.frame = NSRect(
            x: chipX,
            y: (toolbarHeight - chipSize.height) / 2,
            width: chipSize.width,
            height: chipSize.height
        )
        // The collapsed title lives in the gap between the yellow traffic
        // light (ends at x=42) and the chip. It used to be laid out at
        // x=80 with a width computed from the icon group's trailing edge,
        // which came out 0 wide on a 220pt note — and x=80 sat on top of
        // the chip anyway. The title now fills the actual gap.
        let previewLeft: CGFloat = 46
        collapsedPreviewLabel?.frame = NSRect(
            x: previewLeft,
            y: 4,
            width: max(0, chipX - previewLeft - 4),
            height: toolbarHeight - 8
        )
        resizeIndicatorView?.frame = NSRect(
            x: bounds.maxX - 18,
            y: bounds.minY,
            width: 18,
            height: 18
        )
        updateToolbarState()
    }

    private func updateToolbarState() {
        let backgroundColor = NoteColorBridge.nsColor(for: currentColor)
        toolbarView?.layer?.backgroundColor = backgroundColor.cgColor
        collapsedPreviewLabel?.isHidden = !isFullyCollapsed
        collapsedPreviewLabel?.stringValue = collapsedPreviewText
        collapsedPreviewLabel?.backgroundColor = backgroundColor
        pinButton?.contentTintColor = isPinned ? .controlAccentColor : .secondaryLabelColor
        // The chip shows the live mode. Until the editor reports one, fall
        // back to NORMAL — which is where Vim always starts.
        modeChipButton?.vimMode = vimEnabled ? (vimMode ?? .normal) : nil
    }

    @objc private func toolbarClose(_ sender: NSButton) {
        closeSticky()
    }

    @objc private func toolbarMinimize(_ sender: NSButton) {
        window?.miniaturize(nil)
    }

    @objc private func toolbarTogglePin(_ sender: NSButton) {
        togglePin()
    }

    @objc private func toolbarToggleVim(_ sender: NSButton) {
        toggleVim()
    }

    @objc private func toolbarShowColorMenu(_ sender: NSButton) {
        popUp(makeColorMenu(), from: sender)
    }

    @objc private func toolbarShowFontMenu(_ sender: NSButton) {
        popUp(makeFontMenu(), from: sender)
    }

    @objc private func toolbarShowMoreMenu(_ sender: NSButton) {
        popUp(makeMoreMenu(), from: sender)
    }

    @objc private func toolbarSetColor(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let color = NoteColor(rawValue: raw) else { return }
        setColor(color)
        persistColor(color)
        if let menu = window?.contentView?.menu {
            StickyContextMenu.updateColorItems(in: menu, for: self)
        }
    }

    @objc private func toolbarSetFontFamily(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let family = NoteFontFamily(rawValue: raw) else { return }
        setFontFamily(family)
    }

    private func makeColorMenu() -> NSMenu {
        let menu = NSMenu()
        for color in NoteColor.allCases {
            let item = NSMenuItem(title: color.displayName(),
                                  action: #selector(toolbarSetColor(_:)),
                                  keyEquivalent: "")
            item.target = self
            item.representedObject = color.rawValue
            item.image = StickyContextMenu.swatchImage(for: color)
            item.state = color == currentColor ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    private func makeFontMenu() -> NSMenu {
        let menu = NSMenu()
        for family in NoteFontFamily.allCases {
            let item = NSMenuItem(title: displayName(for: family),
                                  action: #selector(toolbarSetFontFamily(_:)),
                                  keyEquivalent: "")
            item.target = self
            item.representedObject = family.rawValue
            item.state = family == currentFontFamily ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    private func makeMoreMenu() -> NSMenu {
        let menu = NSMenu()

        let revealItem = NSMenuItem(title: L10n.string("Reveal in Finder"),
                                    action: #selector(toolbarRevealInFinder(_:)),
                                    keyEquivalent: "")
        revealItem.target = self
        menu.addItem(revealItem)

        menu.addItem(NSMenuItem.separator())

        let deleteItem = NSMenuItem(title: L10n.string("Delete"),
                                    action: #selector(toolbarDelete(_:)),
                                    keyEquivalent: "")
        deleteItem.target = self
        menu.addItem(deleteItem)

        return menu
    }

    @objc private func toolbarRevealInFinder(_ sender: NSMenuItem) {
        revealInFinder()
    }

    @objc private func toolbarDelete(_ sender: NSMenuItem) {
        requestDelete()
    }

    private func popUp(_ menu: NSMenu, from button: NSButton) {
        menu.popUp(positioning: menu.items.first,
                   at: NSPoint(x: 0, y: button.bounds.height + 2),
                   in: button)
    }

    private func displayName(for family: NoteFontFamily) -> String {
        switch family {
        case .sans: return L10n.string("Sans")
        case .serif: return L10n.string("Serif")
        case .handwriting: return L10n.string("Handwriting")
        case .mono: return L10n.string("Mono")
        case .rounded: return L10n.string("Rounded")
        }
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
        guard !vimEnabled else { return }
        isSourceMode.toggle()
        editor?.setSourceMode(isSourceMode)
    }

    // MARK: - Content persistence

    /// 正文落盘的节奏。
    ///
    /// - 停手 `contentIdleDelay` 秒就写 —— 边想边写的人感觉不到延迟。
    /// - 一直不停打字的话，最多每 `contentMaxDelay` 秒写一次 ——
    ///   不然一个长句子里能写十几遍。
    ///
    /// 写成 `var` 是为了让测试能把它们调短。
    static var contentIdleDelay: TimeInterval = 0.4
    static var contentMaxDelay: TimeInterval = 2.0
    /// 元数据（db.json 里的 modifiedAt）停手多久之后才写。
    ///
    /// 正文落盘就够了，modifiedAt 只是给排序用的。写得太勤只是在
    /// iCloud 上白白制造文件事件。
    static var metadataDelay: TimeInterval = 5.0

    /// 收到一次正文变化之后的落盘排程。
    private func scheduleContentWrite() {
        pendingContentWrite?.cancel()
        pendingMetadataWrite?.cancel()

        let now = Date()
        let sinceLastWrite = now.timeIntervalSince(lastContentWriteAt)
        let delay = sinceLastWrite >= Self.contentMaxDelay ? 0 : Self.contentIdleDelay

        let contentWrite = DispatchWorkItem { [weak self] in self?.writeContentToDisk() }
        pendingContentWrite = contentWrite
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: contentWrite)

        let metadataWrite = DispatchWorkItem { [weak self] in self?.writeModifiedAtToDisk() }
        pendingMetadataWrite = metadataWrite
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.metadataDelay, execute: metadataWrite)
    }

    /// 把正文写进 .md。
    ///
    /// 只写 .md —— db.json 是元数据索引，正文改动跟它没关系。
    /// 以前这里是「写 .md + 读整个 db.json + 重写整个 db.json」三件事，
    /// 每敲一个字走一遍。
    private func writeContentToDisk() {
        pendingContentWrite = nil
        // **还没从磁盘上读到过内容，就不许写。**
        //
        // 编辑器还没起来的时候（刚打开、网页还在加载）`currentBody` 是空的。
        // 这时候 flush 一下就是把用户的便签**清空**。
        // 以前 flush 只在换存储位置时调用，碰上的机会少；现在退出、关窗
        // 都会 flush，机会就多了 —— 一次测试跑完就能把真实笔记全抹掉。
        guard let knownDiskBody = lastKnownDiskBody else { return }
        let body = currentBody
        guard body != knownDiskBody else { return }
        do {
            // FileWatcher 会合并事件。失焦或定时保存可能比它更早执行。
            let disk = try store.readNote(id: noteID)
            if disk != knownDiskBody {
                if case let .conflict(current, external) = reconcileExternalBody(disk) {
                    onContentConflict?(current, external)
                }
                return
            }
            try store.writeNote(id: noteID, body: body)
            needsModifiedAtUpdate = true
            lastKnownDiskBody = body
            // 编辑器里的内容已经安全躺在磁盘上了 —— 之后外部再改这份文件，
            // 就可以直接接受，不用当成冲突。
            lastLoadedBody = body
            lastContentWriteAt = Date()
        } catch {
            NSLog("Failed to write note: \(error)")
        }
    }

    /// 把"最后修改时间"写回 db.json。
    private func writeModifiedAtToDisk() {
        pendingMetadataWrite = nil
        guard needsModifiedAtUpdate else { return }
        do {
            try store.updateNote(id: noteID) { $0.modifiedAt = Date() }
            needsModifiedAtUpdate = false
        } catch {
            NSLog("Failed to persist modifiedAt: \(error)")
        }
    }

    // MARK: - External content reconciliation

    /// 设绝对字号（`adjustFontSize` 是加减的）。
    func setFontSize(_ size: Double) {
        let next = NoteFontSize.clamp(size)
        guard next != currentFontSize else { return }
        currentFontSize = next
        editor?.setFontSize(next)
        persistPresentation { note in
            note.fontSize = next
        }
    }

    /// 设绝对折叠状态（`toggleCollapsed` 是翻转的）。
    func setCollapsed(_ collapsed: Bool) {
        guard collapsed != isCollapsed else { return }
        isCollapsed = collapsed
        if collapsed {
            collapseWindow(animated: false)
        } else {
            restoreExpandedWindow()
        }
        persistPresentation { note in
            note.collapsed = collapsed
        }
        updateToolbarState()
    }

    func applyLoadedBody(_ body: String) {
        pendingContentWrite?.cancel()
        pendingContentWrite = nil
        currentBody = body
        lastLoadedBody = body
        lastKnownDiskBody = body
        editor?.setContent(body)
        updateToolbarState()
    }

    func reconcileExternalBody(_ diskBody: String) -> StickyExternalChangeResult {
        // 磁盘内容没变 —— 这不是外部改动，编辑器一根手指都不用动。
        //
        // 以前这里靠一个 0.5 秒的时间窗来分辨"自己的写入"和"外部改动"。
        // 代价是那半秒里真·外部的改动会被静默吞掉，用户根本不知道
        // 自己的便签跟外面不一致了。现在比内容，一次都不漏。
        guard diskBody != lastKnownDiskBody else {
            if diskBody == currentBody {
                lastLoadedBody = currentBody
            }
            return .synced
        }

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
            lastKnownDiskBody = diskBody
            if diskBody == currentBody {
                lastLoadedBody = currentBody
            }
            return .synced
        case .conflict:
            // 解决之前保留原来的基线，下次 flush 仍要看到冲突。
            return .conflict(current: currentBody, disk: diskBody)
        }
    }

    @discardableResult
    func resolveConflict(_ resolution: StickyConflictResolution, diskBody: String) throws -> Note? {
        switch resolution {
        case .keepMine:
            try store.writeNote(id: noteID, body: currentBody)
            needsModifiedAtUpdate = true
            lastKnownDiskBody = currentBody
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
            needsModifiedAtUpdate = true
            lastKnownDiskBody = currentBody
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
        closeSticky()
        return false
    }

    func closeSticky() {
        // 收起来之前先把内存里的字落盘 —— 免得关掉之后那一段只存在于内存。
        flushContentToDisk()
        window?.orderOut(nil)
    }

    /// 删除后即使窗口失焦或编辑器有迟到的消息，也不能再创建正文文件。
    func discardForDeletion() {
        pendingContentWrite?.cancel()
        pendingMetadataWrite?.cancel()
        lastKnownDiskBody = nil
        needsModifiedAtUpdate = false
        editor?.delegate = nil
        window?.delegate = nil
        window?.close()
    }

    /// 把还没落盘的内容立刻写下去。
    ///
    /// 切换存储位置、关闭窗口、App 退出前都要走这一趟。
    /// 编辑器的最后一次 change 消息可能还没到（WebView 那边是异步的），
    /// 直接把控制器丢掉会丢掉最后几个字。
    func flushContentToDisk() {
        pendingContentWrite?.cancel()
        pendingContentWrite = nil
        pendingMetadataWrite?.cancel()
        pendingMetadataWrite = nil
        writeContentToDisk()
        writeModifiedAtToDisk()
    }

    // MARK: - Context menu helpers

    func persistColor(_ color: NoteColor) {
        do {
            try store.updateNote(id: noteID) { $0.color = color }
        } catch {
            NSLog("Failed to persist color: \(error)")
        }
    }

    func togglePin() {
        do {
            var pinned = isPinned
            try store.updateNote(id: noteID) { note in
                note.pinned.toggle()
                pinned = note.pinned
            }
            setPinned(pinned)
        } catch {
            NSLog("Failed to toggle pin: \(error)")
        }
    }

    private func persistPresentation(_ update: (inout Note) -> Void) {
        do {
            try store.updateNote(id: noteID) { note in
                update(&note)
            }
        } catch {
            NSLog("Failed to persist sticky presentation: \(error)")
        }
    }

    private func collapseWindow(animated: Bool) {
        guard let window else { return }
        if expandedFrameBeforeCollapse == nil {
            expandedFrameBeforeCollapse = window.frame
        }
        setWindowHeight(Self.collapsedWindowHeight, animated: animated) { [weak self] in
            guard let self else { return }
            self.isCollapseTransitioning = false
            self.layoutContent()
            self.updateToolbarState()
        }
    }

    private func restoreExpandedWindow() {
        guard let window else { return }
        let target = expandedFrameBeforeCollapse ?? window.frame
        expandedFrameBeforeCollapse = nil
        isCollapseTransitioning = true
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Self.expandDuration
            // 进入用减速曲线：内容落到位时是稳住的，不是甩进来的。
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().setFrame(target, display: true)
        }, completionHandler: { [weak self] in
            // 兜底：动画被打断或窗口先一步关掉时，把几何钉到目标值，
            // 不然 isCollapsed 和窗口实际高度会永久对不上。
            window.setFrame(target, display: true, animate: false)
            self?.isCollapseTransitioning = false
            self?.layoutContent()
            self?.updateToolbarState()
            self?.reportFrame()
        })
        layoutContent()
    }

    private func setWindowHeight(_ height: CGFloat, animated: Bool, completion: (() -> Void)? = nil) {
        guard let window else { return }
        var frame = window.frame
        frame.origin.y = frame.maxY - height
        frame.size.height = height
        if animated {
            isCollapseTransitioning = true
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = Self.collapseDuration
                // 离开用加速曲线：纸加速收走，最后一下是"啪"地合上。
                context.timingFunction = CAMediaTimingFunction(name: .easeIn)
                window.animator().setFrame(frame, display: true)
            }, completionHandler: {
                window.setFrame(frame, display: true, animate: false)
                completion?()
            })
        } else {
            window.setFrame(frame, display: true, animate: false)
            completion?()
        }
        layoutContent()
    }

    private static let toolbarHeight: CGFloat = 28
    private static let collapsedWindowHeight: CGFloat = toolbarHeight
    /// 折叠（内容离开）的时长。
    private static let collapseDuration: TimeInterval = 0.18
    /// 展开（内容进入）的时长。离开比进入快，比例落在 motion.md 的 60–70%。
    private static let expandDuration: TimeInterval = 0.26

    func revealInFinder() {
        let url = (try? store.noteURL(for: noteID)) ?? URL(fileURLWithPath: "/")
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func requestDelete() {
        let alert = NSAlert()
        alert.messageText = L10n.string("Delete this sticky?")
        alert.informativeText = L10n.string("The .md file will be moved to the Trash. This cannot be undone.")
        alert.alertStyle = .warning
        alert.addButton(withTitle: L10n.string("Delete"))
        alert.addButton(withTitle: L10n.string("Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        WindowManager.shared?.deleteNote(id: noteID)
    }
}

extension StickyWindowController: MarkdownEditorDelegate {
    func editor(_ editor: MarkdownEditor, didChangeVimMode mode: StickyVimMode?) {
        vimMode = mode
        updateToolbarState()
    }

    func editor(_ editor: MarkdownEditor, didChangeContent content: String) {
        currentBody = content
        updateToolbarState()
        // 撤销到已保存的内容时不用重复写盘。
        guard content != lastKnownDiskBody else { return }
        scheduleContentWrite()
    }

    func editorDidBecomeReady(_ editor: MarkdownEditor) {
        do {
            let body = try store.readNote(id: noteID)
            if hasPendingEdits {
                // 网页重新加载时不能把新读到的外部改动直接认作本地草稿的基线。
                editor.setContent(currentBody)
                if case let .conflict(current, disk) = reconcileExternalBody(body) {
                    onContentConflict?(current, disk)
                }
            } else {
                applyLoadedBody(body)
            }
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
