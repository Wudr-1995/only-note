# 设置页复核与重做（2026-10-23）

用户拿了两张设置页截图问「有没有优化的空间」。这份文档是复核结论 + 落地记录。

离线渲染工具：`tools/settings-layout-probe.swift`（浅色 / 暗色各出一张，量内容顶端位置）。

---

## 1 · 复核结论

### P0 · 硬缺陷（不是审美偏好，是错的）

**1. Appearance tab 顶部凭空多出 ~105pt 空白**

根因：SwiftUI 的 `Form` 在 macOS 上会把**短内容整体居中**。探针渲染了一个只有一行
Section 的 Form —— 内容上下左右全部居中。用户的截图完全吻合：

```
General    : 顶部 28pt 开始   ← VStack，顶对齐
Appearance : 顶部 ~112pt 开始  ← Form，被居中
```

两个 tab 的内容起始基线差 3 倍。

**2. 字号单位标错：写的是 pt，实际是 CSS px**

- `SettingsView.swift` 里写 `Text("\(Int(defaultFontSize)) pt")`
- `editor-build/src/boot.js:30` → ``const px = `${size}px` ``，直接当 px 用

CSS px = 1/96 英寸，macOS pt = 1/72 英寸。标 "13 pt" 实际渲染 9.75 pt，虚高 33%。
DESIGN.md 里写的也是 13px。

**3. 脚注在说谎：字号不是"只影响新便签"**

```
"New stickies use these defaults. Existing stickies keep their own state."
```

- `Note` 结构里**没有 fontSize 字段** —— 颜色是 per-note，字号不是
- `StickyWindowController.swift` 每张便签打开时都读全局 `defaultFontSize`
- 便签上按 ⌘+ / ⌘- 会直接改**全局默认**

真实语义：颜色只影响新便签，字号影响所有便签。

**4. 两个 tab 视觉语言不一致 + 左边距错位**

General 是裸 VStack（自绘 headline，边距 24pt），Appearance 是 `Form` + `Section`
（系统 Form 样式，边距 20pt）。切 tab 时标题字重、分组底色、控件左边界全变。

### P1 · 值得改

5. 存储路径给的是不可读的原始路径（`com~apple~CloudDocs` 是 iCloud Drive 的内部实现名）。
6. "Custom Location" 这行副标题等于没信息 —— 只说了"现在不是默认位置"。
7. 四个按钮权重完全相同 —— "Use Default"（会改数据位置）和 "Reveal in Finder"（纯只读）平级。
8. "Export Backup…" 文案不明确，产物是一个散落文件夹而不是一个文件。
9. 改完存储位置必须重启 App。
10. 看不到数据规模（几条便签 / 多大空间）。

### P2 · 锦上添花

11. 颜色选择器只有一个写着 "Blue" 的 popup —— 7 色 pastel 是品牌资产，认不出来。
12. 字号没有实时预览。
13. General tab 底部 250pt 空白（`Spacer()` 撑着），窗口 320pt 高只用了 150pt。

---

## 2 · 落地

### 2.1 字号改成 per-note（数据模型动了）

用户选的方案：**顺手做成 per-note**。

```swift
struct Note {
    var fontSize: Double          // CSS px
    static let defaultValue = 13.0
    static let range: ClosedRange<Double> = 10...20
}
```

- **向后兼容**：老库里没有 `fontSize` 字段。解码时用**当时那份全局值**顶上
  （`Note.withLegacyFontSizeFallback(_:_:)`），已有便签的字号不会在升级后跳回 13。
  `NoteStore.init(rootURL:legacyFontSize:)` 传这个值，`AppDelegate` 传
  `SettingsStore.shared.newStickyFontSize`。
- **全局值的语义变了**：`SettingsStore.defaultFontSize` 改名
  **`newStickyFontSize`**，只表示"新建便签的初始字号"。UserDefaults 的 key 不变
  （还是 `defaultFontSize`），老用户升级后设置不丢。
- **⌘+ / ⌘- 只改这张便签**：改的是 `note.fontSize`，落在这张便签的 db 记录里，
  不再动全局值。
- **副本要长得一样**：`NoteStore.duplicateNote` 原来连 `fontFamily` 都没带过去，
  顺手补上（字号同样带过去）。

### 2.2 版式

- Appearance tab 从 `Form` 改成 VStack，**顶对齐**（实测内容顶端 0.5pt）。
- 两个 tab 统一：VStack + 24pt 左边距 + headline 小标题 + `Divider` 分段。
- 窗口从 320 高改成 380（`AppDelegate` 的 contentRect 同步改了 —— 窗口不可缩放，
  矮一点底部会被裁）。
