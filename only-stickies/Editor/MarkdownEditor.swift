import AppKit

protocol MarkdownEditorDelegate: AnyObject {
    func editor(_ editor: MarkdownEditor, didChangeContent content: String)
    func editorDidBecomeReady(_ editor: MarkdownEditor)
}

// Plain NSTextView-based markdown editor. We previously used WKWebView
// with a contenteditable <body>, but the WebContent process crashes on
// launch under macOS 26's stricter WKWebView sandboxing with ad-hoc
// signing — the page never renders and the user can't type. NSTextView
// is native AppKit, no separate process, no IPC, no WebKit sandbox.
// The trade-off: no live WYSIWYG markdown rendering in v1. The user
// edits raw markdown; rendering can come back later as a preview pane
// or via NSAttributedString.
final class MarkdownEditor: NSView, NSTextViewDelegate {
    weak var delegate: MarkdownEditorDelegate?

    private let scrollView = NSScrollView()
    private let textView = NSTextView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setUpTextView()
        addSubview(scrollView)
    }

    convenience init() {
        self.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setUpTextView() {
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.borderType = .noBorder
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.documentView = textView

        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude,
                                  height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude)

        textView.isRichText = false
        textView.allowsUndo = true
        textView.font = NSFont.systemFont(ofSize: 13)
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.backgroundColor = .clear
        textView.drawsBackground = false
        // Smart substitutions make typing markdown punctuation annoying.
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = true
        textView.delegate = self
    }

    override var acceptsFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool {
        return window?.makeFirstResponder(textView) ?? false
    }

    override func layout() {
        super.layout()
        scrollView.frame = bounds
    }

    // MARK: - Commands

    // NSTextView is ready immediately — no async load to wait for. We
    // notify the delegate synchronously so the controller can load the
    // stored content and (for new stickies) focus the editor.
    func loadInitial() {
        delegate?.editorDidBecomeReady(self)
    }

    func setContent(_ body: String) {
        textView.string = body
    }

    func setSourceMode(_ source: Bool) {
        // Source mode is the only mode in v1; kept as a stub so the
        // Cmd+E toggle in StickyWindowController continues to compile.
    }

    func focus() {
        window?.makeFirstResponder(textView)
    }

    // MARK: - NSTextViewDelegate

    func textDidChange(_ notification: Notification) {
        delegate?.editor(self, didChangeContent: textView.string)
    }
}
