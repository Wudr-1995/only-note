import Foundation

/// 本地 socket 服务端。
///
/// 监听一个 Unix domain socket，每来一个连接读一行 JSON、
/// 派发到主线程执行、回一行 JSON。
///
/// **为什么不让 CLI 直接改文件**：App 内存里有一份可能更新的状态
/// （`currentBody`、db.json 的缓存）。两个写者会互相覆盖 ——
/// App 退出时 flush 一遍就能把 CLI 刚写的盖掉。
/// 单一写入方最省心。
///
/// 纯文本协议（JSON Lines）是有意的：任何语言都能写个 client，
/// 不把 CLI 绑死在 Swift 上。
final class CLIServer {
    private var listenDescriptor: Int32 = -1
    /// **必须��并发队列。**
    ///
    /// accept 循环跑在这个队列上，它内部 `queue.async` 派发的连接处理块
    /// 会排在 accept 循环后面 —— 而循环永不结束，于是处理块永远不执行，
    /// 连上了也不回话。串行队列在这儿就是个死锁。
    private let queue = DispatchQueue(
        label: "com.example.onlystickies.cli.server", attributes: .concurrent)
    private var isRunning = false

    /// 命令派发器 —— 由 AppDelegate 注入。
    var handler: ((CLIRequest) -> CLIResponse)?

    func start() {
        guard !isRunning else { return }
        do {
            try CLISocket.prepareDirectory()
        } catch {
            NSLog("CLI server: cannot create socket directory: \(error)")
            return
        }

        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else {
            NSLog("CLI server: socket() failed")
            return
        }

        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let socketPath = CLISocket.path
        withUnsafeMutablePointer(to: &address.sun_path) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: 104) { destination in
                _ = strncpy(destination, socketPath, 103)
            }
        }
        let addressLength = socklen_t(MemoryLayout<sockaddr_un>.size)

        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                Darwin.bind(descriptor, sockaddrPointer, addressLength)
            }
        }
        guard bound == 0 else {
            NSLog("CLI server: bind failed for \(socketPath): \(String(cString: strerror(errno)))")
            close(descriptor)
            return
        }
        guard listen(descriptor, 8) == 0 else {
            NSLog("CLI server: listen failed")
            close(descriptor)
            return
        }
        // 只有本人能连。
        chmod(socketPath, 0o600)

        listenDescriptor = descriptor
        isRunning = true
        queue.async { [weak self] in self?.acceptLoop() }
        NSLog("CLI server listening on \(socketPath)")
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        if listenDescriptor >= 0 {
            close(listenDescriptor)
            listenDescriptor = -1
        }
        try? FileManager.default.removeItem(at: CLISocket.url)
    }

    private func acceptLoop() {
        while isRunning {
            let client = accept(listenDescriptor, nil, nil)
            guard client >= 0 else {
                if isRunning && errno == EINTR { continue }
                break
            }
            queue.async { [weak self] in
                self?.handle(client)
            }
        }
    }

    private func handle(_ client: Int32) {
        defer { close(client) }
        let line = readLine(from: client)
        let response: CLIResponse
        if let line, !line.isEmpty {
            response = dispatch(line)
        } else {
            response = .failure("空的请求")
        }
        let payload = Data((Self.encode(response) + "\n").utf8)
        payload.withUnsafeBytes { buffer in
            _ = write(client, buffer.baseAddress, buffer.count)
        }
    }

    /// 解析 + 执行。
    private func dispatch(_ line: String) -> CLIResponse {
        guard let data = line.data(using: .utf8),
              let request = try? JSONDecoder().decode(CLIRequest.self, from: data) else {
            return .failure("请求不是合法的 JSON")
        }
        guard let handler else {
            return .failure("CLI 服务还没准备好")
        }
        // AppKit 只能在主线程动 —— 窗口、颜色、字号都在那边。
        return DispatchQueue.main.sync { handler(request) }
    }

    private func readLine(from client: Int32) -> String? {
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = read(client, &chunk, chunk.count)
            if count > 0 {
                buffer.append(contentsOf: chunk[0..<count])
                if buffer.contains(0x0A) { break }
            } else {
                break
            }
        }
        var text = String(decoding: buffer, as: UTF8.self)
        while text.hasSuffix("\n") || text.hasSuffix("\r") {
            text.removeLast()
        }
        return text.isEmpty ? nil : text
    }

    static func encode(_ response: CLIResponse) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(response),
              let text = String(data: data, encoding: .utf8) else {
            return "{\"ok\":false,\"error\":\"响应编码失败\"}"
        }
        return text
    }
}