- 字号单位改成 **px**；滑块去掉 `step:`，改成连续滑块 + 绑定里取整 ——
  macOS 上带 step 的滑块会在轨道下面画一排刻度点，10...20 就是 11 个点，太脏。
- 脚注按真实语义重写：颜色「New stickies start in this colour. Existing stickies
  keep theirs.」；字号「New stickies start at this size. Each sticky keeps its own
  size once you change it with ⌘+ or ⌘-.」

### 2.3 存储区

- **人话标签**：iCloud Drive 用产品名，本地用文件夹名，默认位置叫 "Default Location"。
  路径另起一行（monospace caption，中间省略，可复制，tooltip 给全路径）。
  判定见 `StorageLocation.isICloudDrive`（路径里有 `com~apple~CloudDocs`）。
- **数据规模**：`StorageStats.measure(rootURL:)` 数便签条数 + 目录字节数，
  显示成 "12 stickies · 340 KB on disk"。统计在后台队列做，不卡主线程。
- **按钮分层**：Change… 是主操作（`.borderedProminent`），Reveal in Finder /
  Export Backup… 是次操作，"Use Default" 是弱化的纯文字按钮，挪到行尾。
- **Export Backup 改成给一个 zip**：以前导出的是散落文件夹
  （`only-stickies-backup-<时间戳>/`），"导出"应该给一个文件。
  用 `NSFileCoordinator` 的 `.forUploading` 打包，不用外部命令；
  打不成就退回文件夹，至少数据是全的。
- **不再要求重启**：`WindowManager.reload(store:)` 关掉现有便签 → 换 store →
  重挂 FileWatcher → 重新打开新位置的便签。`AppDelegate.reloadStorage()` 接上，
  设置页改完位置直接回调。

### 2.4 新增内容

- Appearance tab 顶部一张**新便签预览卡**：纸色 = 当前选的颜色，字号 = 当前字号。
  文字用固定的纸面墨色（不跟系统外观走 —— 便签纸永远是浅色的）。
- 7 个**色块**代替文字 popup，选中态是 accent 描边 + 墨色对勾。
- General tab 补上 **Shortcuts** 分区（⌘⇧N / ⌘` / ⌘⇧` / ⌘E / ⌘+ / ⌘-）和版本号。

---

## 3 · 验收

- 离线渲染（浅色 + 暗色）目视核对：两个 tab 都顶对齐（实测内容顶端 0.5pt），
  色块描边在两种外观下都在。渲染图在 `shots/`。
- 量过色块的实际像素：7 个颜色在浅色 / 暗色下**完全一致**
  （gray = 0.91/0.91/0.91 两种外观同值）。
- Swift **157 / 0 fail**（原 143 + 新增 14），JS 122 / 0 fail。
- **Release（-O）配置也跑了一遍：157 / 0 fail** —— 验证优化器下没有差异。
  Release 跑测试要加两个开关，跟本轮改动无关：
  ```
  xcodebuild ... -configuration Release test \
    ENABLE_TESTABILITY=YES \
    CODE_SIGN_IDENTITY="-" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO \
    ENABLE_HARDENED_RUNTIME=NO
  ```
  - `ENABLE_TESTABILITY=YES` —— Release 默认不开，测试 bundle 的
    `@testable import only_stickies` 直接编译不过（"Unable to find module dependency"）。
  - 关签名 —— Release 开了 hardened runtime，本机只有 ad-hoc 签名，
    主程序和注入的测试 bundle Team ID 不一致，dlopen 被拒
    （"mapping process and mapped file have different Team IDs"）。
    **项目里 `DEVELOPMENT_TEAM` 是空的，这是既有的配置缺口。**

### 已知的环境性耗时（与本轮改动无关）

全量测试的耗时在 14s ~ 500s 之间跳。**每条用例内部都 < 0.001s**，时间不在用例里，
在**测试宿主的启动路径**：测试宿主就是真 App，启动时
`applicationDidFinishLaunching` 会解析安全作用域书签、打开用户 iCloud Drive 里的
存储目录并 `restoreAllNotes()` —— iCloud 的文件提供器什么时候返回完全看网络。

单独跑 `only_stickiesTests`（11 条，body 都是读文件 / 解析字符串）实测 88s，
其中 88s 全在宿主启动上。这是既有行为，不在本轮范围。

