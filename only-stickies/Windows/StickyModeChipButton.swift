import AppKit

/// The Vim control in a sticky's toolbar: one chip that is both the toggle
/// and the mode readout.
///
/// Off = a ghost keyboard glyph. On = a filled accent badge carrying the
/// current mode letter (NORMAL / INSERT / VISUAL). The editor reports the
/// mode over the host bridge, so the chip never has to guess.
///
/// The old control was a 9pt bold monospace "VIM" text button wedged between
/// SF Symbols — a different visual class from its neighbours, and only 3.25:1
/// contrast on the yellow paper. The chip replaces it without moving any
/// other control.
///
/// The mode letter lives in a **subview** rather than in the button's title:
/// only a separate view can fade and scale on its own, which is what the
/// pulse on a mode change needs. The keyboard glyph stays on the button's own
/// `image` — AppKit only tints template images when NSButtonCell draws them,
/// so a hand-drawn glyph would come out solid black instead of secondaryLabel.
final class StickyModeChipButton: StickyPressableButton {
    /// The mode the chip is currently showing. `nil` means Vim is off.
    var vimMode: StickyVimMode? {
        didSet {
            guard oldValue != vimMode else { return }
            let wasOn = oldValue != nil
            let isOn = vimMode != nil
            if wasOn && isOn {
                // 模式变了，芯片还是开着的：只换字母。
                applyChrome()
                animateLetterChange()
            } else {
                // 开 / 关：底色交叉淡入，字母淡入。
                applyChrome()
                animateSwitch(on: isOn)
            }
        }
    }

    /// The letter drawn inside the chip, or `nil` while Vim is off.
    var chipLetter: String? { vimMode?.chipLetter }

    static let chipSize = NSSize(width: 24, height: 16)

    /// 开关时底色 / 边框的过渡时长。
    private static let switchDuration: TimeInterval = 0.16
    /// 开关时字母淡入的时长。
    private static let letterFadeDuration: TimeInterval = 0.12
    /// 模式切换时旧字母淡出的时长。
    private static let letterOutDuration: TimeInterval = 0.09
    /// 模式切换时新字母弹回的时长。
    private static let letterPopDuration: TimeInterval = 0.18

    /// The accent the chip is filled with. It is deliberately a fixed value
    /// rather than `controlAccentColor`: the system accent on this machine is
    /// #007AFF, whose luminance leaves neither a white nor an ink letter at
    /// the 4.5:1 needed for a 10pt bold glyph (4.0:1 and 4.3:1). #0A60FF
    /// gives a white letter 5.1:1, and it is also the blue the editor uses
    /// for the selection band, so the badge and the selection are one accent.
    static let accent = NSColor(srgbRed: 10 / 255, green: 96 / 255, blue: 255 / 255, alpha: 1)

    /// 动画的 key。抽成常量是为了让实现和测试引用同一个值，
    /// 不用在两处各写一遍字符串。
    static let letterPopKey = "stickyLetterPop"
    static let letterFadeKey = "stickyLetterFade"
    static let backgroundKey = "stickyBackground"
    static let borderWidthKey = "stickyBorderWidth"
    static let borderColorKey = "stickyBorderColor"
    static let fadeKey = "stickyFade"

    /// The mode letter shown while Vim is on.
    let letterView = StickyChipLetterView()

    /// Guards against two mode changes racing: each change bumps the token,
    /// and a deferred swap only runs if its token is still the current one.
    private var letterChangeToken = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        title = ""
        wantsLayer = true
        layer?.cornerRadius = 3
        setButtonType(.momentaryPushIn)

        letterView.text = ""
        letterView.isHidden = true
        addSubview(letterView)

