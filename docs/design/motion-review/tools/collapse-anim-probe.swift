// 探针：折叠动画该怎么落地？三个必须先量清的事实。
//
// 1. animator().setFrame 在「窗口不可见」时还跑不跑？跑的话 window.frame 会不会是中间值？
// 2. 动画期间 windowDidResize 会不会持续触发？
// 3. NSAnimationContext 的 completionHandler 在不可见窗口上会不会调用？
import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

func spin(_ seconds: Double) {
    RunLoop.current.run(until: Date().addingTimeInterval(seconds))
}

final class ProbePanel: NSPanel {
    var resizeCount = 0
    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        resizeCount += 1
        super.setFrame(frameRect, display: flag)
    }
}

func probe(visible: Bool, useAnimator: Bool, label: String) {
    let panel = ProbePanel(contentRect: NSRect(x: 0, y: 0, width: 220, height: 160),
                           styleMask: [.closable, .miniaturizable, .resizable, .nonactivatingPanel],
                           backing: .buffered, defer: false)
    if visible { panel.orderFront(nil); spin(0.15) }

    var target = panel.frame
    target.size.height = 28
    target.origin.y = panel.frame.maxY - 28

    var completionFired = false
    let before = panel.frame.height
    if useAnimator {
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.18
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(target, display: true)
        }, completionHandler: {
            completionFired = true
        })
    } else {
        panel.setFrame(target, display: true, animate: false)
    }
    let immediately = panel.frame.height
    spin(0.05);  let t50 = panel.frame.height
    spin(0.20);  let t250 = panel.frame.height
    spin(0.30);  let t550 = panel.frame.height

    let f: (CGFloat) -> String = { String(format: "%.1f", $0) }
    print("── \(label)")
    print("   起点 \(f(before))  目标 28.0")
    print("   立刻 \(f(immediately))   +50ms \(f(t50))   +250ms \(f(t250))   +550ms \(f(t550))")
    print("   completionHandler 调用了：\(completionFired)")
    print("   → \(abs(t550 - 28) < 0.5 ? "最终到位" : "最终没到位（停在 \(f(t550))）")")
    print("   → 动画期间 frame 是中间值：\(abs(immediately - 28) > 0.5 ? "是" : "否（立刻就是目标）")")
    print("")
    panel.orderOut(nil)
}

print("== animator().setFrame ==\n")
probe(visible: true,  useAnimator: true,  label: "窗口可见（真实 App 场景）")
probe(visible: false, useAnimator: true,  label: "窗口不可见（单元测试场景）")

print("== 对照：setFrame(animate: false) ==\n")
probe(visible: true,  useAnimator: false, label: "窗口可见，硬切")
probe(visible: false, useAnimator: false, label: "窗口不可见，硬切")

// windowDidResize 在动画期间触发几次？
print("== 动画期间 setFrame 被调用几次（近似 windowDidResize 次数）==\n")
do {
    let panel = ProbePanel(contentRect: NSRect(x: 0, y: 0, width: 220, height: 160),
                           styleMask: [.closable, .miniaturizable, .resizable, .nonactivatingPanel],
                           backing: .buffered, defer: false)
    panel.orderFront(nil); spin(0.15)
    var target = panel.frame
    target.size.height = 28
    target.origin.y = panel.frame.maxY - 28
    panel.resizeCount = 0
    NSAnimationContext.runAnimationGroup({ ctx in
        ctx.duration = 0.18
        ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
        panel.animator().setFrame(target, display: true)
    })
    spin(0.4)
    print("   动画期间 setFrame 调用次数：\(panel.resizeCount)")
    print("   → \(panel.resizeCount > 1 ? "窗口几何在动画中逐帧变化，windowDidResize 会持续触发" : "只在开始时设了一次")")
    panel.orderOut(nil)
}
