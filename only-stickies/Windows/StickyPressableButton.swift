import AppKit

/// 工具栏图标按钮的按压反馈。
///
/// AppKit 对 `isBordered = false` 的图标按钮没有任何按下表现 —— 实测按住时
/// 整块 22×22 区域 **0 个像素变化**：不变暗、没有底色、没有边框。用户按下
/// pin / 颜色 / 字体 / 更多 得不到任何确认，所以这一下必须自己给。
///
/// 幅度比 motion.md 写的 0.96 略强（0.94）：22pt 的图标印在浅色便笺纸上，
/// 0.96 的缩小几乎看不出来。同时把不透明度压到 0.45，让"按下去"在
/// 七种 pastel 底色上都成立。
///
/// 时长取自 motion.md「按下时立即生效（约 80ms），松开再弹回」。
///
/// ## 弹回挂在哪儿（这里踩过坑）
///
/// 最初把弹回写在 `mouseUp(with:)` 里，结果按钮点完就一直停在半透明。
/// **NSButton 的跟踪循环会把 mouse-up 吃掉，不会转给按钮自己** —— 实测
/// （`docs/design/motion-review/tools/press-click-trace.swift`）：
///
/// ```
/// NSButton : mouseDown → sendAction → action → mouseDown 返回
/// NSView   : mouseDown → mouseDown 返回 → mouseUp
/// ```
///
/// `mouseUp` 一次都不来，`performClick` 也一次都不来（AppKit 的跟踪循环
/// 直接发 action，不走 `performClick`）。只有 `sendAction(_:to:)` 和
/// `super.mouseDown` 返回是稳的。
///
/// 所以弹回挂在三处，互相兜底：
///
/// 1. `sendAction` —— 点击成立。在 action 之前弹回，因为 action 可能是
///    一个模态 `NSMenu.popUp`，弹回不该等到菜单关掉。
/// 2. `mouseDown` 返回之后 —— 点击没成立（按住拖出按钮外松手）时的兜底。
/// 3. `mouseExited` —— 按住拖出按钮外。
///
/// `mouseUp` 的覆写留着：现在它不会触发，但留着不亏。
///
/// 不是 final —— VIM 芯片继承它，用同一套按压反馈。
class StickyPressableButton: NSButton {
    /// 动画的 key。抽成常量，和实现保持同一处定义。
    static let opacityKey = "stickyPressOpacity"
    static let transformKey = "stickyPressTransform"

    /// 按下时的缩放。
    static let pressedScale: CGFloat = 0.94
    /// 按下时的不透明度。
    static let pressedOpacity: Float = 0.45
    /// 按下生效的时长。
    static let pressDuration: TimeInterval = 0.08
    /// 松开弹回的时长。
    static let releaseDuration: TimeInterval = 0.15

    /// 子类可以调轻一点（芯片是 24×16 的小徽章，比图标按钮更不该晃）。
    var pressedScale: CGFloat { Self.pressedScale }
    var pressedOpacity: Float { Self.pressedOpacity }

    /// 当前是不是"按下"外观。
    ///
    /// 用来挡掉重复的弹回：`mouseExited` 在只是鼠标扫过按钮时也会来，
    /// 那时候没必要再播一遍 150ms 的回弹动画。
    private(set) var isPressActive = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func mouseDown(with event: NSEvent) {
        applyPressState(true)
        // 这里会阻塞在 AppKit 的跟踪循环里，直到 mouse-up 被消费掉。
        super.mouseDown(with: event)
        // 点击没成立时（按住拖出按钮外松手）不会有 sendAction，这里兜底。
        applyPressState(false)
    }

    override func sendAction(_ action: Selector?, to target: Any?) -> Bool {
        // 点击成立 —— 这是跟踪循环里唯一稳定的信号。
        // 先弹回再发 action：action 可能是模态菜单，按钮不能带着半透明去开菜单。
        applyPressState(false)
        return super.sendAction(action, to: target)
    }

    override func mouseUp(with event: NSEvent) {
        // NSButton 实际上不会走到这里（跟踪循环吃掉了 mouse-up），留着不亏。
        applyPressState(false)
        super.mouseUp(with: event)
    }

    override func mouseExited(with event: NSEvent) {
        // 按住拖出按钮外再松手，AppKit 不会发 mouseUp，这里兜底弹回。
        applyPressState(false)
        super.mouseExited(with: event)
    }

    override func performClick(_ sender: Any?) {
        // 键盘触发 / 程序化点击不经过跟踪循环，这里也弹回。
        applyPressState(false)
        super.performClick(sender)
    }

    /// 按下态的过渡。
    ///
    /// 单独抽出来是为了能直接测：真实的 mouseDown 会进 AppKit 的跟踪循环，
    /// 在测试里没法驱动。
    ///
    /// 用 CABasicAnimation 而不是 `animator()`：layer 的 opacity 和 transform
    /// 是可以脱离 AppKit 动画上下文单独插值的，而且从 **呈现层** 的当前值出发，
    /// 连续快速点击时新动画接着当前位置走，不会跳回起点重播。
    func applyPressState(_ pressed: Bool) {
        // 同状态不重复播。恢复只有一次，避免三条兜底路径叠出多余的动画。
        guard pressed != isPressActive else { return }
        isPressActive = pressed

        guard let layer else { return }
        let duration = pressed ? Self.pressDuration : Self.releaseDuration
        let timing = CAMediaTimingFunction(name: .easeOut)
        let targetOpacity: Float = pressed ? pressedOpacity : 1
        let targetScale: CGFloat = pressed ? pressedScale : 1

        let fromOpacity = layer.presentation()?.opacity ?? layer.opacity
        let fromTransform = layer.presentation()?.transform ?? layer.transform

        let opacityAnimation = CABasicAnimation(keyPath: "opacity")
        opacityAnimation.fromValue = fromOpacity
        opacityAnimation.toValue = targetOpacity
        opacityAnimation.duration = duration
        opacityAnimation.timingFunction = timing

        let transformAnimation = CABasicAnimation(keyPath: "transform")
        transformAnimation.fromValue = fromTransform
        transformAnimation.toValue = CATransform3DMakeScale(targetScale, targetScale, 1)
        transformAnimation.duration = duration
        transformAnimation.timingFunction = timing

        // 模型值立刻落到位，动画只负责中间帧。
        layer.opacity = targetOpacity
        layer.transform = CATransform3DMakeScale(targetScale, targetScale, 1)
        layer.add(opacityAnimation, forKey: Self.opacityKey)
        layer.add(transformAnimation, forKey: Self.transformKey)
    }
}