⚠️ 顺带一个副作用：**跑测试会打开用户真实 notes 库**（测试宿主就是那个 App）。
本轮没有跑真实 App 做端到端截图，但 xcodebuild test 本身已经在做了。

### 新增 / 改写的用例

| 用例 | 覆盖什么 |
| --- | --- |
| `NoteTests.testFontSizeDefaultsToThirteen` | 默认字号 |
| `NoteTests.testFontSizeIsClampedToTheSupportedRange` | 越界夹取 |
| `NoteTests.testDecodingOldNoteUsesTheLegacyFontSizeFallback` | 老库解码用回退值 |
| `NoteTests.testLegacyFontSizeFallbackIsRestoredAfterDecoding` | 回退值用完必须还原 |
| `NoteStoreTests.testLoadsLegacyDatabaseUsingTheFontSizeFallback` | 老 db.json 升级兼容 |
| `NoteStoreTests.testStorageStatsCountsNotesAndBytes` | 数据规模 |
| `StickyWindowControllerTests.testAppliesTheNoteFontSizeToTheEditor` | 编辑器用便签自己的字号 |
| `StickyWindowControllerTests.testAdjustingTheFontSizeOnlyAffectsThisSticky` | 改一张不影响另一张 |
| `StickyWindowControllerTests.testAdjustingTheFontSizeLeavesTheNewStickyDefaultAlone` | 不动全局值 |
| `StickyWindowControllerTests.testAdjustingTheFontSizeStaysInsideTheSupportedRange` | 越界 |
| `StickyWindowControllerTests.testFontSizeShortcutUpdatesOnlyThisSticky` | ⌘+ / ⌘- 只改这张 |
| `WindowManagerTests.testNewStickyStartsWithTheConfiguredFontSize` | 新便签继承全局初值 |
| `WindowManagerTests.testReloadSwitchesToTheNewStorageAndOpensItsStickies` | 换位置不用重启 |
| `SettingsStoreTests.testExportBackupProducesASingleZipWithDatabaseAndNotes` | 备份是一个 zip |
| `SettingsStoreTests.testExportBackupAvoidsOverwritingExistingBackup` | 不覆盖已有备份 |
| `StorageLocationTests`（3 条） | iCloud 判定 / 人话名字 |

---

## 4 · 还没做的

- **启动时打开**（Launch at login）—— 要加功能，不是修设置页。
- **快捷键可改** —— ⌘⇧N 现在是硬编码的（`HotkeyManager` 的 keyCode）。
  设置里至少把当前值显示出来了（已做），但还不能改。
- **暗色下正文白字压浅色纸** —— 便签正文在暗色外观下用系统 label 色，
  压在浅色 pastel 纸上对比度不够。这是既有问题，不在本轮范围。


---

## 2026-10-25 复盘：第二版布局

用户看到第一版之后说「看起来还是很乱」。逐条看下来，问题不在配色，在**信息层级**：

| # | 现象 | 根因 | 改法 |
|---|---|---|---|
| 1 | 「更改…」「在访达中显示」「导出备份…」「用默认位置」四个动作挤一行 | 三个权重相同 + 一个孤零零挂右边 | 一个主按钮 + 两个文字链接；「用默认位置」单独一行、弱化 |
| 2 | 路径那一行顶满整个宽度 | 等宽字体 + 完整路径抢了视觉重心 | 淡色 + 只留尾部（完整路径仍可复制，tooltip 里也有） |
| 3 | 「2 张便签 · 占用 1 KB」跟路径挤在一起 | 信息没归位 | 挪到「存储」小标题行右侧 |
| 4 | 快捷键的描述是黑色大字，键位是灰色小字 | **权重反了** —— 键位才是重点 | 描述淡下去，键位改成键帽（等宽 + 淡底圆角） |
| 5 | 底部「语言 ▾」「打开日志」并排 | 一个是设置、一个是工具，性质不同却同级 | 语言升格成独立小节；底部只留版本号 + 日志入口 |
| 6 | 「语言」没有标签 | 不知道那个下拉干什么 | 小节标题「语言」+ 行标签「界面语言」，右边显示**当前**语言 |

另外：窗口从 560×380 涨到 **560×460**（多了一节「语言」）。

新版截图：`shots/general-zh-v2.png`（中文）、`shots/general-en-v2.png`、`shots/appearance-zh-v2.png`。

探针 `docs/design/motion-review/tools/settings-layout-probe.swift` 现在会同时渲染中英文两版
（把 `Resources/*.lproj` 放到探针二进制旁边就能切语言）。
