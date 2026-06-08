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
        textView.font = NSFont.systemFont(ofSize: CGFloat(SettingsStore.shared.defaultFontSize))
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
            .font: NSFont.systemFont(ofSize: CGFloat(SettingsStore.shared.defaultFontSize)),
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
// We hide markdown delimiters (`#`, `**`, `` ` ``, `*`, `_`, `[]()`,
// list markers, blockquote markers, code fences) by giving them a
// near-zero font size. They're still part of the text — the cursor
// can land on them, the user can delete them to demote a heading or
// remove a bold — but they take essentially no visual space. Content
// ranges get the proper style.
//
// Pattern order matters: fenced code blocks run first (largest
// structure, protect their contents from later matches), then
// headings, then inline code (protect from bold/italic), then links
// (their [text] can contain other styling), then bold, then italic
// (negative lookarounds keep it from matching inside bold), and
// finally list/blockquote markers (only affect the leading prefix,
// so they're safe to run last).
final class MarkdownHighlighter: NSObject, NSTextStorageDelegate {
    var isEnabled: Bool = false

    // Fenced code: ``` ... ``` (optionally with a language id on the
    // opening line). .dotMatchesLineSeparators so . in the pattern
    // can span newlines.
    private let fencedCodeRegex = try! NSRegularExpression(
        pattern: "(```)[\\s\\S]*?(```)",
        options: [.dotMatchesLineSeparators])

    // Headings: capture the hashes, the trailing whitespace, and the
    // rest of the line so we can style each piece differently.
    private let headingRegex = try! NSRegularExpression(
        pattern: "^(#{1,3})(\\s+)(.*)$",
        options: [.anchorsMatchLines])

    // Inline code: `text`. Applied before bold/italic so the
    // backticks don't get consumed by a `**` match inside the code.
    private let codeRegex = try! NSRegularExpression(
        pattern: "(`)([^`]+)(`)",
        options: [])

    // Links: [text](url). The text becomes the visible link label
    // (blue + underline); brackets, parens, and url are hidden.
    private let linkRegex = try! NSRegularExpression(
        pattern: "\\[([^\\]]+)\\]\\(([^)]+)\\)",
        options: [])

    // Bold: **text** or __text__. Both delimiter halves are captured
    // so they can be hidden independently.
    private let boldRegex = try! NSRegularExpression(
        pattern: "(\\*\\*|__)([^*_]+?)(\\*\\*|__)",
        options: [])

    // Italic: *text* or _text_, but only when the delimiter isn't
    // adjacent to another delimiter of the same kind (otherwise it's
    // a bold). The negative lookarounds enforce that.
    private let italicStarRegex = try! NSRegularExpression(
        pattern: "(?<!\\*)\\*(?!\\*)([^*]+?)(?<!\\*)\\*(?!\\*)",
        options: [])
    private let italicUnderscoreRegex = try! NSRegularExpression(
        pattern: "(?<!_)_(?!_)([^_]+?)(?<!_)_(?!_)",
        options: [])

    // Bullet list: optional leading whitespace, then -, *, or +,
    // then whitespace. Group 1 = leading ws (kept), group 2 = marker
    // (hidden), group 3 = trailing ws (hidden).
    private let bulletListRegex = try! NSRegularExpression(
        pattern: "^(\\s*)([-*+])(\\s+)",
        options: [.anchorsMatchLines])

    // Ordered list: 1. 2. 10. etc., same group structure as bullets.
    private let orderedListRegex = try! NSRegularExpression(
        pattern: "^(\\s*)(\\d+\\.)(\\s+)",
        options: [.anchorsMatchLines])

    // Blockquote: > followed by whitespace. Group 2 (the >) and
    // group 3 (the space) are hidden.
    private let blockquoteRegex = try! NSRegularExpression(
        pattern: "^(\\s*)(>)(\\s+)",
        options: [.anchorsMatchLines])

    // The base font size comes from user settings; the heading sizes
    // scale proportionally to the same ratio used at the original 13pt
    // baseline (18/15/14/13 for h1/h2/h3/body).
    private var baseSize: CGFloat { CGFloat(SettingsStore.shared.defaultFontSize) }
    private var baseFont: NSFont { NSFont.systemFont(ofSize: baseSize) }
    private var monoFont: NSFont {
        NSFont.monospacedSystemFont(ofSize: max(8, baseSize - 1), weight: .regular)
    }
    // 0.1pt is small enough to be visually invisible while still taking
    // up the character's slot for selection and cursor placement.
    private let hiddenFont = NSFont.systemFont(ofSize: 0.1)
    private let codeColor = NSColor.systemRed
    private let linkColor = NSColor.systemBlue
    private let blockquoteColor = NSColor.secondaryLabelColor
    // List markers stay readable but dim, so the list still looks like
    // a list in preview mode (hiding them would erase the signal).
    private let listMarkerColor = NSColor.tertiaryLabelColor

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

