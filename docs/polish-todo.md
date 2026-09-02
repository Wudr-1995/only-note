# only-stickies 后续完善 TODO

## 进行中

- [x] 颜色菜单视觉完善
  - [x] 右键菜单颜色项显示对应色块
  - [x] 当前便笺颜色显示勾选状态
  - [x] 切换颜色后菜单状态同步刷新
- [x] iCloud 同步冲突识别与提示
  - [x] 三方内容差异判定
  - [x] Keep Mine / Use Disk Version / Save Copy 冲突处理
  - [x] 手测确认外部编辑冲突提示
- [x] 存储目录变更的迁移/回滚策略
  - [x] copy + validate + switch 迁移核心
  - [x] 失败时不切换 storage bookmark
  - [x] 旧目录保留不删除
  - [x] 手测确认 Settings 迁移流程

## 待开始

- [x] 默认设置闭环
  - [x] 确认默认颜色作用到所有新建便笺路径
  - [x] 确认默认字号作用到所有新建便笺和 CodeMirror 显示
  - [x] Settings 修改默认字号/颜色保持为“新建便笺默认值”，不自动改写已打开便笺

- [ ] 发布前体验
  - [ ] app 图标
  - [x] DMG 包装体验检查项
  - [ ] 签名与公证方案
  - [x] 首次启动体验
  - [x] 默认存储目录提示与可恢复入口

- [ ] 数据安全增强
  - [x] 删除进入 Trash 的手测与边界测试
  - [x] 存储目录变更时提示不迁移、不删除旧数据
  - [x] 存储目录变更的迁移/回滚策略
  - [x] iCloud 同步冲突识别与提示
  - [x] 备份/导出入口

- [ ] Markdown 增强
  - [x] checkbox/task list
  - [x] 表格
  - [x] 图片拖入
  - [x] 链接点击/编辑策略
  - [x] strikethrough
  - [x] footnote
  - [x] 嵌套列表缩进

## 已完成或基本闭环

- [x] 便笺窗口顶部栏与编辑区域背景色一致
- [x] 默认颜色设置作用到新建便笺
- [x] 默认字号设置作用到新建便笺
- [x] `Cmd +/-` 调整字号，并同步默认字号
- [x] 字号调整后 CodeMirror 光标高度跟随变化
- [x] Settings 关闭后不崩溃
- [x] 基础 Markdown 渲染：heading、quote、inline code、fenced code、列表
- [x] 基础编辑快捷键：`Cmd+Shift+B/I/K/C`、`Cmd+E`、`Cmd+W`、`Cmd+Q`
