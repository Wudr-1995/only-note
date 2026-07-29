# only-stickies 实时预览编辑器 — 调试笔记

> 记录 `editor-build/src/decorations.js` + `editor-build/src/editor.js` 在实时 markdown 预览改造过程中遇到并解决过的问题，以及当前现状和之后计划。
>
> 状态：本文档已补充到 2026-07-29 的 Editor Web Core 抽离、source/live 切换、fenced code / blockquote / code block 连续渲染修复、列表 marker 可见策略、Markdown 快捷键、轻量 fenced code token 高亮，以及禁用 WKWebView `beforeinput` 拦截后的输入恢复。早期 `Decoration.line` 路线已被后续实现替换为更保守的 `Decoration.mark` + 局部 replace/widget 方案。

---

## 背景

`only-stickies` 用 `WKWebView` + CodeMirror 6（通过 esbuild 打包成 `codemirror.bundle.js`）作为 sticky note 的编辑器。目标体验是 **Obsidian 风格的实时预览**：

- 标题、行内 `**`/`*`/`` ` ``、列表标记、围栏代码块、引用——都按渲染后的样式显示
- 标记符号（`#`、`**`、`` ` ``、`>`、`-`、`` ``` ``）本身被隐藏
- 用户当前正在编辑的行：标记符号**保持显示**（方便继续编辑），但**行级样式**（字号、底色、边框）仍生效
- 围栏代码块和缩进式代码块有浅灰底 + 等宽字体
- 引用（`>`）连续行共享一条左边框

实现由 `editor-build/src/decorations.js` 提供一个 `ViewPlugin`，每帧扫描 `@lezer/markdown` 的语法树，把隐藏 / 标记翻译成 CM6 的 `Decoration.replace` / `Decoration.mark` / 少量 widget。后续避免再使用 `Decoration.line` 做块级样式，因为它在 WKWebView 中会触发行元素重渲染并干扰光标。

---

## 遇到并解决的问题

按调试顺序：

### 1. 光标跳到 0：WKWebView 触发的 spurious `select→0` 事务

**症状**：在任何空文档上输入 `#`，下一个字符会插到 `#` 之前；多打几个字符就成 `olleh#` 这种反序。

**根因**：`Decoration.replace({})` 是 atomic 范围——光标不能停在里面。CM6 在 replace 范围末尾、文档末尾或某些边界上自动产生一个 `userEvent=select` 的事务把光标拉到范围之前。`WKWebView` 还会自己派发一个 `selectionchange` 把 DOM selection 折叠到 0，CM6 把它再翻译成 `select` 事务。

**修复**：`editor.js` 里加 `EditorState.transactionFilter.of(...)` 过滤掉"前一个 selection 不在 0、当前 select 到 0、doc 非空"的纯 select 事务（保留带子类型的 `select.pointer` / `select.keyboard`）。

**位置**：`editor.js` 的 `selectionGuard`（约 69–82 行）。

---

### 2. setDomSelectionToState 的 TreeWalker 走错位

**症状**：每次 `beforeinput` 派发后，DOM 的光标被推到 (DIV, 1) 之类的位置而不是 state 实际指向的字符。

**根因**：原来手写的 `TreeWalker` 只遍历 text 节点、累加 `textContent.length`，假设 state 偏移和 DOM 偏移 1:1。但 `Decoration.replace({})` 把字符从 DOM 里拿掉了，state 还在数这些字符，于是 walker 找到的容器和 `s.head` 对不上。

**修复**：换成 CM6 自带的 `view.domAtPos(pos, side)`，它会正确处理 replace 范围和换行。

**位置**：`editor.js` 的 `setDomSelectionToState`（约 99–144 行）。

---

### 3. 围栏代码块不显示：mark 和 replace 范围冲突

**症状**：输入三连反引号围栏，背景色和等宽字体都没了，光标在块内还会乱跳。

**根因**：围栏块原先用 `Decoration.mark({ class: 'cm-code-block' })` 包整个 `[node.from, node.to)`，但同一范围的 `Decoration.replace({})` 也在 CodeMark / CodeInfo 上加。CM6 的 RangeSet 解析重叠时 replace 胜出，结果整块被刷成只剩 fence 的空行，里面的 `foo` 不见。

