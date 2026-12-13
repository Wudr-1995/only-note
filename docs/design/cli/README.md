# onlystick —— 控制 only-stickies 的命令行工具

`onlystick` 让脚本和 Agent 直接读、改、控制便签，不用模拟点击。

```
onlystick list
onlystick read 2C4F3A64
onlystick set-text 2C4F3A64 --text "# 标题"
onlystick set-color --all --color blue
```

## 一句话设计原则

**CLI 是 App 的遥控器，不是第二个数据源。**

所有写操作都走 App，由 App 落盘。原因很实在：App 退出时会 flush 一遍内存里的正文，
App 还缓存着 `db.json`。要是 CLI 也自己写文件，两边各写各的，
App 一退出就把 CLI 的改动盖掉了 —— 而且盖得很安静，用户看不出来。

所以：

- **写** → 必须 App 在跑。App 没跑，CLI 把它拉起来（`open -b com.example.onlystickies`），等 socket 出现（最多 25 秒）。
- **读** → App 在跑就问它；不在跑**直接读磁盘**，不拉起 App。
  拉起 App 会把用户的便签全开成窗口 —— 只想看一眼 `list`，不该换来一屏窗口。
- **导出和窗口操作** → 需要 App 运行。导出前先保存当前库的编辑，保存失败时取消导出。

## 通信

Unix domain socket + JSON Lines（一行一个 JSON 对象）。

```
<Application Support>/only-stickies/cli.sock
```

选 Unix socket 而不是 TCP：不占网络端口、不需要鉴权、不会隔墙被扫到。
socket 文件权限 0600，所在目录 0700。

一行一个 JSON 是刻意的 —— 任何语言都能写 client（Agent 用 Python/Node 都行），
不用引协议库。

### 请求

```json
{"cmd":"set-text","ids":["2C4F3A64-…"],"body":"正文","args":{"color":"blue"}}
```

### 响应

```json
{"ok":true,"result":{"updated":["2C4F3A64-…"],"count":1}}
{"ok":false,"error":"找不到便签 zzzz"}
```

写命令都在主线程执行 —— AppKit 只能在主线程动。

## 命令

| 命令 | 说明 |
|---|---|
| `list` | 列出所有便签 |
| `read <id...>` | 读正文 |
| `search <词>` | 全文搜索，**带命中行号** |
| `stats` | 统计（张数、占用、存储路径、开着几个窗口） |
| `export --out <目录>` | 导出备份 zip |
| `create` | 新建便签（`--text --color --size --family --pinned`） |
| `set-text <id...>` | 改正文 |
| `append <id...>` | 追加正文 |
| `set-color <id...>` | 换纸色 |
| `set-size <id...>` | 改字号（自动夹到 10–20） |
| `set-family <id...>` | 改字体族 |
| `pin <id...>` | 置顶（`--off` 取消） |
| `collapse <id...>` | 折叠（`--off` 展开） |
| `delete <id...>` | 删除 |
| `show <id...>` | 打开并聚焦 |
| `hide <id...>` | 收起 |
| `focus` | 跳到下一张便签 |
| `raw <json>` | 透传任意 JSON 命令 |

通用选项：`--json`（结构化输出，给 Agent）、`--all`（对所有便签操作）、
`--out`（导出目录）、`--limit`（搜索结果上限）。

退出码：`0` 成功 / `1` App 回错 / `2` 用法错。

### id 用前缀

批量命令按首次出现的顺序处理便签，完整 UUID 和短前缀指向同一张时只操作一次。
读取单张便签仍返回正文字符串。读取多张或使用 `read --all` 时，JSON 结果为包含 `id` 和 `body` 的对象数组。

`onlystick read 2C4F3A64` 就够了 —— 像 git 那样给个开头。
前缀对上一张以上会报错，并把候选都列出来，不替用户瞎猜。

`list` 的输出也是 8 位短 id。

## 装到 PATH

设置页 → 通用 → 「命令行工具」→「装到 PATH」。

装的位置按优先级挑：

1. `/usr/local/bin` —— macOS 默认 PATH 里就有（`/etc/paths`），但通常要管理员权限
2. `/opt/homebrew/bin` —— Apple Silicon 上 Homebrew 的位置
3. `~/bin` —— 一定能写，但不一定在 PATH 里

规则是**先挑「写得进去、而且已经在 PATH 里」的**，都没有就挑写得进去的。
装完状态行会写清楚装在哪儿；不在 PATH 里的话会给一条橙色提示。

**装的是软链，不是拷贝**（`onlystick` → `App.app/Contents/Resources/onlystick`）：

- App 一升级，CLI 跟着升级 —— 拷一份的话会留下旧版本。
- CLI 能顺着软链找到**自己这个版本**的 App，自动拉起时拉的就是同一个版本。
  用 bundle id 启动会启动 LaunchServices 里注册的那个，可能是旧版本，
  CLI 连不上它的 socket（实测：拉起旧版 → 「连不上 only-stickies」）。

