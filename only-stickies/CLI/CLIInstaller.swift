import Foundation

/// 把随 App 分发的 `onlystick` 装到 PATH 上。
///
/// CLI 二进制打包在 `only-stickies.app/Contents/Resources/onlystick`。
///
/// **为什么放 Resources 而不是 Contents/Helpers？**
/// Helpers 是「嵌套代码」的位置 —— 那里放东西就得跟着 App 的签名走一遍
/// 嵌套代码的规矩（team id 一致性、`--deep --strict` 校验……）。
/// Resources 只是资源，不参与那套校验，少一个能让 `codesign` 翻脸的点。
/// 装的时候复制出来：复制出来的文件不带 quarantine 属性，
/// 也不会被 Gatekeeper 拦下。
///
/// **写操作全是 App 干的。** CLI 只是一个遥控器，不碰用户的便签文件。
enum CLIInstaller {

    /// 装的状态。
    struct Status: Equatable {
        /// 已经装在哪儿（nil = 没装过）。
        var installedPath: String?
        /// 装的那个目录在不在用户的 PATH 里。
        var isOnPath: Bool
        /// App 包里带没带 CLI 二进制。
        var hasBundledBinary: Bool
    }

    enum Failure: LocalizedError, Equatable {
        case binaryMissing
        case noWritableDirectory
        case copyFailed(String)

        var errorDescription: String? {
            switch self {
            case .binaryMissing:
                return "这个 App 版本里没有带命令行工具"
            case .noWritableDirectory:
                return "没有可以写入的 bin 目录"
            case .copyFailed(let detail):
                return "安装失败：\(detail)"
            }
        }
    }

    /// 装好的 CLI 记在偏好里。
    ///
    /// 记下来才敢删 —— 用户自己装的同名文件不该被「移除」顺手带走。
    static let installedPathKey = "cliInstalledPath"

    // MARK: - 状态

    /// App 包里那个 CLI 二进制。
    static func bundledBinary(in bundle: Bundle = .main) -> URL? {
        guard let resources = bundle.resourceURL else { return nil }
        let url = resources.appendingPathComponent("onlystick")
        return FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
    }

