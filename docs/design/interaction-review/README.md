# 交互整改记录（2026-10-23）

这一轮做的是上一轮评估里挑出来的三项：**① 打字写入节流**、**③ 欢迎页**、
**④ Undo 菜单**。没有做「真机冒烟脚本」（用户明确不选）。

> **事故记录（2026-10-23 13:11）**：这一轮的第一版实现把用户真实的 notes 库
> 清成了 0 字节。根因、修复和回归测试见文末「事故：便签被清空」一节。
> 交付给用户的 DMG（13:17 那版）带着这个 bug，后来重出了一版修好的。

---

## ① 打字写入：节流 + 只写 .md

### 之前的问题

一次按键走三件事（`StickyWindowController.editor(_:didChangeContent:)`）：

1. `store.writeNote(id:body:)` —— 原子重写 `notes/<uuid>.md`
2. `store.loadDatabase()` —— **读整个 db.json**
3. `store.saveDatabase(db)` —— **原子重写整个 db.json**（只为了更新 `modifiedAt`）

在 iCloud Drive 上，这等于每秒三次文件系统写入。用户的存储位置正是
`~/Library/Mobile Documents/com~apple~CloudDocs/only-stickies`。

连带还有个更隐蔽的坑：`NoteStore.selfWriteSuppressionWindow = 0.5` ——
自写之后 0.5 秒内的文件事件一律忽略。用来挡"写 → FileWatcher → setContent
→ 光标弹回开头"的循环，副作用是**那 0.5 秒里真·外部的改动被静默吞掉**，
用户根本不知道自己的便签跟外面不一致了。

### 现在的做法

**写入节流**（`StickyWindowController`）：

| 场景 | 节奏 |
|---|---|
| 停手 | 0.4 秒后写 `.md` |
| 一直不停打字 | 最多每 2 秒写一次 `.md` |
| db.json 的 `modifiedAt` | 正文停手 5 秒后写一次 |
| 失焦 / 关闭 / 退出 | 立刻 flush |

2 秒上限是为了**不丢字**：一口气打完一段话中间崩了 App，整段都没了。
上限之内 0.4 秒的落盘对"边想边写"的人来说是察觉不到的。

**正文只落 .md**：`db.json` 只在元数据变化（颜色 / 置顶 / 折叠 / 字号 / 位置）
或正文停手后更新 `modifiedAt` 时才写。

**db.json 内存副本**（`NoteStore.cachedDatabase`）：读回来的那一份缓存住，
之后只编码 + 落盘，不再为了改一个字段把整个文件读回来一遍。
代价是外部直接改 db.json 不会实时看到（重启才生效）—— db.json 是 App 自己的
索引文件，用户会手工动的是 `notes/*.md`。

**用比内容代替时间窗**（`StickyWindowController.lastKnownDiskBody`）：
记着磁盘上最后已知的内容。读回来的内容一样 → 说明是"我们写出去的那一版
被读回来了"，不是外部改动，编辑器一根手指都不用动。内容不一样 → 真·外部
改动，按老规矩走冲突判定。**外部改动一次都不漏。**

**外部事件合并而不是丢弃**（`WindowManager.scheduleExternalRefresh`）：
以前是"0.3 秒内的后续事件直接丢掉"，现在改成"合并进同一次刷新"，
刷新时读的是磁盘上最新的那份 —— 最后一次改动一定看得到。

### 顺带修掉的两个既有问题

- `MarkdownEditor.setContent` 在**页面还没起来**时也会记去重标记，
  于是 ready 之后真正的那次 `setContent` 被当成"跟上次一样"跳过，
  正文永远显示不出来。现在页面没起来就直接不推，标记也不记。
- `StickyWindowController.editorDidBecomeReady` 会用磁盘内容盖掉编辑器里
  已有内容。现在只在没有本地内容时才盖。

### 证据

