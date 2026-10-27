# 上线准备（2026-10-24）

这一轮做三件事：**简体中文本地化**、**崩溃兜底**、**更新路径**（MAS 侧）。
分发渠道定了：**Mac App Store**。

---

## 一、简体中文本地化

### 怎么做的

键用**英文原文**。一张表 `Localizable.strings`，两份：

```
only-stickies/Resources/en.lproj/Localizable.strings
only-stickies/Resources/zh-Hans.lproj/Localizable.strings
```

- **SwiftUI** 的 `Text("…")` / `Button("…")` 用的是 `LocalizedStringKey`，
  但它查的是 `Bundle.main` —— **运行时切不了语言**
  （新版 SDK 的 `LocalizedStringKey` 连 bundle 参数都没有了）。
  所以 SwiftUI 那边一律用 `Text(verbatim: L10n.string("…"))`，自己解析。
- **AppKit** 的 `NSMenuItem(title:)`、`alert.messageText`、`toolTip`
  这些是普通 String，得显式 `L10n.string("…")`（`only-stickies/Settings/L10n.swift`）。
- 查不到就回落到英文原文（`NSLocalizedString` 的 `value:` 参数），不会显示成空的。

100 个键，en / zh-Hans 完全一致，无空值。

### App 内可以切语言

`only-stickies/Settings/LanguageModel.swift`：**跟随系统 / 简体中文 / English**
（设置页「关于」那一行里）。

- SwiftUI：根视图注入 `environmentObject(LanguageModel.shared)`，
  视图靠 `@Published` 重画。
- AppKit：`L10n.bundle` 换成对应 .lproj 的 bundle；
  **主菜单要重建**（标题是建菜单时定死的），便签的 tooltip / 右键菜单
  靠 `.appLanguageDidChange` 通知刷新。
- 选择存在 `UserDefaults` 的 `appLanguage`（"system" / "zh-Hans" / "en"）。

### 守卫测试

`only-stickiesTests/Settings/LocalizationTests.swift`（5 条）：

1. 中文表的键跟英文表**完全一致**（不多不少）
2. 没有空值
3. **代码里用到的每个键都必须在表里** —— 扫源码里的 `L10n.string("…")`、
   `Text("…")`、`Button("…")`、`.help("…")` 这些字面量。
   以后新加一个字符串忘了翻译，这条测试会红。
4. 格式化字符串不崩（见下）
5. 中文值不能跟英文一样（专有名词除外）

`only-stickiesTests/Settings/LanguageModelTests.swift`（10 条）：
切换语言 → bundle 和字符串都变了、切回来、重启后还在、选了同一个语言不发通知、
**主菜单跟着语言走**。

### 踩到的坑

**格式化字符串的参数顺序必须跟占位符严格对上。**

`"1 sticky · %@ on disk"` 只有**一个** `%@`，我却按 `%d`、`%@` 的顺序传了两个参数
（`noteCount` 是 Int）。结果 `%@` 去对一个 Int 调 NSString 的方法 —— **直接 SIGSEGV**：

```
EXC_BAD_ACCESS / SIGSEGV
__CFSTRING_IS_CALLING_OUT_TO_AN_OBJECT_FORMAT_ARGUMENT_WITH_CONTEXT__
```

是那条统计摘要的测试把它抓出来的。

**信号处理函数里不能分配内存。** 崩溃标记的内容原本是字符串插值拼的 ——
再崩一次，标记就写不下来了。改成 `StaticString`（字节在静态内存里）。

**外部改 App 的 UserDefaults，App 读不到。** 非沙盒 App 的
`UserDefaults.standard` 直接读磁盘 plist，而 `defaults write` 走 cfprefsd
（先写内存、异步刷盘）；App 退出时还会用自己的视图把 plist 覆写回去。
所以「用 `defaults write` 注入语言再启动」这种测法**不可靠** ——
App 自己写自己读是好的（`storagePathBookmark` 就是这么活下来的），
外部写不行。

---

## 二、崩溃兜底

### 日志

`only-stickies/System/Diagnostics.swift`。

- 日志目录：`~/Library/Logs/only-stickies/`（沙盒下自动落进 App 容器）
- 单文件上限 512KB，超了转存一份 `.1`
- 记关键事件：启动、存储位置、恢复了几张便签、各类错误
- 设置页底部有「打开日志」按钮（用户报问题时能直接把日志发出来）

### 崩溃标记

- 未捕获的 Objective-C 异常 → 写异常名/原因/调用栈 + 日志尾部
- 致命信号（SIGSEGV / SIGBUS / SIGABRT / SIGILL / SIGFPE）→ 写一行标记，
  然后把处理方式还原成默认，**系统照常生成 .ips**，我们只是额外留一份

**下次启动时弹一句「上次崩了」**，并给一个「打开日志」的入口。
看过之后把标记清掉。

### 三个坑

1. **标记 = 文件里有内容，不是文件存在。**
   信号处理用的 fd 是启动时就打开的 —— 那会把标记文件**创建出来**。
   以前按"文件存在"判断，于是**每次启动都误报"上次崩了"**。

