// 探针：NSPanel 的 setFrame(_:display:animate:) 到底会不会动？
//
// 这决定了折叠/展开那条"已有动效"是不是真的。
// 折叠路径：StickyWindowController.setWindowHeight → window.setFrame(frame, display: true, animate: animated)
// 展开路径：StickyWindowController.restoreExpandedWindow → window.setFrame(target, display: true, animate: false)
//
// 判定：调用后立刻读 frame，如果已经是目标值 → 这一步是硬切，没有动画。
import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

func spin(_ seconds: Double) {
    RunLoop.current.run(until: Date().addingTimeInterval(seconds))
}

struct Probe {
    let label: String
    let animate: Bool
    let visible: Bool
}

func run(_ probe: Probe) {
    let style: NSWindow.StyleMask = [.closable, .miniaturizable, .resizable, .nonactivatingPanel]
    let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 220, height: 160),
                        styleMask: style,
                        backing: .buffered,
                        defer: false)
    panel.title = ""
    panel.isOpaque = true

    if probe.visible {
        panel.orderFront(nil)
        spin(0.12)
    }

    let before = panel.frame
    var target = before
    target.size.height = 28
    target.origin.y = before.maxY - 28

    panel.setFrame(target, display: true, animate: probe.animate)
    let immediately = panel.frame

    spin(0.05)
    let after50ms = panel.frame
    spin(0.15)
    let after200ms = panel.frame
    spin(0.30)
    let after500ms = panel.frame

    let fmt: (CGFloat) -> String = { String(format: "%.1f", $0) }
    let moved = abs(immediately.height - target.height) > 0.5
    print("── \(probe.label)")
    print("   调用后立刻 height = \(fmt(immediately.height))  (目标 28.0, 起点 160.0)")
    print("   +50ms   height = \(fmt(after50ms.height))")
    print("   +200ms  height = \(fmt(after200ms.height))")
    print("   +500ms  height = \(fmt(after500ms.height))")
    print("   → \(moved ? "有过渡（调用后还没到位）" : "硬切：调用瞬间已到位，没有任何动画")")
    print("")

    panel.orderOut(nil)
}

print("== StickyWindowController 用的那条 API ==\n")
run(Probe(label: "setFrame(animate: true)，窗口可见（折叠路径）", animate: true, visible: true))
run(Probe(label: "setFrame(animate: false)，窗口可见（展开路径）", animate: false, visible: true))
run(Probe(label: "setFrame(animate: true)，窗口未显示", animate: true, visible: false))

// 备选方案：animator() 代理。AppKit 的标准做法。
func runAnimatorProbe() {
    let style: NSWindow.StyleMask = [.closable, .miniaturizable, .resizable, .nonactivatingPanel]
    let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 220, height: 160),
                        styleMask: style,
                        backing: .buffered,
                        defer: false)
    panel.orderFront(nil)
    spin(0.12)

    let before = panel.frame
    var target = before
    target.size.height = 28
    target.origin.y = before.maxY - 28

    NSAnimationContext.runAnimationGroup { ctx in
        ctx.duration = 0.22
        ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
        panel.animator().setFrame(target, display: true)
    }
    let immediately = panel.frame
    spin(0.05)
    let after50 = panel.frame
    spin(0.20)
    let after250 = panel.frame
    spin(0.30)
    let after550 = panel.frame

    let fmt: (CGFloat) -> String = { String(format: "%.1f", $0) }
    print("── animator().setFrame，窗口可见")
    print("   调用后立刻 height = \(fmt(immediately.height))  (目标 28.0, 起点 160.0)")
    print("   +50ms   height = \(fmt(after50.height))")
    print("   +250ms  height = \(fmt(after250.height))")
    print("   +550ms  height = \(fmt(after550.height))")
    print("   → \(abs(immediately.height - target.height) > 0.5 ? "有过渡（调用后还没到位）" : "硬切：调用瞬间已到位")")
    print("")
    panel.orderOut(nil)
}

print("== 备选方案：window.animator().setFrame(_:display:) ==\n")
runAnimatorProbe()