- `only-stickiesTests/Windows/StickyWindowControllerTests.swift`
  - `testContentIsNotWrittenToDiskOnEveryKeystroke`
  - `testContentIsWrittenToDiskAfterTheIdleDelay`
  - `testContentIsWrittenEvenWhileTypingContinuously`
  - `testTypingDoesNotRewriteTheDatabase`
  - `testFlushingWritesPendingContentToDisk`
  - `testClosingAStickyFlushesPendingContent`
  - `testOurOwnWriteComingBackIsNotTreatedAsAnExternalChange`
  - `testExternalChangeRightAfterOurOwnWriteIsStillDetected`
  - `testUnchangedDiskContentDoesNotDisturbTheEditor`
- `only-stickiesTests/Storage/NoteStoreTests.swift`
  - `testLoadDatabaseIsServedFromTheCache`
  - `testUpdateNoteMutatesTheCachedDatabaseAndWritesItOut`
  - `testUpdateNoteOnlyTouchesTheGivenNote`

---

## ③ 欢迎页：教怎么建便签 + 选完目录立刻生效

### 之前的问题

- 这一页**只教选目录**。看完用户还是不知道怎么建便签。
- 挑完目录**只存书签**：`store` 还指着旧位置，要等下次启动才真的用上，
  中途写进去的便签全落在旧目录里。
- `hasOnboarded` **只在点按钮时置位** —— 选完目录直接关掉窗口，
  下次启动欢迎页又来一遍。

### 现在的样子

![欢迎页（浅色）](shots/onboarding-new.png)

![欢迎页（暗色）](shots/onboarding-dark.png)

- 加了 **Shortcuts** 段落：⌘⇧N / ⌘` / ⌘⇧` / ⌘E / ⌘,
- 挑完目录**立刻生效**：存书签 + 重载存储（`AppDelegate.applyOnboardingStorageLocation`）
- 主按钮变成 **Create My First Sticky**：引导完顺手建第一张便签 ——
  教完就能用，比"只教选目录"强
- **窗口一关就算 onboarding 完**（`AppDelegate.windowWillClose`），
  不会反复弹
- 窗口从 480×260 长到 **480×340**（内容变多了，矮了底部会被裁）

### 证据

- 离线渲染探针：`docs/design/motion-review/tools/onboarding-layout-probe.swift`
  - 浅色 / 暗色各一张
  - 量到内容顶端 **25.5pt**（padding 24）、底端 **315pt**（离底边 25pt，没被裁）
- `only-stickiesTests/only_stickiesTests.swift`
  - `testOnboardingTeachesTheNewStickyShortcut`
  - `testPickingAFolderStoresTheBookmarkRightAway`
  - `testChoosingTheDefaultLocationClearsTheBookmark`
  - `testFinishingOnboardingMarksItAsDone`

---

## ④ Undo / Redo：菜单改走编辑器自己的历史

### 之前的问题

Edit 菜单的 Undo / Redo 用的是 `undo:` / `redo:` —— **NSUndoManager** 的。
编辑器的历史在 **CodeMirror 6 自己的 history** 里（在网页里）。
两套历史完全不通，菜单里的 Undo 按下去编辑器里的字一点没变。

而且菜单快捷键**比窗口先拿到按键** —— ⌘Z 根本到不了 CodeMirror，
光把 action 改成 `undo:` 也没用。

### 现在的做法

```
编辑器网页 ──historyState──▶ 宿主（canUndo / canRedo）──▶ Edit 菜单灰不灰
     ▲                                                      │
     └────────── window.__editorUndo() ◀── 菜单 action ─────┘
```

- JS：`window.__editorUndo()` / `window.__editorRedo()`，直接调 CodeMirror 的
  `undo` / `redo` 命令；`undoDepth` / `redoDepth` 变化时上报 `historyState`。
- Swift：`MarkdownEditor.undo()` / `.redo()` / `canUndo` / `canRedo`。
- 菜单：Undo / Redo 的 target 指向 `AppDelegate`，action 是 `editUndo:` / `editRedo:`。
  目标 = key window 对应的那张便签；key window 不是便签（搜索框、设置页）时
  退回响应链的 undo manager。
