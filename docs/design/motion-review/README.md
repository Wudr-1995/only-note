# 动效审视 —— only-stickies

范围：便笺里所有能点、能拖、能切的地方。产物是一份**评估**，不是实现。

---

## 0 · 一句话结论

**现在一个动画都没有。** Swift / CSS / JS 三层都搜不到任何一处过渡或动画调用。
所以"有没有优化空间"这个问题的答案是：不是"有没有空间"，而是**全部空间都还在**，但真正值得做的只有 6 处。

---

## 1 · 现状取证

### 1.1 全项目零动画

```
grep -rn "NSAnimationContext|CATransition|\.animator\(\)|NSView\.animate|
          CABasicAnimation|CASpringAnimation|CADisplayLink|animate\(|CATransaction"
  only-stickies/                      → 只有 2 处注释里的英文单词 "transition"

grep -c "transition|animation|@keyframes" only-stickies/Editor/Resources/editor.css  → 0

grep -rn "transition|animation|@keyframes|animate\(" editor-build/src/              → 只有 1 条注释
```

`editor.css` 里唯一的 `transform` 是一处静态排版，不是动画。

### 1.2 折叠 / 展开：代码写着 animate: true，实际是硬切

`StickyWindowController.setWindowHeight(_:animated:)` 走的是
`window.setFrame(frame, display: true, animate: animated)`。

探针 `tools/panel-anim-probe.swift` 实测（真实 NSPanel，`.nonactivatingPanel`）：

```
── setFrame(animate: true)，窗口可见（折叠路径）
   调用后立刻 height = 28.0   (目标 28.0, 起点 160.0)
   +50ms   height = 28.0
   → 硬切：调用瞬间已到位，没有任何动画

── setFrame(animate: false)，窗口可见（展开路径）
   → 硬切

── 备选方案：window.animator().setFrame(_:display:)
   调用后立刻 height = 160.0
   +50ms   height = 108.0
   +250ms  height = 28.0
   +550ms  height = 28.0
   → 有过渡
```

`NSWindow.setFrame(_:display:animate:)` 的 `animate` 参数对普通（非文档式）窗口不生效。

**第二个问题，内容先消失。** `toggleCollapsed()` 先置 `isCollapsed = true`，
`layoutContent()` 随即执行 `editor.frame.height = 0` + `editor.isHidden = true`。
即使窗口真的动起来了，内容也是瞬间消失、纸在缩。

展开路径更直接：`restoreExpandedWindow()` 写死 `animate: false`，两段互为逆过程却只有一端有动画的意图。

### 1.3 四个图标按钮：按住时 0 像素变化

`makeToolbarButton` 造的是 `bezelStyle = .texturedRounded` + `isBordered = false`
的 SF Symbol 按钮，没有 tracking area、没有 hover 处理、没有自绘按压态。

探针 `tools/button-press-e2e.swift`，两条独立测法：

```
== 测法 A：NSCell.highlight(_:withFrame:in:) ==
   idle → cell.highlight(true) 差异像素 0/144000，最大分量差 0.000

== 对照组：同样的 SF Symbol，但 isBordered = true ==
   对照组 idle → cell.highlight(true) 差异像素 269/144000，最大分量差 0.931
   → 对照组有变化：测法灵敏，所以 borderless 那个 0 差异是真的没有反馈 ✅

== 测法 B：NSApp.postEvent 真实事件循环 ==
   idle → 按住中 差异像素 0/144000，最大分量差 0.000
```

对照组是关键：**同一套测法在有边框按钮上测出 269 个像素变化**，说明"0 差异"不是测法不灵敏，
而是这个按钮按下时真的什么都不发生。

后果：pin / 颜色 / 字体 / 更多 四个按钮，用户按下时得不到任何确认。

### 1.4 红绿灯按钮：颜色是瞬切

`StickyTrafficButton.updateAppearance()` 把三种颜色一次性写进 `layer.backgroundColor`：

```
normal 中心像素 1.000/0.220/0.235
hover  中心像素 0.718/0.047/0.063
press  中心像素 0.843/0.125/0.137
```

三个值之间没有中间帧。

### 1.5 芯片：整体替换

