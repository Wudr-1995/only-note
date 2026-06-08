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
// Rendering: NSTextView alone doesn't render markdown. Earlier we tried
// AttributedString(markdown:) for a one-shot rendered preview, but that
// overwrote textView.string with the rendered output — typing in
// "preview" mode would save the rendered text, losing the markdown
// source structure. The fix is live syntax highlighting via a
// NSTextStorageDelegate: textView.string always holds the raw markdown,
// and a highlighter applies visual styles (heading sizes, bold, mono
// for inline code) on every edit. Both modes are editable; the source/
// preview toggle only flips whether styles are visible (isRichText).
final class MarkdownEditor: NSView, NSTextViewDelegate {
    weak var delegate: MarkdownEditorDelegate?

    private let scrollView = NSScrollView()
    private let textView = NSTextView()
    private let highlighter = MarkdownHighlighter()
    private var rawMarkdown: String = ""
    private var showsSource: Bool = true

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setUpTextView()
        addSubview(scrollView)
        highlighter.attach(to: textView.textStorage)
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

    // Toggle between plain text and visually-highlighted text. The raw
    // markdown is the source of truth — textView.string is the same in
    // both modes, so typing in either mode saves loss-free markdown.
    func setSourceMode(_ source: Bool) {
        showsSource = source
        applyDisplayMode()
    }

    private func applyDisplayMode() {
        let defaultAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13),
            .foregroundColor: NSColor.labelColor
        ]
        if showsSource {
            highlighter.isEnabled = false
            textView.isRichText = false
            // Clear any leftover attributes from preview mode so the
            // textView shows uniformly plain text, and reset typing
            // attributes so newly-typed characters inherit plain style.
            let fullRange = NSRange(location: 0, length: textView.textStorage?.length ?? 0)
            textView.textStorage?.setAttributes(defaultAttrs, range: fullRange)
            textView.typingAttributes = defaultAttrs
            textView.string = rawMarkdown
        } else {
            highlighter.isEnabled = true
            textView.isRichText = true
            textView.string = rawMarkdown
            // Force a re-style even when the string didn't actually
            // change (e.g. toggling into preview on a fresh note).
            highlighter.highlightAll(textView.textStorage!)
        }
    }

    func focus() {
        window?.makeFirstResponder(textView)
    }

    // MARK: - NSTextViewDelegate

    func textDidChange(_ notification: Notification) {
        rawMarkdown = textView.string
        delegate?.editor(self, didChangeContent: rawMarkdown)
    }
}

// Applies visual styles to the textStorage based on markdown patterns.
// The textView.string is never modified — we only adjust attributes, so
// the underlying plain-text source is preserved exactly for save.
final class MarkdownHighlighter: NSObject, NSTextStorageDelegate {
    var isEnabled: Bool = false

    private let headingRegex = try! NSRegularExpression(
        pattern: "^(#{1,3})\\s+(.*)$",
        options: [.anchorsMatchLines])
    private let codeRegex = try! NSRegularExpression(
        pattern: "`([^`]+)`",
        options: [])
    private let boldRegex = try! NSRegularExpression(
        pattern: "(\\*\\*|__)([^*_]+?)\\1",
        options: [])

    private let baseFont = NSFont.systemFont(ofSize: 13)
    private let monoFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    private let codeColor = NSColor(calibratedRed: 0.78, green: 0.27, blue: 0.27, alpha: 1)

    func attach(to storage: NSTextStorage?) {
        storage?.delegate = self
    }

    // Run only on text changes, not on attribute changes — otherwise
    // setAttributes() inside highlightAll() would re-trigger this
    // method and we'd loop forever.
    func textStorage(_ textStorage: NSTextStorage,
                     didProcessEditing editedMask: NSTextStorageEditActions,
                     range editedRange: NSRange,
                     changeInLength delta: Int) {
        guard isEnabled else { return }
        guard editedMask.contains(.editedCharacters) else { return }
        highlightAll(textStorage)
    }

    func highlightAll(_ storage: NSTextStorage) {
        let text = storage.string
        let fullRange = NSRange(location: 0, length: storage.length)

        storage.beginEditing()

        storage.setAttributes([
            .font: baseFont,
            .foregroundColor: NSColor.labelColor
        ], range: fullRange)

        // Headings: lines that start with 1–3 '#' characters. The whole
        // line including the '#' gets the heading font — simpler than
        // hiding the prefix and matches the user's mental model that
        // the line is "the heading".
        headingRegex.enumerateMatches(in: text, options: [], range: fullRange) { match, _, _ in
            guard let match = match else { return }
            let lineRange = match.range(at: 0)
            let hashesRange = match.range(at: 1)
            let size: CGFloat
            switch hashesRange.length {
            case 1: size = 18
            case 2: size = 15
            case 3: size = 14
            default: size = 13
            }
            storage.addAttribute(.font,
                                 value: NSFont.systemFont(ofSize: size, weight: .bold),
                                 range: lineRange)
        }

        // Inline code: `text`. Monospaced + accent color so it stands
        // out from prose. Applied before bold so the backticks don't
        // get pulled into a bold regex match.
        codeRegex.enumerateMatches(in: text, options: [], range: fullRange) { match, _, _ in
            guard let match = match else { return }
            let range = match.range(at: 0)
            storage.addAttribute(.font, value: monoFont, range: range)
            storage.addAttribute(.foregroundColor, value: codeColor, range: range)
        }

        // Bold: **text** or __text__. The negative char class [^*_]
        // keeps it from grabbing single-asterisk italics or running
        // across nested delimiters.
        let boldFont = NSFontManager.shared.convert(baseFont, toHaveTrait: .boldFontMask)
        boldRegex.enumerateMatches(in: text, options: [], range: fullRange) { match, _, _ in
            guard let match = match else { return }
            storage.addAttribute(.font, value: boldFont, range: match.range(at: 2))
        }

        storage.endEditing()
    }
}