**修复**：把 mark 的范围缩到 `[firstCodeMark.to, lastCodeMark.from)`——只包两段 fence 之间的内容。

**位置**：`decorations.js` 的 `FencedCode` 分支。

---

### 4. 引用不连续 + 出现多余的 `>`

**症状**（2026-06-11 16:23 之后日志）：
- 输入 `> quota` 回车继续输入，新内容能渲染成引用，但多一个 `>` 露出来
- 上下连续的引用行左边框不是一条连续的竖线

**根因**：
- **多余的 `>`**：`lezer/markdown` 把多行 blockquote 拆成 `QuoteMark[0,1)` + `Paragraph[2,N)` 的结构，**内层**的 `>` 是 Paragraph 的子节点。`forEachChild(Blockquote, ...)` 只遍历直接子节点，所以内层 `>` 完全没被 hide。
- **不连续**：活动行（`cm-activeLine`）默认会隐藏内联 mark。如果用 `Decoration.mark({ class: 'cm-blockquote' })`，光标所在那行就丢了 class，左边框断掉。

**修复**：
- 块级（heading / code block / blockquote）改用 `Decoration.line({ attributes: { class } })`——line 装饰不受 active-line 隐藏规则影响。
- 新增独立的 `QuoteMark` 叶子处理器，由 visit 递归保证把外层 + 内层的 `>` 都 hide 掉。

**位置**：`decorations.js` 的 QuoteMark 处理（~324 行）+ heading / FencedCode / Blockquote 三个块级分支。

---

### 5. RangeSetBuilder "sorted by from, startSide" 错误

**症状**（2026-06-12 11:03 日志）：`JS error: add(9,32,i): Ranges must be added sorted by from position and startSide`，所有渲染都错乱。

**根因**：CM6 内部 `Decoration.line` 的 `startSide` 固定为 `Side.Line = -200000000`，`Decoration.replace` 的 `startSide` 是 `Side.NonIncStart - 1 = 499999999`。先加 replace（高 startSide）再加 line（低 startSide）就违反升序。

**修复**：
- 三个块级分支的顺序全部倒过来：先加 `Decoration.line`，再调 `addHide` 加 replace。这样后续的 replace 会走进 builder 的 `nextLayer`（不抛错），但仍在最终 RangeSet 里。
- 顺手把 `add()` 改成只在 `builder.add` 成功时更新 `lastFrom`，避免失败污染后续状态。

**位置**：`decorations.js` 的 `add()` (~209 行) + heading / FencedCode / Blockquote 三个块级分支。

### 6. `Decoration.line` 继续触发 WKWebView 光标/重绘问题

**症状**：即使解决排序问题，标题、引用、代码块等块级装饰在 WKWebView 中仍容易造成行 DOM 重渲染，进而让可见光标与 CM6 state selection 脱节。

**根因**：`Decoration.line` 会改变行容器 class；WebKit 对 contentEditable 行容器替换较敏感，容易在输入事务后把 DOM selection 折到行首。之前的 `beforeinput` / `selectionGuard` 能兜住一部分，但块级行装饰本身仍是高风险触发点。

**修复**：块级视觉改成 `Decoration.mark` 覆盖实际内容区域，隐藏 markdown 标记时用 `Decoration.replace`，空引用行用一个极小的 widget 作为 `.cm-blockquote` 渲染锚点。代码块连续背景通过 `.cm-code-block { display: inline-block; width: 100%; }` 实现，而不是回到 line decoration。

### 7. Editor Web Core 抽离与 source/live 模式

**目标**：为未来 Electron spike 做准备，但不立即迁移整体应用。

**修复/改造**：
- `editor.js` 收窄为全局 API 包装层。
- `boot.js` 负责 CodeMirror 创建、mode reconfigure、change 回调。
- `hostBridge.js` 是唯一允许直接访问 `window.webkit` 的模块。
- `platformPatches/webkitSelectionPatch.js` 隔离 WKWebView 专属光标补丁。
- `Cmd+E` 现在真正切换 source/live：source 模式禁用 live preview decorations。
- `editor-build/dev/index.html` 提供浏览器调试入口。

### 8. 列表 marker 回车后隐藏

