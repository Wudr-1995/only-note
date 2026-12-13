import Foundation

/// `onlystick` 的参数解析。
///
/// 不用 ArgumentParser（多一个依赖），也不写子命令解析器 —— 就是一个
/// `switch`。
struct CLIParser {
    struct Invocation {
        var request: CLIRequest
        /// 会不会改数据 —— 决定 App 没在跑时能不能走离线降级。
        var isWrite: Bool
        var wantsJSON: Bool
        /// 只读命令在 App 没跑时可以直接读磁盘。
        var allowsOffline: Bool
    }

    enum ParseError: LocalizedError {
        case helpRequested
        case unknownCommand(String)
        case missingArguments(String)
        case badOption(String)

        var errorDescription: String? {
            switch self {
            case .helpRequested:
                return CLIParser.usage
            case .unknownCommand(let name):
                return "不认识的命令：\(name)\n" + CLIParser.usage
            case .missingArguments(let detail):
                return "参数不对：\(detail)\n" + CLIParser.usage
            case .badOption(let detail):
                return "选项不对：\(detail)\n" + CLIParser.usage
            }
        }
    }

    static let usage = """
    用法: onlystick <命令> [参数...]

      list                     列出所有便签
      read <id...>             读便签正文（id 可以是 uuid 前缀）
      search <词>              全文搜索
      stats                    统计
      export --out <目录>      导出备份 zip

      create                   新建便签
      set-text <id...>         改正文（--text）
      append <id...>           追加正文（--text）
      set-color <id...>        换纸色（--color）
      set-size <id...>         改字号（--size）
      set-family <id...>       改字体族（--family）
      pin <id...>              置顶（--off 取消）
      collapse <id...>         折叠（--off 展开）
      delete <id...>           删除

      show <id...>             打开并聚焦
      hide <id...>             收起
      focus                    跳到下一张便签

      raw <json>               透传任意 JSON 命令

    通用选项:
      --json                   输出 JSON
      --all                    对所有便签操作
      --text <正文>            正文内容
      --color <颜色>           yellow blue pink green purple orange gray
      --size <数字>            字号 10...20
      --family <字体族>        sans serif handwriting mono rounded
      --out <目录>             导出目录
      --limit <条数>           搜索结果上限
    """

    /// 哪些命令会改数据。
    static let writeCommands: Set<String> = [
        CLICommand.create, CLICommand.setText, CLICommand.append,
        CLICommand.setColor, CLICommand.setSize, CLICommand.setFamily,
        CLICommand.pin, CLICommand.collapse, CLICommand.delete
    ]

    /// CLIConnection.offlineRead 能直接从磁盘完成的命令。
    static let offlineCommands: Set<String> = [
        CLICommand.list, CLICommand.read, CLICommand.search,
        CLICommand.stats
    ]

    static let appCommands: Set<String> = [
        CLICommand.export, CLICommand.show, CLICommand.hide, CLICommand.focus
    ]

    static func parse(_ arguments: [String]) throws -> Invocation {
        guard let command = arguments.first else {
            throw ParseError.unknownCommand("")
        }
        if command == "--help" || command == "-h" || command == "help" {
            throw ParseError.helpRequested
        }
        var positional: [String] = []
        var options: [String: String] = [:]
        var flags: Set<String> = []
        var wantsJSON = false

        var index = arguments.index(after: arguments.startIndex)
        while index < arguments.endIndex {
            let argument = arguments[index]
            if argument.hasPrefix("--") {
                let name = String(argument.dropFirst(2))
                if name == "json" {
                    wantsJSON = true
                } else if name == "all" || name == "off" || name == "pinned" {
                    flags.insert(name)
                } else {
                    // 需要值的选项
                    let valueIndex = arguments.index(after: index)
                    guard valueIndex < arguments.endIndex else {
                        throw ParseError.badOption("--\(name) 缺值")
                    }
                    options[name] = arguments[valueIndex]
                    index = valueIndex
                }
            } else {
                positional.append(argument)
            }
            index = arguments.index(after: index)
        }

        // raw：整条 JSON 原样透传
        if command == CLICommand.raw {
            guard let payload = positional.first else {
                throw ParseError.missingArguments("raw 需要一段 JSON")
            }
            guard let data = payload.data(using: .utf8),
                  let request = try? JSONDecoder().decode(CLIRequest.self, from: data) else {
                throw ParseError.badOption("raw 的参数不是合法的请求 JSON")
            }
            return Invocation(
                request: request,
                isWrite: writeCommands.contains(request.cmd),
                wantsJSON: wantsJSON,
                allowsOffline: offlineCommands.contains(request.cmd)
            )
        }

        guard writeCommands.contains(command) || offlineCommands.contains(command)
            || appCommands.contains(command) else {
            throw ParseError.unknownCommand(command)
        }

        var request = CLIRequest(cmd: command)

        // 所有选项都进 `args`。字典要先建出来 —— 直接写
        // `request.args?["pinned"] = "true"` 在 args 还是 nil 的时候是
        // 一次**空操作**，开关会被整个丢掉。
        var args: [String: String] = [:]
        if flags.contains("all") { args["all"] = "true" }
        for (key, value) in options { args[key] = value }
        if flags.contains("pinned") { args["pinned"] = "true" }
        switch command {
        case CLICommand.pin:
            args["pinned"] = flags.contains("off") ? "false" : "true"
        case CLICommand.collapse:
            args["collapsed"] = flags.contains("off") ? "false" : "true"
        default:
            break
        }
        request.args = args.isEmpty ? nil : args

        if let text = options["text"] { request.body = text }
        if let out = options["out"] { request.outputPath = out }
        if let limit = options["limit"], let value = Int(limit) { request.limit = value }

        switch command {
        case CLICommand.search:
            guard let query = positional.first, !query.isEmpty else {
                throw ParseError.missingArguments("search 需要一个关键词")
            }
            request.query = query
        case CLICommand.list, CLICommand.stats, CLICommand.focus,
             CLICommand.create, CLICommand.export:
            // 这些命令不要 id。
            break
        default:
            // 有 id 就用；`--all` 是「全部」，不需要 id。
            if !positional.isEmpty {
                request.ids = positional
                request.id = positional.first
            } else if args["all"] != "true" {
                throw ParseError.missingArguments("\(command) 至少要一个便签 id")
            }
        }

        return Invocation(
            request: request,
            isWrite: writeCommands.contains(command),
            wantsJSON: wantsJSON,
            allowsOffline: offlineCommands.contains(command)
        )
    }
}
