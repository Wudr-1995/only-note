# only-stickies 设计规范

更新：2026-10-23

## 方向

一张粉彩纸面的小便签：正文安静、纸面完整，界面状态用一枚小徽章说清楚，不占正文一行。
参照物是 macOS 自带便笺的纸面感，不是工具面板。

## 品牌资产（不动）

- 7 色粉彩便笺底色，定义在 `only-stickies/Windows/NoteColorBridge.swift`：黄 `#FFF2C2`、蓝 `#C2E0FF`、粉 `#FFD9E0`、绿 `#CFF5C9`、紫 `#DED1FF`、橙 `#FFD4B0`、灰 `#DBDBDB`（用户确认）
- 系统字体族（SF Pro / PingFang SC）；编辑器内的 5 族映射见 `editor-build/src/boot.js`（用户确认）
- SF Symbols 图标（用户确认）
- 便笺窗口 220×160、工具栏 28pt（用户确认）
- 关闭 / 最小化 / 置顶控件的位置与外观（用户确认）

## 语义角色

变量在 `only-stickies/Editor/Resources/editor.css`（编辑器侧）与
`only-stickies/Windows/StickyModeChipButton.swift`（AppKit 侧），这里只写每个角色用在哪。

- `--sticky-background`：便笺纸色，唯一来源是 `NoteColorBridge.cssColor(for:)`（用户确认）
- **强调蓝 `#0A60FF`**：整个产品只有一个强调色，三处共用同一色相 ——
  编辑器选中区 `rgba(10,96,255,.65)`、编辑器焦点环 `rgba(10,96,255,.22)`、
  工具栏芯片填充 `#0A60FF`（Agent 推断）
  不用 `NSColor.controlAccentColor`：本机系统强调色是 `#007AFF`，白字只有 4.0:1、
  墨字只有 4.3:1，都达不到 10pt 粗体字母要的 4.5:1；`#0A60FF` 配白字是 5.1:1
- 墨色 `rgba(24, 22, 18, ·)`：光标与正文强调。光标块实心 .82，字符反色为纸色；
  芯片关闭态外框用同色 .50（Agent 推断）
- 字体：正文 13px / 行高 1.5；h1–h3 加粗下划线；VIM 命令面板 12px（Agent 推断）
- 形状：芯片圆角 3，编辑器圆角 4（Agent 推断）
- 动效：**三处基本动效已落地**（2026-10-22）——
  ① 工具栏四个图标按钮的按压反馈（按下 80ms / 松开 150ms，图标 opacity 0.45 + scale 0.94）；
  ② VIM 芯片的模式字母脉冲（淡出 90ms → 从 1.18× 弹回 180ms）；
  ③ 折叠 / 展开用 `animator().setFrame` 真动画（折叠 180ms 加速 / 展开 260ms 减速）。
  光标闪烁仍沿用 CodeMirror 内置节奏（用户确认）。
  刻意不加动效的地方：NSMenu 弹出、删除确认、拖拽跟手、便笺出场（理由见
  `docs/design/motion-review/README.md`）
- AppKit 约束（踩过坑，改按压反馈时必须知道）：**NSButton 不把 mouse-up 转给按钮
  自己**（跟踪循环吃掉了），`performClick` 也不会被调用；点击成立唯一稳定的信号是
  `sendAction(_:to:)`。按压的弹回因此挂在 `sendAction` + `mouseDown` 返回 + `mouseExited`
  三处，而不是 `mouseUp`。证据：`docs/design/motion-review/tools/press-click-trace.swift`
- SwiftUI 约束（踩过坑，改设置页时必须知道）：**`Form` 在 macOS 上会把短内容整体居中**，
  顶对齐要自己用 VStack 搭。两个 tab 必须用同一套骨架（VStack + 24pt 左边距 +
  headline 小标题 + Divider 分段），否则切 tab 时标题字重和左边距都会跳。
  证据：`docs/design/motion-review/tools/settings-layout-probe.swift`
- **字号是每张便签自己的**（`Note.fontSize`，CSS px 不是 pt）。全局那份
  `SettingsStore.newStickyFontSize` 只表示"新建便签的初始字号"，
  便签上按 ⌘+ / ⌘- 改的是那张便签，不动全局值。
- 存储位置的**人话标签**优先于路径：iCloud Drive 用产品名，本地用文件夹名，
  默认位置叫 "Default Location"。`com~apple~CloudDocs` 是内部实现名，
  不要拿它当标题给用户看。判定见 `StorageLocation.isICloudDrive`。