**症状**：有序列表或无序列表中按 Enter 生成下一项后，`-` / `2.` 这类 marker 会被隐藏，用户看起来像已经不在列表中。

**根因**：早期 live preview 把 `ListMark` 当成普通 Markdown delimiter 隐藏。静态 inactive 行这样看起来接近 preview，但列表 marker 实际上是结构性编辑锚点；如果 WKWebView selection / decoration 更新有短暂偏差，新生成的列表项就会被当成 inactive 行处理，导致 marker 消失。

**修复**：`ListMark` 不再使用 `Decoration.replace` 隐藏。有序 / 无序 marker 始终可见，作为列表编辑锚点。

**测试**：`editor-build/test/editorDom.test.js` 覆盖 inactive bullet / ordered marker，以及 `insertNewlineContinueMarkup` 生成的新列表项 marker。

### 9. WKWebView 无法编辑

**症状**：重新构建后，真机 WKWebView 中编辑器无法输入或输入被吞掉。

**根因**：自定义 `beforeinput` capture-phase 拦截补丁会阻止 WKWebView 的原生输入路径，再手动 dispatch CodeMirror transaction。这个补丁曾用于绕开 WebKit selection 折返，但真实 WKWebView 输入行为与 jsdom/Chromium 不完全一致，容易造成输入被拦截后没有正确落入编辑器。

**修复**：`boot.js` 不再安装 `installWebKitBeforeInputPatch(view)`。当前只保留 `createWebKitSelectionGuard`，文本输入交回 CodeMirror 原生处理。

**测试**：`editor-build/test/architecture.test.js` 明确禁止 `boot.js` 重新安装 WebKit `beforeinput` 拦截补丁。

### 10. Electron spike 对照测试与 Blockquote decoration 排序

**目标**：验证 Electron/Chromium 是否能复用同一份 Editor Web Core，并把它作为 WKWebView 问题的对照环境。

**发现**：
- 早期 Electron spike 只等窗口 `did-finish-load`，没有验证 DOM 渲染。
- Electron renderer 直接 `import ../src/boot.js` 时，Chromium 无法解析 `codemirror` 这类 bare module specifier。
- Electron preload 以 CommonJS 方式执行，不能使用 ESM `import`。
- 自动 DOM smoke 暴露了 Web Core 层问题：多行 blockquote 的父节点已经手动处理内部 `QuoteMark` / `Paragraph` 后，通用递归又进入子节点，导致 `RangeSetBuilder` 收到 out-of-order decoration。

**修复/改造**：
- Electron spike 改为加载 WKWebView 同用的 `codemirror.bundle.js`，再由 `renderer.js` 调 `window.__editorBoot(..., { platform: 'browser' })`。
- preload 改为 CommonJS `require('electron')`。
- smoke 模式现在等待 renderer 回传 `editor:smoke-result`，失败时 `app.exit(1)`。
- `renderer.js` 的 smoke 检查覆盖 heading、blockquote、inline code、fenced code 背景、Python keyword 高亮、source/live 切换。
- `decorations.js` 的 `Blockquote` 分支设置 `skipChildren`，避免同一块内部的 `QuoteMark` 被重复处理。

**结果（2026-07-29）**：
- `ONLY_STICKIES_ELECTRON_SMOKE=1 npm run electron:dev` 通过，输出 `[electron-smoke] PASS`。
- 这个问题同时会影响 Electron 和 WKWebView，因此归类为 Editor Web Core bug，而不是 host bug。

**本机注意事项**：如果 Electron 启动即 `SIGKILL`，可能是 npm 解压出的 `node_modules/electron/dist/Electron.app` 签名损坏。执行 `npm rebuild electron` 后，用 `codesign --force --deep --sign - node_modules/electron/dist/Electron.app` 重签名即可恢复本地 smoke。

---

## 当前现状

### 正常的部分（已在真机测过）