- 菜单项的灰不灰由编辑器上报的历史深度决定（`validateMenuItem`）。

### 证据

- `editor-build/test/history.test.js`（5 条）
  - 撤销回到上一版内容 / 重做恢复 / 没得撤时返回 false
  - 宿主能学到"有得撤 / 有得重做"
  - 撤销会以一次内容变化的形式回到宿主（所以会落盘）
- `only-stickiesTests/only_stickiesTests.swift`
  - `testEditMenuUndoAndRedoRouteThroughTheAppDelegate`
  - `testEditMenuFallsBackToTheResponderChainWithoutAnAppDelegate`
  - `testMarkdownEditorReadsTheHistoryStatePayload`

### 没验证到的

**没有在真机 WKWebView 上确认过** ⌘Z 走完整条链路。
JS 侧的撤销/重做是在 jsdom 里用真的 CodeMirror 验的；Swift 侧的菜单路由
是单测验的。两段之间的接缝（`evaluateJavaScript` → JS 函数）没有在真机上跑过。

---

## 附带修掉的一个测试环境问题

`testEditorFontSizeVariableAlsoAppliesToCursorLayer` 原来直接读**源码树**里的
`editor.css`。仓库在 `~/Documents` 下面，而 Release 的测试宿主是**未签名**的
（跑 Release 测试要关掉签名，不然注入的测试 bundle 跟主程序 Team ID 不一致）。
macOS 的 TCC 对没有签名的进程算不出 designated requirement，于是直接拒绝读
Documents 文件夹，测试挂在 `Operation not permitted` 上。

实测证据（`log stream`）：

```
tccd: Failed to match existing code requirement for subject com.example.onlystickies
      and service kTCCServiceSystemPolicyDocumentsFolder
kernel: (Sandbox) System Policy: only-stickies(25062) deny(1) file-read-data
        /Users/wudiru/Documents/develop/only-note/only-stickies/Editor/Resources/editor.css
```

改法：改成读 **app bundle 里的那份**（测试宿主就是那个 App，bundle 里的
`editor.css` 跟源码树里的是同一个文件）。顺带也不依赖源码树布局了。

> 这个不影响出货：装好的 App 是 ad-hoc 签名的，TCC 能算出 designated
> requirement，用户的第一次访问会正常弹授权框。

---

## 事故：便签被清空（2026-10-23 13:11）

### 发生了什么

用户真实的 notes 库（iCloud Drive）里，所有 `notes/<uuid>.md` 变成 **0 字节**。
`fileproviderctl evaluate` 读到的元数据：

```
documentSize = 0;
contentModificationDate = "2026-10-23 05:11:46 +0000";   // = 13:11:46 台北
creationDate          = "2026-10-23 05:11:46 +0000";      // 同样是 13:11:46
isUploaded = 1;
```

`creationDate` == `contentModificationDate` → 文件是被**整个替换**的
（原子写 = 写临时文件 + rename），不是被截断。

### 根因

这一轮把「flush 落盘」接到了三个新地方：

| 触发点 | 以前 | 现在 |
|---|---|---|
| 换存储位置 | 会 flush | 会 flush |
| 关掉便签 | **不会** | 会 flush |
| App 退出 | **不会** | 会 flush |

而 flush 写的是 `currentBody` —— **编辑器还没加载完时它是空的**。

更要命的是：**单元测试的宿主就是那个 App 本体**。`xcodebuild test` 会：

1. 按用户的设置打开**真实的** notes 库（`AppDelegate.applicationDidFinishLaunching`
   解析用户的存储书签 → `restoreAllNotes()` 给每条便签建一个控制器）
2. 跑完全部用例
3. 退出 → `applicationWillTerminate` → `flushAllPendingContent()`
   → 给每条便签的控制器 flush 一次

测试宿主里那些 WKWebView 往往还没 ready（`lastKnownDiskBody` 还是 nil），
于是 `currentBody`（空）被写进了每一条便签文件。

