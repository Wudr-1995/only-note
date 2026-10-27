import Foundation

setvbuf(stdout, nil, _IONBF, 0)

/// 只stick —— 控制 only-stickies 的命令行工具。
///
/// 设计在 `docs/design/cli/README.md`。

let arguments = Array(CommandLine.arguments.dropFirst())

do {
    let invocation = try CLIParser.parse(arguments)
    let response = try CLIConnection.send(
        invocation.request, allowsOffline: invocation.allowsOffline)

    guard response.ok else {
        let message = response.error ?? "未知错误"
        FileHandle.standardError.write(Data("错误：\(message)\n".utf8))
        exit(1)
    }

    if invocation.wantsJSON || invocation.request.cmd == CLICommand.raw {
        print(CLIFormatter.json(response.result))
    } else {
        print(CLIFormatter.human(response.result, command: invocation.request.cmd))
    }
    exit(0)
} catch CLIParser.ParseError.helpRequested {
    print(CLIParser.usage)
    exit(0)
} catch let error as CLIParser.ParseError {
    FileHandle.standardError.write(Data("错误：\(error.localizedDescription)\n".utf8))
    exit(2)
} catch {
    FileHandle.standardError.write(Data("错误：\(error.localizedDescription)\n".utf8))
    exit(2)
}