- **写入是节流的**：正文改动只落 `notes/<uuid>.md`，**不碰 db.json**。
  停手 0.4 秒写一次；一直打字的话最多每 2 秒写一次（不然一口气打完一段话
  中途崩了 App，整段都没了）。db.json 只在元数据变化（颜色 / 置顶 / 折叠 /
  字号 / 位置）或正文停手 5 秒后更新 `modifiedAt` 时才写。
  以前一次按键 = 写 .md + 读整个 db.json + 重写整个 db.json，
  在 iCloud Drive 上等于每秒三次文件系统写入。
- **没从磁盘读到过内容，就不许写盘**（`StickyWindowController.lastKnownDiskBody`）。
  编辑器刚打开、网页还在加载的时候 `currentBody` 是空的，这时候 flush
  就是**把用户的便签清空**。
  这不是理论风险：2026-10-23 就发生过一次真实事故 —— `xcodebuild test`
  的宿主就是那个 App，它按用户设置打开了真实的 notes 库，测试跑完宿主
  退出时 flush 了一遍，用户所有便签被清成 0 字节。
  **落盘前必须先知道磁盘上原本是什么。**
- **db.json 读不出来不许抛错**：0 字节 / 解析失败 → 当成空库继续 +
  备份一份 `db.json.broken-<时间戳>` + 告诉用户「正文没动，只是索引读不了」。
  以前直接抛错，后果是便签一个都不恢复，**新建便签也静默失败** ——
  只在目录里留一个孤零零的 .md，窗口不出现（2026-10-23 实测复现）。
- **新建便签失败要清场 + 报错**：不留孤儿 .md，并且把原因说出来
  （`WindowManager.creationFailurePresenter`）。
  只有一行 NSLog 的话，用户按了 ⌘⇧N 什么都没发生，也不知道为什么。