`StickyModeChipButton.updateAppearance()` 在开关时直接改 `image` / `attributedTitle` /
`backgroundColor` / `borderWidth`，N→I→V 时直接换字母。全是硬切。

### 1.6 其它

| 交互点 | 现状 |
| --- | --- |
| 颜色 / 字体 / 更多 菜单弹出 | `NSMenu.popUp` —— 系统自带动画 |
| 右键上下文菜单 | `NSMenu` —— 系统自带动画 |
| 删除确认 | `NSAlert.runModal()` —— 系统自带动画 |
| 换底色 | `applyColor` 直接改 `backgroundColor` + WKWebView 背景 —— 硬切 |
| 换字体 | `editor.setFontFamily` → CSS 变量变化 —— 正文硬切重排 |
| 置顶 | `contentTintColor` 灰→蓝瞬切；`window.level` 也瞬切 |
| 缩放抓手 | 拖拽跟手，但连 hover 都没有 |

---

## 2 · 按 motion.md 的三处基本动效筛选

| 基本动效 | 本项目对应 | 现状 |
| --- | --- | --- |
| 1. 主操作的反馈（按下立刻有回应） | 4 个图标按钮 + 芯片 + 红绿灯 | **完全缺失**，实测 0 像素变化 |
| 2. 一处状态切换的来路 | 折叠/展开、芯片开关、芯片模式、置顶、换色、换字体 | **全是硬切** |
| 3. 第一次进入时的一次出场 | 新建便笺 | **不适用** —— 便笺是常驻窗口，反复进出，出场动效会变成噪音 |

另有一条专门对上这个产品：

> **看不见的结果要说出来。** 一次点击产生了看不见的副作用，用一条短暂的提示说出结果本身。

VIM 模式切换就是典型 —— 模式发生在编辑区里，便笺不一定有焦点，但芯片在工具栏上。
所以芯片的字母脉冲不是装饰，是**唯一可见的结果播报**。

---

## 3 · 该做 / 不该做

### 3.1 建议加动效（6 处）

| # | 交互点 | 动效 | 时长 / 缓动 | 幅度 | 依据 |
| --- | --- | --- | --- | --- | --- |
| 1 | **4 个图标按钮按下** | 图标 opacity 1→0.45 + scale→0.94 | 按下 80ms ease-out / 松开 150ms `cubic-bezier(.2,.8,.3,1)` | scale 0.94 | motion.md「按下缩到 0.96–0.98，按下时立即生效（约 80ms），松开再弹回」。22pt 按钮在浅色纸上，0.96 太弱，取 0.94 |
| 2 | **VIM 芯片开关** | 底色 transparent→#0A60FF 交叉淡入 + 边框淡出 + 图标淡出 / 字母淡入 | 160ms `cubic-bezier(.2,.8,.3,1)`；图标 90ms / 字母 120ms | 只变色，不位移 | 24×16 挪一下就压到旁边的置顶图标 |
| 3 | **VIM 芯片模式切换** | 旧字母淡出 + 新字母从 1.18× 弹回 | 淡出 90ms / 淡入 180ms `cubic-bezier(.34,1.56,.64,1)` | scale 1.0→1.18→1.0 | motion.md「徽章、勾选标记这类小东西可以过冲 10–20%」 |
| 4 | **置顶 pin** | tint 插值 + 图标下压回弹 | tint 150ms；下压 220ms 回弹 | 位移 2px | motion.md「悬停上浮 2–4px」取下限；2px 不会碰到芯片 |
| 5 | **折叠 / 展开** | `animator().setFrame` 真动画 + 内容同步裁切 | 折叠 180ms / 展开 240ms `cubic-bezier(.2,.8,.3,1)` | 高度 132↔28 | motion.md「离开比进入快。退出时长约为进入的 60–70%」「打开和关闭互为逆过程」 |
| 6 | **红绿灯 hover / press** | 只插颜色 | 100ms `cubic-bezier(.2,.8,.3,1)` | 现有三色之间的距离 | 幅度已经够了，只缺中间帧 |

**可选（2 处，价值低于上面 6 处）**

- 换底色：200ms `ease-in-out` 交叉淡入。整张纸换色是大面积变化，硬切会闪一下。
- 换字体：正文 120ms 极短淡化。风险是光标会被一起淡化、位置会跳，需要在 WKWebView 里做，比前 6 处麻烦。
- 缩放抓手 hover：描边提亮 120ms。优先级最低。

