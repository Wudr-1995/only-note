# only-stickies 设计文档

**日期:** 2026-06-06
**状态:** 已确认

## 概述

only-stickies 是一款 macOS 原生便笺应用,结合 macOS Sticky Notes 的轻量、浮动特性与 Typora 级别的 Markdown 编辑体验。每个便笺是独立的桌面浮窗,支持 WYSIWYG 编辑,可任意拖拽、置顶、换色。数据以纯 `.md` 文件存储,用户完全拥有,可用 Typora / VS Code 等任意编辑器打开。

## 设计目标

- **快:** 灵感捕获响应时间 < 200ms(全局热键到出窗口)
- **轻:** macOS 原生应用,安装包 ~10MB
- **开放:** 数据是标准 Markdown,无格式锁定
- **集成:** 与 macOS 深度集成(全局热键、置顶、Spotlight)

## 产品形态

| 维度 | 决策 |
|------|------|
| 窗口模型 | 多浮动便笺(每个便笺一个独立 NSWindow) |
| 编辑模式 | 默认 WYSIWYG,`Cmd+E` 切换源码 |
| 平台 | macOS(v1 限定) |
| 存储 | 混合 — 内容存 `.md` 文件,元数据存 `db.json` |
| 同步 | 不做(仅本地) |
| 发现 | 集成 macOS Spotlight(系统级搜索便笺内容) |
| 快速创建 | Dock 点击 + 全局热键(默认 `Cmd+Shift+N`,可改) |
| 文件名 | UUID(标题从 `.md` 内容智能提取,详见"标题提取规则") |

## 技术架构

### 技术选型

- **语言:** Swift 5.9+
- **UI:** SwiftUI(设置面板) + AppKit(便笺窗口)
- **Markdown 编辑器:** WKWebView 嵌入 Tiptap / ProseMirror 提供 WYSIWYG
- **最低系统:** macOS 14(SwiftUI 多窗口 API 完善)
- **分发:** 直接下载 `.dmg`(v1 暂不上 App Store)

### 模块

| 模块 | 职责 |
|------|------|
| `WindowManager` | 浮窗创建 / 置顶(`NSWindow.level`)/ 位置大小持久化 |
| `NoteStore` | `.md` 文件 IO + `db.json` 读写 + FSEvents 监听 |
| `MarkdownEditor` | WKWebView + Tiptap 桥接,WYSIWYG / 源码切换 |
| `HotkeyManager` | 全局热键注册(需辅助功能权限) |
| `Settings` | SwiftUI 设置面板 |

**Spotlight 集成说明:** 不需要单独的 `SpotlightBridge` 模块。`.md` 文件存放在用户已开启 Spotlight 索引的位置(如 `~/Documents/`),系统会自动建立索引。App 需在 `Info.plist` 中声明能打开 markdown(`CFBundleDocumentTypes` + UTI),Spotlight 点击结果会通过 `NSApplicationDelegate.application(_:openFile:)` 唤起 App,App 从文件路径解析出 UUID 并打开对应便笺。

### 数据流

```
用户操作
  → NoteStore (写 .md + 更新 db.json)
  → 触发 SwiftUI / AppKit 重新渲染

外部编辑(用户在 Typora 改 .md)
  → FSEvents 触发
  → NoteStore 重新读取 .md
  → MarkdownEditor 刷新

Spotlight 搜索
  → macOS 系统索引(自动)
  → 用户点击结果
  → App 通过 `application(_:openFile:)` 接收文件路径
  → 从路径解析出 UUID,打开对应便笺
```

## 数据模型

### 存储位置

- 默认:`~/Documents/only-stickies/`
- 用户可在设置中更改(更改时复制旧目录到新位置)
- 目录结构:
  ```
  <storage>/
    notes/
      {uuid-1}.md
      {uuid-2}.md
      ...
    db.json
  ```

### db.json Schema

```json
{
  "schemaVersion": 1,
  "notes": {
    "{uuid}": {
      "color": "yellow",
      "frame": { "x": 240, "y": 180, "w": 220, "h": 160 },
      "pinned": false,
      "createdAt": "2026-06-06T14:30:00Z",
      "modifiedAt": "2026-06-06T15:45:00Z"
    }
  }
}
```

**字段说明:**
- `color`: `yellow | blue | pink | green | purple | orange | gray`(默认 `yellow`)
- `frame`: 窗口位置和大小(屏幕坐标系)
  - 默认尺寸: `220 × 160` 像素
  - 默认位置: 活动屏(`NSApp.keyWindow` 所在屏幕)中心,新便笺依次偏移 20px 避免完全重叠
- `pinned`: 是否置顶(`NSWindow.level = .floating`)
- 时间戳:ISO 8601,UTC