    /// 当前状态。
    static func status(
        bundledBinaryURL: URL? = nil,
        defaults: UserDefaults = .standard,
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> Status {
        let bundled = bundledBinaryURL ?? bundledBinary()
        let hasBundled = bundled != nil
        guard let recorded = defaults.string(forKey: installedPathKey), !recorded.isEmpty else {
            return Status(installedPath: nil, isOnPath: false, hasBundledBinary: hasBundled)
        }
        let directory = URL(fileURLWithPath: recorded).deletingLastPathComponent()
        return Status(
            installedPath: recorded,
            isOnPath: isOnUserPath(directory, home: home),
            hasBundledBinary: hasBundled
        )
    }

    // MARK: - 装 / 卸

    /// 装到 PATH 上的某个目录。
    ///
    /// 挑目录的规则：**先挑「写得进去、而且已经在 PATH 里」的**，
    /// 都没有的话退而求其次挑写得进去的 —— 装上了但 PATH 里没有，
    /// 至少状态行会告诉用户还差什么。
    /// 装到 PATH 上某个目录的 `onlystick`。
    ///
    /// **装的是软链，不是拷贝。** 软链指向 App 包里那个二进制，好处有两个：
    ///
    /// - App 一升级，CLI 跟着升级 —— 拷一份的话会留下旧版本。
    /// - CLI 能顺着软链找到**自己这个版本**的 App（见 `CLIConnection`），
    ///   自动拉起时拉的就是同一个版本，不会出现「CLI 是新的、App 是旧的」。
    ///
    /// 建不了软链（比如目标目录在别的卷上）就退回拷贝。
    @discardableResult
    static func install(
        from source: URL? = nil,
        candidates: [URL]? = nil,
        defaults: UserDefaults = .standard,
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) throws -> URL {
        guard let source = source ?? bundledBinary(),
              FileManager.default.isExecutableFile(atPath: source.path) else {
            throw Failure.binaryMissing
        }
        let directory = try targetDirectory(candidates: candidates, home: home)
        let destination = directory.appendingPathComponent("onlystick")
        let temporary = directory.appendingPathComponent(".onlystick.installing")
        do {
            if !FileManager.default.fileExists(atPath: directory.path) {
                try FileManager.default.createDirectory(
                    at: directory, withIntermediateDirectories: true)
            }
            try? FileManager.default.removeItem(at: temporary)
            try? FileManager.default.removeItem(at: destination)
            if !installSymlink(source, to: destination) {
                // 建不了软链就拷一份 —— 至少还能用。
                try FileManager.default.copyItem(at: source, to: temporary)
                try FileManager.default.setAttributes(
                    [.posixPermissions: 0o755], ofItemAtPath: temporary.path)
                try FileManager.default.moveItem(at: temporary, to: destination)
            }
            defaults.set(destination.path, forKey: installedPathKey)
            return destination
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw Failure.copyFailed(error.localizedDescription)
        }
    }

    /// 建软链。建不成返回 false（调用方退回拷贝）。
    private static func installSymlink(_ source: URL, to destination: URL) -> Bool {
        do {
            try FileManager.default.createSymbolicLink(
                at: destination, withDestinationURL: source)
            return true
        } catch {
            return false
        }
    }

    /// 移除装过的 CLI。
    ///
    /// 只删自己记下来的那个 —— 用户自己放的同名文件不动。
    static func uninstall(defaults: UserDefaults = .standard) throws {
        guard let path = defaults.string(forKey: installedPathKey), !path.isEmpty else { return }
        try? FileManager.default.removeItem(at: URL(fileURLWithPath: path))
        defaults.removeObject(forKey: installedPathKey)
    }

    /// 装到哪个目录。
    static func targetDirectory(
        candidates: [URL]? = nil,
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) throws -> URL {
        let candidates = candidates ?? candidateDirectories(home: home)
        for directory in candidates where isWritable(directory) && isOnUserPath(directory, home: home) {
            return directory
        }
        for directory in candidates where isWritable(directory) {
            return directory
        }
        throw Failure.noWritableDirectory
    }

    /// 候选目录，按优先级排。
    ///
    /// - `/usr/local/bin` —— macOS 默认 PATH 里就有（`/etc/paths`），
    ///   装那儿最省事，但通常要管理员权限。
    /// - `/opt/homebrew/bin` —— Apple Silicon 上 Homebrew 的位置，
    ///   一般用户自己就能写。
    /// - `~/bin` —— 一定能写，但不一定在 PATH 里。
    static func candidateDirectories(
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [URL] {
        [
            URL(fileURLWithPath: "/usr/local/bin"),
            URL(fileURLWithPath: "/opt/homebrew/bin"),
            home.appendingPathComponent("bin")
        ]
    }

    /// 目录能不能写进去。
    ///
    /// 目录不存在的话，看它的父目录 —— `~/bin` 这种就是能建的。
    static func isWritable(_ directory: URL) -> Bool {
        let manager = FileManager.default
        if manager.fileExists(atPath: directory.path) {
            return manager.isWritableFile(atPath: directory.path)
        }
        return manager.isWritableFile(atPath: directory.deletingLastPathComponent().path)
    }

    /// 目录在不在用户的 PATH 里。
    ///
    /// 不去跑用户的 shell（`zsh -lic` 会源一堆配置，可能有副作用），
    /// 而是直接看 PATH 是从哪儿配的：
    /// `~/.zshrc` / `~/.zprofile` / `~/.zshenv` / `~/.bash_profile` /
    /// `~/.bashrc` / `~/.profile` / fish 的 config，
    /// 加上系统级的 `/etc/paths` 和 `/etc/paths.d/*`。
    static func isOnUserPath(
        _ directory: URL,
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> Bool {
        let needle = directory.path
        return pathConfigFiles(home: home).contains { file in
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { return false }
            return text.contains(needle)
        }
    }

    /// 配 PATH 的那些文件。
    static func pathConfigFiles(
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [URL] {
        var files: [URL] = [
            URL(fileURLWithPath: "/etc/paths"),
            home.appendingPathComponent(".zshenv"),
            home.appendingPathComponent(".zprofile"),
            home.appendingPathComponent(".zshrc"),
            home.appendingPathComponent(".bash_profile"),
            home.appendingPathComponent(".bashrc"),
            home.appendingPathComponent(".profile"),
            home.appendingPathComponent(".config/fish/config.fish")
        ]
        // /etc/paths.d/* —— 一个目录里的若干个片段文件。
        let pathsDirectory = URL(fileURLWithPath: "/etc/paths.d")
        if let entries = try? FileManager.default.contentsOfDirectory(
            at: pathsDirectory, includingPropertiesForKeys: nil
        ) {
            files.append(contentsOf: entries.sorted { $0.path < $1.path })
        }
        return files
    }
}