「PATH 里没有」是查 `~/.zshrc` / `~/.zprofile` / `~/.zshenv` / `~/.bash_profile` /
`~/.bashrc` / `~/.profile` / fish 的 config，再加系统的 `/etc/paths` 和
`/etc/paths.d/*` 判断的。**故意不去跑用户的 shell**（`zsh -lic` 会源一堆配置，
可能有副作用），只看配置文件。

「移除」只删自己装的那一个 —— 用户自己放的同名文件不动（装的时候位置记在偏好里）。

## 打包

CLI 二进制放在 `only-stickies.app/Contents/Resources/onlystick`。

**为什么是 Resources 不是 `Contents/Helpers`？**
Helpers 是「嵌套代码」的位置，放进去就得跟着 App 的签名走一遍嵌套代码的规矩
（team id 一致性、`codesign --verify --deep --strict` 那一套）。
Resources 只是资源，不参与那套校验 —— 少一个能让 `codesign` 翻脸的点。

装的时候复制出来。复制出来的文件不带 quarantine 属性，不会被 Gatekeeper 拦。

打包时 `make-dmg.sh` 会检查这个二进制在不在包里，不在就直接失败 ——
不然会出一个「设置页说没有 CLI」的包。

## 目录

```
only-stickies/CLI/
  CLIProtocol.swift      JSONValue / CLIRequest / CLIResponse / CLICommand / CLIError
  CLISocket.swift        socket 路径、bundle id
  CLIReadCommands.swift  只读命令（App 和 CLI 共用同一份实现）
  CLIParser.swift        命令行参数解析
  CLIFormatter.swift     输出格式化（给人看的对齐表格 / 给 Agent 的 JSON）
  CLIServer.swift        socket 服务端（App 侧）
  CLICommandRouter.swift 命令 → 实际操作 的映射（App 侧）
  CLIInstaller.swift     装到 PATH（App 侧）

only-stickiesCLI/
  main.swift              入口
  CLIConnection.swift     连接 App / 离线降级
```

**共用同一份实现**是有意的：CLI 在 App 没跑的时候直接读磁盘出结果，
这份代码要是只住在 App 那边，两边就会写出两套不一样的东西。

## 踩过的坑

1. **`applyLoadedBody` 不能用来改正文。**
   它先把 `lastKnownDiskBody` 设成新正文，编辑器回传的 change 于是被
   `guard content != lastKnownDiskBody` 拦掉，新正文永远不落盘 ——
   命令返回成功，文件还是旧的。所以另外开了 `replaceBody()`：先写盘，
   再同步编辑器和三个状态字段。

2. **accept 循环不能跑在串行队列上。**
   循环里再 `queue.async` 的话，处理块永远排在 accept 循环后面 ——
   连接建立了，处理永远不执行。必须用 `.concurrent`。

3. **`id` 和 `ids` 不能都算进去。**
   `ids` 里已经含第一个 id，再单独加一遍 `id` 会让同一张便签被操作两次。
   这个 bug 的后果是 `delete` 把一张便签删了两遍、计数翻倍。

4. **`collapse --off` 不该动 `pinned`。**
   `--off` 曾经被无差别地翻译成 `pinned=false`，于是
   `collapse --off` 会顺手把置顶也关了。

5. **socket 路径要用 `withUnsafePointer` + `withMemoryRebound`。**
   `connect(fd, &sockaddr_un, len)` 不能直接把 `sockaddr_un` 传进去。
   另外方法名别叫 `connect` —— 会跟 Darwin 的全局函数撞名。

6. **`String(format:)` 的参数顺序必须跟占位符对上。**
   `%@` 拿到一个 Int 会直接 SIGSEGV。

## MAS 下要改什么

App 沙盒一开，`<Application Support>` 会被重定向到容器里，
CLI 算不出同一个路径 —— **socket 路径得靠 App Group 共享**
（App 和 CLI 都声明同一个 group，两边算出来的容器路径一致）。

「装到 PATH」在沙盒里也写不了 `/usr/local/bin`。到时候要么让用户手动装，
要么把 CLI 的安装说明改成「复制 App 包里的二进制」。

## 2026-10-27 · 事故复盘

调试 `delete` 时，`targets()` 把 `id` 重复计入，同一张便签被处理了两次。
其中一张是用户自己的**空便签**（0 字节），连带被删。

- 那张便签的内容是空的，**没有内容损失**，只是条目没了。
- 教训不是「delete 要小心」，而是：**批量操作的计数必须能被测试盯住**。
  现在 `testTheSameStickyIsNotProcessedTwice` 和
  `testAllTargetsEveryStickyExactlyOnce` 两条测试就是盯着这个的。
