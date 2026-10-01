import AppKit

final class StickyPanel: NSPanel {
    weak var stickyController: StickyWindowController?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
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
    private(set) var isCollapsed: Bool
    private(set) var currentBody = ""
    private(set) var lastLoadedBody = ""
    private var expandedFrameBeforeCollapse: NSRect?
    private(set) var toolbarView: StickyToolbarView?
    private(set) var collapsedPreviewLabel: NSTextField?
    private(set) var closeButton: NSButton?
    private(set) var minimizeButton: NSButton?
    private(set) var pinButton: NSButton?
    private(set) var colorButton: NSButton?
    private(set) var fontButton: NSButton?
    private(set) var moreButton: NSButton?
    private(set) var resizeIndicatorView: StickyResizeIndicatorView?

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
        self.currentFontFamily = note.fontFamily
        self.isPinned = note.pinned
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
        applyColor(note.color)
        editor.setAssetsRootURL(store.assetsURL)
        editor.setFontSize(SettingsStore.shared.defaultFontSize)
        editor.setFontFamily(note.fontFamily)
        editor.loadInitial()
        if note.collapsed {
            collapseWindow(animated: false)
        }
        layoutContent()

        StickyContextMenu.install(on: window, controller: self)
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Frame persistence

    func windowDidMove(_ notification: Notification) { reportFrame() }
    func windowDidResize(_ notification: Notification) {
        layoutContent()
        reportFrame()
    }

    private func reportFrame() {
        guard !isCollapsed else { return }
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

    func adjustFontSize(by delta: Double) {
        let current = editor?.fontSize ?? SettingsStore.shared.defaultFontSize
        SettingsStore.shared.defaultFontSize = current + delta
        editor?.setFontSize(SettingsStore.shared.defaultFontSize)
    }

    func setFontFamily(_ family: NoteFontFamily) {
        currentFontFamily = family
        editor?.setFontFamily(family)
        persistPresentation { note in
            note.fontFamily = family
        }
        updateToolbarState()
    }

    // MARK: - Toolbar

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

        let closeButton = makeTrafficButton(color: .systemRed, accessibilityLabel: "Close")
        closeButton.target = self
        closeButton.action = #selector(toolbarClose(_:))
        toolbar.addSubview(closeButton)
        self.closeButton = closeButton

        let minimizeButton = makeTrafficButton(color: .systemYellow, accessibilityLabel: "Minimize")
        minimizeButton.target = self
        minimizeButton.action = #selector(toolbarMinimize(_:))
        toolbar.addSubview(minimizeButton)
        self.minimizeButton = minimizeButton

        let pinButton = makeToolbarButton(symbolName: "pin", accessibilityLabel: "Pin on Top")
        pinButton.target = self
        pinButton.action = #selector(toolbarTogglePin(_:))
        toolbar.addSubview(pinButton)
        self.pinButton = pinButton

        let colorButton = makeToolbarButton(symbolName: "paintpalette", accessibilityLabel: "Color")
        colorButton.target = self
        colorButton.action = #selector(toolbarShowColorMenu(_:))
        toolbar.addSubview(colorButton)
        self.colorButton = colorButton

        let fontButton = makeToolbarButton(symbolName: "textformat", accessibilityLabel: "Font")
        fontButton.target = self
        fontButton.action = #selector(toolbarShowFontMenu(_:))
        toolbar.addSubview(fontButton)
        self.fontButton = fontButton

        let moreButton = makeToolbarButton(symbolName: "ellipsis", accessibilityLabel: "More")
        moreButton.target = self
        moreButton.action = #selector(toolbarShowMoreMenu(_:))
        toolbar.addSubview(moreButton)
        self.moreButton = moreButton

        return toolbar
    }

    private func makeToolbarButton(symbolName: String, accessibilityLabel: String) -> NSButton {
        let button = NSButton(frame: .zero)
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
            height: isCollapsed ? 0 : max(0, bounds.height - toolbarHeight)
        )
        editor?.isHidden = isCollapsed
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
        collapsedPreviewLabel?.frame = NSRect(
            x: 80,
            y: 4,
            width: max(0, trailingX - 88),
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
        collapsedPreviewLabel?.isHidden = !isCollapsed
        collapsedPreviewLabel?.stringValue = collapsedPreviewText
        collapsedPreviewLabel?.backgroundColor = backgroundColor
        pinButton?.contentTintColor = isPinned ? .controlAccentColor : .secondaryLabelColor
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
            let item = NSMenuItem(title: color.rawValue.capitalized,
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

        let revealItem = NSMenuItem(title: "Reveal in Finder",
                                    action: #selector(toolbarRevealInFinder(_:)),
                                    keyEquivalent: "")
        revealItem.target = self
        menu.addItem(revealItem)

        menu.addItem(NSMenuItem.separator())

        let deleteItem = NSMenuItem(title: "Delete",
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
        case .sans: return "Sans"
        case .serif: return "Serif"
        case .handwriting: return "Handwriting"
        case .mono: return "Mono"
        case .rounded: return "Rounded"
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
        isSourceMode.toggle()
        editor?.setSourceMode(isSourceMode)
    }

    // MARK: - External content reconciliation

    func applyLoadedBody(_ body: String) {
        currentBody = body
        lastLoadedBody = body
        editor?.setContent(body)
        updateToolbarState()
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
        closeSticky()
        return false
    }

    func closeSticky() {
        window?.orderOut(nil)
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

    private func persistPresentation(_ update: (inout Note) -> Void) {
        do {
            var db = try store.loadDatabase()
            if var note = db.notes[noteID.uuidString] {
                update(&note)
                note.modifiedAt = Date()
                db.notes[noteID.uuidString] = note
                try store.saveDatabase(db)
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
        setWindowHeight(Self.collapsedWindowHeight, animated: animated)
        layoutContent()
    }

    private func restoreExpandedWindow() {
        guard let window else { return }
        let target = expandedFrameBeforeCollapse ?? window.frame
        expandedFrameBeforeCollapse = nil
        window.setFrame(target, display: true, animate: false)
        layoutContent()
        reportFrame()
    }

    private func setWindowHeight(_ height: CGFloat, animated: Bool) {
        guard let window else { return }
        var frame = window.frame
        frame.origin.y = frame.maxY - height
        frame.size.height = height
        window.setFrame(frame, display: true, animate: animated)
        layoutContent()
    }

    private static let toolbarHeight: CGFloat = 28
    private static let collapsedWindowHeight: CGFloat = toolbarHeight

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
        updateToolbarState()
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