**整个测试过程持续了几轮，13:11:46 那次退出把全部便签清成了 0 字节。**

### 修法

**一、没从磁盘读到过内容，就不许写盘。**

```swift
private func writeContentToDisk() {
    pendingContentWrite = nil
    // 编辑器还没起来的时候 currentBody 是空的。
    // 这时候 flush 一下就是把用户的便签清空。
    guard let knownDiskBody = lastKnownDiskBody else { return }
    let body = currentBody
    guard body != knownDiskBody else { return }
    ...
}
```

`lastKnownDiskBody` 在 `editorDidBecomeReady` 读到磁盘内容时置上
（并且在 `applyLoadedBody` 里同步更新）。**落盘前必须先知道磁盘上原本是什么。**

**二、跑测试不许碰用户的真实库。**

```swift
static var isRunningUnderTests: Bool {
    ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        || NSClassFromString("XCTestCase") != nil
}
```

为真时 `AppDelegate` 一律用临时目录，真实库一根手指都不碰。

### 回归测试

- `testFlushingBeforeTheEditorLoadsNeverEmptiesTheNote`
  —— 编辑器没 ready 就 flush，便签内容必须原封不动
- 其余节流测试的造景函数补上了 `applyLoadedBody("")` ——
  模拟"编辑器已经读过磁盘内容"，否则新规则下根本不会写盘

### 事故二：存储设置被静默清掉（2026-10-23 14:34）

事故一修完之后，为了验证重建出来的 6 张便签，我用 DerivedData 里的构建
启动了一次 App。App 打开了「设置」窗口，Storage 一栏写着：

```
📁 Default Location
/Users/wudiru/Documents/only-stickies
0 stickies · Zero KB on disk
```

—— **App 用的不是 iCloud 那个目录。**

原因：`SettingsStore.resolveStorageBookmark()` 的 catch 分支里有一句
`defaults.removeObject(forKey: kStoragePathBookmark)`。书签是
security-scoped 的，绑在"创建它的那个 App"上；DerivedData 里的构建跟创建
书签的那个已安装 App 签名不同 → 解析抛错 → **书签被删了** → App 静默退回
默认位置 → 用户看到的是"便签全没了"。

**这是 App 自己的 bug，跟我的改动无关，但确实是我踩中并触发的。**

修法：

- **解析失败不许删书签**（`testInvalidStorageBookmarkIsNotSilentlyCleared`）
- **存一份纯路径兜底**：目录还在就重新生成一份属于当前签名的书签，
  App 自己就修好了（`testAFailedBookmarkResolutionFallsBackToTheSavedPath`）
- **实在打不开要说出来**：启动时弹提醒，设置页显示橙色警告 ——
  不要静默换库（`testAFailedResolutionReportsAnErrorWhenThePathIsGoneToo`）

### 重建：6 张便签的壳

正文找不回来了，但元数据（uuid / 颜色 / 位置 / 字号 / 字体 / VIM / 创建日期）
一个没丢。`db.json` 里的 `modifiedAt` 被事故刷成了事故时间，
用 `docs/design/interaction-review/tools/restore-modified-at.swift`
把它还原成创建时间（脚本用 App 自己的模型 + 编码器，
干跑会验证「重编码与磁盘逐字节一致」，保证只改这一个字段）。

对照表在 `~/Documents/only-stickies-recovery-20261023/README.md`。

### 教训

- **测试宿主就是 App 本体**，它会打开用户的真实数据。跑测试前必须先隔离。
  这一条我前面几轮就记在 Blocker 里了，一直没做，代价是用户的真实数据。
- **任何"把内存里的东西写回磁盘"的路径，都要先确认内存里的东西是有效的。**
  空字符串是最危险的"有效值" —— 它看起来像个合法的正文。
- **静默降级比报错更伤。** 存储位置打不开的时候悄悄换一个库，
  用户看到的是"便签全没了"；把"打不开了"说出来，用户 3 秒钟就能修好。
