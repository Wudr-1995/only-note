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
//
// We hide markdown delimiters (`#`, `**`, `` ` ``) by giving them a
// near-zero font size. They're still part of the text — the cursor
// can land on them, the user can delete them to demote a heading or
// remove a bold — but they take essentially no visual space. Content
// ranges get the proper style (heading sizes, bold weight, monospace).
final class MarkdownHighlighter: NSObject, NSTextStorageDelegate {
    var isEnabled: Bool = false

    // Headings: capture (1) the hashes, (2) the whitespace after them,
    // and (3) the rest of the line so we can style each piece differently.
    private let headingRegex = try! NSRegularExpression(
        pattern: "^(#{1,3})(\\s+)(.*)$",
        options: [.anchorsMatchLines])
    private let codeRegex = try! NSRegularExpression(
        pattern: "(`)([^`]+)(`)",
        options: [])
    private let boldRegex = try! NSRegularExpression(
        pattern: "(\\*\\*|__)([^*_]+?)(\\*\\*|__)",
        options: [])

    private let baseFont = NSFont.systemFont(ofSize: 13)
    private let monoFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    // 0.1pt is small enough to be visually invisible while still taking
    // up the character's slot for selection and cursor placement.
    private let hiddenFont = NSFont.systemFont(ofSize: 0.1)
    private let codeColor = NSColor.systemRed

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

        // Reset everything to body defaults first so any earlier styles
        // (from a previous highlight pass or pasted text) get cleared.
        storage.setAttributes([
            .font: baseFont,
            .foregroundColor: NSColor.labelColor
        ], range: fullRange)

        // Headings: style the entire line as the heading, then shrink
        // the '#' prefix and the following whitespace to the hidden
        // font so only the content renders as the heading visually.
        headingRegex.enumerateMatches(in: text, options: [], range: fullRange) { match, _, _ in
            guard let match = match else { return }
            let lineRange = match.range(at: 0)
            let hashesRange = match.range(at: 1)
            let spaceRange = match.range(at: 2)
            let contentRange = match.range(at: 3)
            let hashesLength = hashesRange.length
            let size: CGFloat
            switch hashesLength {
            case 1: size = 18
            case 2: size = 15
            case 3: size = 14
            default: size = 13
            }
            let headingFont = NSFont.systemFont(ofSize: size, weight: .bold)
            storage.addAttribute(.font, value: headingFont, range: lineRange)
            storage.addAttribute(.font, value: hiddenFont, range: hashesRange)
            storage.addAttribute(.font, value: hiddenFont, range: spaceRange)
            // After all attributes are set, make sure the content's
            // font wins (addAttribute is override-on-overlap, so this
            // is belt-and-suspenders).
            storage.addAttribute(.font, value: headingFont, range: contentRange)
        }

        // Inline code: monospace + accent color for content, hidden
        // backticks. Applied before bold so the backticks aren't
        // consumed by a `**` regex match inside the content.
        codeRegex.enumerateMatches(in: text, options: [], range: fullRange) { match, _, _ in
            guard let match = match else { return }
            let fullRange = match.range(at: 0)
            let openRange = match.range(at: 1)
            let contentRange = match.range(at: 2)
            let closeRange = match.range(at: 3)
            storage.addAttribute(.font, value: monoFont, range: fullRange)
            storage.addAttribute(.foregroundColor, value: codeColor, range: fullRange)
            storage.addAttribute(.font, value: hiddenFont, range: openRange)
            storage.addAttribute(.font, value: hiddenFont, range: closeRange)
            storage.addAttribute(.font, value: monoFont, range: contentRange)
        }

        // Bold: **text** or __text__. Style the whole match bold, then
        // shrink the delimiters. Note: this regex doesn't enforce that
        // the opening and closing delimiters are the same character
        // (`**...**` vs `__...__`); for v1.1 we don't care about
        // `**...__` style edge cases.
        let boldFont = NSFontManager.shared.convert(baseFont, toHaveTrait: .boldFontMask)
        boldRegex.enumerateMatches(in: text, options: [], range: fullRange) { match, _, _ in
            guard let match = match else { return }
            let fullRange = match.range(at: 0)
            let openRange = match.range(at: 1)
            let contentRange = match.range(at: 2)
            let closeRange = match.range(at: 3)
            storage.addAttribute(.font, value: boldFont, range: fullRange)
            storage.addAttribute(.font, value: hiddenFont, range: openRange)
            storage.addAttribute(.font, value: hiddenFont, range: closeRange)
            storage.addAttribute(.font, value: boldFont, range: contentRange)
        }

        storage.endEditing()
    }
}