        setAccessibilityLabel(L10n.string("Vim editing"))
        applyChrome()
        applyState(animated: false)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        letterView.frame = bounds
    }

    // MARK: - Appearance

    /// The chip's chrome: which glyph, which tint, tooltip and accessibility.
    ///
    /// 语言切换时要重刷 —— tooltip 是建的时候定死的。
    func applyChrome() {
        if let mode = vimMode {
            image = nil
            imagePosition = .noImage
            attributedTitle = NSAttributedString(string: "")
            contentTintColor = Self.readableForeground(on: Self.accent)
            toolTip = L10n.string("Vim editing — %@. Click to turn off.", mode.chipLetter)
            setAccessibilityValue(mode.chipLetter)
        } else {
            attributedTitle = NSAttributedString(string: "")
            title = ""
            image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: L10n.string("Vim editing"))
            imagePosition = .imageOnly
            contentTintColor = .secondaryLabelColor
            toolTip = L10n.string("Toggle Vim editing (i: insert, Esc: normal)")
            setAccessibilityValue("Off")
        }
    }

    /// The mode letter has to stay readable whatever accent the user picked.
    /// A white letter is 5.1:1 on the default blue accent but only 1.9:1 on a
    /// yellow one, so the foreground follows the fill's luminance.
    static func readableForeground(on background: NSColor) -> NSColor {
        guard let rgb = background.usingColorSpace(.sRGB) else { return .white }
        func linear(_ c: CGFloat) -> CGFloat {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear(rgb.redComponent)
            + 0.7152 * linear(rgb.greenComponent)
            + 0.0722 * linear(rgb.blueComponent)
        let whiteOnAccent = 1.05 / (luminance + 0.05)
        let inkOnAccent = (luminance + 0.05) / (0.011 + 0.05)
        return whiteOnAccent >= inkOnAccent ? .white : NSColor(calibratedWhite: 0.12, alpha: 1)
    }

    // MARK: - Motion

    /// 开关时的过渡。底色和边框一起走，字母淡入。
    ///
    /// 字形不做交叉淡入 —— 它画在 button 自己的 cell 上，和底色同一个 layer，
    /// 要单独淡出就得把底色搬到另一个视图里，不值得。字形直接换成字母，
    /// 由底色的交叉淡入把这一下"接"住。
    private func animateSwitch(on: Bool) {
        if on {
            letterView.text = vimMode?.chipLetter ?? ""
            letterView.color = Self.readableForeground(on: Self.accent)
            letterView.isHidden = false
        }

        animateBackground(to: on ? Self.accent : .clear, duration: Self.switchDuration)
        animateBorder(
            width: on ? 0 : 1,
            color: on ? .clear : NSColor(srgbRed: 24 / 255, green: 22 / 255, blue: 18 / 255, alpha: 0.50),
            duration: Self.switchDuration
        )
        fade(letterView, to: on ? 1 : 0, duration: Self.letterFadeDuration)
        if !on {
            // 字母淡出完再藏起来，避免动画中途被子视图裁掉。
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.letterFadeDuration) { [weak self] in
                guard let self, self.vimMode == nil else { return }
                self.letterView.isHidden = true
            }
        }
    }

    /// 模式切换：旧字母淡出，新字母从 1.18× 弹回。
    ///
    /// 这是「看不见的结果要说出来」—— 模式本身发生在编辑区里，便笺不一定有
    /// 焦点，芯片上的这一下是唯一能让用户知道模式变了的地方。
    private func animateLetterChange() {
        guard let mode = vimMode else { return }
        let foreground = Self.readableForeground(on: Self.accent)
        letterChangeToken &+= 1
        let token = letterChangeToken

        fade(letterView, to: 0, duration: Self.letterOutDuration)

        DispatchQueue.main.asyncAfter(deadline: .now() + Self.letterOutDuration) { [weak self] in
            guard let self, self.letterChangeToken == token else { return }
            self.letterView.text = mode.chipLetter
            self.letterView.color = foreground
            self.letterView.needsDisplay = true

            guard let layer = self.letterView.layer else { return }
            let fadeIn = CABasicAnimation(keyPath: "opacity")
            fadeIn.fromValue = 0
            fadeIn.toValue = 1
            fadeIn.duration = Self.letterFadeDuration
            fadeIn.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.opacity = 1
            layer.add(fadeIn, forKey: Self.letterFadeKey)

            // 1.18 → 1.0，末段带一点过冲，像一个小徽章弹了一下。
            let pop = CABasicAnimation(keyPath: "transform")
            pop.fromValue = CATransform3DMakeScale(1.18, 1.18, 1)
            pop.toValue = CATransform3DIdentity
            pop.duration = Self.letterPopDuration
            pop.timingFunction = CAMediaTimingFunction(controlPoints: 0.34, 1.56, 0.64, 1.0)
            layer.transform = CATransform3DIdentity
            layer.add(pop, forKey: Self.letterPopKey)
        }
    }

    /// 不透明度过渡。从呈现层的当前值出发，连续快速切换时接着当前位置走。
    private func fade(_ view: NSView, to opacity: Float, duration: TimeInterval) {
        guard let layer = view.layer else { return }
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = layer.presentation()?.opacity ?? layer.opacity
        animation.toValue = opacity
        animation.duration = duration
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.opacity = opacity
        layer.add(animation, forKey: Self.fadeKey)
    }

    private func animateBackground(to color: NSColor, duration: TimeInterval) {
        guard let layer else { return }
        let animation = CABasicAnimation(keyPath: "backgroundColor")
        animation.fromValue = layer.presentation()?.backgroundColor ?? layer.backgroundColor
        animation.toValue = color.cgColor
        animation.duration = duration
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.backgroundColor = color.cgColor
        layer.add(animation, forKey: Self.backgroundKey)
    }

    private func animateBorder(width: CGFloat, color: NSColor, duration: TimeInterval) {
        guard let layer else { return }
        let widthAnimation = CABasicAnimation(keyPath: "borderWidth")
        widthAnimation.fromValue = layer.presentation()?.borderWidth ?? layer.borderWidth
        widthAnimation.toValue = width
        widthAnimation.duration = duration
        widthAnimation.timingFunction = CAMediaTimingFunction(name: .easeOut)

        let colorAnimation = CABasicAnimation(keyPath: "borderColor")
        colorAnimation.fromValue = layer.presentation()?.borderColor ?? layer.borderColor
        colorAnimation.toValue = color.cgColor
        colorAnimation.duration = duration
        colorAnimation.timingFunction = CAMediaTimingFunction(name: .easeOut)

        layer.borderWidth = width
        layer.borderColor = color.cgColor
        layer.add(widthAnimation, forKey: Self.borderWidthKey)
        layer.add(colorAnimation, forKey: Self.borderColorKey)
    }

    /// 直接落到某个状态，不播动画（初始化时用）。
    private func applyState(animated: Bool) {
        guard let layer else { return }
        if let mode = vimMode {
            layer.borderWidth = 0
            layer.backgroundColor = Self.accent.cgColor
            layer.borderColor = NSColor.clear.cgColor
            letterView.text = mode.chipLetter
            letterView.color = Self.readableForeground(on: Self.accent)
            letterView.isHidden = false
            letterView.layer?.opacity = 1
            letterView.layer?.transform = CATransform3DIdentity
        } else {
            layer.borderWidth = 1
            layer.backgroundColor = NSColor.clear.cgColor
            // separatorColor is black at 9.8%, which is 1.24:1 on every pastel
            // note — the chip's shape disappears entirely. This hairline is
            // the same ink the cursor uses, at a strength that clears the 3:1
            // non-text contrast bar on all seven papers (3.14:1 on the worst,
            // the purple one).
            layer.borderColor = NSColor(srgbRed: 24 / 255, green: 22 / 255, blue: 18 / 255, alpha: 0.50).cgColor
            letterView.text = ""
            letterView.isHidden = true
            letterView.layer?.opacity = 0
            letterView.layer?.transform = CATransform3DIdentity
        }
    }
}

/// The mode letter inside the chip.
///
/// Drawn rather than using an NSTextField so the glyph can be centred exactly
/// the way the button's own title used to be, and so it can carry its own
/// layer for the opacity and scale animations.
final class StickyChipLetterView: NSView {
    var text: String = "" {
        didSet { needsDisplay = true }
    }
    var color: NSColor = .white {
        didSet { needsDisplay = true }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        guard !text.isEmpty else { return }
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let attributed = NSAttributedString(
            string: text,
            attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .bold),
                .foregroundColor: color,
                .paragraphStyle: paragraph
            ]
        )
        let textSize = attributed.size()
        attributed.draw(in: NSRect(
            x: 0,
            y: (bounds.height - textSize.height) / 2,
            width: bounds.width,
            height: textSize.height
        ))
    }
}
