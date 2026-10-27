import Foundation

/// CLI → App 的连接。
///
/// 优先走 Unix domain socket。**App 没在跑的时候，CLI 把它拉起来** ——
/// Agent 用起来就是一条命令的事，不用先手动开 App。
struct CLIConnection {
    enum Failure: LocalizedError {
        case appNotRunning
        case badResponse
        case offlineFailed(String)

        var errorDescription: String? {
            switch self {
            case .appNotRunning:
                return "连不上 only-stickies（App 没在跑，而且拉不起来）"
            case .badResponse:
                return "App 回的响应看不懂"
            case .offlineFailed(let detail):
                return "离线读取失败：\(detail)"
            }
        }
    }

    /// 拉起 App 之后等 socket 出现的最长时间。
    private static let launchTimeout: TimeInterval = 25

    /// 发一条命令。
    ///
    /// - 只读命令：App 在跑就问它（拿最新的），不在跑就直接读磁盘
    ///   —— **不拉起 App**，因为 App 一起来就会把用户的便签全开成窗口。
    /// - 写命令：App 不在跑就把它拉起来。写操作必须有单一所有者，
    ///   不然 App 退出时 flush 一遍就能把 CLI 写的东西盖掉。
    static func send(
        _ request: CLIRequest,
        allowsOffline: Bool
    ) throws -> CLIResponse {
        if let descriptor = openSocket() {
            defer { close(descriptor) }
            return try exchange(request, on: descriptor)
        }

        if allowsOffline {
            return try offlineRead(request)
        }

        // App 没在跑 —— 先拉起来。
        launchApp()
        let deadline = Date().addingTimeInterval(launchTimeout)
        while Date() < deadline {
            Thread.sleep(forTimeInterval: 0.2)
            if let descriptor = openSocket() {
                defer { close(descriptor) }
                return try exchange(request, on: descriptor)
            }
        }

        throw Failure.appNotRunning
    }

    // MARK: - socket

    private static func openSocket() -> Int32? {
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return nil }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let path = CLISocket.path
        withUnsafeMutablePointer(to: &address.sun_path) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: 104) { destination in
                _ = strncpy(destination, path, 103)
            }
        }
        let length = socklen_t(MemoryLayout<sockaddr_un>.size)
        let connected = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                Darwin.connect(descriptor, sockaddrPointer, length)
            }
        }
        guard connected == 0 else {
            close(descriptor)
            return nil
        }
        return descriptor
    }

    private static func exchange(_ request: CLIRequest, on descriptor: Int32) throws -> CLIResponse {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let payload = try encoder.encode(request)
        var toWrite = payload
        toWrite.append(0x0A)
        toWrite.withUnsafeBytes { buffer in
            _ = write(descriptor, buffer.baseAddress, buffer.count)
        }

        // 读一行响应。
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = read(descriptor, &chunk, chunk.count)
            if count > 0 {
                buffer.append(contentsOf: chunk[0..<count])
                if buffer.contains(0x0A) { break }
            } else {
                break
            }
        }
        let line = String(decoding: buffer, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = line.data(using: .utf8),
              let response = try? JSONDecoder().decode(CLIResponse.self, from: data) else {
            throw Failure.badResponse
        }
        return response
    }

    /// 把 App 拉起来。
    ///
    /// **优先启动跟 CLI 同一个版本的那个 App。**
    /// 设置页装的是软链（`onlystick` → `App.app/Contents/Resources/onlystick`），
    /// 顺着软链就能找到 App 本体 —— 用 bundle id 启动的话会启动
    /// LaunchServices 里注册的那个（可能是旧版本），CLI 连不上它的 socket。
    ///
    /// 找不到（比如手动装的拷贝）再退回 `open -b`。
    private static func launchApp() {
        if let appURL = bundledAppURL() {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            process.arguments = ["-a", appURL.path]
            try? process.run()
            return
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-b", CLISocket.appBundleIdentifier]
        try? process.run()
    }

    /// 自己这个可执行文件所在的 App 包。
    ///
    /// 软链装的时候，真实路径是 `<App>.app/Contents/Resources/onlystick`，
    /// 往上三层就是 App 包。
    static func bundledAppURL() -> URL? {
        var buffer = [CChar](repeating: 0, count: 4096)
        var size = UInt32(buffer.count)
        guard _NSGetExecutablePath(&buffer, &size) == 0 else { return nil }
        let executable = String(cString: buffer)
        let resolved = URL(fileURLWithPath: executable).resolvingSymlinksInPath()
        let app = resolved
            .deletingLastPathComponent()   // Resources
            .deletingLastPathComponent()   // Contents
            .deletingLastPathComponent()   // only-stickies.app
        guard app.pathExtension == "app" else { return nil }
        return app
    }

    // MARK: - 离线降级

    /// App 拉不起来时的只读降级：直接读磁盘。
    private static func offlineRead(_ request: CLIRequest) throws -> CLIResponse {
        do {
            let store = try NoteStore(rootURL: try offlineStorageRoot())
            switch request.cmd {
            case CLICommand.list:
                return .success(try CLIReadCommands.list(store: store, isOpen: { _ in false }))
            case CLICommand.read:
                let id = try CLIReadCommands.resolve(request.id ?? "", store: store)
                return .success(try CLIReadCommands.read(store: store, id: id))
            case CLICommand.search:
                guard let query = request.query, !query.isEmpty else {
                    throw CLIError.missingArgument("query")
                }
                return .success(try CLIReadCommands.search(
                    store: store, query: query, limit: request.limit))
            case CLICommand.stats:
                return .success(try CLIReadCommands.stats(store: store))
            default:
                throw Failure.offlineFailed("这个命令必须 App 在跑")
            }
        } catch let error as Failure {
            throw error
        } catch {
            throw Failure.offlineFailed(error.localizedDescription)
        }
    }

    /// 离线时怎么找到存储目录。
    ///
    /// App 把纯路径存在自己的偏好里（`storagePath`）—— 直接读那份 plist。
    /// 读不到就退回默认位置。
    private static func offlineStorageRoot() throws -> URL {
        let preferences = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Preferences/\(CLISocket.appBundleIdentifier).plist")
        if let data = try? Data(contentsOf: preferences),
           let plist = try? PropertyListSerialization.propertyList(from: data, format: nil)
                as? [String: Any],
           let path = plist["storagePath"] as? String,
           !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        return URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Documents/only-stickies")
    }
}