- 普通文本编辑、撤销 / 重做、复制粘贴
- 光标不在飞、不再跳到 0
- `# Heading`、`## Heading` 等 ATX 标题字号正确，活动行也保持
- `**strong**` / `*em*` / `` `inline` `` 行内样式
- `- bullet` / `1. ordered` 列表 marker 保持可见，作为编辑锚点
- 围栏代码块（` ```js\nfoo\n``` `）整块浅灰底 + 等宽
- 围栏代码块内有轻量 token 高亮：keyword / string / number / comment
- 缩进式代码块（4 空格）
- 引用（`> ...`）连续行共享左边框，活动行也不断
- 内层 `>` 全部隐藏
- 不同颜色的 dark mode（`@media (prefers-color-scheme: dark)`）
- Electron smoke 已可自动检查核心 live-preview DOM 渲染，并作为 WKWebView 的 host 对照。

### 已知缺陷 / 技术债

- `BulletWidget` / `OrderedBulletWidget` 已移除；列表目前保留原始 marker，还没有漂亮的 bullet 占位。
- `minimalDecorations()` A/B 测试插件已移除。
- `editor.js` 已拆薄，诊断日志通过 host bridge 进入 Swift。
- 列表 marker 目前选择保持可见，不做 bullet widget 替换。视觉更接近 source，但交互稳定性更好。
- Markdown 快捷键已经接入 Editor Web Core，WKWebView 和 Electron spike 共用同一组 commands / keymap。
- 代码高亮是轻量正则 token 方案，不是完整语言 parser；支持 `python/py`、`javascript/js/jsx/ts/tsx`、`swift`、`json`、`html`、`css`、`shell/bash/sh/zsh`。
- 没有图片语法（`![](url)`）支持。

### 残留的诊断框架

- `reportToSwift` / `reportError` / `reportLog` 三个函数保留——以后再有 bug 排查还能用。
- `selectionGuard` 里的日志还在，能在日志里看到 `selectionGuard: dropped spurious select→0`，方便确认 guard 还在工作。
- WKWebView `beforeinput` 拦截补丁已经从源码移除；历史结论保留在本文档中，避免后续误把旧补丁当成可用路径。
- `decorations.js` 的 visit 整体还在 `try { ... } catch (err) { reportError(`visit(${name})`, err); }` 包住，单个节点出错不会让整个 walker 抛——保留。

---

## 之后计划

### 短期（清理 + 收尾）

1. **跑完整手动对照**：WKWebView / Electron 都按 `docs/editor-regression-checklist.md` 覆盖输入、source/live、heading、quote、inline code、fenced code、list、中文输入。
2. **手动确认代码高亮边界**：重点看未知语言、空 info string、长行、中文注释、active line 编辑时的视觉稳定性。
3. **完善 Electron smoke**：后续可加入列表、中文输入、快捷键命令的自动检查。

### 中期

1. **接回 bullet widget**（按需）
   - `BulletWidget.eq` 写得正确（return `other instanceof BulletWidget`），理论上次次重建也能复用 DOM
   - `OrderedBulletWidget` 也类似
   - 但要先把 `addHide` 换成 `addReplaceWithWidget`，并在新一轮真机测试里**特别盯光标**（task #67 的惨痛教训）
2. **图片语法**：`![alt](url)` 解析 + 显示
3. **更完整的 Markdown 扩展**：strikethrough、task list、table、nested list indentation commands。

### 长期（task #47 + 后续）

- **Phase 5**：删掉旧 `NSTextView` 的 editor 代码（`only-stickies/Editor/MarkdownEditor.swift` 现在的 NSTextView 实现如果还在的话）。当前已经是 WKWebView 主用，但 Swift 侧可能还有兜底逻辑。
- **性能**：长文档（>1000 行）下每帧重 build decorations 可能卡。需要测一下，必要时按视口 / 按需增量。
- **CSP / 安全**：现在 WKWebView 加载本地 HTML + 内联 bundle 没问题。如果以后要支持富文本（图片外链、HTML 块），要重新评估。
- **iOS 化**（如果产品方向要的话）：当前架构 SwiftUI + WKWebView 跨平台成本低，但 NSPanel 那些 macOS-only 的窗体管理要重写。

---

## 关联任务（task system）

最后状态：

- #46 [in_progress] Phase 4: test and verify on real machine
- #47 [pending] Phase 5: clean up NSTextView code
- 其他 #42-#81 全部 completed

调试过程衍生的诊断任务（#65–#80）也都标 completed 了——它们只是排查路径上的脚手架，不是产品功能。