    // Helpers — apply styles to a three-group match where group 1
    // and group 3 are delimiters to hide and group 2 is the content
    // to style with the given font.
    private func styleThreeGroupMatch(
        _ storage: NSTextStorage,
        match: NSTextCheckingResult,
        contentFont: NSFont,
        contentColor: NSColor? = nil
    ) {
        let fullRange = match.range(at: 0)
        let openRange = match.range(at: 1)
        let contentRange = match.range(at: 2)
        let closeRange = match.range(at: 3)
        storage.addAttribute(.font, value: contentFont, range: fullRange)
        if let contentColor = contentColor {
            storage.addAttribute(.foregroundColor, value: contentColor, range: fullRange)
        }
        storage.addAttribute(.font, value: hiddenFont, range: openRange)
        storage.addAttribute(.font, value: hiddenFont, range: closeRange)
        storage.addAttribute(.font, value: contentFont, range: contentRange)
    }

    // Same shape but the content is also a different color.
    private func styleThreeGroupMatchWithContentColor(
        _ storage: NSTextStorage,
        match: NSTextCheckingResult,
        contentFont: NSFont,
        contentColor: NSColor
    ) {
        let fullRange = match.range(at: 0)
        let openRange = match.range(at: 1)
        let contentRange = match.range(at: 2)
        let closeRange = match.range(at: 3)
        storage.addAttribute(.font, value: contentFont, range: fullRange)
        storage.addAttribute(.foregroundColor, value: contentColor, range: fullRange)
        storage.addAttribute(.font, value: hiddenFont, range: openRange)
        storage.addAttribute(.font, value: hiddenFont, range: closeRange)
        storage.addAttribute(.font, value: contentFont, range: contentRange)
        storage.addAttribute(.foregroundColor, value: contentColor, range: contentRange)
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

        // Fenced code blocks: style the whole block (including any
        // language id on the opening line) as monospace, then hide
        // the two ``` fences. Applied first so the content's
        // punctuation doesn't get picked up by bold/italic regexes.
        fencedCodeRegex.enumerateMatches(in: text, options: [], range: fullRange) { match, _, _ in
            guard let match = match else { return }
            let fullRange = match.range(at: 0)
            let openRange = match.range(at: 1)
            let closeRange = match.range(at: 2)
            storage.addAttribute(.font, value: monoFont, range: fullRange)
            storage.addAttribute(.foregroundColor, value: codeColor, range: fullRange)
            storage.addAttribute(.font, value: hiddenFont, range: openRange)
            storage.addAttribute(.font, value: hiddenFont, range: closeRange)
            storage.addAttribute(.font, value: monoFont, range: fullRange)
        }

        // Headings: style the entire line as the heading, then shrink
        // the '#' prefix and the following whitespace.
        headingRegex.enumerateMatches(in: text, options: [], range: fullRange) { match, _, _ in
            guard let match = match else { return }
            let lineRange = match.range(at: 0)
            let hashesRange = match.range(at: 1)
            let spaceRange = match.range(at: 2)
            let contentRange = match.range(at: 3)
            let hashesLength = hashesRange.length
            // Scale heading sizes proportionally to the user's base size.
            // Original baseline was 13pt with h1=18, h2=15, h3=14.
            let scale: CGFloat
            switch hashesLength {
            case 1: scale = 18.0 / 13.0
            case 2: scale = 15.0 / 13.0
            case 3: scale = 14.0 / 13.0
            default: scale = 1.0
            }
            let size = baseSize * scale
            let headingFont = NSFont.systemFont(ofSize: size, weight: .bold)
            storage.addAttribute(.font, value: headingFont, range: lineRange)
            storage.addAttribute(.font, value: hiddenFont, range: hashesRange)
            storage.addAttribute(.font, value: hiddenFont, range: spaceRange)
            storage.addAttribute(.font, value: headingFont, range: contentRange)
        }

        // Inline code: monospace + accent color for content, hidden
        // backticks.
        codeRegex.enumerateMatches(in: text, options: [], range: fullRange) { match, _, _ in
            guard let match = match else { return }
            styleThreeGroupMatchWithContentColor(
                storage, match: match, contentFont: monoFont, contentColor: codeColor)
        }

        // Links: [text](url). Text gets the link color + underline;
        // the brackets, parens, and url are hidden. The underline is
        // added via .underlineStyle so it works alongside the font.
        linkRegex.enumerateMatches(in: text, options: [], range: fullRange) { match, _, _ in
            guard let match = match else { return }
            let fullRange = match.range(at: 0)
            let openBracketRange = match.range(at: 0) // we'll narrow it below
            // Rebuild manually because the shape is [text](url), not
            // a simple three-group delimiter/content/delimiter.
            let textRange = match.range(at: 1)
            // The url is group 2; [text](url) means:
            //   [  (1 char)  text  ]  (  url  )
            // We can derive the bracket, paren, and url ranges by
            // arithmetic from textRange and the full match range.
            let openBracket = NSRange(location: textRange.location - 1, length: 1)
            let closeBracket = NSRange(location: textRange.location + textRange.length, length: 1)
            // url sits between '(' and ')' right after closeBracket.
            // fullRange is [open..close+1+url+1], so url starts at
            // closeBracket.upperBound + 1 and ends 1 before fullRange.upperBound.
            let urlStart = closeBracket.location + closeBracket.length + 1
            let urlEnd = fullRange.location + fullRange.length - 1
            let urlRange = NSRange(location: urlStart, length: urlEnd - urlStart)
            let openParen = NSRange(location: urlStart - 1, length: 1)
            let closeParen = NSRange(location: urlEnd, length: 1)
            _ = openBracketRange // silence unused warning

            // Style the visible link text: blue + underline.
            storage.addAttribute(.foregroundColor, value: linkColor, range: textRange)
            storage.addAttribute(.underlineStyle,
                                 value: NSUnderlineStyle.single.rawValue,
                                 range: textRange)

            // Hide the rest: [, ], (, ), and the url itself.
            for r in [openBracket, closeBracket, openParen, closeParen, urlRange] {
                storage.addAttribute(.font, value: hiddenFont, range: r)
            }
        }

        // Bold: **text** or __text__.
        let boldFont = NSFontManager.shared.convert(baseFont, toHaveTrait: .boldFontMask)
        boldRegex.enumerateMatches(in: text, options: [], range: fullRange) { match, _, _ in
            guard let match = match else { return }
            styleThreeGroupMatch(storage, match: match, contentFont: boldFont)
        }

        // Italic: *text* or _text_, with lookarounds that exclude the
        // bold case.
        let italicFont = NSFontManager.shared.convert(baseFont, toHaveTrait: .italicFontMask)
        for regex in [italicStarRegex, italicUnderscoreRegex] {
            regex.enumerateMatches(in: text, options: [], range: fullRange) { match, _, _ in
                guard let match = match else { return }
                let fullRange = match.range(at: 0)
                let openRange = match.range(at: 1)
                let contentRange = match.range(at: 2)
                let closeRange = match.range(at: 3)
                // If the content range is already bold (because it's
                // inside a `**...**` we styled earlier), skip — bold
                // wins over italic. addAttribute would have made it
                // bold via a wider attribute, so re-applying italic
                // would just undo that. Better to leave it bold.
                let existingFont = storage.attribute(.font, at: contentRange.location,
                                                     effectiveRange: nil) as? NSFont
                if existingFont?.fontDescriptor.symbolicTraits.contains(.bold) == true {
                    return
                }
                storage.addAttribute(.font, value: italicFont, range: fullRange)
                storage.addAttribute(.font, value: hiddenFont, range: openRange)
                storage.addAttribute(.font, value: hiddenFont, range: closeRange)
                storage.addAttribute(.font, value: italicFont, range: contentRange)
            }
        }

        // Blockquote: > with following space. Leading whitespace (if
        // any) is kept, marker and following space are hidden, content
        // uses the secondary label color to read as "quoted".
        blockquoteRegex.enumerateMatches(in: text, options: [], range: fullRange) { match, _, _ in
            guard let match = match else { return }
            let fullRange = match.range(at: 0)
            let leadingWS = match.range(at: 1)
            let marker = match.range(at: 2)
            let trailingWS = match.range(at: 3)
            // The content range is everything from end-of-full-match
            // to end-of-line. The simplest way: from
            // fullRange.upperBound to the next newline or end of text.
            let lineStart = fullRange.location
            var lineEnd = text.unicodeScalars.count
            let nsText = text as NSString
            let searchRange = NSRange(location: fullRange.upperBound,
                                      length: max(0, nsText.length - fullRange.upperBound))
            let newlineRange = nsText.range(of: "\n", options: [], range: searchRange)
            if newlineRange.location != NSNotFound {
                lineEnd = newlineRange.location
            }
            let contentRange = NSRange(location: lineStart, length: lineEnd - lineStart)

            // Style the whole blockquote line with secondary color
            // (content color only; the leading whitespace keeps the
            // default label color so indentation is visually distinct).
            storage.addAttribute(.foregroundColor, value: blockquoteColor, range: contentRange)
            // Hide marker and trailing whitespace.
            storage.addAttribute(.font, value: hiddenFont, range: marker)
            storage.addAttribute(.font, value: hiddenFont, range: trailingWS)
            _ = leadingWS // preserved as default style
        }

        // Bullet list: keep the marker visible but dim, plus dim the
        // following space. Leading whitespace stays so indentation
        // survives.
        bulletListRegex.enumerateMatches(in: text, options: [], range: fullRange) { match, _, _ in
            guard let match = match else { return }
            let marker = match.range(at: 2)
            let trailingWS = match.range(at: 3)
            storage.addAttribute(.foregroundColor, value: listMarkerColor, range: marker)
            storage.addAttribute(.foregroundColor, value: listMarkerColor, range: trailingWS)
        }

        // Ordered list: same treatment — keep the "1." / "2." visible
        // but dimmed, with the following space dimmed too.
        orderedListRegex.enumerateMatches(in: text, options: [], range: fullRange) { match, _, _ in
            guard let match = match else { return }
            let marker = match.range(at: 2)
            let trailingWS = match.range(at: 3)
            storage.addAttribute(.foregroundColor, value: listMarkerColor, range: marker)
            storage.addAttribute(.foregroundColor, value: listMarkerColor, range: trailingWS)
        }

        storage.endEditing()
    }
}
