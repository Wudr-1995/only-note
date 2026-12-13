<p align="center">
  <img src="docs/only-stickies-cover.png" width="100%" alt="only-stickies · macOS 上的 Markdown 便签。三张粉彩便签叠在一起，最上面是「周六去看海」的出行清单。">
</p>

<p align="center">
  <a href="#安装与运行">安装与运行</a>　·　<a href="#第一张便签">第一张便签</a>　·　<a href="#快捷键">快捷键</a>　·　<a href="#存储与备份">存储与备份</a>　·　<a href="#命令行">命令行</a>
</p>

**only-stickies** 是一款原生 macOS 便签应用。无论在看网页还是写代码，按 <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>N</kbd> 就能随手记下一笔。每张便签都有自己的窗口，正文自动保存为独立的 `.md` 文件，也能用你喜欢的文本编辑器打开。

## 安装与运行

目前从源码运行。需要 **macOS 14 或更高版本**、完整的 Xcode 和 Node.js（含 npm，推荐 Node.js 24）。

```bash
git clone https://github.com/Wudr-1995/only-note.git
cd only-note
open only-stickies.xcodeproj
```

在 Xcode 中选择 `only-stickies` 方案和 **My Mac**，按 <kbd>⌘</kbd> <kbd>R</kbd> 运行。首次构建会自动安装编辑器依赖并打包 CodeMirror，需要联网。

首次启动时，直接点击 **建我的第一张便签** 即可使用默认目录。想把便签放在别处，可以先点 **选择…** 指定文件夹。界面语言可在设置中切换为简体中文、English 或跟随系统。

## 第一张便签

把下面这段 Markdown 粘贴到便签里，按 <kbd>⌘</kbd> <kbd>E</kbd> 在源码和实时预览之间切换。

```markdown
# 周六去看海

- [x] 给相机充电
- [ ] 带上胶片
- [ ] 17:40 前到灯塔
```

**出发前**，在预览中点击复选框就能勾掉任务。把路线截图拖进便签，或直接粘贴图片，应用会保存附件并插入 Markdown 引用。正文也支持链接、表格、脚注和代码块。

**查路线时**，点图钉让清单浮在地图上方。双击顶部工具栏的空白处，便签会折叠成一行，再双击即可展开。调色板提供 7 种纸色，**Aa** 提供 5 种字体。用快捷键调整字号（10–20 px），只影响当前便签。

**回家后**，按 <kbd>⌘</kbd> <kbd>W</kbd> 收起窗口，内容仍然保留。下次按 <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>O</kbd>，输入正文里的「灯塔」，用方向键选中结果，按回车重新打开。

## 快捷键

| 操作 | 按键 |
| --- | --- |
| 全局新建便签（应用运行时） | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>N</kbd> |
| 在应用内新建便签 | <kbd>⌘</kbd> <kbd>N</kbd> |
| 搜索标题和正文 | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>O</kbd> |
| 下一张 / 上一张便签 | <kbd>⌘</kbd> <kbd>&#96;</kbd> / <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>&#96;</kbd> |
| 切换源码与实时预览 | <kbd>⌘</kbd> <kbd>E</kbd> |
| 放大 / 缩小当前便签的字号 | <kbd>⌘</kbd> <kbd>+</kbd> / <kbd>⌘</kbd> <kbd>−</kbd> |
| 关闭当前窗口，保留便签 | <kbd>⌘</kbd> <kbd>W</kbd> |
| 打开设置 | <kbd>⌘</kbd> <kbd>,</kbd> |

**习惯用 Vim？** 点击工具栏的 **VIM**，按 `i` 插入，按 `Esc` 回到普通模式。Vim 开启期间使用 Markdown 源码，暂时停用 `⌘E`。再次点击 **VIM** 会恢复之前的视图。每张便签单独记住这项设置。[查看 Vim 按键表](docs/vim-editing.md)

## 存储与备份

右键便签，选择 **在访达中显示**，即可定位对应的 Markdown 文件。默认目录如下。

```text
~/Documents/only-stickies/
├── notes/             每张便签对应一个 <UUID>.md
├── assets/            按便签 ID 分组的图片附件
└── db.json            窗口位置、纸色、字体、置顶等信息
```

- **外部编辑**　直接修改已有的 `.md` 文件，应用会检测更改。如果两边都改过，选择 **另存一份** 可让当前窗口保留本地编辑，同时把磁盘版本保存为另一张便签。
- **更换位置**　在 **设置 → 通用 → 存储 → 更改…** 中选择本地或 iCloud 云盘文件夹。选 **移动现有便签** 会复制到新位置并保留旧目录。选 **只用这个文件夹** 则直接切换到目标库。
- **完整备份**　在同一页点击 **导出备份…**，将正文、附件和索引一起保存为 ZIP。只复制 `notes/` 会遗漏图片和窗口设置。

## 命令行

在 **设置 → 通用 → 命令行工具** 中点击 **装到 PATH**，就能在终端里用 `onlystick` 管理便签。

```bash
onlystick create --text "# 下次出行" --color blue --pinned
onlystick list
onlystick search "灯塔" --json
```

在 `list` 输出中找到「下次出行」，用它的短 ID 替换下面的 `2C4F3A64`。

```bash
onlystick append 2C4F3A64 --text "- [ ] 带上三脚架"
onlystick read 2C4F3A64
onlystick show 2C4F3A64
```

应用没运行时，`list`、`read`、`search` 和 `stats` 可以直接读盘。写入、导出和窗口操作会尝试启动应用。[查看全部命令与批量用法](docs/design/cli/README.md)

---

<details>
<summary><strong>开发者指南 · 构建、测试与打包</strong></summary>

窗口和设置由 AppKit 与 SwiftUI 实现。Markdown 编辑器运行在 WKWebView 中，由 CodeMirror 6 提供编辑能力。应用和命令行通过 Unix socket 通信。

在仓库根目录执行以下命令即可构建应用并运行测试。

```bash
xcodebuild -project only-stickies.xcodeproj -scheme only-stickies \
  -destination 'platform=macOS' build

xcodebuild -project only-stickies.xcodeproj -scheme only-stickies \
  -destination 'platform=macOS' test

npm --prefix editor-build test
```

测试宿主使用临时便签库。修改启动逻辑时，请保留 `AppDelegate.isRunningUnderTests` 的隔离分支，避免测试写入真实便签。

- **重新生成工程**　仓库已包含 Xcode 工程。修改 [project.yml](project.yml) 后，使用 XcodeGen 执行 `xcodegen generate`。
- **制作安装包**　运行 `./make-dmg.sh`，在 `dist/` 中取得本地构建的 DMG。签名和公证选项见 [打包脚本](make-dmg.sh)。

[设计规范](DESIGN.md) · [编辑器回归检查](docs/editor-regression-checklist.md) · [发布检查](docs/release-checklist.md)

</details>