- **不要在 db.json 坏了的时候自动把 notes/*.md 收编回索引** ——
  那会丢掉用户每张便签的颜色和位置，破坏性比一张空列表更大。
- **跑测试不许碰用户的真实库**。单元测试的宿主就是那个 App，本体不是 mock ——
  它会按用户设置打开真实的 notes 库。`AppDelegate.isRunningUnderTests` 为真时
  一律用临时目录。
- **存储位置存了书签 + 一份纯路径**（`SettingsStore`）。
  书签是 security-scoped 的，绑在"创建它的那个 App"上；App 换了签名
  （每次重新构建都是新的 ad-hoc 签名）旧书签就解析不出来。
  - **解析失败不许删书签** —— 删了等于把用户的存储设置删掉，
    App 悄悄退回默认位置，用户看到的是"便签全没了"。
  - 用存下来的纯路径兜底：目录还在就重新生成一份属于当前签名的书签，
    App 自己就修好了。
  - 实在打不开（路径也没了）要说出来：启动时弹提醒，设置页显示橙色警告。
    **不要静默换库。**
- **用户可见的字符串一律走本地化表**（`only-stickies/Resources/*.lproj/Localizable.strings`）。
  键用英文原文。**SwiftUI 那边也必须用 `Text(verbatim: L10n.string("…"))`**
  —— `Text("…")` 走的是 `Bundle.main`，运行时切不了语言
  （新版 SDK 的 `LocalizedStringKey` 连 bundle 参数都没有了）。
  `LocalizationTests` 会扫源码，**新加的字符串忘了翻译就会红**。
- **App 内可以切语言**（`LanguageModel`）：跟随系统 / 简体中文 / English。
  - SwiftUI：根视图注入 `environmentObject(LanguageModel.shared)`，
    字符串自己解析（`L10n.string`），视图靠 `@Published` 重画。
  - AppKit：`L10n.bundle` 换成对应 .lproj 的 bundle；
    **主菜单要重建**（标题是建菜单时定死的），便签的 tooltip / 右键菜单
    靠 `.appLanguageDidChange` 通知刷新。
- **格式化字符串的参数顺序必须跟占位符严格对上**。
  `%@` 拿到一个 Int 的话，CoreFoundation 会去对那个 Int 调 NSString 的方法 ——
  **直接 SIGSEGV**。
- **信号处理函数里不能分配内存**（不能字符串插值、不能拼 String）——
  再崩一次，崩溃标记就写不下来了。用 `StaticString`。
- **崩溃标记看的是"文件里有内容"，不是"文件存在"**：
  信号处理用的 fd 是启动时就打开的，会把标记文件创建出来。
  清标记要**截断**而不是删除 —— handler 还攥着那个 fd。
- **测试宿主里不能弹模态框**：模态会话会把整个进程的 action 派发挡掉
  （`sendAction` 一律返回 false），后面所有跟按钮 / 菜单有关的测试会全挂。
- **db.json 在 NoteStore 里有内存副本**（`NoteStore.cachedDatabase`）。
  改元数据不再为了改一个字段把整个文件读回来一遍。
  代价：外部直接改 db.json 不会实时看到（重启才生效）——
  db.json 是 App 自己的索引文件，用户会手工动的是 `notes/*.md`。
- **自己的写入 vs 外部改动靠比内容，不靠时间窗**。
  以前用"自写之后 0.5 秒内的文件事件一律忽略"来分辨，那半秒里真·外部的
  改动会被**静默吞掉** —— 用户根本不知道自己的便签跟外面不一致了。
  现在记着磁盘上最后已知的内容（`lastKnownDiskBody`），
  读回来的内容一样就说明是"我们写出去的那一版被读回来了"，不是外部改动。
  外部改动一次都不漏。
- **撤销走编辑器自己的历史**：CodeMirror 6 的 history 活在网页里，
  NSUndoManager 看不到它。Edit 菜单的 Undo / Redo 走
  `window.__editorUndo()` / `window.__editorRedo()`，菜单项的灰不灰由编辑器
  上报的 `historyState` 决定。**不要**改回 `undo:` / `redo:`。
  另外：菜单快捷键比窗口先拿到按键，⌘Z 到不了 CodeMirror ——
  只能由菜单自己转过去。
- **欢迎页要教怎么建便签**，不只教选目录。挑完目录**立刻生效**
  （存书签 + 重载存储），不能等到下次启动。窗口一关就算 onboarding 完，
  不会反复弹。

### 可判定的对比度阈值

评审与验收都按渲染后的实际像素算，不是 CSS 里写的值。对 7 种底色取最差的那个：

| 元素 | 阈值 | 现状 |
|---|---|---|
| 芯片填充对纸色 | ≥3:1 | 3.55:1（紫） |
| 芯片字母对填充 | ≥4.5:1 | 5.08:1 |
| 芯片关闭态外框对纸色 | ≥3:1 | 3.15:1（紫） |
| 芯片关闭态符号对纸色 | ≥3:1 | 3.66:1（紫） |
| 选中区对纸色（当前行内） | ≥1.7:1 | 1.74:1（紫） |
| 选中区对纸色（当前行外） | ≥2.3:1 | 2.32:1（紫） |
| 选中区里的正文对选中区 | ≥7:1 | 8.4:1（橙） |

选中区的阈值定在 1.7:1 而不是 3:1：它是一块半透明色带，再浓就会盖过正文；
macOS 系统选中区对页面的对比度也只有 1.2:1 一档。3:1 的非文本对比阈值留给
芯片这类实心控件。


## 可用组件

- `StickyModeChipButton`（`only-stickies/Windows/StickyModeChipButton.swift`）：工具栏上的 VIM 开关兼模式徽章。24×16；关闭时是墨色描边的键盘 SF Symbol，开启时是强调蓝实心块加白色等宽字母 N / I / V。新页面先用它，不另画一套。
- `editor.css` 的 `.cm-*` 覆盖层：VIM 模式下的光标、选中区、命令面板（Agent 推断）

## 样板页面

- `docs/design/release-prep/README.md`：上线准备记录（2026-10-24）——
  简体中文本地化、崩溃兜底、更新路径，以及 Mac App Store 还差什么。
- `docs/design/vim-mode-comparison/harness/editor-vim.html`：编辑器三模式渲染样板，取值以真实 `editor.css` 与 `codemirror.bundle.js` 为准。
- `docs/design/vim-mode-comparison/harness/editor-sel.html`：选中区处理在 7 种底色上的并排对比样板。
- `docs/design/settings-review/README.md`：设置页的复核结论与落地记录（2026-10-23）。
  版式探针 `docs/design/motion-review/tools/settings-layout-probe.swift` 会渲染浅色 / 暗色
  两张设置页并量内容顶端位置。
- `docs/design/interaction-review/README.md`：交互整改记录（2026-10-23）——
  打字写入节流、欢迎页重做、Undo 菜单改走编辑器历史。
  欢迎页版式探针 `docs/design/motion-review/tools/onboarding-layout-probe.swift`。

## 用户取舍

- 2026-10-22：VIM 模式信息选「工具栏状态芯片」（第 01 轮候选 02）；放弃底部状态条与纸面浮贴。约束：编辑区一行高度都不占，工具栏控件一个都不挪。（用户确认）
- 2026-10-22：保留 7 色粉彩底色、系统字体、SF Symbols、220×160 尺寸与 28pt 工具栏，不引入新设计系统。（用户确认）
- 2026-10-23：设置页按 P0 + P1 + P2 全量重做；字号从全局改成 **per-note**（动数据模型，
  老库解码时用当时的全局值兜底，不让已有便签字号跳变）。（用户确认）
- 2026-10-23：交互质量整改三项 —— ① 打字写入改节流 + 正文只落 .md，
  ③ 欢迎页教 ⌘⇧N 并让"选目录"立刻生效，④ Edit 菜单的 Undo/Redo 改走
  CodeMirror 自己的历史。**没有**做"真机冒烟脚本"。（用户确认）

## 不要做

- 不要在还没从磁盘读到内容的时候写盘：那会把用户的便签清空（2026-10-23 出过事故）。
- 不要让测试宿主碰用户真实的 notes 库：测试就是那个 App 本体。
- 不要每敲一个字就重写整个 db.json：正文在 .md 里，db.json 只管元数据。
  一秒三次文件系统写入在 iCloud Drive 上是能感觉出来的卡。
- 不要用"自写之后 N 秒内忽略文件事件"来分辨自己的写入和外部改动：
  那 N 秒里真·外部的改动会被静默吞掉。要比内容。
- 不要把 Edit 菜单的 Undo / Redo 改回 `undo:` / `redo:`：
  那是 NSUndoManager 的，跟编辑器里的历史不通，按下去什么都不会发生。
- 不要常驻 `-- NORMAL --` 状态条：它吃掉编辑区一行，且默认渲染成系统灰而不是纸色（Agent 推断）
- 不要用 VIM 插件自带的亮粉光标 `#ff9696`：与 7 色底色里的 6 种打架（Agent 推断）
- 不要让选中区只在编辑器聚焦时才变色：便笺失焦后仍保留选区，CodeMirror 自带的灰底在粉彩纸上等于隐形（Agent 推断）
- 不要在便笺正文里塞模式说明文字：模式只由芯片承载（Agent 推断）
- 不要用实心块盖住光标下的字符：墨块上的字必须反色为纸色，否则字符对比度掉到 1.2:1（Agent 推断）
- 不要用 `separatorColor` 画芯片外框：它在 7 种底色上都只有 1.24:1，芯片的形状直接消失（Agent 推断）
- 不要在内容区画焦点环：一圈蓝色圆角框会把便签变成输入框，还和芯片、选中区抢同一个蓝。
  焦点由光标和工具栏表达，和 macOS 便笺一致。（用户确认 2026-10-22）
- 不要让光标形态承担模式：NORMAL 与 VISUAL 的光标是同一个墨块，模式由芯片承担，
  VISUAL 靠蓝色选中带区分。（Agent 推断）
- 不要在测试里用 `FileManager.enumerator` 遍历源码目录来列文件：
  源码在 `~/Documents` 下面，而 `~/Documents` 是 iCloud 云盘管的目录，
  第一次列它要走 FileProvider 守护进程来回一趟（实测 2.3 秒），
  云盘正忙的时候能卡好几分钟 —— 测试就整个挂住，看着像代码坏了。
  列文件用 `git ls-files`，读文件本身是快的。（2026-10-27 实测）
- 不要在 CLI 里用 `request.args?["x"] = "y"` 写参数：`args` 还是 nil 的时候
  这是**一次空操作**，开关会被整个丢掉。先把字典建出来。（2026-10-27 实测）
- 不要让 CLI 自己写便签文件：App 退出时会 flush，App 还缓存着 db.json，
  两边各写各的，App 一退出就把 CLI 的改动盖掉。写操作必须单一所有者。（2026-10-27）
- 不要在 `~/Documents` 下面直接启动 esbuild 的服务进程：那个目录带
  `com.apple.macl`（App Management 保护），服务进程会挂死 —— bundle 写得出来，
  但进程不退出，`xcodebuild` 就一直等着。搬到临时目录就正常（33ms vs 无限期）。
  构建设置页的 CodeMirror bundle 时已经这么做了。（2026-10-27 实测）
- 不要在测试里用 `FileManager.enumerator` 遍历目录：受 macl 保护的目录
  一次遍历能卡好几分钟。列文件用构建时拷好的清单。（2026-10-27 实测）

## 待迁移

- （空。VIM 模式相关的改动已落在唯一使用点上：编辑器样式表、工具栏芯片、编辑器与宿主之间的消息桥。）