### 3.2 建议保持不动（4 处）

| 交互点 | 理由 |
| --- | --- |
| 更多 / 右键菜单弹出 | NSMenu 自带弹出动画，自己再画一遍只会和系统不一致 |
| 删除流程 | NSAlert 已有系统动画。删除不可逆，给它加退场动画反而让人以为还能撤销 |
| 缩放抓手拖拽 | 拖拽要跟手，差一帧就是「不粘手」。加过渡反而破坏跟手 |
| 新建便笺出场 | 便笺是常驻窗口，反复进出。出场动效每次都播，很快变成噪音 |

---

## 4 · 实施上的坑（真要落地时先看这三条）

1. **折叠必须重写，不能只把 `animate: false` 改成 `true`。**
   `layoutContent()` 在 `isCollapsed` 为 true 时立刻把编辑器高度设成 0 并隐藏，
   内容会在窗口开始动之前就没了。要么动画期间不隐藏编辑器、让它跟着裁切，
   要么先量好目标高度再走 `animator()`。
   `windowDidResize` 在动画过程中会持续触发 `layoutContent()`，这条路径要保证不打架。

2. **4 个图标按钮共用一套按压动画，别各写各的。**
   `makeToolbarButton` 是唯一的产地，在这里加一个共用的按压处理，
   4 个按钮一次到位；芯片是单独一个类，逻辑相近但尺寸小、幅度要更小，不要合并。

3. **「减少动态效果」要照顾。**
   macOS 的 `NSWorkspace.shared.accessibilityDisplayShouldReduceMotion` 为 true 时，
   所有状态直接到位，内容一样不少。

---

## 5 · 证据文件

```
docs/design/motion-review/
  index.html                      对比页（现状 / 建议 逐项并排，建议侧可点可重播）
  shots/page.png                  对比页整页
  shots/chip/page-mid80.png       芯片过渡的中间帧（证明是交叉淡入，不是硬切）
  shots/rec/record-chip.mp4       芯片切换录屏
  shots/rec/motion-chip-{start,mid,end}.jpg
  assets/*.png                    从系统导出的真实 SF Symbol（页面里的图标和 App 逐像素一致）
  tools/panel-anim-probe.swift    NSPanel 动画探针
  tools/button-press-e2e.swift    按钮按压探针（带 isBordered=true 对照组）
  tools/button-state-probe.swift  红绿灯三态颜色测量
  tools/export-symbols.swift      SF Symbol 导出
  tools/press-click-trace.swift   点击回调路径探针（mouse-up 被吞的证据 + 透明度复现）
```

设置页那一轮的复核与落地记录在 `docs/design/settings-review/README.md`
（版式探针：`docs/design/motion-review/tools/settings-layout-probe.swift`）。

对比页里的 `.mini`（小便签模型）被截图工具报成「卡片里套卡片」，这是误报：
它是被演示的产品本体，不是装饰性套卡。

---

## 6 · 已落地（2026-10-22）

按上一轮建议的顺序实现了三批，其余保持不变。

### 6.1 四个图标按钮的按压反馈

`makeToolbarButton` 改用新的 `StickyPressableButton`（`only-stickies/Windows/StickyPressableButton.swift`）。
按压过渡用 `CABasicAnimation` 直接驱动 layer 的 `opacity` 和 `transform`：

- 按下 80ms `ease-out`：opacity 1→0.45、scale 1→0.94
- 松开 150ms `cubic-bezier(.2,.8,.3,1)`：弹回
- 从**呈现层**的当前值出发，连续快速点击时动画接着当前位置走，不跳回起点重播
- 幅度取 0.94 而不是 motion.md 写的 0.96：22pt 图标印在浅色便笺纸上，0.96 几乎看不出来

实测：常态→按下 **628/4356 像素变化**（上一轮是 0/4356）；按下→松开 **0 像素差异**，完全复位。
截图 `shots/press-states.png`（左=常态 中=按下 右=松开）。

