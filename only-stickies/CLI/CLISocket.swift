import Foundation

/// CLI ⇄ App 之间的本地 socket 位置。
///
/// **只在 Unix domain socket 上跑** —— 没有任何网络暴露面。
/// 路径两边算得一模一样才算数，所以这个逻辑在 App 和 CLI 里是同一份代码。
enum CLISocket {
    /// App 的 bundle id —— CLI 靠它把 App 拉起来。
    static let appBundleIdentifier = "com.example.onlystickies"

    /// 环境变量可以覆盖 socket 路径（测试用）。
    static let pathOverrideKey = "ONLYSTICK_SOCKET"

    /// socket 文件的位置。
    ///
    /// 放在 `~/Library/Application Support/only-stickies/` 下 ——
    /// 只有本人能进（目录权限 0700），socket 本身再 chmod 0600。
    ///
    /// 注意：**MAS 沙盒下 `Application Support` 会被重定向到 App 容器里**，
    /// 而 CLI 是另一个进程，算不出同一个路径。那时候得靠 App Group
    /// 共享一个容器，或者换一条通道 —— 沙盒改造那一轮再处理。
    static var path: String {
        if let override = ProcessInfo.processInfo.environment[pathOverrideKey],
           !override.isEmpty {
            return override
        }
        let base = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library")
        return base
            .appendingPathComponent("only-stickies", isDirectory: true)
            .appendingPathComponent("cli.sock")
            .path
    }

    static var url: URL { URL(fileURLWithPath: path) }

    /// 建 socket 之前先保证目录在、并且把上次的残留清掉。
    static func prepareDirectory() throws {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        // 上次崩溃留下的 socket 文件会让 bind 失败（Address already in use）。
        try? FileManager.default.removeItem(at: url)
    }
}