2. **清标记要截断，不能删。** 信号处理函数还攥着那个 fd，
   删了文件，标记就写进了一个没人看得见的 inode。

3. **测试宿主里绝对不能弹模态框。**
   模态会话会把整个进程的 action 派发挡掉（`sendAction` 一律返回 false），
   后面所有跟按钮 / 菜单有关的测试会**全挂**。
   现在启动时的三个提示（崩溃 / 索引读不出来 / 存储位置打不开）
   在 `AppDelegate.isRunningUnderTests` 时一律不弹。

---

## 三、更新路径（MAS）

**MAS 自带自动更新**，App 里不需要 Sparkle / Homebrew 那套。
这一轮实际做的是**保证升级不丢数据**：

| 风险 | 状态 |
|---|---|
| db.json 结构变了，老用户读不了 | ✅ `Note` 的解码全是 `decodeIfPresent` + 旧字段兜底（`fontSize` 走 legacy fallback） |
| 存储位置的 security-scoped 书签在换签名后失效 | ✅ 存了纯路径兜底，重新生成当前签名的书签；**Developer ID 签名后这个问题自然消失**（签名稳定 → designated requirement 稳定） |
| 升级后旧库读不出来就静默换库 | ✅ 读不出来会备份 + 提示，不静默清空 |

`schemaVersion` 写了但从来没被检查过 —— 现在结构是 v1 且解码向后兼容，
暂时不需要迁移。`only-stickies/Storage/StorageMigrator.swift` 是**换存储目录**
用的迁移，不是 schema 迁移，别混。

---

## 四、Mac App Store 的前提（还没做，另起一轮）

1. **必须开 App Sandbox**（现在 `com.apple.security.app-sandbox: false`）。
   开了之后 **默认存储位置 `~/Documents/only-stickies` 拿不到授权** ——
   沙盒下 `~/Documents` 只能靠用户手动选。产品的核心承诺
   「纯 .md 文件、随时能打开」要重新设计落点。
2. **iCloud Drive 那个选项要换实现**。沙盒里没有 iCloud 容器授权就看不到用户的
   `iCloud Drive/`；给了授权也只能用**App 自己的容器**
   （`iCloud Drive/开发者名/Documents/`），不是用户那个根目录。
3. **需要付费开发者账号**配 iCloud 容器 + 上架。
4. **隐私清单**（`PrivacyInfo.xcprivacy`）—— App Store 现在要求。
   理由码要按 Apple 当前清单核对后再写。

**不上 Mac App Store 的话**：Homebrew cask 或官网直装（公证 DMG）便宜得多，
而且不用跟沙盒打架。

---

## 五、这次的证据

| | |
|---|---|
| Swift 单测 | **260 / 0**（Debug 与 Release 都跑过），比上轮 +54 |
| JS 单测 | 127 / 0（这轮没动 JS） |
| 中文确实生效 | 测试里读到的菜单标题是「剪切」「关闭」「置顶」「颜色」「字体」「更多」 |
| App 内切语言 | 单测覆盖：切语言 → bundle 和字符串都变、主菜单跟着变、重启后还在 |
| 本地化守卫 | en / zh-Hans 各 100 键，键集完全一致，代码里用到的键全部有翻译 |
| 命令行工具 | `onlystick` 实机跑通：读（list/read/search/stats）写（create/set-text/set-color/pin/collapse/delete）窗口（show/hide/focus）导出、软链安装、自动拉起 App |

---

## 六、命令行工具（2026-10-27 加的）

设计细节见 `docs/design/cli/README.md`。这里只记跟上线有关的部分。

**随 App 一起分发**：`only-stickies.app/Contents/Resources/onlystick`。
设置页 → 通用 → 「命令行工具」→「装到 PATH」，装的是**软链**
（`onlystick` → App 包里那个二进制）。

- 装的是 Resources 而不是 `Contents/Helpers` —— Helpers 是嵌套代码的位置，
  得跟着 App 签名走一遍嵌套代码的规矩；Resources 只是资源，不参与那套校验。
- 装软链而不是拷贝：App 升级 CLI 跟着升级，而且 CLI 能顺着软链找到
  **同版本**的 App（自动拉起时不会拉起 `/Applications` 里的旧版本）。
- MAS 下要改：socket 路径得靠 App Group 共享；沙盒里写不了 `/usr/local/bin`，
  「装到 PATH」得改成让用户手动做。

**`make-dmg.sh` 会检查包里有没有这个二进制**，没有就直接失败 ——
不然会出一个「设置页说没有 CLI」的包。

### 没验证到的

**点击切换器的整条链路没在实机上点过** —— 用 AppleScript 驱动时，App 弹了一个
系统对话框（TCC：DerivedData 里的构建拿不到 iCloud Drive 的安全作用域），
AX 自动化过不去。

已验证的是两端：`LanguageModel.set()` → bundle / 字符串变了（单测），
以及主菜单跟着语言走（单测）。中间那段 SwiftUI 的 `@EnvironmentObject` 重画
走的是标准机制，但**没有实机截图**。