> ⚠️ 上面那句"按下→松开 0 像素差异"是**离线探针**的结果，当时是直接调
> `applyPressState(false)` 量的，所以看着没问题。接进真 App 之后按钮点完一直
> 半透明 —— 恢复逻辑其实一次都没跑过。根因见 [§6.7](#67-按压反馈的坑nsbutton-不给你-mouse-up)。

### 6.2 VIM 芯片的模式字母脉冲

字母从 button 的 `title` 挪到独立子视图 `StickyChipLetterView`，这样才能单独淡出淡入和缩放：

- 模式切换：旧字母淡出 90ms → 换字 → 新字母从 1.18× 弹回 180ms
  （`cubic-bezier(.34,1.56,.64,1)`，末段带一点过冲）
- 开关：底色与边框交叉淡入 160ms，字母淡入 120ms

**实现中踩到并绕过的两个 AppKit 坑**（都实测过）：

1. `NSImageView` 在 layer-backed 的父视图里**不会**把图像画进自己的 layer contents，
   CALayer 合成时整个字形直接消失。`CALayer.render(in:)` 对嵌套的 layer-backed 子视图
   也不可靠 —— 字形会「消失」，其实只是诊断工具不灵。
2. 模板图（SF Symbol）**只有经 NSButtonCell 画出来才会被着色**；自定义视图的
   `draw(_:)` 里画模板图拿到的是纯黑，不是 `secondaryLabelColor` 的灰。

所以字形**留在 button 自己的 `image` 上**（和上一版同一条渲染路径），只有字母用子视图。
代价是字形不做交叉淡入 —— 它和底色在同一个 layer 上，要单独淡出就得把底色搬到另一个视图。
改成字形直接换字母、由底色的交叉淡入把这一下接住。

**新旧像素级 A/B**（`tools/chip-compare.swift`，同一渲染路径、真实窗口）：

| 状态 | 差异像素 | 字母对比度 |
|---|---|---|
| Vim 关 | **0 / 1536（完全一致）** | — |
| NORMAL | 70 / 1536（4.6%，抗锯齿边缘） | 新旧都 **5.11:1** |
| INSERT | 35 / 1536（2.3%） | 新旧都 **5.11:1** |
| VISUAL | 58 / 1536（3.8%） | 新旧都 **5.11:1** |

上一轮量到的 5.08:1 仍然成立。

### 6.3 折叠 / 展开的真动画

`setFrame(_:display:animate: true)` 在 NSPanel 上**是硬切**（实测调用瞬间就到位），
换成 `window.animator().setFrame`：

- 折叠 180ms `easeIn`（离开用加速曲线），展开 260ms `easeOut`（进入用减速曲线）
- 比例 180/260 = 0.69，落在 motion.md「退出时长约为进入的 60–70%」里
- 动画期间编辑区**按窗口实际高度裁切**，跟着纸一起缩，不是先消失
- 折叠标题等动画结束再出现

两个连带修的问题：

- **展开动画期间不能逐帧落盘。** `onFrameChange` 会整份重写 `db.json`，
  动画期间每帧都写既慢又会把中间尺寸写进数据库。改成动画期间抑制 `reportFrame()`，
  结束时只报一次。
- **动画兜底。** completion handler 里再钉一次目标 frame ——
  动画被打断或窗口先关掉时，不让 `isCollapsed` 和窗口实际高度永久对不上。

### 6.4 顺手修的一个既有 bug

折叠标题预览标签的宽度算出来是 **0**：旧算法把它摆在 x=80（正好压在芯片上），
宽度用图标组的尾部坐标减 88，220pt 宽的便笺上算出来是负数，被 `max(0, …)` 截成 0。
折叠后一个字都看不见。改成排在黄点（x=42）和芯片之间：x=46，宽度 = 芯片左边界 − 50。
220pt 宽的便笺上得到 28pt，320pt 上得到 128pt。

### 6.5 一条验证方法上的坑（别再踩）

排查 Release 二进制里"少了 `stickyLetterPop`"时踩的：

**Swift 在 `-O` 下会把 ≤15 字节的短字符串字面量内联成 small string，不落 `__cstring`。**
所以用 `strings` / `grep` 在 Release 二进制里搜字面量，**≤15 字节的会假阴性**。

实测对照（Release 二进制）：

| 字面量 | 长度 | `grep` 结果 |
|---|---|---|
| `stickyBackground` | 16 | 2 处 ✓ |
| `stickyLetterFade` | 16 | 2 处 ✓ |
| `stickyBorderWidth` | 17 | 2 处 ✓ |
| `stickyPressOpacity` | 18 | 2 处 ✓ |
| `stickyLetterPop` | **15** | **0 处**（其实在） |
| `stickyFade` | **10** | **0 处**（其实在） |

我据此差点误判成"Release 少了弹回动画"。定论靠的是**运行期行为**：
`-O` 编译一个做同样事的可执行文件，打印 `layer.animationKeys()` →
`["stickyLetterFade", "stickyLetterPop"]`，两个动画都在。

**结论：验证编译产物有没有某段逻辑，不能靠搜二进制里的字符串。**
要么搜 >15 字节的标识符（类名、方法名），要么直接跑一下看行为。

### 6.6 还没做的

- **置顶 tint 插值 + 图标下压回弹**（原表第 4 项）
- **红绿灯 hover / press 颜色插值**（原表第 6 项）
- **换底色交叉淡入**、**换字体淡化**（可选两项）
- **缩放抓手 hover 提亮**（优先级最低）

这四项都是独立的小改动，随时可以接着做。

### 6.7 按压反馈的坑：NSButton 不给你 mouse-up

用户装包试跑后报：「点击了某个按钮之后它的颜色就会变淡，之后再点击它也仍然是淡色的，
现在顶部的右上角的所有按钮都是这样」。

**根因**：恢复逻辑写在 `mouseUp(with:)` 里，但 **NSButton 的跟踪循环会把
mouse-up 吃掉，不转给按钮自己**。`applyPressState(false)` 一次都没执行过，
`layer.opacity` 永久停在 0.45。

探针 `tools/press-click-trace.swift` 的实测（合成真实点击，对照组是普通 NSView）：

```
NSButton  : mouseDown → sendAction → mouseDown 返回
NSView    : mouseDown → mouseDown 返回 → mouseUp
```

三个信号的情况：

| 信号 | 会不会来 | 说明 |
| --- | --- | --- |
| `mouseUp(with:)` | ❌ 一次都不来 | 跟踪循环吞掉了 mouse-up |
| `performClick(_:)` | ❌ 一次都不来 | AppKit 直接发 action，不走 `performClick` |
| `sendAction(_:to:)` | ✅ 点击成立就来 | **唯一稳定的"点击成立"信号** |
| `super.mouseDown` 返回 | ✅ 总是回来 | 跟踪循环结束 |

**修法**：弹回挂三处，互相兜底 ——

1. `sendAction` —— 点击成立。**在 action 之前弹回**：颜色 / 字体 / 更多三个按钮的
   action 是 `NSMenu.popUp`，弹回不能等到菜单关掉。
2. `super.mouseDown` 返回之后 —— 点击没成立（按住拖出按钮外松手）时的兜底。
3. `mouseExited` —— 按住拖出按钮外。

另加 `isPressActive` 标志：同状态不重复播，避免 `mouseExited`（鼠标只是扫过按钮
也会来）叠出多余的回弹动画。

探针五轮全绿：

```
第 1 轮 NSButton 回调路径   : mouseDown → sendAction → mouseDown 返回
第 2 轮 NSView 对照组       : mouseDown → mouseDown 返回 → mouseUp
第 3 轮 点击后透明度        : opacity 1.000 / scale 1.000  ✅
第 4 轮 action 看到的透明度 : 1.000（菜单不会带着半透明按钮弹出）✅
第 5 轮 mouseExited 兜底    : opacity 1.000 / scale 1.000  ✅
```

**探针写法的两个坑**（下次写 GUI 探针会再踩）：

- 合成点击时 mouseDown 和 mouseUp **必须一起投递再进 run loop**。只投递 mouseDown
  的话，跟踪循环会卡在 `app.run()` 里面出不来（跟踪循环自己带一层 run loop，
  嵌套的 `app.run()` 停不掉）。
- 不要用 `app.run()` + `Timer` 来推进事件循环：app 拿不到前台激活的时候 timer
  根本不触发，探针会挂在第一轮。用手写的事件循环（`NSApp.nextEvent` +
  `NSApp.sendEvent`）才稳。
