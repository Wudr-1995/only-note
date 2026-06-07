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
//
// Rendering: NSTextView alone doesn't render markdown, so we use
// AttributedString(markdown:) (macOS 13+) to produce styled output and
// show it in the same textView when the user toggles into preview
// mode (Cmd+E). Source mode (default) shows the raw markdown as
// editable plain text — that keeps the roundtrip loss-free and lets
// the user start typing on a fresh note without first hitting Cmd+E.
final class MarkdownEditor: NSView, NSTextViewDelegate {
    weak var delegate: MarkdownEditorDelegate?

    private let scrollView = NSScrollView()
    private let textView = NSTextView()
    private var rawMarkdown: String = ""
    private var showsSource: Bool = true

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
        rawMarkdown = body
        applyDisplayMode()
    }

    // Toggle between raw editable text (source) and read-only rendered
    // preview. The raw markdown is the source of truth — preview is
    // derived from it, never edited directly, so toggling back is
    // loss-free and the .md file on disk always round-trips.
    func setSourceMode(_ source: Bool) {
        showsSource = source
        applyDisplayMode()
    }

    private func applyDisplayMode() {
        if showsSource {
            textView.isEditable = true
            textView.isSelectable = true
            textView.isRichText = false
            textView.string = rawMarkdown
        } else {
            textView.isEditable = false
            textView.isSelectable = true
            textView.isRichText = true
            renderPreview()
        }
    }

    private func renderPreview() {
        // AttributedString(markdown:) handles the common syntax (headings,
        // bold, italic, code, lists, links). .full enables block-level
        // constructs; .inlineOnlyPreservingWhitespace would strip block
        // structure and is wrong for a sticky note preview.
        var options = AttributedString.MarkdownParsingOptions()
        options.interpretedSyntax = .full
        options.allowsExtendedAttributes = true
        do {
            let attributed = try AttributedString(markdown: rawMarkdown, options: options)
            textView.textStorage?.setAttributedString(NSAttributedString(attributed))
        } catch {
            // Fall back to plain text if the source is malformed.
            textView.string = rawMarkdown
        }
    }

    func focus() {
        window?.makeFirstResponder(textView)
    }

    // MARK: - NSTextViewDelegate

    // Only source mode writes back to the delegate — preview is read-only
    // and is always derived from rawMarkdown.
    func textDidChange(_ notification: Notification) {
        guard showsSource else { return }
        rawMarkdown = textView.string
        delegate?.editor(self, didChangeContent: rawMarkdown)
    }
}