**标题提取规则:**
- 解析 `.md` 内容,取第一个非空行
- 若以 `#` 开头 → 去掉 `#` 和空白 → 作为标题
- 否则 → 截取前 30 字符作为标题
- 没有内容 → 标题显示为"无标题便笺"

### 文件监听与冲突

- `FSEvents`(`DispatchSource.makeFileSystemObjectSource`)监听 `notes/` 目录
- 检测到外部修改 → 重新读取 `.md` → 更新编辑器
- 冲突策略:取文件 `mtime` 最新者(last-write-wins,本地单用户)
- 正在编辑的便笺不直接覆盖,等失焦后再 reload

## 核心 UX 流程

### 首次启动

1. 引导用户选择存储目录(默认 `~/Documents/only-stickies/`)
2. 创建目录结构(`notes/` + 空 `db.json`)
3. 请求辅助功能权限(用于全局热键)
4. Spotlight 索引无需手动启动,系统自动索引 `.md` 文件
5. 在**活动屏中心**创建第一个空便笺

### 创建便笺

- **Dock 点击 / 菜单栏图标** → 在活动屏中心弹出空白便笺
- **全局热键**(`Cmd+Shift+N`,可配置)→ 同上,适用于任意 App 前台

### 编辑

- 单击便笺 → 获得焦点,进入编辑模式
- 失焦或 `Cmd+Enter` → 保存 `.md`,更新 `db.json.modifiedAt`
- `Cmd+E` → WYSIWYG ⇄ 源码 切换
- 自动保存:失焦后 500ms 内写盘(防崩溃)

### 窗口操作

- **拖动标题栏** → 移动,松开时更新 `db.frame`
- **拖动窗口角** → 调大小,松开时更新 `db.frame`
- **右键菜单:**
  - 换色(子菜单列出 7 种颜色)
  - 置顶切换(📍)
  - 在 Finder 中显示
  - 删除(`.md` 进废纸篓 + 从 `db.json` 移除)
- **关闭按钮 (X)** → 隐藏窗口(文件保留,Spotlight 仍可搜到)
- **真正删除:** 右键 → 删除

### 监听外部编辑

- FSEvents 触发 → 比对文件 mtime vs 当前内容时间
- 若文件更新 → 重新读取并更新编辑器
- 编辑焦点中 → 等失焦再 reload,避免破坏输入

### 设置面板(SwiftUI)

- 存储目录(可改,带复制迁移确认)
- 全局热键(可改,带冲突检测)
- 默认颜色 / 默认尺寸
- 主题:浅色 / 深色 / 跟随系统

## 风险与权衡

| 决策 | 风险 | 缓解 |
|------|------|------|
| SwiftUI + AppKit 混合 | SwiftUI 多窗口 API 早期不完善 | 限定最低 macOS 14 |
| WYSIWYG 用 WKWebView | 编辑器与原生窗口桥接复杂 | 选用 Tiptap 成熟方案,消息协议清晰 |
| 本地限定 | 用户期望云同步 | 文档说明,数据格式标准,易于迁移 |
| Spotlight 兜底搜索 | 用户不熟悉用 Spotlight 找便笺 | 首次启动引导提示 |
| UUID 文件名 | 用户在 Finder 看到无意义文件名 | 标题从 `.md` 第一行 H1 提取显示 |
| `.md` + `db.json` 双写 | 数据可能不一致 | `.md` 是 source of truth,`db.json` 可重建 |
| 不做内嵌图片 | 限制了某些用例 | v1 专注文本,后续再加 |

## v1 不做(范围边界)

- 跨设备同步
- App 内列表 / 搜索
- 文件夹 / 标签层级分类
- 图片粘贴
- 代码高亮
- 加密
- 导出 / 导入
- 协作 / 分享
- 历史版本
- iPad / iPhone
- 插件系统

## 后续可能

- 多便笺 stack(同主题折叠为一张卡片)
- 便笺内图片 / 附件
- 提醒 / Alarm
- 模板系统
- 跨平台(需重写非 UI 层)

## 验收标准

- [ ] 启动 App,所有历史便笺在原位置恢复
- [ ] 创建便笺 < 200ms
- [ ] 编辑内容失焦后 500ms 内写盘
- [ ] 关闭 App 后重新打开,数据完整
- [ ] 在 Typora 中修改 `.md`,App 内对应便笺内容更新
- [ ] Spotlight 搜索便笺内容,点击结果打开对应便笺
- [ ] 全局热键在任何 App 前台都能创建新便笺
- [ ] 便笺置顶后浮在所有应用之上
- [ ] 删除便笺,`.md` 文件进入废纸篓
