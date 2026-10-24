import AppKit
import Foundation
import Darwin

/// 崩溃时写标记用的 fd。
///
/// 信号处理函数只能是**不捕获上下文**的 C 函数指针，所以这个 fd
/// 放在文件级，而不是 enum 里。
private var onlyStickiesCrashFileDescriptor: Int32 = -1

/// 未捕获的 Objective-C 异常。
private func onlyStickiesHandleException(_ exception: NSException) {
    var report = """
    --- uncaught exception ---
    name: \(exception.name.rawValue)
    reason: \(exception.reason ?? "(none)")
    userInfo: \(exception.userInfo ?? [:])
    stack:
    \(exception.callStackSymbols.joined(separator: "\n"))

    """
    report += "--- log tail ---\n\(Diagnostics.logTail())\n"
    Diagnostics.writeCrashReport(report)
}

/// 致命信号。
///
/// handler 里只做两件事：`write` 一个标记、把处理方式还原成默认 ——
/// 这样系统照常会生成 .ips，我们只是**额外**留一份用户能看懂的记录。
private func onlyStickiesHandleFatalSignal(_ received: Int32) {
    // 信号处理函数里不能分配内存 —— 字符串插值、String 拼接都可能再崩一次，
    // 那样标记就写不下来了。用一个静态的 C 字符串。
    onlyStickiesFatalSignalNotice.withUTF8Buffer { buffer in
        guard let base = buffer.baseAddress else { return }
        _ = write(onlyStickiesCrashFileDescriptor, base, buffer.count)
    }
    signal(received, SIG_DFL)
    raise(received)
}

/// 写进崩溃标记的固定内容（不能动态拼 —— 见上）。
///
/// 用 `StaticString` 而不是 `String`：它的字节在静态内存里，
/// `withUTF8Buffer` 不会分配，信号处理函数里才安全。
private let onlyStickiesFatalSignalNotice: StaticString =
    "--- only-stickies hit a fatal signal (see the .ips report for details) ---\n"

/// 崩溃与诊断日志。
///
/// macOS 自己会生成 .ips 崩溃报告 —— 用户在「系统设置 → 隐私与安全性 →
/// 报告与分析」能看到，MAS 用户还能在 App Store Connect 里看。但那是给
/// 开发者看的格式。
///
/// 这里额外留一份**用户自己就能打开**的日志：
///
/// - 崩了（未捕获异常 / 致命信号）留一个标记文件，**下次启动时告诉用户**；
/// - 平时记关键事件（启动、存储位置、错误）。
///
/// 沙盒下日志目录会落在 App 容器里
/// （`~/Library/Containers/<id>/Data/Library/Logs/only-stickies`），
/// 非沙盒下是 `~/Library/Logs/only-stickies`。
enum Diagnostics {
    /// 单个日志文件的上限 —— 超了就转存一份，把旧的丢掉。
    private static let maxLogBytes: Int = 512 * 1024

    private static let lock = NSLock()
    private static var logHandle: FileHandle?
    private static var logHandleURL: URL?

    /// 测试用：把日志目录指到别处去。
    static var logDirectoryOverride: URL?

    // MARK: - Locations

    static var logDirectory: URL {
        if let logDirectoryOverride { return logDirectoryOverride }
        // 用 `.libraryDirectory` 再拼 "Logs" —— 沙盒下它会落在 App 容器里
        // （`~/Library/Containers/<id>/Data/Library/Logs`）。
        let base = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Logs", isDirectory: true)
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("only-stickies", isDirectory: true)
    }

    static var logFileURL: URL {
        logDirectory.appendingPathComponent("only-stickies.log")
    }

    /// 崩溃标记。存在 = 上一次启动崩了。
    static var crashFileURL: URL {
        logDirectory.appendingPathComponent("last-crash.txt")
    }

    // MARK: - Install

    static func install() {
        do {
            try FileManager.default.createDirectory(
                at: logDirectory, withIntermediateDirectories: true)
        } catch {
            NSLog("Diagnostics: cannot create log directory: \(error)")
            return
        }
        rotateLogIfNeeded()
        installExceptionHandler()
        installSignalHandlers()
        log("--- launched (pid \(ProcessInfo.processInfo.processIdentifier)) ---")
    }

    private static func installExceptionHandler() {
        NSSetUncaughtExceptionHandler(onlyStickiesHandleException)
    }

    private static func installSignalHandlers() {
        onlyStickiesCrashFileDescriptor = open(
            crashFileURL.path, O_WRONLY | O_CREAT | O_APPEND, 0o644)
        guard onlyStickiesCrashFileDescriptor >= 0 else { return }

        for signalNumber in [SIGSEGV, SIGBUS, SIGABRT, SIGILL, SIGFPE] {
            signal(signalNumber, onlyStickiesHandleFatalSignal)
        }
    }

    static func signalName(_ number: Int32) -> String {
        switch number {
        case SIGSEGV: return "SIGSEGV"
        case SIGBUS: return "SIGBUS"
        case SIGABRT: return "SIGABRT"
        case SIGILL: return "SIGILL"
        case SIGFPE: return "SIGFPE"
        default: return "signal \(number)"
        }
    }

    // MARK: - Logging

    /// 记一行。
    static func log(_ message: String) {
        let line = "[\(timestamp())] \(message)\n"
        lock.lock()
        defer { lock.unlock() }
        guard let handle = openLogHandle() else { return }
        handle.seekToEndOfFile()
        handle.write(Data(line.utf8))
    }

    private static func openLogHandle() -> FileHandle? {
        // 目录变了（换存储位置 / 测试）—— 旧的句柄指着一个没用的文件。
        if let logHandle, logHandleURL == logFileURL { return logHandle }
        logHandle = nil
        logHandleURL = logFileURL
        // 文件还不存在 —— `FileHandle(forWritingTo:)` 不会创建它。
        if !FileManager.default.fileExists(atPath: logFileURL.path) {
            guard FileManager.default.createFile(atPath: logFileURL.path, contents: nil) else {
                return nil
            }
        }
        guard let handle = try? FileHandle(forWritingTo: logFileURL) else { return nil }
        handle.seekToEndOfFile()
        logHandle = handle
        return handle
    }

    /// 超过上限就把当前日志转存一份，从新文件继续写。
    private static func rotateLogIfNeeded() {
        let attributes = try? FileManager.default.attributesOfItem(atPath: logFileURL.path)
        let size = (attributes?[.size] as? Int) ?? 0
        guard size > maxLogBytes else { return }
        let archived = logDirectory.appendingPathComponent("only-stickies.log.1")
        try? FileManager.default.removeItem(at: archived)
        try? FileManager.default.moveItem(at: logFileURL, to: archived)
        logHandle = nil
    }

    private static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: Date())
    }

    static func logTail(maxLines: Int = 40) -> String {
        guard let contents = try? String(contentsOf: logFileURL, encoding: .utf8) else {
            return "(日志还没写过)"
        }
        let lines = contents.split(separator: "\n", omittingEmptySubsequences: false)
        return lines.suffix(maxLines).joined(separator: "\n")
    }

    static func writeCrashReport(_ text: String) {
        try? FileManager.default.createDirectory(
            at: logDirectory, withIntermediateDirectories: true)
        if let handle = try? FileHandle(forWritingTo: crashFileURL) {
            handle.seekToEndOfFile()
            handle.write(Data(text.utf8))
            try? handle.close()
        } else {
            try? Data(text.utf8).write(to: crashFileURL, options: .atomic)
        }
    }

    // MARK: - Crash report

    /// 上一次启动崩了吗？
    ///
    /// **看的是文件里有没有内容，不是文件在不在。**
    /// 信号处理用的 fd 是启动时就打开的 —— 那会把标记文件**创建出来**，
    /// 于是每次启动都误报"上次崩了"。内容才是判据。
    static func hasCrashReport() -> Bool {
        let attributes = try? FileManager.default.attributesOfItem(atPath: crashFileURL.path)
        let size = (attributes?[.size] as? Int) ?? 0
        return size > 0
    }

    static func crashReportText() -> String? {
        try? String(contentsOf: crashFileURL, encoding: .utf8)
    }

    /// 看过之后就把标记清掉 —— 下次不该再提醒。
    ///
    /// **截断而不是删除** —— 信号处理函数还攥着那个 fd，
    /// 删了文件的话标记就写进了一个没人看得见的 inode。
    static func clearCrashReport() {
        let handle = try? FileHandle(forWritingTo: crashFileURL)
        handle?.truncateFile(atOffset: 0)
        try? handle?.close()
    }

    /// 在访达里打开日志。
    static func revealLogs() {
        try? FileManager.default.createDirectory(
            at: logDirectory, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([logFileURL])
    }
}
